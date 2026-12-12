import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/ai_agent/backends/openai_backend.dart';
import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/ai_agent/proxy/agent_proxy_service.dart';
import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:dio/dio.dart';

class McpDiscoveredTool {
  final String serverId;
  final String serverName;
  final String namespacedName; // mcp__server__tool
  final String rawToolName;
  final String description;
  final Map<String, dynamic> inputSchema;

  const McpDiscoveredTool({
    required this.serverId,
    required this.serverName,
    required this.namespacedName,
    required this.rawToolName,
    required this.description,
    required this.inputSchema,
  });

  AgentToolSchema toSchema() => AgentToolSchema(
        name: namespacedName,
        description: '[MCP:$serverName] $description',
        parameters: inputSchema.isNotEmpty
            ? inputSchema
            : const {'type': 'object', 'properties': {}},
      );
}

class McpServerRuntimeState {
  final String serverId;
  final bool connected;
  final String statusText;
  final List<McpDiscoveredTool> tools;

  const McpServerRuntimeState({
    required this.serverId,
    this.connected = false,
    this.statusText = '未连接',
    this.tools = const [],
  });
}

/// 跨平台 MCP (Model Context Protocol) 客户端管理器
/// 支持 Stdio（桌面子进程）与 StreamableHTTP / SSE（全平台）
class McpClientManager {
  final Map<String, _McpConnection> _connections = {};
  final Map<String, McpServerRuntimeState> states = {};

  static String sanitizeName(String raw) {
    final s = raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]+'), '_');
    return s.replaceAll(RegExp(r'^_+|_+$'), '').isEmpty
        ? 'server'
        : s.replaceAll(RegExp(r'^_+|_+$'), '');
  }

  static Map<String, dynamic> decodeJsonRpcPayload(dynamic raw) =>
      _McpConnection.decodeJsonRpcResponse(raw);

  List<AgentToolSchema> get allToolSchemas => states.values
      .expand((s) => s.tools)
      .map((t) => t.toSchema())
      .toList();

  McpDiscoveredTool? findTool(String namespacedName) {
    for (final s in states.values) {
      for (final t in s.tools) {
        if (t.namespacedName == namespacedName) return t;
      }
    }
    return null;
  }

  Future<void> syncServers(List<McpServerConfig> configs) async {
    final activeIds = configs.where((c) => c.enabled).map((c) => c.id).toSet();
    final toRemove = _connections.keys.where((k) => !activeIds.contains(k)).toList();
    for (final id in toRemove) {
      await _connections.remove(id)?.close();
      states.remove(id);
    }

    for (final cfg in configs) {
      if (!cfg.enabled) {
        states[cfg.id] = McpServerRuntimeState(
          serverId: cfg.id,
          connected: false,
          statusText: '已禁用',
        );
        continue;
      }
      await connectServer(cfg);
    }
  }

  Future<McpServerRuntimeState> connectServer(McpServerConfig cfg) async {
    await _connections.remove(cfg.id)?.close();
    final conn = _McpConnection(cfg);
    try {
      final tools = await conn.connectAndDiscover();
      _connections[cfg.id] = conn;
      final state = McpServerRuntimeState(
        serverId: cfg.id,
        connected: true,
        statusText: '已连接 (${tools.length} 个工具)',
        tools: tools,
      );
      states[cfg.id] = state;
      return state;
    } catch (e) {
      await conn.close();
      final state = McpServerRuntimeState(
        serverId: cfg.id,
        connected: false,
        statusText: '连接失败: $e',
      );
      states[cfg.id] = state;
      return state;
    }
  }

  Future<String> callTool(
    String namespacedName,
    Map<String, dynamic> arguments,
  ) async {
    final tool = findTool(namespacedName);
    if (tool == null) {
      return jsonEncode({'error': '未找到 MCP 工具: $namespacedName'});
    }
    final conn = _connections[tool.serverId];
    if (conn == null) {
      return jsonEncode({'error': 'MCP 服务器未连接: ${tool.serverName}'});
    }
    return await conn.callTool(tool.rawToolName, arguments);
  }

  Future<void> disposeAll() async {
    for (final c in _connections.values) {
      await c.close();
    }
    _connections.clear();
    states.clear();
  }
}

class _McpConnection {
  final McpServerConfig config;
  Process? _proc;
  StreamSubscription<String>? _stdoutSub;
  final Map<int, Completer<Map<String, dynamic>>> _pending = {};
  int _nextId = 1;
  String? _sessionId;
  Dio? _dio;

  _McpConnection(this.config);

