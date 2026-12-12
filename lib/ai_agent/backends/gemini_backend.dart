import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/ai_agent/backends/openai_backend.dart';
import 'package:PiliPlus/ai_agent/core/error_and_failover.dart';
import 'package:PiliPlus/ai_agent/core/reasoning_parser.dart';
import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/ai_agent/proxy/agent_proxy_service.dart';
import 'package:dio/dio.dart';

/// Google Gemini 原生 API 后端（支持原生视频 inlineData、图像多模态、Tool Calling）
class GeminiBackend {
  Dio _buildDio(AgentChannel channel, String apiKey) {
    return AgentProxyService.instance.createProxiedDio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 25),
        receiveTimeout: Duration(seconds: channel.timeoutSeconds.clamp(20, 300)),
        sendTimeout: const Duration(seconds: 60),
        validateStatus: (_) => true,
        headers: {
          'content-type': 'application/json',
          if (apiKey.trim().isNotEmpty) 'x-goog-api-key': apiKey.trim(),
          ...channel.customHeaders,
        },
      ),
    );
  }

  static String streamEndpoint(String baseUrl, String modelId) {
    final cleaned = baseUrl.trim().isEmpty
        ? 'https://generativelanguage.googleapis.com/v1beta'
        : baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    return '$cleaned/models/$modelId:streamGenerateContent?alt=sse';
  }

  Future<AgentMessage> completeChat({
    required AgentChannel channel,
    required AgentModelProfile model,
    required String apiKey,
    required List<AgentMessage> messages,
    List<AgentToolSchema> tools = const [],
    double temperature = 0.65,
    void Function(AgentTurnEvent event)? onEvent,
  }) async {
    final url = streamEndpoint(channel.baseUrl, model.modelId);
    final dio = _buildDio(channel, apiKey);
    try {
      final systemText = StringBuffer();
      final contents = <Map<String, dynamic>>[];

      for (final m in messages) {
        if (m.role == AgentMessageRole.system) {
          if (m.plainText.isNotEmpty) {
            if (systemText.isNotEmpty) systemText.writeln('\n');
            systemText.write(m.plainText);
          }
          continue;
        }
        if (m.role == AgentMessageRole.user) {
          final parts = <Map<String, dynamic>>[];
          if (m.plainText.isNotEmpty) {
            parts.add({'text': m.plainText});
          }
          for (final img in m.images) {
            if ((model.supportsVision || model.supportsVideo) &&
                img.base64Data != null &&
                img.base64Data!.isNotEmpty) {
              parts.add({
                'inlineData': {
                  'mimeType': img.mimeType ?? 'image/jpeg',
                  'data': img.base64Data,
                },
              });
            }
          }
          for (final vr in m.videoRefs) {
            if (model.supportsVideo &&
                vr.filePath != null &&
                vr.filePath!.isNotEmpty) {
              final f = File(vr.filePath!);
              if (f.existsSync() && f.lengthSync() <= 18 * 1024 * 1024) {
                final b64 = base64Encode(f.readAsBytesSync());
                parts.add({
                  'inlineData': {
                    'mimeType': vr.mimeType ?? 'video/mp4',
                    'data': b64,
                  },
                });
              }
            }
          }
          if (parts.isNotEmpty) {
            contents.add({'role': 'user', 'parts': parts});
          }
        } else if (m.role == AgentMessageRole.assistant) {
          final parts = <Map<String, dynamic>>[];
          for (final rp in m.parts.where((p) => p.type == AgentPartType.reasoning)) {
            final sig = rp.metadata?['thoughtSignature']?.toString();
            if (sig != null && sig.isNotEmpty) {
              parts.add({
                'thought': true,
                'text': rp.text,
                'thoughtSignature': sig,
              });
            }
          }
          if (m.plainText.isNotEmpty) {
            parts.add({'text': m.plainText});
          }
          for (final tc in m.toolCalls) {
            final sig = tc.metadata?['thoughtSignature']?.toString();
            parts.add({
              'functionCall': {
                'name': tc.toolName ?? '',
                'args': tc.arguments ?? const {},
              },
              if (sig != null && sig.isNotEmpty) 'thoughtSignature': sig,
            });
          }
          if (parts.isNotEmpty) {
            contents.add({'role': 'model', 'parts': parts});
          }
        } else if (m.role == AgentMessageRole.tool) {
          final parts = <Map<String, dynamic>>[];
          final extraMedia = <Map<String, dynamic>>[];
          for (final tr in m.toolResults) {
            parts.add({
              'functionResponse': {
                'name': tr.toolName ?? 'tool',
                'response': {'result': tr.text, 'isError': tr.isError},
              },
            });
            for (final media in tr.embeddedMedia) {
              if (media.base64Data != null && media.base64Data!.isNotEmpty) {
                if (media.text.isNotEmpty) {
                  extraMedia.add({'text': media.text});
                }
                extraMedia.add({
                  'inlineData': {
                    'mimeType': media.mimeType ?? 'image/jpeg',
                    'data': media.base64Data,
                  },
                });
              }
            }
          }
          contents.add({'role': 'function', 'parts': parts});
          if (extraMedia.isNotEmpty &&
              (model.supportsVision || model.supportsVideo)) {
            contents.add({
              'role': 'user',
              'parts': [
                {'text': '[工具采样的视频画面帧，若需要更密细节可再调用 inspect_video_frames]'},
                ...extraMedia,
              ],
            });
          }
        }
      }

      final enableThinking = ReasoningPayloadExtractor.isReasoningCapable(model);
      final genConfig = <String, dynamic>{
        'temperature': temperature,
        'maxOutputTokens': model.maxOutputTokens.clamp(1024, 32768),
        if (enableThinking)
          'thinkingConfig': {
            'includeThoughts': true,
          },
      };
      final body = <String, dynamic>{
        if (systemText.isNotEmpty)
          'systemInstruction': {
            'parts': [
              {'text': systemText.toString()},
            ],
          },
        'contents': contents,
        'generationConfig': genConfig,
        if (tools.isNotEmpty && model.supportsTools)
          'tools': [
            {
              'functionDeclarations': tools
                  .map(
                    (t) => {
                      'name': t.name,
                      'description': t.description,
                      'parameters': t.parameters,
                    },
                  )
                  .toList(),
            },
          ],
      };

      var res = await dio.post<ResponseBody>(
        url,
        data: jsonEncode(body),
        options: Options(responseType: ResponseType.stream),
      );
      var status = res.statusCode ?? 0;
      if ((status == 400 || status == 404 || status == 422) &&
          genConfig.containsKey('thinkingConfig')) {
        final bytes = await res.data!.stream.fold<List<int>>(
          [],
          (acc, c) => acc..addAll(c),
        );
        final errStr = utf8.decode(bytes, allowMalformed: true);
        if (errStr.toLowerCase().contains('thinking') ||
            errStr.toLowerCase().contains('thinkingconfig')) {
          final fallbackGen = Map<String, dynamic>.from(genConfig)
            ..remove('thinkingConfig');
          final fallbackBody = Map<String, dynamic>.from(body)
            ..['generationConfig'] = fallbackGen;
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
            message: 'Gemini 请求失败 (HTTP $status)',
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
          message: 'Gemini 请求失败 (HTTP $status)',
        );
      }

      final textBuf = StringBuffer();
      final reasonBuf = StringBuffer();
      final streamParser = ReasoningStreamParser();
      final toolCalls = <AgentMessagePart>[];
      String? lastThoughtSignature;
      AgentTokenUsage? usage;
      final rawNonSseLines = <String>[];

      void processCandidateMap(Map<String, dynamic> map) {
        if (map['usageMetadata'] is Map) {
          final u = (map['usageMetadata'] as Map).cast<String, dynamic>();
          usage = AgentTokenUsage(
            promptTokens: (u['promptTokenCount'] as num?)?.toInt() ?? 0,
            completionTokens: (u['candidatesTokenCount'] as num?)?.toInt() ?? 0,
            totalTokens: (u['totalTokenCount'] as num?)?.toInt() ?? 0,
            cachedTokens: (u['cachedContentTokenCount'] as num?)?.toInt() ?? 0,
          );
        }
        final candidates = map['candidates'] as List? ?? const [];
        if (candidates.isEmpty || candidates.first is! Map) return;
        final content = (candidates.first as Map)['content'];
        if (content is! Map) return;
        for (final p in (content['parts'] as List? ?? const [])) {
          if (p is! Map) continue;
          final sig =
              (p['thoughtSignature'] ?? p['thought_signature'])?.toString();
          if (sig != null && sig.isNotEmpty) {
            lastThoughtSignature = sig;
          }
          if (p['thought'] == true && p['text'] != null) {
            final t = '${p['text']}';
            if (t.isNotEmpty) {
              reasonBuf.write(t);
              onEvent?.call(
                AgentTurnEvent(
                  kind: AgentTurnEventKind.reasoningDelta,
                  message: t,
                ),
              );
            }
          } else if (p['text'] != null) {
            final parsed = streamParser.addChunk('${p['text']}');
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
          } else if (p['functionCall'] is Map) {
            final fc = (p['functionCall'] as Map).cast<String, dynamic>();
            final name = fc['name']?.toString() ?? '';
            if (name.isNotEmpty) {
              toolCalls.add(
                AgentMessagePart.toolCall(
                  id: 'gem_${DateTime.now().microsecondsSinceEpoch}_${toolCalls.length}',
                  name: name,
                  arguments:
                      (fc['args'] as Map?)?.cast<String, dynamic>() ?? const {},
                  metadata: sig != null && sig.isNotEmpty
                      ? {'thoughtSignature': sig}
                      : null,
                ),
              );
            }
          }
        }
      }

      final lineStream = res.data!.stream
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
        if (payload.isEmpty || payload == '[DONE]') continue;
        dynamic decoded;
        try {
          decoded = jsonDecode(payload);
        } catch (_) {
          continue;
        }
        if (decoded is Map) {
          processCandidateMap(decoded.cast<String, dynamic>());
        }
      }

      if (textBuf.isEmpty &&
          reasonBuf.isEmpty &&
          toolCalls.isEmpty &&
          rawNonSseLines.isNotEmpty) {
        try {
          final decoded = jsonDecode(rawNonSseLines.join('\n'));
          if (decoded is List) {
            for (final item in decoded) {
              if (item is Map) {
                processCandidateMap(item.cast<String, dynamic>());
              }
            }
          } else if (decoded is Map) {
            processCandidateMap(decoded.cast<String, dynamic>());
          }
        } catch (_) {}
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

      final parts = <AgentMessagePart>[
        if (reasonBuf.isNotEmpty)
          AgentMessagePart.reasoning(
            reasonBuf.toString().trim(),
            metadata: lastThoughtSignature != null
                ? {'thoughtSignature': lastThoughtSignature}
                : null,
          ),
        if (textBuf.isNotEmpty) AgentMessagePart.text(textBuf.toString().trim()),
        ...toolCalls,
      ];

      return AgentMessage(
        id: 'asst_${DateTime.now().microsecondsSinceEpoch}',
        role: AgentMessageRole.assistant,
        parts: parts.isEmpty ? [AgentMessagePart.text('')] : parts,
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
        usage: usage,
        modelUsed: model.modelId,
        channelUsed: channel.name,
      );
    } finally {
      dio.close();
    }
  }
}
