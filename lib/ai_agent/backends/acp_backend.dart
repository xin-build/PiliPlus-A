import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/ai_agent/backends/openai_backend.dart';
import 'package:PiliPlus/ai_agent/core/error_and_failover.dart';
import 'package:PiliPlus/ai_agent/core/reasoning_parser.dart';
import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:path/path.dart' as p;

/// AGY ACP (`agy acp --stdio`) 本地智能体 CLI JSON-RPC 2.0 后端
///
/// 桌面端直接通过 stdio 启动官方 ACP 进程，传递多模态图帧 + 视频文件引用，
/// 并支持通过 `<pili_tool_call>` 桥接调用 PiliPlus 内置 B 站工具与 `inspect_video_frames`。
class AgyAcpBackend {
  static String? resolveAgyExecutable(AgentChannel channel, AgentModelProfile model) {
    final custom = model.acpCommand?.trim();
    if (custom != null && custom.isNotEmpty) return custom;

    if (Platform.isWindows) {
      final localAppData = Platform.environment['LOCALAPPDATA'];
      if (localAppData != null && localAppData.isNotEmpty) {
        final candidate = p.join(localAppData, 'agy', 'bin', 'agy.exe');
        if (File(candidate).existsSync()) return candidate;
      }
      final userProfile = Platform.environment['USERPROFILE'];
      if (userProfile != null && userProfile.isNotEmpty) {
        final candidate =
            p.join(userProfile, 'AppData', 'Local', 'agy', 'bin', 'agy.exe');
        if (File(candidate).existsSync()) return candidate;
      }
      return 'agy.exe';
    }
    return 'agy';
  }

