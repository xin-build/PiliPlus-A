import 'package:PiliPlus/ai_agent/backends/acp_backend.dart';
import 'package:PiliPlus/ai_agent/backends/anthropic_backend.dart';
import 'package:PiliPlus/ai_agent/backends/gemini_backend.dart';
import 'package:PiliPlus/ai_agent/backends/openai_backend.dart';
import 'package:PiliPlus/ai_agent/core/error_and_failover.dart';
import 'package:PiliPlus/ai_agent/models/agent_models.dart';

/// 统一多协议 AI 客户端门面 + FailoverRouter 调度入口
class AgentProviderClient {
  final OpenAiCompatibleBackend _openAi = OpenAiCompatibleBackend();
  final AnthropicBackend _anthropic = AnthropicBackend();
  final GeminiBackend _gemini = GeminiBackend();
  final AgyAcpBackend _acp = AgyAcpBackend();
  final ProviderFailoverRouter router;

  AgentProviderClient({ProviderFailoverRouter? router})
      : router = router ?? ProviderFailoverRouter();

  Future<({
    AgentMessage message,
    AgentChannel channel,
    AgentModelProfile model,
    List<AgentRouteFailure> failures,
  })> chat({
    required List<AgentChannel> channels,
    required AgentRoutingPolicy policy,
    required List<AgentMessage> messages,
    List<AgentToolSchema> tools = const [],
    AgentRouteTarget? overridePrimary,
    double temperature = 0.65,
    bool stream = true,
    Future<bool> Function()? onContextOverflow,
    void Function(AgentTurnEvent event)? onEvent,
    bool Function(AgentModelProfile model)? routeFilter,
    bool Function()? isCancelled,
  }) async {
    final outcome = await router.executeWithFailover<AgentMessage>(
      channels: channels,
      policy: policy,
      overridePrimary: overridePrimary,
      onContextOverflow: onContextOverflow,
      onEvent: onEvent,
      routeFilter: routeFilter,
      isCancelled: isCancelled,
      invoke: (channel, model, apiKey) {
        return invokeSingle(
          channel: channel,
          model: model,
          apiKey: apiKey,
          messages: messages,
          tools: tools,
          temperature: temperature,
          stream: stream,
          onEvent: onEvent,
        );
      },
    );
    return (
      message: outcome.result,
      channel: outcome.channel,
      model: outcome.model,
      failures: outcome.failures,
    );
  }

  Future<AgentMessage> invokeSingle({
    required AgentChannel channel,
    required AgentModelProfile model,
    required String apiKey,
    required List<AgentMessage> messages,
    List<AgentToolSchema> tools = const [],
    double temperature = 0.65,
    bool stream = true,
    void Function(AgentTurnEvent event)? onEvent,
  }) {
    switch (channel.kind) {
      case AgentChannelKind.openaiCompatible:
        return _openAi.completeChat(
          channel: channel,
          model: model,
          apiKey: apiKey,
          messages: messages,
          tools: tools,
          temperature: temperature,
          stream: stream,
          onEvent: onEvent,
        );
      case AgentChannelKind.anthropic:
        return _anthropic.completeChat(
          channel: channel,
          model: model,
          apiKey: apiKey,
          messages: messages,
          tools: tools,
          temperature: temperature,
          stream: stream,
          onEvent: onEvent,
        );
      case AgentChannelKind.gemini:
        return _gemini.completeChat(
          channel: channel,
          model: model,
          apiKey: apiKey,
          messages: messages,
          tools: tools,
          temperature: temperature,
          onEvent: onEvent,
        );
      case AgentChannelKind.agyAcp:
        return _acp.completeChat(
          channel: channel,
          model: model,
          messages: messages,
          tools: tools,
          onEvent: onEvent,
        );
    }
  }

  /// 一键探测渠道模型列表并验证连通性
  Future<({bool ok, List<AgentModelProfile> models, String detail})>
      testChannelAndFetchModels(AgentChannel channel) async {
    if (channel.kind == AgentChannelKind.agyAcp) {
      final probe = await AgyAcpBackend.probe(channel: channel);
      return (
        ok: probe.available,
        models: [
          AgentModelProfile(
            modelId: 'acp-default',
            displayName: 'AGY ACP 默认助手',
            contextWindow: 200000,
            supportsVision: true,
            supportsVideo: true,
            supportsTools: true,
            acpCommand: probe.executable,
          ),
        ],
        detail: '${probe.executable} -> ${probe.detail}',
      );
    }

    if (channel.apiKeys.isEmpty) {
      return const (ok: false, models: <AgentModelProfile>[], detail: '请先填写至少一个 API Key');
    }
    final key = channel.apiKeys.first;

    try {
      if (channel.kind == AgentChannelKind.openaiCompatible) {
        final models = await _openAi.listModels(channel: channel, apiKey: key);
        if (models.isNotEmpty) {
          return (
            ok: true,
            models: models,
            detail: '成功拉取 ${models.length} 个模型',
          );
        }
      }
      // 对于 Anthropic / Gemini 或不开放 /models 的代理，直接发送轻量 ping 消息验证连通性
      final probeModel = channel.models.isNotEmpty
          ? channel.models.first
          : AgentModelProfile(
              modelId: channel.kind == AgentChannelKind.anthropic
                  ? 'claude-3-5-sonnet-latest'
                  : 'gemini-2.5-flash',
            );
      await invokeSingle(
        channel: channel,
        model: probeModel,
        apiKey: key,
        stream: false,
        messages: [
          AgentMessage(
            id: 'ping',
            role: AgentMessageRole.user,
            createdAtMs: DateTime.now().millisecondsSinceEpoch,
            parts: [AgentMessagePart.text('Reply only OK.')],
          ),
        ],
      );
      return (
        ok: true,
        models: channel.models.isNotEmpty ? channel.models : [probeModel],
        detail: '轻量对话握手成功',
      );
    } catch (e) {
      return (ok: false, models: <AgentModelProfile>[], detail: '$e');
    }
  }
}
