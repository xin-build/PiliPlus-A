import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/ai_agent/backends/openai_backend.dart';
import 'package:PiliPlus/ai_agent/container/debian_container_service.dart';
import 'package:PiliPlus/ai_agent/core/error_and_failover.dart';
import 'package:PiliPlus/ai_agent/core/reasoning_parser.dart';
import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/ai_agent/proxy/agent_proxy_service.dart';
import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:path/path.dart' as p;

/// AGY ACP (`agy acp`) 本地智能体 CLI JSON-RPC 2.0 后端
///
/// 桌面端直接通过 stdio 启动官方 ACP 进程，传递多模态图帧 + 视频文件引用，
/// 并支持通过 `<pili_tool_call>` 桥接调用 PiliPlus 内置 B 站工具与 `inspect_video_frames`。
class AgyAcpBackend {
  static String? resolveAgyExecutable(
    AgentChannel channel,
    AgentModelProfile model,
  ) {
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
        final candidate = p.join(
          userProfile,
          'AppData',
          'Local',
          'agy',
          'bin',
          'agy.exe',
        );
        if (File(candidate).existsSync()) return candidate;
      }
      return 'agy.exe';
    }
    return 'agy';
  }

  static bool _shouldUseContainerRuntime(AgentChannel channel) {
    final container = DebianContainerService.instance;
    final cmdHint = channel.acpWorkingDir?.trim() ?? '';
    if (cmdHint.startsWith('container://')) return true;
    return container.isEnabled &&
        (container.isRunning ||
            !(Platform.isWindows || Platform.isLinux || Platform.isMacOS));
  }

  /// 探测本地或 Debian 虚拟容器内 `agy` 是否可用并支持 `acp`
  static Future<({bool available, String executable, String detail})> probe({
    AgentChannel? channel,
    AgentModelProfile? model,
  }) async {
    final effChannel =
        channel ??
        const AgentChannel(
          id: 'acp',
          name: 'AGY ACP',
          kind: AgentChannelKind.agyAcp,
        );
    final effModel = model ?? const AgentModelProfile(modelId: 'acp-default');

    if (_shouldUseContainerRuntime(effChannel) ||
        DebianContainerService.testExecutorOverride != null &&
            DebianContainerService.instance.isEnabled) {
      final res = await DebianContainerService.instance.probeAntigravityAcp();
      if (res.available) {
        return (
          available: true,
          executable: 'debian-container:agy',
          detail: 'Debian 容器联动就绪: ${res.detail}',
        );
      }
      if (_shouldUseContainerRuntime(effChannel) ||
          !(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
        return (
          available: false,
          executable: 'debian-container:agy',
          detail:
              '容器内 ACP 尚未就绪 (${res.detail})，请在 AI Agent -> Linux 容器 中安装 Antigravity',
        );
      }
    }

    if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      return const (
        available: false,
        executable: 'agy',
        detail: '请在「AI Agent -> Linux 容器」开启 Debian 容器并安装 agy，即可在移动端调用 ACP',
      );
    }
    final exe = resolveAgyExecutable(effChannel, effModel)!;
    try {
      final res = await Process.run(
        exe,
        const ['acp', '--help'],
        runInShell: Platform.isWindows,
        environment: AgentProxyService.instance.envVarsForSubprocess(),
      ).timeout(const Duration(seconds: 6));
      final out = '${res.stdout}\n${res.stderr}'.trim();
      return (
        available: res.exitCode == 0 && out.contains('stdio'),
        executable: exe,
        detail: out.isNotEmpty
            ? out.split('\n').first.trim()
            : 'exit ${res.exitCode}',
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
    if (_shouldUseContainerRuntime(channel)) {
      return _completeChatViaDebianContainer(
        channel: channel,
        model: model,
        messages: messages,
        tools: tools,
        onEvent: onEvent,
      );
    }

    if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      throw const AgentHttpException(
        statusCode: 400,
        body: 'container disabled on mobile for acp stdio',
        message: '移动端请先在「AI Agent -> Linux 容器」开启并启动 Debian 后调用 AGY ACP，当前已自动切换备用云端模型',
      );
    }

    final exe = resolveAgyExecutable(channel, model)!;
    final cwd =
        (channel.acpWorkingDir?.trim().isNotEmpty == true &&
            Directory(channel.acpWorkingDir!).existsSync())
        ? channel.acpWorkingDir!
        : Directory.current.path;

    final args = <String>[
      'acp',
      if (channel.acpDangerouslySkipPermissions)
        '--dangerously-skip-permissions',
      ...model.acpArgs.where((arg) => arg != 'acp' && arg != '--stdio'),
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
        environment: AgentProxyService.instance.envVarsForSubprocess(),
        runInShell:
            Platform.isWindows && !exe.contains('\\') && !exe.contains('/'),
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
      return comp.future.timeout(
        timeout,
        onTimeout: () {
          pending.remove(id);
          throw TimeoutException('ACP $method 超时');
        },
      );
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
                'error': {
                  'code': -32601,
                  'message': 'Method not handled: $method',
                },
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

  /// 通过虚拟 Debian 容器内部 `agy acp` 联动执行 JSON-RPC 2.0 对话
  Future<AgentMessage> _completeChatViaDebianContainer({
    required AgentChannel channel,
    required AgentModelProfile model,
    required List<AgentMessage> messages,
    List<AgentToolSchema> tools = const [],
    void Function(AgentTurnEvent event)? onEvent,
  }) async {
    final container = DebianContainerService.instance;
    if (!container.isEnabled) {
      throw const AgentHttpException(
        statusCode: 400,
        body: 'debian container disabled',
        message: '虚拟 Debian 容器未开启，无法调用容器内 AGY ACP',
      );
    }
    if (!container.isRunning) {
      final boot = await container.startContainer();
      if (!boot.ok) {
        throw AgentHttpException(
          statusCode: 500,
          body: boot.message,
          message: '启动 Debian 容器失败: ${boot.message}',
        );
      }
    }

    final promptBlocks = _buildAcpPromptBlocks(messages, tools);
    final rpcLines = [
      jsonEncode({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {
          'protocolVersion': 1,
          'clientCapabilities': {
            'fs': {'readTextFile': false, 'writeTextFile': false},
            'terminal': false,
          },
          'clientInfo': {
            'name': '${Constants.appName}-DebianContainer',
            'version': BuildConfig.versionName == 'SNAPSHOT'
                ? '2.2.1.1'
                : BuildConfig.versionName,
          },
        },
      }),
      jsonEncode({
        'jsonrpc': '2.0',
        'id': 2,
        'method': 'session/new',
        'params': {
          'cwd': container.config.value.workingDir,
          'mcpServers': const <dynamic>[],
        },
      }),
      jsonEncode({
        'jsonrpc': '2.0',
        'id': 3,
        'method': 'session/prompt',
        'params': {
          'sessionId': r'$SESSION_ID',
          'prompt': promptBlocks,
        },
      }),
    ];

    final extraArgs = <String>[
      if (channel.acpDangerouslySkipPermissions)
        '--dangerously-skip-permissions',
      ...model.acpArgs.where((arg) => arg != 'acp' && arg != '--stdio'),
      if (model.modelId.isNotEmpty &&
          model.modelId != 'acp-default' &&
          model.modelId != 'auto' &&
          !model.acpArgs.contains('--model')) ...[
        '--model',
        model.modelId,
      ],
    ];

    final res = await container.runAcpStdioPayload(
      jsonRpcLines: rpcLines,
      extraAgyArgs: extraArgs,
      timeout: Duration(seconds: channel.timeoutSeconds.clamp(30, 300)),
    );
    if (!res.ok && res.stdout.trim().isEmpty) {
      throw AgentHttpException(
        statusCode: 500,
        body: res.stderr,
        message:
            '容器内 AGY ACP 调用失败 (exit=${res.exitCode}): ${res.combinedOutput}',
      );
    }

    final textBuf = StringBuffer();
    final reasonBuf = StringBuffer();
    final streamParser = ReasoningStreamParser();
    String fallbackPromptText = '';

    for (final rawLine in const LineSplitter().convert(res.stdout)) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      dynamic decoded;
      try {
        decoded = jsonDecode(line);
      } catch (_) {
        continue;
      }
      if (decoded is! Map) continue;
      final msg = decoded.cast<String, dynamic>();
      if (msg['method'] == 'session/update') {
        final update =
            (msg['params']?['update'] as Map?)?.cast<String, dynamic>() ??
            const {};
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
      } else if (msg['id'] == 3 && msg['result'] is Map) {
        final r = msg['result'] as Map;
        if (r['text'] != null) {
          fallbackPromptText = r['text'].toString().trim();
        }
      }
    }

    final flushed = streamParser.finish();
    if (flushed.reasoningDelta.isNotEmpty)
      reasonBuf.write(flushed.reasoningDelta);
    if (flushed.textDelta.isNotEmpty) textBuf.write(flushed.textDelta);

    final finalText = textBuf.toString().trim().isNotEmpty
        ? textBuf.toString().trim()
        : (fallbackPromptText.isNotEmpty
              ? fallbackPromptText
              : res.stdout.trim());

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
      if (parsed.cleanText.isNotEmpty) AgentMessagePart.text(parsed.cleanText),
      ...parsed.toolCalls,
    ];

    return AgentMessage(
      id: 'asst_container_acp_${DateTime.now().microsecondsSinceEpoch}',
      role: AgentMessageRole.assistant,
      parts: parts.isEmpty ? [AgentMessagePart.text('')] : parts,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
      modelUsed: model.modelId,
      channelUsed: '${channel.name} (Debian Container ACP)',
    );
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