  /// 探测本地 `agy` 是否可用并支持 `acp`
  static Future<({bool available, String executable, String detail})> probe({
    AgentChannel? channel,
    AgentModelProfile? model,
  }) async {
    if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      return const (
        available: false,
        executable: 'agy',
        detail: '移动端暂不支持本地 CLI 子进程 ACP，已支持自动切备用云端模型',
      );
    }
    final exe = resolveAgyExecutable(
      channel ??
          const AgentChannel(
            id: 'acp',
            name: 'AGY ACP',
            kind: AgentChannelKind.agyAcp,
          ),
      model ?? const AgentModelProfile(modelId: 'acp-default'),
    )!;
    try {
      final res = await Process.run(
        exe,
        const ['acp', '--help'],
        runInShell: Platform.isWindows,
      ).timeout(const Duration(seconds: 6));
      final out = '${res.stdout}\n${res.stderr}'.trim();
      return (
        available: res.exitCode == 0 && out.contains('stdio'),
        executable: exe,
        detail: out.isNotEmpty ? out.split('\n').first.trim() : 'exit ${res.exitCode}',
      );
    } catch (e) {
      return (available: false, executable: exe, detail: '$e');
    }
  }

  Future<AgentMessage> completeChat({
    required AgentChannel channel,
    required AgentModelProfile model,
    required List<AgentMessage> messages,
    List<AgentToolSchema> tools = const [],
    void Function(AgentTurnEvent event)? onEvent,
  }) async {
    if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      throw const AgentHttpException(
        statusCode: 400,
        body: 'unsupported platform for acp stdio',
        message: 'AGY ACP 本地进程仅支持桌面端（Windows/macOS/Linux），正在自动降级备用模型',
      );
    }

    final exe = resolveAgyExecutable(channel, model)!;
    final cwd = (channel.acpWorkingDir?.trim().isNotEmpty == true &&
            Directory(channel.acpWorkingDir!).existsSync())
        ? channel.acpWorkingDir!
        : Directory.current.path;

    final args = <String>[
      'acp',
      '--stdio',
      if (channel.acpDangerouslySkipPermissions) '--dangerously-skip-permissions',
      ...model.acpArgs,
      if (model.modelId.isNotEmpty &&
          model.modelId != 'acp-default' &&
          model.modelId != 'auto' &&
          !model.acpArgs.contains('--model')) ...[
        '--model',
        model.modelId,
      ],
    ];

    Process process;
    try {
      process = await Process.start(
        exe,
        args,
        workingDirectory: cwd,
        runInShell: Platform.isWindows && !exe.contains('\\') && !exe.contains('/'),
      );
    } catch (e) {
      throw AgentHttpException(
        statusCode: 400,
        body: '$e',
        message: '启动 AGY ACP 失败 ($exe): $e',
      );
    }

    final textBuf = StringBuffer();
    final reasonBuf = StringBuffer();
    final streamParser = ReasoningStreamParser();
    final stderrBuf = StringBuffer();
    final pending = <int, Completer<Map<String, dynamic>>>{};
    int nextId = 1;
    late final StreamSubscription<String> outSub;
    late final StreamSubscription<String> errSub;

    void sendJson(Map<String, dynamic> obj) {
      process.stdin.writeln(jsonEncode(obj));
    }

    Future<Map<String, dynamic>> rpcRequest(
      String method,
      Map<String, dynamic> params, {
      Duration timeout = const Duration(seconds: 90),
    }) async {
      final id = nextId++;
      final comp = Completer<Map<String, dynamic>>();
      pending[id] = comp;
      sendJson({
        'jsonrpc': '2.0',
        'id': id,
        'method': method,
        'params': params,
      });
      return comp.future.timeout(timeout, onTimeout: () {
        pending.remove(id);
        throw TimeoutException('ACP $method 超时');
      });
    }

    errSub = process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
      if (line.trim().isNotEmpty) {
        stderrBuf.writeln(line);
      }
    });

    outSub = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) return;
      dynamic decoded;
      try {
        decoded = jsonDecode(trimmed);
      } catch (_) {
        return;
      }
      if (decoded is! Map) return;
      final msg = decoded.cast<String, dynamic>();

      // JSON-RPC Response
      if (msg.containsKey('id') &&
          !msg.containsKey('method') &&
          msg['id'] is num) {
        final id = (msg['id'] as num).toInt();
        final comp = pending.remove(id);
        if (comp != null && !comp.isCompleted) {
          if (msg['error'] != null) {
            comp.completeError(
              AgentHttpException(
                statusCode: 500,
                body: jsonEncode(msg['error']),
                message: 'ACP RPC 错误: ${msg['error']}',
              ),
            );
          } else {
            comp.complete(
              (msg['result'] as Map?)?.cast<String, dynamic>() ?? const {},
            );
          }
        }
        return;
      }

      // JSON-RPC Request from Agent -> Client (e.g. session/request_permission)
      final method = msg['method']?.toString();
      if (method != null && msg.containsKey('id')) {
        if (method == 'session/request_permission') {
          final params =
              (msg['params'] as Map?)?.cast<String, dynamic>() ?? const {};
          final options = params['options'] as List? ?? const [];
          String? pickedOptionId;
          for (final opt in options) {
            if (opt is Map &&
                ('${opt['kind']}'.contains('allow') ||
                    '${opt['optionId']}'.contains('allow'))) {
              pickedOptionId = opt['optionId']?.toString();
              break;
            }
          }
          sendJson({
            'jsonrpc': '2.0',
            'id': msg['id'],
            'result': {
              'outcome': pickedOptionId != null
                  ? {'outcome': 'selected', 'optionId': pickedOptionId}
                  : {'outcome': 'cancelled'},
            },
          });
        } else {
          sendJson({
            'jsonrpc': '2.0',
            'id': msg['id'],
            'error': {'code': -32601, 'message': 'Method not handled: $method'},
          });
        }
        return;
      }

      // JSON-RPC Notification: session/update
      if (method == 'session/update') {
        final params =
            (msg['params'] as Map?)?.cast<String, dynamic>() ?? const {};
        final update =
            (params['update'] as Map?)?.cast<String, dynamic>() ?? const {};
        final kind = update['sessionUpdate']?.toString() ?? '';
        final content = update['content'];
        if (kind == 'agent_message_chunk' && content is Map) {
          final txt = content['text']?.toString() ?? '';
          if (txt.isNotEmpty) {
            final parsed = streamParser.addChunk(txt);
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
        } else if (kind == 'agent_thought_chunk' && content is Map) {
          final txt = content['text']?.toString() ?? '';
          if (txt.isNotEmpty) {
            reasonBuf.write(txt);
            onEvent?.call(
              AgentTurnEvent(
                kind: AgentTurnEventKind.reasoningDelta,
                message: txt,
              ),
            );
          }
        }
      }
    });

    try {
      await rpcRequest(
        'initialize',
        {
          'protocolVersion': 1,
          'clientCapabilities': {
            'fs': {'readTextFile': false, 'writeTextFile': false},
            'terminal': false,
          },
          'clientInfo': {
            'name': Constants.appName,
            'version': BuildConfig.versionName == 'SNAPSHOT'
                ? '2.2.1.1'
                : BuildConfig.versionName,
          },
        },
        timeout: const Duration(seconds: 25),
      );

      final sessionRes = await rpcRequest(
        'session/new',
        {
          'cwd': cwd,
          'mcpServers': const <dynamic>[],
        },
        timeout: const Duration(seconds: 25),
      );
      final sessionId = sessionRes['sessionId']?.toString() ?? '';
      if (sessionId.isEmpty) {
        throw AgentHttpException(
          statusCode: 500,
          body: stderrBuf.toString(),
          message: 'AGY ACP 未返回有效的 sessionId',
        );
      }

      final promptBlocks = _buildAcpPromptBlocks(messages, tools);
      final promptRes = await rpcRequest(
        'session/prompt',
        {
          'sessionId': sessionId,
          'prompt': promptBlocks,
        },
        timeout: Duration(seconds: channel.timeoutSeconds.clamp(30, 300)),
      );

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

      final fallbackText = textBuf.toString().trim();
      final finalText = fallbackText.isNotEmpty
          ? fallbackText
          : (promptRes['text']?.toString() ?? '').trim();

      final split = ReasoningStreamParser.extractComplete(finalText);
      if (split.reasoning.isNotEmpty && reasonBuf.isEmpty) {
        reasonBuf.write(split.reasoning);
      }
      final parsed = _extractToolBridgeCalls(
        split.cleanText.isNotEmpty ? split.cleanText : finalText,
      );
      final parts = <AgentMessagePart>[
        if (reasonBuf.isNotEmpty)
          AgentMessagePart.reasoning(reasonBuf.toString().trim()),
        if (parsed.cleanText.isNotEmpty)
          AgentMessagePart.text(parsed.cleanText),
        ...parsed.toolCalls,
      ];

      return AgentMessage(
        id: 'asst_acp_${DateTime.now().microsecondsSinceEpoch}',
        role: AgentMessageRole.assistant,
        parts: parts.isEmpty ? [AgentMessagePart.text('')] : parts,
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
        modelUsed: model.modelId,
        channelUsed: '${channel.name} (ACP)',
      );
    } finally {
      await outSub.cancel();
      await errSub.cancel();
      process.kill();
    }
  }

  List<Map<String, dynamic>> _buildAcpPromptBlocks(
    List<AgentMessage> messages,
    List<AgentToolSchema> tools,
  ) {
    final transcript = StringBuffer();
    final mediaBlocks = <Map<String, dynamic>>[];

    if (tools.isNotEmpty) {
      transcript.writeln('=== PiliPlus 内置工具桥接协议 ===');
      transcript.writeln(
        '若需操作 B 站接口或使用 `inspect_video_frames` 提高采样率细看视频片段，请直接输出如下 XML 块（可多个并行），系统将执行并回填结果：',
      );
      transcript.writeln(
        '<pili_tool_call>{"name": "工具名", "arguments": {...}}</pili_tool_call>',
      );
      transcript.writeln('可用工具列表：');
      for (final t in tools) {
        transcript.writeln(
          '- ${t.name}: ${t.description} | schema=${jsonEncode(t.parameters)}',
        );
      }
      transcript.writeln();
    }

    transcript.writeln('=== 对话与工具执行上下文 ===');
    for (final m in messages) {
      switch (m.role) {
        case AgentMessageRole.system:
          transcript.writeln('[SYSTEM]\n${m.plainText}\n');
        case AgentMessageRole.user:
          transcript.writeln('[USER]\n${m.plainText}\n');
          for (final img in m.images) {
            if (img.base64Data != null && img.base64Data!.isNotEmpty) {
              if (img.text.isNotEmpty) {
                transcript.writeln('[附带图片说明: ${img.text}]');
              }
              mediaBlocks.add({
                'type': 'image',
                'mimeType': img.mimeType ?? 'image/jpeg',
                'data': img.base64Data,
              });
            }
          }
          for (final vr in m.videoRefs) {
            if (vr.filePath != null && vr.filePath!.isNotEmpty) {
              transcript.writeln('[附带本地视频文件: ${vr.filePath}]');
              mediaBlocks.add({
                'type': 'resource_link',
                'uri': Uri.file(vr.filePath!).toString(),
                'name': p.basename(vr.filePath!),
                'mimeType': vr.mimeType ?? 'video/mp4',
              });
            }
          }
        case AgentMessageRole.assistant:
          if (m.plainText.isNotEmpty) {
            transcript.writeln('[ASSISTANT]\n${m.plainText}');
          }
          for (final tc in m.toolCalls) {
            transcript.writeln(
              '[ASSISTANT TOOL CALL] ${tc.toolName}(${jsonEncode(tc.arguments ?? const {})})',
            );
          }
          transcript.writeln();
        case AgentMessageRole.tool:
          for (final tr in m.toolResults) {
            transcript.writeln('[TOOL RESULT ${tr.toolName}]: ${tr.text}');
            for (final media in tr.embeddedMedia) {
              if (media.base64Data != null && media.base64Data!.isNotEmpty) {
                if (media.text.isNotEmpty) {
                  transcript.writeln('[视频抽帧: ${media.text}]');
                }
                mediaBlocks.add({
                  'type': 'image',
                  'mimeType': media.mimeType ?? 'image/jpeg',
                  'data': media.base64Data,
                });
              }
            }
          }
          transcript.writeln();
      }
    }

    // 控制单次 ACP 请求附带图片上限，防止命令行 stdio 消息过载
    final cappedMedia = mediaBlocks.length > 16
        ? mediaBlocks.sublist(mediaBlocks.length - 16)
        : mediaBlocks;

    return [
      {'type': 'text', 'text': transcript.toString()},
      ...cappedMedia,
    ];
  }

  static ({String cleanText, List<AgentMessagePart> toolCalls})
      _extractToolBridgeCalls(String text) {
    final exp = RegExp(
      r'<pili_tool_call>\s*(\{[\s\S]*?\})\s*</pili_tool_call>',
      multiLine: true,
    );
    final calls = <AgentMessagePart>[];
    int idx = 0;
    final clean = text.replaceAllMapped(exp, (m) {
      final rawJson = m.group(1) ?? '';
      try {
        final decoded = jsonDecode(rawJson);
        if (decoded is Map) {
          final name = decoded['name']?.toString() ?? '';
          final args =
              (decoded['arguments'] as Map?)?.cast<String, dynamic>() ??
                  const <String, dynamic>{};
          if (name.isNotEmpty) {
            calls.add(
              AgentMessagePart.toolCall(
                id: 'acp_${DateTime.now().microsecondsSinceEpoch}_${idx++}',
                name: name,
                arguments: args,
              ),
            );
          }
        }
      } catch (_) {}
      return '';
    }).trim();
    return (cleanText: clean, toolCalls: calls);
  }
}
