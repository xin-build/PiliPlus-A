import 'dart:async';
import 'dart:convert';

import 'package:PiliPlus/ai_agent/backends/openai_backend.dart';
import 'package:PiliPlus/ai_agent/core/error_and_failover.dart';
import 'package:PiliPlus/ai_agent/core/reasoning_parser.dart';
import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/ai_agent/proxy/agent_proxy_service.dart';
import 'package:dio/dio.dart';

/// Anthropic Messages API 后端（原生支持 Tool Use、Thinking 与 tool_result 内嵌图像）
class AnthropicBackend {
  Dio _buildDio(AgentChannel channel, String apiKey) {
    return AgentProxyService.instance.createProxiedDio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 25),
        receiveTimeout: Duration(seconds: channel.timeoutSeconds.clamp(15, 300)),
        sendTimeout: const Duration(seconds: 30),
        validateStatus: (_) => true,
        headers: {
          'content-type': 'application/json',
          'anthropic-version': '2023-06-01',
          if (apiKey.trim().isNotEmpty) 'x-api-key': apiKey.trim(),
          ...channel.customHeaders,
        },
      ),
    );
  }

  static String endpoint(String baseUrl) {
    final cleaned = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (cleaned.endsWith('/messages')) return cleaned;
    if (cleaned.endsWith('/v1')) return '$cleaned/messages';
    return '$cleaned/v1/messages';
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
    final url = endpoint(channel.baseUrl);
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      throw ArgumentError('无效 Anthropic API URL: $url');
    }

    final dio = _buildDio(channel, apiKey);
    try {
      final sysBuf = StringBuffer();
      final encodedMsgs = <Map<String, dynamic>>[];

      void appendMerged(String role, List<Map<String, dynamic>> blocks) {
        if (blocks.isEmpty) return;
        if (encodedMsgs.isNotEmpty && encodedMsgs.last['role'] == role) {
          final prev = encodedMsgs.last['content'] as List<Map<String, dynamic>>;
          prev.addAll(blocks);
        } else {
          encodedMsgs.add({'role': role, 'content': blocks});
        }
      }

      for (final m in messages) {
        if (m.role == AgentMessageRole.system) {
          if (m.plainText.isNotEmpty) {
            if (sysBuf.isNotEmpty) sysBuf.writeln('\n');
            sysBuf.write(m.plainText);
          }
          continue;
        }
        if (m.role == AgentMessageRole.user) {
          final blocks = <Map<String, dynamic>>[];
          if (m.plainText.isNotEmpty) {
            blocks.add({'type': 'text', 'text': m.plainText});
          }
          for (final img in m.images) {
            if (model.supportsVision &&
                img.base64Data != null &&
                img.base64Data!.isNotEmpty) {
              if (img.text.isNotEmpty) {
                blocks.add({'type': 'text', 'text': img.text});
              }
              blocks.add({
                'type': 'image',
                'source': {
                  'type': 'base64',
                  'media_type': img.mimeType ?? 'image/jpeg',
                  'data': img.base64Data,
                },
              });
            }
          }
          appendMerged('user', blocks);
        } else if (m.role == AgentMessageRole.assistant) {
          final blocks = <Map<String, dynamic>>[];
          for (final rp in m.parts.where((p) => p.type == AgentPartType.reasoning)) {
            final meta = rp.metadata;
            if (meta?['isRedacted'] == true &&
                meta?['redactedData'] is String) {
              blocks.add({
                'type': 'redacted_thinking',
                'data': meta!['redactedData'],
              });
            } else if (meta?['signature'] is String &&
                (meta!['signature'] as String).isNotEmpty &&
                rp.text.isNotEmpty) {
              blocks.add({
                'type': 'thinking',
                'thinking': rp.text,
                'signature': meta['signature'],
              });
            }
          }
          if (m.plainText.isNotEmpty) {
            blocks.add({'type': 'text', 'text': m.plainText});
          }
          for (final tc in m.toolCalls) {
            blocks.add({
              'type': 'tool_use',
              'id': tc.toolCallId ?? 'toolu_${tc.toolName}',
              'name': tc.toolName ?? '',
              'input': tc.arguments ?? const {},
            });
          }
          appendMerged('assistant', blocks);
        } else if (m.role == AgentMessageRole.tool) {
          final blocks = <Map<String, dynamic>>[];
          for (final tr in m.toolResults) {
            final contentBlocks = <Map<String, dynamic>>[
              {'type': 'text', 'text': tr.text},
            ];
            if (model.supportsVision) {
              for (final media in tr.embeddedMedia) {
                if (media.base64Data != null && media.base64Data!.isNotEmpty) {
                  if (media.text.isNotEmpty) {
                    contentBlocks.add({'type': 'text', 'text': media.text});
                  }
                  contentBlocks.add({
                    'type': 'image',
                    'source': {
                      'type': 'base64',
                      'media_type': media.mimeType ?? 'image/jpeg',
                      'data': media.base64Data,
                    },
                  });
                }
              }
            }
            blocks.add({
              'type': 'tool_result',
              'tool_use_id': tr.toolCallId ?? '',
              'content': contentBlocks,
              if (tr.isError) 'is_error': true,
            });
          }
          appendMerged('user', blocks);
        }
      }

      final enableThinking = ReasoningPayloadExtractor.isReasoningCapable(model);
      final maxTokens = model.maxOutputTokens.clamp(2048, 32768);
      final budgetTokens = (maxTokens * 0.6).round().clamp(1024, maxTokens - 512);
      final body = <String, dynamic>{
        'model': model.modelId,
        if (sysBuf.isNotEmpty) 'system': sysBuf.toString(),
        'messages': encodedMsgs,
        'max_tokens': maxTokens,
        if (enableThinking)
          'thinking': {
            'type': 'enabled',
            'budget_tokens': budgetTokens,
          }
        else
          'temperature': temperature,
        if (tools.isNotEmpty && model.supportsTools)
          'tools': tools
              .map(
                (t) => {
                  'name': t.name,
                  'description': t.description,
                  'input_schema': t.parameters,
                },
              )
              .toList(),
        if (stream) 'stream': true,
      };

      if (!stream) {
        var res = await dio.post<dynamic>(url, data: jsonEncode(body));
        var st = res.statusCode ?? 0;
        if ((st == 400 || st == 422) && body.containsKey('thinking')) {
          final errText = '${res.data}'.toLowerCase();
          if (errText.contains('thinking') || errText.contains('budget_tokens')) {
            final fallbackBody = Map<String, dynamic>.from(body)
              ..remove('thinking')
              ..['temperature'] = temperature;
            res = await dio.post<dynamic>(url, data: jsonEncode(fallbackBody));
          }
        }
        return _parseJson(res, channel, model);
      }

      var res = await dio.post<ResponseBody>(
        url,
        data: jsonEncode(body),
        options: Options(responseType: ResponseType.stream),
      );
      var status = res.statusCode ?? 0;
      if ((status == 400 || status == 422) && body.containsKey('thinking')) {
        final bytes = await res.data!.stream.fold<List<int>>(
          [],
          (acc, c) => acc..addAll(c),
        );
        final errStr = utf8.decode(bytes, allowMalformed: true);
        if (errStr.toLowerCase().contains('thinking') ||
            errStr.toLowerCase().contains('budget_tokens')) {
          final fallbackBody = Map<String, dynamic>.from(body)
            ..remove('thinking')
            ..['temperature'] = temperature;
          res = await dio.post<ResponseBody>(
            url,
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
            body: errStr,
            headers: hdrs,
            message: 'Anthropic 请求失败 (HTTP $status)',
          );
        }
      }
      if (status < 200 || status >= 300) {
        final bytes = await res.data!.stream.fold<List<int>>(
          [],
          (acc, c) => acc..addAll(c),
        );
        final hdrs = <String, String>{};
        res.headers.forEach((k, v) {
          if (v.isNotEmpty) hdrs[k] = v.join(',');
        });
        throw AgentHttpException(
          statusCode: status,
          body: utf8.decode(bytes, allowMalformed: true),
          headers: hdrs,
          message: 'Anthropic 请求失败 (HTTP $status)',
        );
      }

      return await _consumeSse(res.data!, channel, model, onEvent);
    } finally {
      dio.close();
    }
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
    final blocks = <int, _AnthBlock>{};
    int promptTokens = 0;
    int outputTokens = 0;
    int cachedTokens = 0;

    void emitTextTagChunk(String chunk) {
      final parsed = streamParser.addChunk(chunk);
      if (parsed.reasoningDelta.isNotEmpty) {
        reasonBuf.write(parsed.reasoningDelta);
        onEvent?.call(
          AgentTurnEvent(
            kind: AgentTurnEventKind.reasoningDelta,
            message: parsed.reasoningDelta,
          ),
        );
      }
      if (parsed.textDelta.isNotEmpty) {
        textBuf.write(parsed.textDelta);
        onEvent?.call(
          AgentTurnEvent(
            kind: AgentTurnEventKind.textDelta,
            message: parsed.textDelta,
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
      if (!trimmed.startsWith('data:')) continue;
      final payload = trimmed.substring(5).trim();
      if (payload.isEmpty || payload == '[DONE]') continue;
      dynamic decoded;
      try {
        decoded = jsonDecode(payload);
      } catch (_) {
        continue;
      }
      if (decoded is! Map) continue;
      final map = decoded.cast<String, dynamic>();
      final type = map['type']?.toString() ?? '';

      switch (type) {
        case 'error':
          throw AgentHttpException(
            statusCode: 400,
            body: payload,
            message: map['error']?.toString() ?? 'Anthropic error',
          );
        case 'message_start':
          final usage = (map['message']?['usage'] as Map?)?.cast<String, dynamic>();
          final baseIn = (usage?['input_tokens'] as num?)?.toInt() ?? 0;
          final cacheWrite =
              (usage?['cache_creation_input_tokens'] as num?)?.toInt() ?? 0;
          final cacheRead =
              (usage?['cache_read_input_tokens'] as num?)?.toInt() ?? 0;
          promptTokens = baseIn + cacheWrite + cacheRead;
          cachedTokens = cacheRead;
        case 'content_block_start':
          final idx = (map['index'] as num?)?.toInt() ?? 0;
          final cb = (map['content_block'] as Map?)?.cast<String, dynamic>() ?? {};
          final bType = cb['type']?.toString() ?? 'text';
          final block = _AnthBlock(
            type: bType,
            id: cb['id']?.toString() ?? '',
            name: cb['name']?.toString() ?? '',
            redactedData: cb['data']?.toString() ?? '',
          );
          if (cb['signature'] is String) {
            block.signatureBuf.write(cb['signature']);
          }
          if (bType == 'thinking' && cb['thinking'] is String) {
            final t = cb['thinking'] as String;
            if (t.isNotEmpty) {
              block.thinkingBuf.write(t);
              reasonBuf.write(t);
              onEvent?.call(
                AgentTurnEvent(
                  kind: AgentTurnEventKind.reasoningDelta,
                  message: t,
                ),
              );
            }
          }
          blocks[idx] = block;
        case 'content_block_delta':
          final idx = (map['index'] as num?)?.toInt() ?? 0;
          final delta = (map['delta'] as Map?)?.cast<String, dynamic>() ?? {};
          final dtype = delta['type']?.toString() ?? '';
          if (dtype == 'text_delta') {
            final t = delta['text']?.toString() ?? '';
            if (t.isNotEmpty) {
              emitTextTagChunk(t);
            }
          } else if (dtype == 'thinking_delta') {
            final t = delta['thinking']?.toString() ?? '';
            if (t.isNotEmpty) {
              blocks[idx]?.thinkingBuf.write(t);
              reasonBuf.write(t);
              onEvent?.call(
                AgentTurnEvent(
                  kind: AgentTurnEventKind.reasoningDelta,
                  message: t,
                ),
              );
            }
          } else if (dtype == 'signature_delta') {
            final s = delta['signature']?.toString() ?? '';
            if (s.isNotEmpty) {
              blocks[idx]?.signatureBuf.write(s);
            }
          } else if (dtype == 'input_json_delta') {
            final j = delta['partial_json']?.toString() ?? '';
            blocks[idx]?.jsonBuf.write(j);
          }
        case 'message_delta':
          final usage = (map['usage'] as Map?)?.cast<String, dynamic>();
          outputTokens = (usage?['output_tokens'] as num?)?.toInt() ?? outputTokens;
          final deltaCache =
              (usage?['cache_read_input_tokens'] as num?)?.toInt() ?? 0;
          if (deltaCache > 0) cachedTokens = deltaCache;
      }
    }

    final flushed = streamParser.finish();
    if (flushed.reasoningDelta.isNotEmpty) {
      reasonBuf.write(flushed.reasoningDelta);
      onEvent?.call(
        AgentTurnEvent(
          kind: AgentTurnEventKind.reasoningDelta,
          message: flushed.reasoningDelta,
        ),
      );
    }
    if (flushed.textDelta.isNotEmpty) {
      textBuf.write(flushed.textDelta);
      onEvent?.call(
        AgentTurnEvent(
          kind: AgentTurnEventKind.textDelta,
          message: flushed.textDelta,
        ),
      );
    }

    final parts = <AgentMessagePart>[];
    final sorted = blocks.keys.toList()..sort();
    bool addedStructuredThinking = false;
    for (final k in sorted) {
      final b = blocks[k]!;
      if (b.type == 'thinking') {
        final sig = b.signatureBuf.toString();
        final txt = b.thinkingBuf.toString();
        if (txt.isNotEmpty || sig.isNotEmpty) {
          addedStructuredThinking = true;
          parts.add(
            AgentMessagePart.reasoning(
              txt,
              metadata: sig.isNotEmpty ? {'signature': sig} : null,
            ),
          );
        }
      } else if (b.type == 'redacted_thinking' && b.redactedData.isNotEmpty) {
        addedStructuredThinking = true;
        parts.add(
          AgentMessagePart.reasoning(
            '[已加密思维链块]',
            metadata: {
              'isRedacted': true,
              'redactedData': b.redactedData,
            },
          ),
        );
      }
    }
    if (!addedStructuredThinking && reasonBuf.isNotEmpty) {
      parts.add(AgentMessagePart.reasoning(reasonBuf.toString().trim()));
    } else if (addedStructuredThinking) {
      // 若除原生 thinking 块之外还从 <think> 标签解析出额外思维链，一并保留
      final inlineExtra = reasonBuf.toString().trim();
      final structuredLen = sorted
          .where((k) => blocks[k]!.type == 'thinking')
          .fold<int>(0, (acc, k) => acc + blocks[k]!.thinkingBuf.length);
      if (inlineExtra.length > structuredLen + 4) {
        parts.add(AgentMessagePart.reasoning(inlineExtra));
      }
    }
    if (textBuf.isNotEmpty) {
      parts.add(AgentMessagePart.text(textBuf.toString().trim()));
    }
    for (final k in sorted) {
      final b = blocks[k]!;
      if (b.type == 'tool_use' && b.name.isNotEmpty) {
        Map<String, dynamic> args = const {};
        final rawArgs = b.jsonBuf.toString().trim();
        if (rawArgs.isNotEmpty) {
          try {
            final d = jsonDecode(rawArgs);
            if (d is Map) args = d.cast<String, dynamic>();
          } catch (_) {
            args = {'_raw': rawArgs};
          }
        }
        parts.add(
          AgentMessagePart.toolCall(
            id: b.id.isNotEmpty ? b.id : 'toolu_$k',
            name: b.name,
            arguments: args,
          ),
        );
      }
    }

    return AgentMessage(
      id: 'asst_${DateTime.now().microsecondsSinceEpoch}',
      role: AgentMessageRole.assistant,
      parts: parts.isEmpty ? [AgentMessagePart.text('')] : parts,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
      usage: AgentTokenUsage(
        promptTokens: promptTokens,
        completionTokens: outputTokens,
        totalTokens: promptTokens + outputTokens,
        cachedTokens: cachedTokens,
      ),
      modelUsed: model.modelId,
      channelUsed: channel.name,
    );
  }

  AgentMessage _parseJson(
    Response<dynamic> res,
    AgentChannel channel,
    AgentModelProfile model,
  ) {
    final status = res.statusCode ?? 0;
    final bodyStr = res.data is String ? res.data as String : jsonEncode(res.data);
    if (status < 200 || status >= 300) {
      throw AgentHttpException(
        statusCode: status,
        body: bodyStr,
        message: 'Anthropic 请求失败 (HTTP $status)',
      );
    }
    final map = res.data is Map<String, dynamic>
        ? res.data as Map<String, dynamic>
        : (jsonDecode(bodyStr) as Map).cast<String, dynamic>();
    final parts = <AgentMessagePart>[];
    for (final block in (map['content'] as List? ?? const [])) {
      if (block is! Map) continue;
      final t = block['type']?.toString() ?? '';
      if (t == 'thinking') {
        final sig = block['signature']?.toString() ?? '';
        parts.add(
          AgentMessagePart.reasoning(
            block['thinking']?.toString() ?? '',
            metadata: sig.isNotEmpty ? {'signature': sig} : null,
          ),
        );
      } else if (t == 'redacted_thinking') {
        final data = block['data']?.toString() ?? '';
        if (data.isNotEmpty) {
          parts.add(
            AgentMessagePart.reasoning(
              '[已加密思维链块]',
              metadata: {'isRedacted': true, 'redactedData': data},
            ),
          );
        }
      } else if (t == 'text') {
        final split = ReasoningStreamParser.extractComplete(
          block['text']?.toString() ?? '',
        );
        if (split.reasoning.isNotEmpty) {
          parts.add(AgentMessagePart.reasoning(split.reasoning));
        }
        if (split.cleanText.isNotEmpty) {
          parts.add(AgentMessagePart.text(split.cleanText));
        }
      } else if (t == 'tool_use') {
        parts.add(
          AgentMessagePart.toolCall(
            id: block['id']?.toString() ?? '',
            name: block['name']?.toString() ?? '',
            arguments: (block['input'] as Map?)?.cast<String, dynamic>() ?? const {},
          ),
        );
      }
    }
    final usageMap = (map['usage'] as Map?)?.cast<String, dynamic>();
    return AgentMessage(
      id: 'asst_${DateTime.now().microsecondsSinceEpoch}',
      role: AgentMessageRole.assistant,
      parts: parts.isEmpty ? [AgentMessagePart.text('')] : parts,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
      usage: usageMap != null
          ? () {
              final baseIn = (usageMap['input_tokens'] as num?)?.toInt() ?? 0;
              final cacheWrite =
                  (usageMap['cache_creation_input_tokens'] as num?)?.toInt() ?? 0;
              final cacheRead =
                  (usageMap['cache_read_input_tokens'] as num?)?.toInt() ?? 0;
              final outTok = (usageMap['output_tokens'] as num?)?.toInt() ?? 0;
              final totalIn = baseIn + cacheWrite + cacheRead;
              return AgentTokenUsage(
                promptTokens: totalIn,
                completionTokens: outTok,
                totalTokens: totalIn + outTok,
                cachedTokens: cacheRead,
              );
            }()
          : null,
      modelUsed: model.modelId,
      channelUsed: channel.name,
    );
  }
}

class _AnthBlock {
  final String type;
  final String id;
  final String name;
  final String redactedData;
  final StringBuffer jsonBuf = StringBuffer();
  final StringBuffer thinkingBuf = StringBuffer();
  final StringBuffer signatureBuf = StringBuffer();

  _AnthBlock({
    required this.type,
    required this.id,
    required this.name,
    this.redactedData = '',
  });
}