  Future<List<McpDiscoveredTool>> connectAndDiscover() async {
    if (config.transport == McpTransportKind.stdio) {
      if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
        throw UnsupportedError('移动端不支持 Stdio MCP 进程，请使用 HTTP/SSE 传输');
      }
      final proxyEnv = AgentProxyService.instance.envVarsForSubprocess(
        forMcp: true,
      );
      final mergedEnv = <String, String>{...proxyEnv, ...config.env};
      _proc = await Process.start(
        config.command,
        config.args,
        environment: mergedEnv.isEmpty ? null : mergedEnv,
        workingDirectory: config.workingDirectory,
        runInShell: Platform.isWindows &&
            !config.command.contains('\\') &&
            !config.command.contains('/'),
      );
      _stdoutSub = _proc!.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(_handleStdioLine);
    } else {
      _dio = AgentProxyService.instance.createProxiedDio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: Duration(seconds: config.timeoutSeconds.clamp(10, 180)),
          validateStatus: (_) => true,
          headers: {
            'content-type': 'application/json',
            'accept': 'application/json, text/event-stream',
            ...config.headers,
          },
        ),
        forMcp: true,
      );
    }

    await _rpc('initialize', {
      'protocolVersion': '2024-11-05',
      'capabilities': const <String, dynamic>{},
      'clientInfo': {
        'name': Constants.appName,
        'version': BuildConfig.versionName == 'SNAPSHOT'
            ? '2.2.1.1'
            : BuildConfig.versionName,
      },
    });

    await _notify('notifications/initialized', const <String, dynamic>{});

    final toolsRes = await _rpc('tools/list', const <String, dynamic>{});
    final list = toolsRes['tools'] as List? ?? const [];
    final serverSlug = McpClientManager.sanitizeName(config.name);
    final out = <McpDiscoveredTool>[];
    for (final raw in list) {
      if (raw is! Map) continue;
      final name = raw['name']?.toString() ?? '';
      if (name.isEmpty) continue;
      final schema =
          (raw['inputSchema'] as Map?)?.cast<String, dynamic>() ??
              const <String, dynamic>{};
      out.add(
        McpDiscoveredTool(
          serverId: config.id,
          serverName: config.name,
          namespacedName: 'mcp__${serverSlug}__$name',
          rawToolName: name,
          description: raw['description']?.toString() ?? '',
          inputSchema: schema,
        ),
      );
    }
    return out;
  }

  Future<String> callTool(
    String rawName,
    Map<String, dynamic> arguments,
  ) async {
    final res = await _rpc('tools/call', {
      'name': rawName,
      'arguments': arguments,
    });
    final content = res['content'] as List?;
    if (content != null && content.isNotEmpty) {
      final textParts = content
          .whereType<Map>()
          .map((e) => e['text']?.toString() ?? jsonEncode(e))
          .join('\n');
      if (res['isError'] == true) {
        return jsonEncode({'error': textParts});
      }
      return textParts;
    }
    return jsonEncode(res);
  }

  void _handleStdioLine(String line) {
    final t = line.trim();
    if (t.isEmpty) return;
    try {
      final decoded = jsonDecode(t);
      if (decoded is! Map) return;
      final id = decoded['id'];
      if (id is num) {
        final comp = _pending.remove(id.toInt());
        if (comp != null && !comp.isCompleted) {
          if (decoded['error'] != null) {
            comp.completeError(StateError('${decoded['error']}'));
          } else {
            comp.complete(
              (decoded['result'] as Map?)?.cast<String, dynamic>() ?? const {},
            );
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _notify(String method, Map<String, dynamic> params) async {
    final msg = {'jsonrpc': '2.0', 'method': method, 'params': params};
    if (config.transport == McpTransportKind.stdio) {
      _proc?.stdin.writeln(jsonEncode(msg));
      return;
    }
    try {
      await _dio?.post<dynamic>(
        config.url,
        data: jsonEncode(msg),
        options: Options(
          headers: {
            if (_sessionId != null) 'mcp-session-id': _sessionId!,
          },
        ),
      );
    } catch (_) {}
  }

  Future<Map<String, dynamic>> _rpc(
    String method,
    Map<String, dynamic> params,
  ) async {
    final id = _nextId++;
    final payload = {
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      'params': params,
    };

    if (config.transport == McpTransportKind.stdio) {
      final comp = Completer<Map<String, dynamic>>();
      _pending[id] = comp;
      _proc!.stdin.writeln(jsonEncode(payload));
      return comp.future.timeout(
        Duration(seconds: config.timeoutSeconds.clamp(5, 180)),
        onTimeout: () {
          _pending.remove(id);
          throw TimeoutException('MCP Stdio $method 超时');
        },
      );
    }

    final res = await _dio!.post<dynamic>(
      config.url,
      data: jsonEncode(payload),
      options: Options(
        headers: {
          if (_sessionId != null) 'mcp-session-id': _sessionId!,
        },
      ),
    );
    final sid = res.headers.value('mcp-session-id');
    if (sid != null && sid.isNotEmpty) {
      _sessionId = sid;
    }
    final status = res.statusCode ?? 0;
    if (status < 200 || status >= 300) {
      throw StateError('MCP HTTP $status: ${res.data}');
    }
    return decodeJsonRpcResponse(res.data);
  }

  /// 兼容纯 JSON 与 SSE (`data: {...}`) 响应解码（便于单测）
  static Map<String, dynamic> decodeJsonRpcResponse(dynamic raw) {
    if (raw is Map) {
      if (raw['error'] != null) {
        throw StateError('${raw['error']}');
      }
      return (raw['result'] as Map?)?.cast<String, dynamic>() ?? const {};
    }
    final str = raw?.toString() ?? '';
    final trimmed = str.trim();
    if (trimmed.startsWith('{')) {
      final decoded = jsonDecode(trimmed) as Map;
      if (decoded['error'] != null) throw StateError('${decoded['error']}');
      return (decoded['result'] as Map?)?.cast<String, dynamic>() ?? const {};
    }
    // 解析 SSE `data: {...}`
    for (final line in LineSplitter.split(str).toList().reversed) {
      final l = line.trim();
      if (!l.startsWith('data:')) continue;
      final d = l.substring(5).trim();
      if (d.isEmpty || d == '[DONE]') continue;
      try {
        final m = jsonDecode(d) as Map;
        if (m['error'] != null) throw StateError('${m['error']}');
        if (m['result'] is Map) {
          return (m['result'] as Map).cast<String, dynamic>();
        }
      } catch (_) {}
    }
    return const {};
  }

  Future<void> close() async {
    await _stdoutSub?.cancel();
    _proc?.kill();
    _dio?.close();
    for (final c in _pending.values) {
      if (!c.isCompleted) c.completeError(StateError('MCP closed'));
    }
    _pending.clear();
  }
}
