import 'dart:async';
import 'dart:convert';

import 'package:PiliPlus/ai_agent/core/error_and_failover.dart';
import 'package:PiliPlus/ai_agent/core/reasoning_parser.dart';
import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/ai_agent/proxy/agent_proxy_service.dart';
import 'package:dio/dio.dart';

class AgentToolSchema {
  final String name;
  final String description;
  final Map<String, dynamic> parameters;

  const AgentToolSchema({
    required this.name,
    required this.description,
    required this.parameters,
  });
}

/// OpenAI Chat Completions 兼容后端（支持流式 SSE、Tool Calls、Reasoning、Vision、Model 探测）
class OpenAiCompatibleBackend {
  Dio _buildDio(AgentChannel channel, String apiKey) {
    return AgentProxyService.instance.createProxiedDio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 25),
        receiveTimeout: Duration(seconds: channel.timeoutSeconds.clamp(15, 300)),
        sendTimeout: const Duration(seconds: 30),
        validateStatus: (_) => true,
        headers: {
          'content-type': 'application/json',
          if (apiKey.trim().isNotEmpty) 'authorization': 'Bearer ${apiKey.trim()}',
          ...channel.customHeaders,
        },
      ),
    );
  }

  static String chatEndpoint(String baseUrl) {
    final cleaned = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (cleaned.endsWith('/chat/completions')) return cleaned;
    return '$cleaned/chat/completions';
  }

  static String modelsEndpoint(String baseUrl) {
    var cleaned = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (cleaned.endsWith('/chat/completions')) {
      cleaned = cleaned.substring(0, cleaned.length - '/chat/completions'.length);
    }
    if (cleaned.endsWith('/models')) return cleaned;
    return '$cleaned/models';
  }

  /// 探测渠道可用模型并按命名规则推断能力画像
  Future<List<AgentModelProfile>> listModels({
    required AgentChannel channel,
    required String apiKey,
  }) async {
    final url = modelsEndpoint(channel.baseUrl);
    final dio = _buildDio(channel, apiKey);
    try {
      final res = await dio.get<dynamic>(url);
      final status = res.statusCode ?? 0;
      if (status < 200 || status >= 300) {
        throw AgentHttpException(
          statusCode: status,
          body: res.data?.toString() ?? '',
          message: '获取模型列表失败 ($status)',
        );
      }
      final data = res.data is String ? jsonDecode(res.data as String) : res.data;
      final list = (data is Map ? data['data'] : data) as List? ?? const [];
      final models = <AgentModelProfile>[];
      for (final raw in list) {
        if (raw is! Map) continue;
        final id = raw['id']?.toString() ?? '';
        if (id.isEmpty) continue;
        models.add(inferProfile(id));
      }
      models.sort((a, b) => a.modelId.compareTo(b.modelId));
      return models;
    } finally {
      dio.close();
    }
  }

  static AgentModelProfile inferProfile(String modelId) {
    final low = modelId.toLowerCase();
    final isVision = low.contains('vision') ||
        low.contains('-vl') ||
        low.contains('4o') ||
        low.contains('4.1') ||
        low.contains('4.5') ||
        low.contains('gemini') ||
        low.contains('claude-3') ||
        low.contains('claude-4') ||
        low.contains('claude-sonnet') ||
        low.contains('claude-opus') ||
        low.contains('glm-4v') ||
        low.contains('glm-5') ||
        low.contains('qwen3') ||
        low.contains('qwen2.5-vl') ||
        low.contains('minimax');
    final isVideo = low.contains('gemini');
    final isFast = low.contains('flash') ||
        low.contains('mini') ||
        low.contains('lite') ||
        low.contains('haiku');
    final isReasoning = low.contains('reasoner') ||
        low.contains('thinking') ||
        low.contains('-r1') ||
        low.endsWith('r1') ||
        low.contains('qwq') ||
        low.startsWith('o1') ||
        low.startsWith('o3') ||
        low.startsWith('o4');
    final ctx = (low.contains('gemini') || low.contains('claude'))
        ? 200000
        : (low.contains('128k') ||
                low.contains('deepseek') ||
                low.contains('qwen3') ||
                low.contains('glm-5') ||
                low.contains('minimax'))
            ? 128000
            : 64000;
    return AgentModelProfile(
      modelId: modelId,
      displayName: modelId,
      contextWindow: ctx,
      supportsVision: isVision,
      supportsVideo: isVideo,
      supportsTools: true,
      costTier: isReasoning ? 'reasoning' : (isFast ? 'fast' : 'standard'),
    );
  }

  Future<AgentMessage> completeChat({
    required AgentChannel channel,
    required AgentModelProfile model,
    required String apiKey,
    required List<AgentMessage> messages,
    List<AgentToolSchema> tools = const [],
    double temperature = 0.65,
    bool stream = true,
    void Function(AgentTurnEvent event)? onEvent,
  }) async {
    final endpoint = chatEndpoint(channel.baseUrl);
    if (!endpoint.startsWith('http://') && !endpoint.startsWith('https://')) {
      throw ArgumentError('无效 OpenAI API URL: $endpoint');
    }

    final dio = _buildDio(channel, apiKey);
    try {
      final body = <String, dynamic>{
        'model': model.modelId,
        'messages': _encodeMessages(messages, supportsVision: model.supportsVision),
        'temperature': temperature,
        'max_tokens': model.maxOutputTokens.clamp(512, 16384),
        if (tools.isNotEmpty && model.supportsTools)
          'tools': tools
              .map(
                (t) => {
                  'type': 'function',
                  'function': {
                    'name': t.name,
                    'description': t.description,
                    'parameters': t.parameters,
                  },
                },
              )
              .toList(),
        if (stream) 'stream': true,
        if (stream) 'stream_options': const {'include_usage': true},
      };

      if (!stream) {
        var res = await dio.post<dynamic>(endpoint, data: jsonEncode(body));
        var st = res.statusCode ?? 0;
        if ((st == 400 || st == 422) && _shouldStripReasoningContent(res.data)) {
          final cleanBody = _withoutAssistantReasoningContent(body);
          res = await dio.post<dynamic>(endpoint, data: jsonEncode(cleanBody));
        }
        final parsed = _parseJsonResponse(res, channel, model);
        return _ensureUsageFallback(parsed, messages, channel, model);
      }

      var currentBody = body;
      var res = await dio.post<ResponseBody>(
        endpoint,
        data: jsonEncode(currentBody),
        options: Options(responseType: ResponseType.stream),
      );
      var status = res.statusCode ?? 0;
      if ((status == 400 || status == 422) &&
          (currentBody.containsKey('stream_options') ||
              _hasAssistantReasoningContent(currentBody))) {
        final errPreview = await _readStreamBody(res.data);
        final lowerErr = errPreview.toLowerCase();
        final retryStripStreamOpts =
            lowerErr.contains('stream_options') ||
            lowerErr.contains('include_usage');
        final retryStripReasoning = _shouldStripReasoningContent(errPreview);
        if (retryStripStreamOpts || retryStripReasoning) {
          var fallbackBody = Map<String, dynamic>.from(currentBody);
          if (retryStripStreamOpts) fallbackBody.remove('stream_options');
          if (retryStripReasoning) {
            fallbackBody = _withoutAssistantReasoningContent(fallbackBody);
          }
          res = await dio.post<ResponseBody>(
            endpoint,
            data: jsonEncode(fallbackBody),
            options: Options(responseType: ResponseType.stream),
          );
          status = res.statusCode ?? 0;
        } else {
          final hdrs = <String, String>{};
          res.headers.forEach((k, v) {
            if (v.isNotEmpty) hdrs[k] = v.join(',');
          });
          throw AgentHttpException(
            statusCode: status,
            body: errPreview,
            headers: hdrs,
            message: 'OpenAI 请求失败 (HTTP $status)',
          );
        }
      }
      if (status < 200 || status >= 300) {
        final errBody = await _readStreamBody(res.data);
        final hdrs = <String, String>{};
        res.headers.forEach((k, v) {
          if (v.isNotEmpty) hdrs[k] = v.join(',');
        });
        throw AgentHttpException(
          statusCode: status,
          body: errBody,
          headers: hdrs,
          message: 'OpenAI 请求失败 (HTTP $status)',
        );
      }

      final contentType =
          res.headers.value('content-type')?.toLowerCase() ?? '';
      if (contentType.contains('application/json') &&
          !contentType.contains('event-stream')) {
        final full = await _readStreamBody(res.data);
        final parsed = _parseDecodedJson(
          jsonDecode(full) as Map<String, dynamic>,
          channel,
          model,
        );
        return _ensureUsageFallback(parsed, messages, channel, model);
      }

      final streamed = await _consumeSse(res.data!, channel, model, onEvent);
      return _ensureUsageFallback(streamed, messages, channel, model);
    } finally {
      dio.close();
    }
  }

  List<Map<String, dynamic>> _encodeMessages(
    List<AgentMessage> messages, {
    required bool supportsVision,
  }) {
    final encoded = <Map<String, dynamic>>[];

    for (final m in messages) {
      switch (m.role) {
        case AgentMessageRole.system:
          encoded.add({
            'role': 'system',
            'content': m.plainText,
          });
        case AgentMessageRole.user:
          final imgs = m.images;
          if (imgs.isNotEmpty && supportsVision) {
            final content = <Map<String, dynamic>>[
              if (m.plainText.isNotEmpty)
                {'type': 'text', 'text': m.plainText},
              for (final img in imgs)
                if (img.base64Data != null && img.base64Data!.isNotEmpty) ...[
                  if (img.text.isNotEmpty)
                    {'type': 'text', 'text': img.text},
                  {
                    'type': 'image_url',
                    'image_url': {
                      'url':
                          'data:${img.mimeType ?? 'image/jpeg'};base64,${img.base64Data}',
                    },
                  },
                ],
            ];
            encoded.add({'role': 'user', 'content': content});
          } else {
            final extra = imgs.isNotEmpty
                ? '\n[附带 ${imgs.length} 张图片，但当前模型不支持视觉识别]'
                : '';
            encoded.add({
              'role': 'user',
              'content': '${m.plainText}$extra'.trim(),
            });
          }
        case AgentMessageRole.assistant:
          final toolCalls = m.toolCalls;
          final txt = m.plainText;
          final reasoning = m.reasoningText;
          final map = <String, dynamic>{
            'role': 'assistant',
            'content': txt.isNotEmpty ? txt : (toolCalls.isEmpty ? '' : null),
          };
          if (toolCalls.isNotEmpty) {
            if (reasoning.isNotEmpty) {
              map['reasoning_content'] = reasoning;
            }
            map['tool_calls'] = toolCalls
                .map(
                  (tc) => {
                    'id': tc.toolCallId ?? 'call_${tc.toolName}',
                    'type': 'function',
                    'function': {
                      'name': tc.toolName ?? '',
                      'arguments': jsonEncode(tc.arguments ?? const {}),
                    },
                  },
                )
                .toList();
          }
          encoded.add(map);
        case AgentMessageRole.tool:
          final carriedImages = <AgentMessagePart>[];
          for (final tr in m.toolResults) {
            encoded.add({
              'role': 'tool',
              'tool_call_id': tr.toolCallId ?? '',
              'content': tr.text,
            });
            carriedImages.addAll(tr.embeddedMedia);
          }
          // 所有 tool 消息输出完毕后再附带合成的 user 载体携带截图，严格遵守 OpenAI 工具序列规范
          if (carriedImages.isNotEmpty && supportsVision) {
            final carrier = <Map<String, dynamic>>[
              {
                'type': 'text',
                'text': '[系统视觉载体] 以下是工具采集的高清视频抽帧图像（附时间戳水印），请结合文字分析结果仔细审视；若某一段画面仍不够清晰，请再次调用 inspect_video_frames 并提高 fps 进行特写细看：',
              },
              for (final media in carriedImages)
                if (media.base64Data != null &&
                    media.base64Data!.isNotEmpty) ...[
                  if (media.text.isNotEmpty)
                    {'type': 'text', 'text': media.text},
                  {
                    'type': 'image_url',
                    'image_url': {
                      'url':
                          'data:${media.mimeType ?? 'image/jpeg'};base64,${media.base64Data}',
                    },
                  },
                ],
            ];
            encoded.add({'role': 'user', 'content': carrier});
          }
      }
    }

    return encoded;
  }

  static bool _hasAssistantReasoningContent(Map<String, dynamic> body) {
    final msgs = body['messages'];
    if (msgs is! List) return false;
    return msgs.any(
      (m) => m is Map && m.containsKey('reasoning_content'),
    );
  }

  static bool _shouldStripReasoningContent(dynamic errData) {
    final s = '$errData'.toLowerCase();
    return s.contains('reasoning_content') &&
        (s.contains('unknown') ||
            s.contains('extra') ||
            s.contains('invalid') ||
            s.contains('unexpected') ||
            s.contains('unsupported') ||
            s.contains('not supported') ||
            s.contains('not allowed') ||
            s.contains('unrecognized'));
  }

  static Map<String, dynamic> _withoutAssistantReasoningContent(
    Map<String, dynamic> body,
  ) {
    final copy = Map<String, dynamic>.from(body);
    final msgs = body['messages'];
    if (msgs is List) {
      copy['messages'] = msgs.map((m) {
        if (m is Map && m.containsKey('reasoning_content')) {
          return Map<String, dynamic>.from(m)..remove('reasoning_content');
        }
        return m;
      }).toList();
    }
    return copy;
  }

  Future<AgentMessage> _consumeSse(
    ResponseBody body,
    AgentChannel channel,
    AgentModelProfile model,
    void Function(AgentTurnEvent event)? onEvent,
  ) async {
    final textBuf = StringBuffer();
    final reasonBuf = StringBuffer();
    final streamParser = ReasoningStreamParser();
    bool sawNativeReasoning = false;
    final toolAccum = <int, _ToolAcc>{};
    AgentTokenUsage? usage;
    final rawNonSseLines = <String>[];

    void emitParsed({required String textDelta, required String reasoningDelta}) {
      if (reasoningDelta.isNotEmpty) {
        reasonBuf.write(reasoningDelta);
        onEvent?.call(
          AgentTurnEvent(
            kind: AgentTurnEventKind.reasoningDelta,
            message: reasoningDelta,
          ),
        );
      }
      if (textDelta.isNotEmpty) {
        textBuf.write(textDelta);
        onEvent?.call(
          AgentTurnEvent(
            kind: AgentTurnEventKind.textDelta,
            message: textDelta,
          ),
        );
      }
    }

    final lineStream = body.stream
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter());

    await for (final line in lineStream) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      if (!trimmed.startsWith('data:')) {
        rawNonSseLines.add(trimmed);
        continue;
      }
      final payload = trimmed.substring(5).trim();
      if (payload == '[DONE]') break;

      dynamic decoded;
      try {
        decoded = jsonDecode(payload);
      } catch (_) {
        continue;
      }
      if (decoded is! Map) continue;
      final map = decoded.cast<String, dynamic>();

      if (map['error'] != null) {
        final err = map['error'];
        final errMsg = err is Map
            ? (err['message']?.toString() ?? jsonEncode(err))
            : '$err';
        throw AgentHttpException(
          statusCode: 400,
          body: payload,
          message: errMsg,
        );
      }

      if (map['usage'] is Map) {
        final u = (map['usage'] as Map).cast<String, dynamic>();
        final details = (u['prompt_tokens_details'] as Map?)
                ?.cast<String, dynamic>() ??
            (u['input_tokens_details'] as Map?)?.cast<String, dynamic>();
        final cached = (details?['cached_tokens'] as num?)?.toInt() ??
            (u['prompt_cache_hit_tokens'] as num?)?.toInt() ??
            (u['cached_tokens'] as num?)?.toInt() ??
            0;
        final prompt = (u['prompt_tokens'] as num?)?.toInt() ??
            (u['input_tokens'] as num?)?.toInt() ??
            0;
        final comp = (u['completion_tokens'] as num?)?.toInt() ??
            (u['output_tokens'] as num?)?.toInt() ??
            0;
        usage = AgentTokenUsage(
          promptTokens: prompt,
          completionTokens: comp,
          totalTokens: (u['total_tokens'] as num?)?.toInt() ?? (prompt + comp),
          cachedTokens: cached,
        );
      }

      final choices = map['choices'] as List?;
      if (choices == null || choices.isEmpty) continue;
      final c0 = choices.first as Map;
      final delta = (c0['delta'] as Map?)?.cast<String, dynamic>() ??
          (c0['message'] as Map?)?.cast<String, dynamic>();
      if (delta == null) continue;

      final rChunk = ReasoningPayloadExtractor.extractFromMap(delta);
      if (rChunk.isNotEmpty) {
        sawNativeReasoning = true;
        emitParsed(textDelta: '', reasoningDelta: rChunk);
      }

      final cChunk = delta['content']?.toString();
      if (cChunk != null && cChunk.isNotEmpty) {
        final parsed = streamParser.addChunk(cChunk);
        emitParsed(
          textDelta: parsed.textDelta,
          reasoningDelta: parsed.reasoningDelta,
        );
      }

      final tcs = delta['tool_calls'] as List?;
      if (tcs != null) {
        for (final rawTc in tcs) {
          if (rawTc is! Map) continue;
          final idx = (rawTc['index'] as num?)?.toInt() ?? 0;
          final acc = toolAccum.putIfAbsent(idx, () => _ToolAcc());
          if (rawTc['id'] != null && '${rawTc['id']}'.isNotEmpty) {
            acc.id = '${rawTc['id']}';
          }
          final fn = rawTc['function'];
          if (fn is Map) {
            if (fn['name'] != null && '${fn['name']}'.isNotEmpty) {
              acc.name += '${fn['name']}';
            }
            if (fn['arguments'] != null) {
              acc.args.write('${fn['arguments']}');
            }
          }
        }
      }
    }

    final flushed = streamParser.finish();
    emitParsed(
      textDelta: flushed.textDelta,
      reasoningDelta: flushed.reasoningDelta,
    );

    // 兜底：部分代理忽略 stream=true 直接返回单行完整 JSON
    if (textBuf.isEmpty &&
        reasonBuf.isEmpty &&
        toolAccum.isEmpty &&
        rawNonSseLines.isNotEmpty) {
      final joined = rawNonSseLines.join('\n');
      try {
        final decoded = jsonDecode(joined);
        if (decoded is Map<String, dynamic>) {
          final parsed = _parseDecodedJson(decoded, channel, model);
          for (final p in parsed.parts) {
            if (p.type == AgentPartType.reasoning && p.text.isNotEmpty) {
              onEvent?.call(
                AgentTurnEvent(
                  kind: AgentTurnEventKind.reasoningDelta,
                  message: p.text,
                ),
              );
            } else if (p.type == AgentPartType.text && p.text.isNotEmpty) {
              onEvent?.call(
                AgentTurnEvent(
                  kind: AgentTurnEventKind.textDelta,
                  message: p.text,
                ),
              );
            }
          }
          return parsed;
        }
      } catch (_) {}
    }

    final parts = <AgentMessagePart>[];
    if (reasonBuf.isNotEmpty) {
      parts.add(
        AgentMessagePart.reasoning(
          reasonBuf.toString().trim(),
          metadata: sawNativeReasoning ? const {'native': true} : null,
        ),
      );
    }
    if (textBuf.isNotEmpty) {
      parts.add(AgentMessagePart.text(textBuf.toString().trim()));
    }
    final sortedKeys = toolAccum.keys.toList()..sort();
    for (final k in sortedKeys) {
      final acc = toolAccum[k]!;
      if (acc.name.trim().isEmpty) continue;
      parts.add(
        AgentMessagePart.toolCall(
          id: acc.id.isNotEmpty
              ? acc.id
              : 'call_${DateTime.now().microsecondsSinceEpoch}_$k',
          name: acc.name.trim(),
          arguments: _safeDecodeJsonObject(acc.args.toString()),
        ),
      );
    }

    return AgentMessage(
      id: 'asst_${DateTime.now().microsecondsSinceEpoch}',
      role: AgentMessageRole.assistant,
      parts: parts.isEmpty ? [AgentMessagePart.text('')] : parts,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
      usage: usage,
      modelUsed: model.modelId,
      channelUsed: channel.name,
    );
  }

  AgentMessage _parseJsonResponse(
    Response<dynamic> res,
    AgentChannel channel,
    AgentModelProfile model,
  ) {
    final status = res.statusCode ?? 0;
    final bodyStr = res.data is String ? res.data as String : jsonEncode(res.data);
    if (status < 200 || status >= 300) {
      final hdrs = <String, String>{};
      res.headers.forEach((k, v) {
        if (v.isNotEmpty) hdrs[k] = v.join(',');
      });
      throw AgentHttpException(
        statusCode: status,
        body: bodyStr,
        headers: hdrs,
        message: 'OpenAI 请求失败 (HTTP $status)',
      );
    }
    final map = res.data is Map<String, dynamic>
        ? res.data as Map<String, dynamic>
        : (jsonDecode(bodyStr) as Map).cast<String, dynamic>();
    return _parseDecodedJson(map, channel, model);
  }

  AgentMessage _parseDecodedJson(
    Map<String, dynamic> map,
    AgentChannel channel,
    AgentModelProfile model,
  ) {
    if (map['error'] != null) {
      throw AgentHttpException(
        statusCode: 400,
        body: jsonEncode(map),
        message: map['error'].toString(),
      );
    }
    final choices = map['choices'] as List? ?? const [];
    final msg = choices.isNotEmpty && choices.first is Map
        ? ((choices.first as Map)['message'] as Map?)?.cast<String, dynamic>() ??
            const <String, dynamic>{}
        : const <String, dynamic>{};
    final parts = <AgentMessagePart>[];
    final nativeReasoning = ReasoningPayloadExtractor.extractFromMap(msg);
    final rawContent = msg['content']?.toString() ?? '';
    final split = ReasoningStreamParser.extractComplete(rawContent);
    final combinedReasoning = [
      if (nativeReasoning.trim().isNotEmpty) nativeReasoning.trim(),
      if (split.reasoning.isNotEmpty) split.reasoning,
    ].join('\n\n');
    if (combinedReasoning.isNotEmpty) {
      parts.add(
        AgentMessagePart.reasoning(
          combinedReasoning,
          metadata: nativeReasoning.isNotEmpty ? const {'native': true} : null,
        ),
      );
    }
    if (split.cleanText.isNotEmpty) {
      parts.add(AgentMessagePart.text(split.cleanText));
    }
    final toolCalls = msg['tool_calls'] as List? ?? const [];
    int idx = 0;
    for (final raw in toolCalls) {
      if (raw is! Map) continue;
      final fn = (raw['function'] as Map?)?.cast<String, dynamic>() ?? const {};
      final name = fn['name']?.toString() ?? '';
      if (name.isEmpty) continue;
      parts.add(
        AgentMessagePart.toolCall(
          id: raw['id']?.toString() ?? 'call_${idx++}',
          name: name,
          arguments: _safeDecodeJsonObject(fn['arguments']?.toString() ?? '{}'),
        ),
      );
    }
    AgentTokenUsage? usage;
    if (map['usage'] is Map) {
      final u = (map['usage'] as Map).cast<String, dynamic>();
      final details = (u['prompt_tokens_details'] as Map?)
              ?.cast<String, dynamic>() ??
          (u['input_tokens_details'] as Map?)?.cast<String, dynamic>();
      final cached = (details?['cached_tokens'] as num?)?.toInt() ??
          (u['prompt_cache_hit_tokens'] as num?)?.toInt() ??
          (u['cached_tokens'] as num?)?.toInt() ??
          0;
      final prompt = (u['prompt_tokens'] as num?)?.toInt() ??
          (u['input_tokens'] as num?)?.toInt() ??
          0;
      final comp = (u['completion_tokens'] as num?)?.toInt() ??
          (u['output_tokens'] as num?)?.toInt() ??
          0;
      usage = AgentTokenUsage(
        promptTokens: prompt,
        completionTokens: comp,
        totalTokens: (u['total_tokens'] as num?)?.toInt() ?? (prompt + comp),
        cachedTokens: cached,
      );
    }
    return AgentMessage(
      id: 'asst_${DateTime.now().microsecondsSinceEpoch}',
      role: AgentMessageRole.assistant,
      parts: parts.isEmpty ? [AgentMessagePart.text('')] : parts,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
      usage: usage,
      modelUsed: model.modelId,
      channelUsed: channel.name,
    );
  }

  static Future<String> _readStreamBody(ResponseBody? body) async {
    if (body == null) return '';
    final bytes = await body.stream.fold<List<int>>(
      <int>[],
      (acc, chunk) => acc..addAll(chunk),
    );
    return utf8.decode(bytes, allowMalformed: true);
  }

  static int estimateTextTokens(String text) {
    if (text.isEmpty) return 0;
    int cjk = 0;
    int ascii = 0;
    for (final r in text.runes) {
      if ((r >= 0x4E00 && r <= 0x9FFF) || (r >= 0x3040 && r <= 0x30FF)) {
        cjk++;
      } else {
        ascii++;
      }
    }
    return ((cjk / 1.25) + (ascii / 3.6)).ceil().clamp(1, 2000000);
  }

  static AgentMessage _ensureUsageFallback(
    AgentMessage msg,
    List<AgentMessage> promptMessages,
    AgentChannel channel,
    AgentModelProfile model,
  ) {
    final u = msg.usage;
    if (u != null && (u.promptTokens > 0 || u.completionTokens > 0)) {
      return msg;
    }
    var pTok = 0;
    for (final m in promptMessages) {
      pTok += estimateTextTokens(m.plainText) + 6;
    }
    final outBuf = StringBuffer();
    for (final p in msg.parts) {
      if (p.text.isNotEmpty) outBuf.write(p.text);
      if (p.arguments != null) outBuf.write(jsonEncode(p.arguments));
    }
    final cTok = estimateTextTokens(outBuf.toString()).clamp(1, 1000000);
    return msg.copyWith(
      usage: AgentTokenUsage(
        promptTokens: pTok,
        completionTokens: cTok,
        totalTokens: pTok + cTok,
        cachedTokens: u?.cachedTokens ?? 0,
      ),
      modelUsed: msg.modelUsed ?? model.modelId,
      channelUsed: msg.channelUsed ?? channel.name,
    );
  }

  static Map<String, dynamic> _safeDecodeJsonObject(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return const {};
    try {
      final v = jsonDecode(trimmed);
      if (v is Map) return v.cast<String, dynamic>();
      return {'value': v};
    } catch (_) {
      return {'_raw': trimmed};
    }
  }
}

class _ToolAcc {
  String id = '';
  String name = '';
  final StringBuffer args = StringBuffer();
}
