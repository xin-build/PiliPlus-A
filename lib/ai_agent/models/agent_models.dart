import 'dart:convert';

/// AI 渠道协议类型
enum AgentChannelKind {
  openaiCompatible('OpenAI 兼容接口'),
  anthropic('Anthropic Messages'),
  gemini('Google Gemini'),
  agyAcp('AGY ACP 本地 CLI');

  const AgentChannelKind(this.label);
  final String label;

  static AgentChannelKind fromName(String? raw) {
    return AgentChannelKind.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => AgentChannelKind.openaiCompatible,
    );
  }
}

/// 单个模型能力画像
class AgentModelProfile {
  final String modelId;
  final String displayName;
  final int contextWindow;
  final int maxOutputTokens;
  final bool supportsVision;
  final bool supportsVideo;
  final bool supportsTools;
  final String costTier; // 'fast' | 'standard' | 'reasoning'
  final String? acpCommand;
  final List<String> acpArgs;

  const AgentModelProfile({
    required this.modelId,
    this.displayName = '',
    this.contextWindow = 128000,
    this.maxOutputTokens = 4096,
    this.supportsVision = false,
    this.supportsVideo = false,
    this.supportsTools = true,
    this.costTier = 'standard',
    this.acpCommand,
    this.acpArgs = const [],
  });

  String get effectiveName =>
      displayName.trim().isNotEmpty ? displayName : modelId;

  AgentModelProfile copyWith({
    String? modelId,
    String? displayName,
    int? contextWindow,
    int? maxOutputTokens,
    bool? supportsVision,
    bool? supportsVideo,
    bool? supportsTools,
    String? costTier,
    String? acpCommand,
    List<String>? acpArgs,
  }) {
    return AgentModelProfile(
      modelId: modelId ?? this.modelId,
      displayName: displayName ?? this.displayName,
      contextWindow: contextWindow ?? this.contextWindow,
      maxOutputTokens: maxOutputTokens ?? this.maxOutputTokens,
      supportsVision: supportsVision ?? this.supportsVision,
      supportsVideo: supportsVideo ?? this.supportsVideo,
      supportsTools: supportsTools ?? this.supportsTools,
      costTier: costTier ?? this.costTier,
      acpCommand: acpCommand ?? this.acpCommand,
      acpArgs: acpArgs ?? this.acpArgs,
    );
  }

  Map<String, dynamic> toJson() => {
        'modelId': modelId,
        'displayName': displayName,
        'contextWindow': contextWindow,
        'maxOutputTokens': maxOutputTokens,
        'supportsVision': supportsVision,
        'supportsVideo': supportsVideo,
        'supportsTools': supportsTools,
        'costTier': costTier,
        if (acpCommand != null) 'acpCommand': acpCommand,
        if (acpArgs.isNotEmpty) 'acpArgs': acpArgs,
      };

  factory AgentModelProfile.fromJson(Map<String, dynamic> json) {
    return AgentModelProfile(
      modelId: json['modelId']?.toString() ?? '',
      displayName: json['displayName']?.toString() ?? '',
      contextWindow: (json['contextWindow'] as num?)?.toInt() ?? 128000,
      maxOutputTokens: (json['maxOutputTokens'] as num?)?.toInt() ?? 4096,
      supportsVision: json['supportsVision'] as bool? ?? false,
      supportsVideo: json['supportsVideo'] as bool? ?? false,
      supportsTools: json['supportsTools'] as bool? ?? true,
      costTier: json['costTier']?.toString() ?? 'standard',
      acpCommand: json['acpCommand']?.toString(),
      acpArgs: (json['acpArgs'] as List?)?.map((e) => '$e').toList() ?? const [],
    );
  }
}

/// 渠道配置（支持单渠道多 Key 轮换、多模型、自定义 Header）
class AgentChannel {
  final String id;
  final String name;
  final AgentChannelKind kind;
  final String baseUrl;
  final List<String> apiKeys;
  final List<AgentModelProfile> models;
  final Map<String, String> customHeaders;
  final int timeoutSeconds;
  final bool enabled;
  final String? acpWorkingDir;
  final bool acpDangerouslySkipPermissions;

  const AgentChannel({
    required this.id,
    required this.name,
    required this.kind,
    this.baseUrl = '',
    this.apiKeys = const [],
    this.models = const [],
    this.customHeaders = const {},
    this.timeoutSeconds = 90,
    this.enabled = true,
    this.acpWorkingDir,
    this.acpDangerouslySkipPermissions = true,
  });

  AgentChannel copyWith({
    String? id,
    String? name,
    AgentChannelKind? kind,
    String? baseUrl,
    List<String>? apiKeys,
    List<AgentModelProfile>? models,
    Map<String, String>? customHeaders,
    int? timeoutSeconds,
    bool? enabled,
    String? acpWorkingDir,
    bool? acpDangerouslySkipPermissions,
  }) {
    return AgentChannel(
      id: id ?? this.id,
      name: name ?? this.name,
      kind: kind ?? this.kind,
      baseUrl: baseUrl ?? this.baseUrl,
      apiKeys: apiKeys ?? this.apiKeys,
      models: models ?? this.models,
      customHeaders: customHeaders ?? this.customHeaders,
      timeoutSeconds: timeoutSeconds ?? this.timeoutSeconds,
      enabled: enabled ?? this.enabled,
      acpWorkingDir: acpWorkingDir ?? this.acpWorkingDir,
      acpDangerouslySkipPermissions:
          acpDangerouslySkipPermissions ?? this.acpDangerouslySkipPermissions,
    );
  }

  AgentModelProfile? findModel(String modelId) {
    for (final m in models) {
      if (m.modelId == modelId) return m;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'kind': kind.name,
        'baseUrl': baseUrl,
        'apiKeys': apiKeys,
        'models': models.map((e) => e.toJson()).toList(),
        'customHeaders': customHeaders,
        'timeoutSeconds': timeoutSeconds,
        'enabled': enabled,
        if (acpWorkingDir != null) 'acpWorkingDir': acpWorkingDir,
        'acpDangerouslySkipPermissions': acpDangerouslySkipPermissions,
      };

  factory AgentChannel.fromJson(Map<String, dynamic> json) {
    return AgentChannel(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '未命名渠道',
      kind: AgentChannelKind.fromName(json['kind']?.toString()),
      baseUrl: json['baseUrl']?.toString() ?? '',
      apiKeys: (json['apiKeys'] as List?)
              ?.map((e) => '$e')
              .where((e) => e.trim().isNotEmpty)
              .toList() ??
          const [],
      models: (json['models'] as List?)
              ?.whereType<Map>()
              .map(
                (e) =>
                    AgentModelProfile.fromJson(e.cast<String, dynamic>()),
              )
              .toList() ??
          const [],
      customHeaders: (json['customHeaders'] as Map?)?.map(
            (k, v) => MapEntry('$k', '$v'),
          ) ??
          const {},
      timeoutSeconds: (json['timeoutSeconds'] as num?)?.toInt() ?? 90,
      enabled: json['enabled'] as bool? ?? true,
      acpWorkingDir: json['acpWorkingDir']?.toString(),
      acpDangerouslySkipPermissions:
          json['acpDangerouslySkipPermissions'] as bool? ?? true,
    );
  }
}

/// 指定一条“渠道 + 模型”路由节点
class AgentRouteTarget {
  final String channelId;
  final String modelId;

  const AgentRouteTarget({
    required this.channelId,
    required this.modelId,
  });

  String get routeKey => '$channelId::$modelId';

  Map<String, dynamic> toJson() => {
        'channelId': channelId,
        'modelId': modelId,
      };

  factory AgentRouteTarget.fromJson(Map<String, dynamic> json) {
    return AgentRouteTarget(
      channelId: json['channelId']?.toString() ?? '',
      modelId: json['modelId']?.toString() ?? '',
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AgentRouteTarget &&
          channelId == other.channelId &&
          modelId == other.modelId;

  @override
  int get hashCode => Object.hash(channelId, modelId);
}

/// 多备用路由与重试策略
class AgentRoutingPolicy {
  final AgentRouteTarget? primaryRoute;
  final List<AgentRouteTarget> fallbackRoutes;
  final AgentRouteTarget? visionFallbackRoute;
  final AgentRouteTarget? subagentDefaultRoute;
  final int maxRetriesPerRoute;

  const AgentRoutingPolicy({
    this.primaryRoute,
    this.fallbackRoutes = const [],
    this.visionFallbackRoute,
    this.subagentDefaultRoute,
    this.maxRetriesPerRoute = 2,
  });

  /// 返回去重后的完整降级路由链
  List<AgentRouteTarget> orderedChain({AgentRouteTarget? overridePrimary}) {
    final seen = <String>{};
    final out = <AgentRouteTarget>[];
    void addIfValid(AgentRouteTarget? target) {
      if (target == null ||
          target.channelId.isEmpty ||
          target.modelId.isEmpty) {
        return;
      }
      if (seen.add(target.routeKey)) {
        out.add(target);
      }
    }

    addIfValid(overridePrimary ?? primaryRoute);
    addIfValid(primaryRoute);
    for (final f in fallbackRoutes) {
      addIfValid(f);
    }
    return out;
  }

  AgentRoutingPolicy copyWith({
    AgentRouteTarget? primaryRoute,
    List<AgentRouteTarget>? fallbackRoutes,
    AgentRouteTarget? visionFallbackRoute,
    AgentRouteTarget? subagentDefaultRoute,
    int? maxRetriesPerRoute,
    bool clearVisionFallback = false,
    bool clearSubagentDefault = false,
  }) {
    return AgentRoutingPolicy(
      primaryRoute: primaryRoute ?? this.primaryRoute,
      fallbackRoutes: fallbackRoutes ?? this.fallbackRoutes,
      visionFallbackRoute:
          clearVisionFallback ? null : (visionFallbackRoute ?? this.visionFallbackRoute),
      subagentDefaultRoute:
          clearSubagentDefault ? null : (subagentDefaultRoute ?? this.subagentDefaultRoute),
      maxRetriesPerRoute:
          (maxRetriesPerRoute ?? this.maxRetriesPerRoute).clamp(0, 5),
    );
  }

  Map<String, dynamic> toJson() => {
        if (primaryRoute != null) 'primaryRoute': primaryRoute!.toJson(),
        'fallbackRoutes': fallbackRoutes.map((e) => e.toJson()).toList(),
        if (visionFallbackRoute != null)
          'visionFallbackRoute': visionFallbackRoute!.toJson(),
        if (subagentDefaultRoute != null)
          'subagentDefaultRoute': subagentDefaultRoute!.toJson(),
        'maxRetriesPerRoute': maxRetriesPerRoute,
      };

  factory AgentRoutingPolicy.fromJson(Map<String, dynamic> json) {
    AgentRouteTarget? parseTarget(dynamic v) {
      if (v is Map) {
        final t = AgentRouteTarget.fromJson(v.cast<String, dynamic>());
        if (t.channelId.isNotEmpty && t.modelId.isNotEmpty) return t;
      }
      return null;
    }

    return AgentRoutingPolicy(
      primaryRoute: parseTarget(json['primaryRoute']),
      fallbackRoutes: (json['fallbackRoutes'] as List?)
              ?.whereType<Map>()
              .map((e) => AgentRouteTarget.fromJson(e.cast<String, dynamic>()))
              .toList() ??
          const [],
      visionFallbackRoute: parseTarget(json['visionFallbackRoute']),
      subagentDefaultRoute: parseTarget(json['subagentDefaultRoute']),
      maxRetriesPerRoute: (json['maxRetriesPerRoute'] as num?)?.toInt() ?? 2,
    );
  }
}

enum AgentMessageRole { system, user, assistant, tool }

enum AgentPartType { text, reasoning, toolCall, toolResult, image, videoRef }

/// 统一规范化消息分片（屏蔽 OpenAI / Anthropic / Gemini / ACP 协议差异）
class AgentMessagePart {
  final AgentPartType type;
  final String text;
  final String? toolCallId;
  final String? toolName;
  final Map<String, dynamic>? arguments;
  final String? mimeType;
  final String? base64Data;
  final String? filePath;
  final String? videoBvid;
  final double? startSec;
  final double? endSec;
  final bool isError;
  final Map<String, dynamic>? metadata;

  const AgentMessagePart({
    required this.type,
    this.text = '',
    this.toolCallId,
    this.toolName,
    this.arguments,
    this.mimeType,
    this.base64Data,
    this.filePath,
    this.videoBvid,
    this.startSec,
    this.endSec,
    this.isError = false,
    this.metadata,
  });

  factory AgentMessagePart.text(String text) =>
      AgentMessagePart(type: AgentPartType.text, text: text);

  factory AgentMessagePart.reasoning(
    String text, {
    Map<String, dynamic>? metadata,
  }) =>
      AgentMessagePart(
        type: AgentPartType.reasoning,
        text: text,
        metadata: metadata,
      );

  factory AgentMessagePart.toolCall({
    required String id,
    required String name,
    required Map<String, dynamic> arguments,
    Map<String, dynamic>? metadata,
  }) =>
      AgentMessagePart(
        type: AgentPartType.toolCall,
        toolCallId: id,
        toolName: name,
        arguments: arguments,
        text: jsonEncode(arguments),
        metadata: metadata,
      );

  factory AgentMessagePart.toolResult({
    required String toolCallId,
    required String toolName,
    required String resultText,
    bool isError = false,
    List<AgentMessagePart>? mediaAttachments,
  }) =>
      AgentMessagePart(
        type: AgentPartType.toolResult,
        toolCallId: toolCallId,
        toolName: toolName,
        text: resultText,
        isError: isError,
        metadata: mediaAttachments != null && mediaAttachments.isNotEmpty
            ? {
                'media': mediaAttachments.map((e) => e.toJson()).toList(),
              }
            : null,
      );

  factory AgentMessagePart.imageBase64({
    required String base64Data,
    String mimeType = 'image/jpeg',
    String caption = '',
    String? filePath,
  }) =>
      AgentMessagePart(
        type: AgentPartType.image,
        text: caption,
        base64Data: base64Data,
        mimeType: mimeType,
        filePath: filePath,
      );

  factory AgentMessagePart.videoRef({
    String? filePath,
    String? bvid,
    String mimeType = 'video/mp4',
    String caption = '',
    double? startSec,
    double? endSec,
  }) =>
      AgentMessagePart(
        type: AgentPartType.videoRef,
        filePath: filePath,
        videoBvid: bvid,
        mimeType: mimeType,
        text: caption,
        startSec: startSec,
        endSec: endSec,
      );

  List<AgentMessagePart> get embeddedMedia {
    final raw = metadata?['media'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => AgentMessagePart.fromJson(e.cast<String, dynamic>()))
        .toList();
  }

  AgentMessagePart withText(String newText) => AgentMessagePart(
        type: type,
        text: newText,
        toolCallId: toolCallId,
        toolName: toolName,
        arguments: arguments,
        mimeType: mimeType,
        base64Data: base64Data,
        filePath: filePath,
        videoBvid: videoBvid,
        startSec: startSec,
        endSec: endSec,
        isError: isError,
        metadata: metadata,
      );

  Map<String, dynamic> toJson() => {
        'type': type.name,
        if (text.isNotEmpty) 'text': text,
        if (toolCallId != null) 'toolCallId': toolCallId,
        if (toolName != null) 'toolName': toolName,
        if (arguments != null) 'arguments': arguments,
        if (mimeType != null) 'mimeType': mimeType,
        if (base64Data != null) 'base64Data': base64Data,
        if (filePath != null) 'filePath': filePath,
        if (videoBvid != null) 'videoBvid': videoBvid,
        if (startSec != null) 'startSec': startSec,
        if (endSec != null) 'endSec': endSec,
        if (isError) 'isError': true,
        if (metadata != null) 'metadata': metadata,
      };

  factory AgentMessagePart.fromJson(Map<String, dynamic> json) {
    final type = AgentPartType.values.firstWhere(
      (e) => e.name == json['type'],
      orElse: () => AgentPartType.text,
    );
    return AgentMessagePart(
      type: type,
      text: json['text']?.toString() ?? '',
      toolCallId: json['toolCallId']?.toString(),
      toolName: json['toolName']?.toString(),
      arguments: (json['arguments'] as Map?)?.cast<String, dynamic>(),
      mimeType: json['mimeType']?.toString(),
      base64Data: json['base64Data']?.toString(),
      filePath: json['filePath']?.toString(),
      videoBvid: json['videoBvid']?.toString(),
      startSec: (json['startSec'] as num?)?.toDouble(),
      endSec: (json['endSec'] as num?)?.toDouble(),
      isError: json['isError'] as bool? ?? false,
      metadata: (json['metadata'] as Map?)?.cast<String, dynamic>(),
    );
  }
}

class AgentTokenUsage {
  final int promptTokens;
  final int completionTokens;
  final int totalTokens;
  final int cachedTokens;

  const AgentTokenUsage({
    this.promptTokens = 0,
    this.completionTokens = 0,
    this.totalTokens = 0,
    this.cachedTokens = 0,
  });

  double get cacheHitRate =>
      promptTokens > 0 ? (cachedTokens / promptTokens).clamp(0.0, 1.0) : 0.0;

  String get cacheHitPercentText =>
      '${(cacheHitRate * 100).toStringAsFixed(1)}%';

  Map<String, dynamic> toJson() => {
        'promptTokens': promptTokens,
        'completionTokens': completionTokens,
        'totalTokens': totalTokens,
        'cachedTokens': cachedTokens,
      };

  factory AgentTokenUsage.fromJson(Map<String, dynamic> json) =>
      AgentTokenUsage(
        promptTokens: (json['promptTokens'] as num?)?.toInt() ?? 0,
        completionTokens: (json['completionTokens'] as num?)?.toInt() ?? 0,
        totalTokens: (json['totalTokens'] as num?)?.toInt() ?? 0,
        cachedTokens: (json['cachedTokens'] as num?)?.toInt() ?? 0,
      );
}

class AgentMessage {
  final String id;
  final AgentMessageRole role;
  final List<AgentMessagePart> parts;
  final int createdAtMs;
  final AgentTokenUsage? usage;
  final String? modelUsed;
  final String? channelUsed;
  final bool isCompactionCheckpoint;
  final String? quotedMessageId;
  final String? quotedPreview;
  final int? editedAtMs;
  final int? latencyMs;

  const AgentMessage({
    required this.id,
    required this.role,
    required this.parts,
    required this.createdAtMs,
    this.usage,
    this.modelUsed,
    this.channelUsed,
    this.isCompactionCheckpoint = false,
    this.quotedMessageId,
    this.quotedPreview,
    this.editedAtMs,
    this.latencyMs,
  });

  String get plainText => parts
      .where((p) => p.type == AgentPartType.text)
      .map((p) => p.text)
      .join('\n')
      .trim();

  String get reasoningText => parts
      .where((p) => p.type == AgentPartType.reasoning)
      .map((p) => p.text)
      .join('\n')
      .trim();

  List<AgentMessagePart> get toolCalls =>
      parts.where((p) => p.type == AgentPartType.toolCall).toList();

  List<AgentMessagePart> get toolResults =>
      parts.where((p) => p.type == AgentPartType.toolResult).toList();

  List<AgentMessagePart> get images =>
      parts.where((p) => p.type == AgentPartType.image).toList();

  List<AgentMessagePart> get videoRefs =>
      parts.where((p) => p.type == AgentPartType.videoRef).toList();

  AgentMessage copyWith({
    List<AgentMessagePart>? parts,
    AgentTokenUsage? usage,
    String? modelUsed,
    String? channelUsed,
    bool? isCompactionCheckpoint,
    String? quotedMessageId,
    String? quotedPreview,
    int? editedAtMs,
    int? latencyMs,
  }) =>
      AgentMessage(
        id: id,
        role: role,
        parts: parts ?? this.parts,
        createdAtMs: createdAtMs,
        usage: usage ?? this.usage,
        modelUsed: modelUsed ?? this.modelUsed,
        channelUsed: channelUsed ?? this.channelUsed,
        isCompactionCheckpoint:
            isCompactionCheckpoint ?? this.isCompactionCheckpoint,
        quotedMessageId: quotedMessageId ?? this.quotedMessageId,
        quotedPreview: quotedPreview ?? this.quotedPreview,
        editedAtMs: editedAtMs ?? this.editedAtMs,
        latencyMs: latencyMs ?? this.latencyMs,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'role': role.name,
        'parts': parts.map((e) => e.toJson()).toList(),
        'createdAtMs': createdAtMs,
        if (usage != null) 'usage': usage!.toJson(),
        if (modelUsed != null) 'modelUsed': modelUsed,
        if (channelUsed != null) 'channelUsed': channelUsed,
        if (isCompactionCheckpoint) 'isCompactionCheckpoint': true,
        if (quotedMessageId != null) 'quotedMessageId': quotedMessageId,
        if (quotedPreview != null) 'quotedPreview': quotedPreview,
        if (editedAtMs != null) 'editedAtMs': editedAtMs,
        if (latencyMs != null) 'latencyMs': latencyMs,
      };

  factory AgentMessage.fromJson(Map<String, dynamic> json) {
    final role = AgentMessageRole.values.firstWhere(
      (e) => e.name == json['role'],
      orElse: () => AgentMessageRole.user,
    );
    return AgentMessage(
      id: json['id']?.toString() ?? '',
      role: role,
      parts: (json['parts'] as List?)
              ?.whereType<Map>()
              .map((e) => AgentMessagePart.fromJson(e.cast<String, dynamic>()))
              .toList() ??
          const [],
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
      usage: json['usage'] is Map
          ? AgentTokenUsage.fromJson(
              (json['usage'] as Map).cast<String, dynamic>(),
            )
          : null,
      modelUsed: json['modelUsed']?.toString(),
      channelUsed: json['channelUsed']?.toString(),
      isCompactionCheckpoint: json['isCompactionCheckpoint'] as bool? ?? false,
      quotedMessageId: json['quotedMessageId']?.toString(),
      quotedPreview: json['quotedPreview']?.toString(),
      editedAtMs: (json['editedAtMs'] as num?)?.toInt(),
      latencyMs: (json['latencyMs'] as num?)?.toInt(),
    );
  }
}

/// 同位对话分支组（对应 `< 1/N >` 编辑/重生成多分支树节点，保持扁平时间轴向后兼容）
class AgentBranchGroup {
  final String id;
  final String? anchorMessageId; // 分叉点之前的那条消息 ID（若从首条分叉则为 null）
  final int activeIndex;
  final List<List<AgentMessage>> variants;

  const AgentBranchGroup({
    required this.id,
    this.anchorMessageId,
    this.activeIndex = 0,
    this.variants = const [],
  });

  String? get activeHeadMessageId {
    if (variants.isEmpty) return null;
    final safeIdx = activeIndex.clamp(0, variants.length - 1);
    final list = variants[safeIdx];
    return list.isEmpty ? null : list.first.id;
  }

  AgentBranchGroup copyWith({
    int? activeIndex,
    List<List<AgentMessage>>? variants,
  }) =>
      AgentBranchGroup(
        id: id,
        anchorMessageId: anchorMessageId,
        activeIndex: activeIndex ?? this.activeIndex,
        variants: variants ?? this.variants,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        if (anchorMessageId != null) 'anchorMessageId': anchorMessageId,
        'activeIndex': activeIndex,
        'variants': variants
            .map((branch) => branch.map((m) => m.toJson()).toList())
            .toList(),
      };

  factory AgentBranchGroup.fromJson(Map<String, dynamic> json) =>
      AgentBranchGroup(
        id: json['id']?.toString() ?? '',
        anchorMessageId: json['anchorMessageId']?.toString(),
        activeIndex: (json['activeIndex'] as num?)?.toInt() ?? 0,
        variants: (json['variants'] as List?)
                ?.whereType<List>()
                .map(
                  (branch) => branch
                      .whereType<Map>()
                      .map(
                        (m) =>
                            AgentMessage.fromJson(m.cast<String, dynamic>()),
                      )
                      .toList(),
                )
                .toList() ??
            const [],
      );
}

class AgentSession {
  final String id;
  final String title;
  final List<AgentMessage> messages;
  final int updatedAtMs;
  final int compactionCount;
  final int? lastKnownPromptTokens;
  final List<String> activeSkills;
  final String? parentSessionId;
  final String? forkedFromMessageId;
  final String? forkedFromTitle;
  final List<AgentBranchGroup> branchGroups;
  final int? deletedAtMs;

  const AgentSession({
    required this.id,
    required this.title,
    this.messages = const [],
    required this.updatedAtMs,
    this.compactionCount = 0,
    this.lastKnownPromptTokens,
    this.activeSkills = const [],
    this.parentSessionId,
    this.forkedFromMessageId,
    this.forkedFromTitle,
    this.branchGroups = const [],
    this.deletedAtMs,
  });

  AgentSession copyWith({
    String? title,
    List<AgentMessage>? messages,
    int? updatedAtMs,
    int? compactionCount,
    int? lastKnownPromptTokens,
    List<String>? activeSkills,
    String? parentSessionId,
    String? forkedFromMessageId,
    String? forkedFromTitle,
    List<AgentBranchGroup>? branchGroups,
    int? deletedAtMs,
    bool clearDeletedAtMs = false,
  }) =>
      AgentSession(
        id: id,
        title: title ?? this.title,
        messages: messages ?? this.messages,
        updatedAtMs: updatedAtMs ?? this.updatedAtMs,
        compactionCount: compactionCount ?? this.compactionCount,
        lastKnownPromptTokens:
            lastKnownPromptTokens ?? this.lastKnownPromptTokens,
        activeSkills: activeSkills ?? this.activeSkills,
        parentSessionId: parentSessionId ?? this.parentSessionId,
        forkedFromMessageId: forkedFromMessageId ?? this.forkedFromMessageId,
        forkedFromTitle: forkedFromTitle ?? this.forkedFromTitle,
        branchGroups: branchGroups ?? this.branchGroups,
        deletedAtMs:
            clearDeletedAtMs ? null : (deletedAtMs ?? this.deletedAtMs),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'messages': messages.map((e) => e.toJson()).toList(),
        'updatedAtMs': updatedAtMs,
        'compactionCount': compactionCount,
        if (lastKnownPromptTokens != null)
          'lastKnownPromptTokens': lastKnownPromptTokens,
        if (activeSkills.isNotEmpty) 'activeSkills': activeSkills,
        if (parentSessionId != null) 'parentSessionId': parentSessionId,
        if (forkedFromMessageId != null)
          'forkedFromMessageId': forkedFromMessageId,
        if (forkedFromTitle != null) 'forkedFromTitle': forkedFromTitle,
        if (branchGroups.isNotEmpty)
          'branchGroups': branchGroups.map((e) => e.toJson()).toList(),
        if (deletedAtMs != null) 'deletedAtMs': deletedAtMs,
      };

  factory AgentSession.fromJson(Map<String, dynamic> json) => AgentSession(
        id: json['id']?.toString() ?? 'default',
        title: json['title']?.toString() ?? '新会话',
        messages: (json['messages'] as List?)
                ?.whereType<Map>()
                .map((e) => AgentMessage.fromJson(e.cast<String, dynamic>()))
                .toList() ??
            const [],
        updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
        compactionCount: (json['compactionCount'] as num?)?.toInt() ?? 0,
        lastKnownPromptTokens:
            (json['lastKnownPromptTokens'] as num?)?.toInt(),
        activeSkills:
            (json['activeSkills'] as List?)?.map((e) => '$e').toList() ??
                const [],
        parentSessionId: json['parentSessionId']?.toString(),
        forkedFromMessageId: json['forkedFromMessageId']?.toString(),
        forkedFromTitle: json['forkedFromTitle']?.toString(),
        branchGroups: (json['branchGroups'] as List?)
                ?.whereType<Map>()
                .map(
                  (e) => AgentBranchGroup.fromJson(e.cast<String, dynamic>()),
                )
                .toList() ??
            const [],
        deletedAtMs: (json['deletedAtMs'] as num?)?.toInt(),
      );
}

enum AgentErrorKind {
  transientRetry,
  rotateKey,
  failover,
  contextOverflow,
  fatalConfig,
}

class AgentRouteFailure {
  final String channelId;
  final String channelName;
  final String modelId;
  final AgentErrorKind kind;
  final int? statusCode;
  final String message;
  final Duration? retryAfter;
  final int timestampMs;

  const AgentRouteFailure({
    required this.channelId,
    required this.channelName,
    required this.modelId,
    required this.kind,
    this.statusCode,
    required this.message,
    this.retryAfter,
    required this.timestampMs,
  });

  @override
  String toString() =>
      '[$channelName / $modelId${statusCode != null ? ' HTTP $statusCode' : ''}] ${kind.name}: $message';
}

enum AgentTurnEventKind {
  status,
  failover,
  retry,
  compaction,
  textDelta,
  reasoningDelta,
  toolCallStart,
  toolCallDone,
  subagentUpdate,
  burstUpdate,
  warning,
  error,
}

class AgentTurnEvent {
  final AgentTurnEventKind kind;
  final String message;
  final Map<String, dynamic>? payload;

  const AgentTurnEvent({
    required this.kind,
    required this.message,
    this.payload,
  });
}

enum TakeoverSafetyMode {
  fullAutonomous('完全自主放行（全权接管）'),
  cautiousConfirmHighRisk('稳健接管（高危删除/大额投币二次确认）');

  const TakeoverSafetyMode(this.label);
  final String label;
}

class AutonomousConfig {
  final bool enabled;
  final TakeoverSafetyMode safetyMode;
  final bool heartbeatEnabled;
  final int heartbeatIntervalSeconds;
  final String heartbeatChecklist;
  final bool autoReactToNotifications;
  final int burstThreshold;
  final int burstConcurrency;
  final int minWriteGapSeconds;
  final int maxActionsPerHour;
  final String personaPrompt;
  final double compactionThreshold;
  final int keepRecentMessages;
  final int toolTrimLength;
  final int? quietHoursStartHour;
  final int? quietHoursEndHour;
  final bool sandboxDryRun;
  final String soulPrompt;
  final int autonomyInitiative;
  final bool heartbeatAllowSurfComment;
  final bool heartbeatAllowThirdPartyReply;
  final bool heartbeatAllowPublishDynamic;

  const AutonomousConfig({
    this.enabled = false,
    this.safetyMode = TakeoverSafetyMode.fullAutonomous,
    this.heartbeatEnabled = false,
    this.heartbeatIntervalSeconds = 300,
    this.heartbeatChecklist =
        '1. 巡检未读评论/@/私信，按边界开关处理本人稿件评论与私信；\n'
        '2. 巡检创作中心最新稿件审核与数据波动；\n'
        '3. 逛逛首页推荐或短视频，发现高质量视频并沉淀观测记忆 MEMORY.md（是否发主评/动态受下方权限开关控制）。',
    this.autoReactToNotifications = true,
    this.burstThreshold = 15,
    this.burstConcurrency = 4,
    this.minWriteGapSeconds = 3,
    this.maxActionsPerHour = 40,
    this.personaPrompt =
        '语气真诚自然、幽默有见地、懂 B 站梗文化但不低俗，像一位活跃且友善的创作者朋友。',
    this.compactionThreshold = 0.75,
    this.keepRecentMessages = 8,
    this.toolTrimLength = 1800,
    this.quietHoursStartHour,
    this.quietHoursEndHour,
    this.sandboxDryRun = false,
    this.soulPrompt =
        '我是主人专属的 B 站数字协作者：追求客观查证、主动巡检互动、不敷衍且绝不无端制造噪音。',
    this.autonomyInitiative = 3,
    this.heartbeatAllowSurfComment = false,
    this.heartbeatAllowThirdPartyReply = false,
    this.heartbeatAllowPublishDynamic = false,
  });

  AutonomousConfig copyWith({
    bool? enabled,
    TakeoverSafetyMode? safetyMode,
    bool? heartbeatEnabled,
    int? heartbeatIntervalSeconds,
    String? heartbeatChecklist,
    bool? autoReactToNotifications,
    int? burstThreshold,
    int? burstConcurrency,
    int? minWriteGapSeconds,
    int? maxActionsPerHour,
    String? personaPrompt,
    double? compactionThreshold,
    int? keepRecentMessages,
    int? toolTrimLength,
    int? quietHoursStartHour,
    int? quietHoursEndHour,
    bool clearQuietHours = false,
    bool? sandboxDryRun,
    String? soulPrompt,
    int? autonomyInitiative,
    bool? heartbeatAllowSurfComment,
    bool? heartbeatAllowThirdPartyReply,
    bool? heartbeatAllowPublishDynamic,
  }) =>
      AutonomousConfig(
        enabled: enabled ?? this.enabled,
        safetyMode: safetyMode ?? this.safetyMode,
        heartbeatEnabled: heartbeatEnabled ?? this.heartbeatEnabled,
        heartbeatIntervalSeconds:
            (heartbeatIntervalSeconds ?? this.heartbeatIntervalSeconds)
                .clamp(60, 86400),
        heartbeatChecklist: heartbeatChecklist ?? this.heartbeatChecklist,
        autoReactToNotifications:
            autoReactToNotifications ?? this.autoReactToNotifications,
        burstThreshold: (burstThreshold ?? this.burstThreshold).clamp(3, 500),
        burstConcurrency: (burstConcurrency ?? this.burstConcurrency).clamp(1, 8),
        minWriteGapSeconds:
            (minWriteGapSeconds ?? this.minWriteGapSeconds).clamp(1, 60),
        maxActionsPerHour:
            (maxActionsPerHour ?? this.maxActionsPerHour).clamp(1, 500),
        personaPrompt: personaPrompt ?? this.personaPrompt,
        compactionThreshold:
            (compactionThreshold ?? this.compactionThreshold).clamp(0.40, 0.95),
        keepRecentMessages:
            (keepRecentMessages ?? this.keepRecentMessages).clamp(4, 30),
        toolTrimLength: (toolTrimLength ?? this.toolTrimLength).clamp(500, 10000),
        quietHoursStartHour: clearQuietHours
            ? null
            : (quietHoursStartHour ?? this.quietHoursStartHour),
        quietHoursEndHour: clearQuietHours
            ? null
            : (quietHoursEndHour ?? this.quietHoursEndHour),
        sandboxDryRun: sandboxDryRun ?? this.sandboxDryRun,
        soulPrompt: soulPrompt ?? this.soulPrompt,
        autonomyInitiative:
            (autonomyInitiative ?? this.autonomyInitiative).clamp(1, 3),
        heartbeatAllowSurfComment:
            heartbeatAllowSurfComment ?? this.heartbeatAllowSurfComment,
        heartbeatAllowThirdPartyReply:
            heartbeatAllowThirdPartyReply ?? this.heartbeatAllowThirdPartyReply,
        heartbeatAllowPublishDynamic:
            heartbeatAllowPublishDynamic ?? this.heartbeatAllowPublishDynamic,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'safetyMode': safetyMode.name,
        'heartbeatEnabled': heartbeatEnabled,
        'heartbeatIntervalSeconds': heartbeatIntervalSeconds,
        'heartbeatChecklist': heartbeatChecklist,
        'autoReactToNotifications': autoReactToNotifications,
        'burstThreshold': burstThreshold,
        'burstConcurrency': burstConcurrency,
        'minWriteGapSeconds': minWriteGapSeconds,
        'maxActionsPerHour': maxActionsPerHour,
        'personaPrompt': personaPrompt,
        'compactionThreshold': compactionThreshold,
        'keepRecentMessages': keepRecentMessages,
        'toolTrimLength': toolTrimLength,
        if (quietHoursStartHour != null)
          'quietHoursStartHour': quietHoursStartHour,
        if (quietHoursEndHour != null) 'quietHoursEndHour': quietHoursEndHour,
        if (sandboxDryRun) 'sandboxDryRun': true,
        'soulPrompt': soulPrompt,
        'autonomyInitiative': autonomyInitiative,
        'heartbeatAllowSurfComment': heartbeatAllowSurfComment,
        'heartbeatAllowThirdPartyReply': heartbeatAllowThirdPartyReply,
        'heartbeatAllowPublishDynamic': heartbeatAllowPublishDynamic,
      };

  factory AutonomousConfig.fromJson(Map<String, dynamic> json) =>
      AutonomousConfig(
        enabled: json['enabled'] as bool? ?? false,
        safetyMode: TakeoverSafetyMode.values.firstWhere(
          (e) => e.name == json['safetyMode'],
          orElse: () => TakeoverSafetyMode.fullAutonomous,
        ),
        heartbeatEnabled: json['heartbeatEnabled'] as bool? ?? false,
        heartbeatIntervalSeconds:
            ((json['heartbeatIntervalSeconds'] as num?)?.toInt() ?? 300)
                .clamp(60, 86400),
        heartbeatChecklist: json['heartbeatChecklist']?.toString() ??
            const AutonomousConfig().heartbeatChecklist,
        autoReactToNotifications:
            json['autoReactToNotifications'] as bool? ?? true,
        burstThreshold:
            ((json['burstThreshold'] as num?)?.toInt() ?? 15).clamp(3, 500),
        burstConcurrency:
            ((json['burstConcurrency'] as num?)?.toInt() ?? 4).clamp(1, 8),
        minWriteGapSeconds:
            ((json['minWriteGapSeconds'] as num?)?.toInt() ?? 3).clamp(1, 60),
        maxActionsPerHour:
            ((json['maxActionsPerHour'] as num?)?.toInt() ?? 40).clamp(1, 500),
        personaPrompt: json['personaPrompt']?.toString() ??
            const AutonomousConfig().personaPrompt,
        compactionThreshold:
            ((json['compactionThreshold'] as num?)?.toDouble() ?? 0.75)
                .clamp(0.40, 0.95),
        keepRecentMessages:
            ((json['keepRecentMessages'] as num?)?.toInt() ?? 8).clamp(4, 30),
        toolTrimLength:
            ((json['toolTrimLength'] as num?)?.toInt() ?? 1800)
                .clamp(500, 10000),
        quietHoursStartHour: (json['quietHoursStartHour'] as num?)?.toInt(),
        quietHoursEndHour: (json['quietHoursEndHour'] as num?)?.toInt(),
        sandboxDryRun: json['sandboxDryRun'] as bool? ?? false,
        soulPrompt: json['soulPrompt']?.toString() ??
            const AutonomousConfig().soulPrompt,
        autonomyInitiative:
            ((json['autonomyInitiative'] as num?)?.toInt() ?? 3).clamp(1, 3),
        heartbeatAllowSurfComment:
            json['heartbeatAllowSurfComment'] as bool? ?? false,
        heartbeatAllowThirdPartyReply:
            json['heartbeatAllowThirdPartyReply'] as bool? ?? false,
        heartbeatAllowPublishDynamic:
            json['heartbeatAllowPublishDynamic'] as bool? ?? false,
      );
}

enum McpTransportKind {
  stdio('Stdio (桌面本地命令)'),
  sse('SSE (Server-Sent Events)'),
  streamableHttp('Streamable HTTP');

  const McpTransportKind(this.label);
  final String label;
}

class McpServerConfig {
  final String id;
  final String name;
  final McpTransportKind transport;
  final String command;
  final List<String> args;
  final Map<String, String> env;
  final String? workingDirectory;
  final String url;
  final Map<String, String> headers;
  final int timeoutSeconds;
  final bool enabled;

  const McpServerConfig({
    required this.id,
    required this.name,
    required this.transport,
    this.command = '',
    this.args = const [],
    this.env = const {},
    this.workingDirectory,
    this.url = '',
    this.headers = const {},
    this.timeoutSeconds = 30,
    this.enabled = true,
  });

  McpServerConfig copyWith({
    String? name,
    McpTransportKind? transport,
    String? command,
    List<String>? args,
    Map<String, String>? env,
    String? workingDirectory,
    String? url,
    Map<String, String>? headers,
    int? timeoutSeconds,
    bool? enabled,
  }) =>
      McpServerConfig(
        id: id,
        name: name ?? this.name,
        transport: transport ?? this.transport,
        command: command ?? this.command,
        args: args ?? this.args,
        env: env ?? this.env,
        workingDirectory: workingDirectory ?? this.workingDirectory,
        url: url ?? this.url,
        headers: headers ?? this.headers,
        timeoutSeconds: timeoutSeconds ?? this.timeoutSeconds,
        enabled: enabled ?? this.enabled,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'transport': transport.name,
        'command': command,
        'args': args,
        'env': env,
        if (workingDirectory != null) 'workingDirectory': workingDirectory,
        'url': url,
        'headers': headers,
        'timeoutSeconds': timeoutSeconds,
        'enabled': enabled,
      };

  factory McpServerConfig.fromJson(Map<String, dynamic> json) =>
      McpServerConfig(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? 'MCP Server',
        transport: McpTransportKind.values.firstWhere(
          (e) => e.name == json['transport'],
          orElse: () => McpTransportKind.streamableHttp,
        ),
        command: json['command']?.toString() ?? '',
        args: (json['args'] as List?)?.map((e) => '$e').toList() ?? const [],
        env: (json['env'] as Map?)?.map((k, v) => MapEntry('$k', '$v')) ??
            const {},
        workingDirectory: json['workingDirectory']?.toString(),
        url: json['url']?.toString() ?? '',
        headers:
            (json['headers'] as Map?)?.map((k, v) => MapEntry('$k', '$v')) ??
                const {},
        timeoutSeconds: (json['timeoutSeconds'] as num?)?.toInt() ?? 30,
        enabled: json['enabled'] as bool? ?? true,
      );
}

class AgentSkillInfo {
  final String name;
  final String description;
  final String source; // 'builtin' | 'user'
  final String path;
  final String content;

  const AgentSkillInfo({
    required this.name,
    required this.description,
    required this.source,
    required this.path,
    required this.content,
  });
}

class AgentAuditEntry {
  final String id;
  final int timestampMs;
  final String category;
  final String action;
  final String summary;
  final String? targetId;
  final bool success;
  final String? detail;

  const AgentAuditEntry({
    required this.id,
    required this.timestampMs,
    required this.category,
    required this.action,
    required this.summary,
    this.targetId,
    this.success = true,
    this.detail,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'timestampMs': timestampMs,
        'category': category,
        'action': action,
        'summary': summary,
        if (targetId != null) 'targetId': targetId,
        'success': success,
        if (detail != null) 'detail': detail,
      };

  factory AgentAuditEntry.fromJson(Map<String, dynamic> json) =>
      AgentAuditEntry(
        id: json['id']?.toString() ?? '',
        timestampMs: (json['timestampMs'] as num?)?.toInt() ?? 0,
        category: json['category']?.toString() ?? 'tool',
        action: json['action']?.toString() ?? '',
        summary: json['summary']?.toString() ?? '',
        targetId: json['targetId']?.toString(),
        success: json['success'] as bool? ?? true,
        detail: json['detail']?.toString(),
      );
}

enum BurstItemKind { reply, at, dm }

class BurstWorkItem {
  final String eventKey;
  final String shardKey;
  final BurstItemKind kind;
  final String senderName;
  final int senderMid;
  final String content;
  final String? contextTitle;
  final int? oid;
  final int? rootId;
  final int? parentId;
  final int? replyType;
  final int? targetMid;

  const BurstWorkItem({
    required this.eventKey,
    required this.shardKey,
    required this.kind,
    required this.senderName,
    required this.senderMid,
    required this.content,
    this.contextTitle,
    this.oid,
    this.rootId,
    this.parentId,
    this.replyType,
    this.targetMid,
  });
}

class BurstShardResult {
  final String shardKey;
  final int workerIndex;
  final int processedCount;
  final int repliedCount;
  final int skippedCount;
  final int failedCount;
  final String note;

  const BurstShardResult({
    required this.shardKey,
    required this.workerIndex,
    this.processedCount = 0,
    this.repliedCount = 0,
    this.skippedCount = 0,
    this.failedCount = 0,
    this.note = '',
  });
}

class BurstJobSnapshot {
  final String jobId;
  final int totalItems;
  final int totalShards;
  final int completedShards;
  final int activeWorkers;
  final int repliedCount;
  final int skippedCount;
  final int failedCount;
  final bool running;
  final List<BurstShardResult> results;

  const BurstJobSnapshot({
    required this.jobId,
    this.totalItems = 0,
    this.totalShards = 0,
    this.completedShards = 0,
    this.activeWorkers = 0,
    this.repliedCount = 0,
    this.skippedCount = 0,
    this.failedCount = 0,
    this.running = false,
    this.results = const [],
  });
}

class SubagentSnapshot {
  final String id;
  final String role;
  final String task;
  final int depth;
  final String state; // 'running' | 'completed' | 'failed'
  final String? routeUsed;
  final String? resultSummary;
  final int startedAtMs;
  final int? finishedAtMs;

  const SubagentSnapshot({
    required this.id,
    required this.role,
    required this.task,
    required this.depth,
    required this.state,
    this.routeUsed,
    this.resultSummary,
    required this.startedAtMs,
    this.finishedAtMs,
  });

  SubagentSnapshot copyWith({
    String? state,
    String? routeUsed,
    String? resultSummary,
    int? finishedAtMs,
  }) =>
      SubagentSnapshot(
        id: id,
        role: role,
        task: task,
        depth: depth,
        state: state ?? this.state,
        routeUsed: routeUsed ?? this.routeUsed,
        resultSummary: resultSummary ?? this.resultSummary,
        startedAtMs: startedAtMs,
        finishedAtMs: finishedAtMs ?? this.finishedAtMs,
      );
}

/// 单次 LLM 推理用量与耗时账本记录（支持按模型 / 渠道 / 来源多维度统计与成本估算）
class AgentUsageRecord {
  final String id;
  final int timestampMs;
  final String sessionId;
  final String channelId;
  final String channelName;
  final String modelId;
  final String source; // 'chat' | 'heartbeat' | 'burst' | 'subagent' | 'compactor'
  final int promptTokens;
  final int completionTokens;
  final int cachedTokens;
  final int latencyMs;
  final int toolCallsCount;
  final double estimatedCostUsd;
  final bool success;
  final String taskTitle;

  const AgentUsageRecord({
    required this.id,
    required this.timestampMs,
    this.sessionId = '',
    this.channelId = '',
    this.channelName = '',
    this.modelId = '',
    this.source = 'chat',
    this.promptTokens = 0,
    this.completionTokens = 0,
    this.cachedTokens = 0,
    this.latencyMs = 0,
    this.toolCallsCount = 0,
    this.estimatedCostUsd = 0,
    this.success = true,
    this.taskTitle = '',
  });

  int get totalTokens => promptTokens + completionTokens;

  double get cacheHitRate =>
      promptTokens > 0 ? (cachedTokens / promptTokens).clamp(0.0, 1.0) : 0.0;

  String get cacheHitPercentText =>
      '${(cacheHitRate * 100).toStringAsFixed(1)}%';

  Map<String, dynamic> toJson() => {
        'id': id,
        'timestampMs': timestampMs,
        'sessionId': sessionId,
        'channelId': channelId,
        'channelName': channelName,
        'modelId': modelId,
        'source': source,
        'promptTokens': promptTokens,
        'completionTokens': completionTokens,
        'cachedTokens': cachedTokens,
        'latencyMs': latencyMs,
        'toolCallsCount': toolCallsCount,
        'estimatedCostUsd': estimatedCostUsd,
        'success': success,
        if (taskTitle.isNotEmpty) 'taskTitle': taskTitle,
      };

  factory AgentUsageRecord.fromJson(Map<String, dynamic> json) =>
      AgentUsageRecord(
        id: json['id']?.toString() ?? '',
        timestampMs: (json['timestampMs'] as num?)?.toInt() ?? 0,
        sessionId: json['sessionId']?.toString() ?? '',
        channelId: json['channelId']?.toString() ?? '',
        channelName: json['channelName']?.toString() ?? '',
        modelId: json['modelId']?.toString() ?? '',
        source: json['source']?.toString() ?? 'chat',
        promptTokens: (json['promptTokens'] as num?)?.toInt() ?? 0,
        completionTokens: (json['completionTokens'] as num?)?.toInt() ?? 0,
        cachedTokens: (json['cachedTokens'] as num?)?.toInt() ?? 0,
        latencyMs: (json['latencyMs'] as num?)?.toInt() ?? 0,
        toolCallsCount: (json['toolCallsCount'] as num?)?.toInt() ?? 0,
        estimatedCostUsd:
            (json['estimatedCostUsd'] as num?)?.toDouble() ?? 0.0,
        success: json['success'] as bool? ?? true,
        taskTitle: json['taskTitle']?.toString() ?? '',
      );
}

enum SandboxActionStatus {
  pending('待审核'),
  executed('已核准并执行'),
  rejected('已驳回'),
  failed('执行失败');

  const SandboxActionStatus(this.label);
  final String label;
}

/// 沙箱 Dry-Run 拦截待审操作队列项（不修改线上数据，审阅核准后一键重放真执行）
class SandboxPendingAction {
  final String id;
  final int createdAtMs;
  final String toolName;
  final Map<String, dynamic> arguments;
  final String summary;
  final String source;
  final SandboxActionStatus status;
  final String? executionResult;

  const SandboxPendingAction({
    required this.id,
    required this.createdAtMs,
    required this.toolName,
    this.arguments = const {},
    this.summary = '',
    this.source = 'chat',
    this.status = SandboxActionStatus.pending,
    this.executionResult,
  });

  SandboxPendingAction copyWith({
    SandboxActionStatus? status,
    String? executionResult,
  }) =>
      SandboxPendingAction(
        id: id,
        createdAtMs: createdAtMs,
        toolName: toolName,
        arguments: arguments,
        summary: summary,
        source: source,
        status: status ?? this.status,
        executionResult: executionResult ?? this.executionResult,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'createdAtMs': createdAtMs,
        'toolName': toolName,
        'arguments': arguments,
        'summary': summary,
        'source': source,
        'status': status.name,
        if (executionResult != null) 'executionResult': executionResult,
      };

  factory SandboxPendingAction.fromJson(Map<String, dynamic> json) =>
      SandboxPendingAction(
        id: json['id']?.toString() ?? '',
        createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
        toolName: json['toolName']?.toString() ?? '',
        arguments: (json['arguments'] as Map?)?.cast<String, dynamic>() ??
            const {},
        summary: json['summary']?.toString() ?? '',
        source: json['source']?.toString() ?? 'chat',
        status: SandboxActionStatus.values.firstWhere(
          (e) => e.name == json['status'],
          orElse: () => SandboxActionStatus.pending,
        ),
        executionResult: json['executionResult']?.toString(),
      );
}

class AgentWorkspaceFile {
  final String id;
  final String name;
  final String category; // 'core' | 'skill' | 'artifact'
  final String path;
  final String description;
  final bool writable;

  const AgentWorkspaceFile({
    required this.id,
    required this.name,
    required this.category,
    required this.path,
    this.description = '',
    this.writable = true,
  });
}

/// 复杂多步骤任务的实时计划步骤（`update_plan` 工具维护，在 UI 对话流实时显示）
class AgentPlanStep {
  final String id;
  final String title;
  final String status; // 'pending' | 'in_progress' | 'done' | 'failed' | 'skipped'
  final String? note;

  const AgentPlanStep({
    required this.id,
    required this.title,
    this.status = 'pending',
    this.note,
  });

  AgentPlanStep copyWith({
    String? title,
    String? status,
    String? note,
  }) =>
      AgentPlanStep(
        id: id,
        title: title ?? this.title,
        status: status ?? this.status,
        note: note ?? this.note,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'status': status,
        'note': ?note,
      };

  factory AgentPlanStep.fromJson(Map<String, dynamic> json) => AgentPlanStep(
        id: json['id']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        status: json['status']?.toString() ?? 'pending',
        note: json['note']?.toString(),
      );
}

/// 持久化定时 / 一次性自动化任务（Cron Engine，可由用户或 `schedule_agent_task` 工具创建与调度）
class AgentScheduledTask {
  final String id;
  final String name;
  final String prompt;
  final int intervalMinutes; // 周期分钟数（oneShot=true 时作为延迟触发分钟数）
  final bool oneShot;
  final bool allowWrite;
  final bool enabled;
  final int createdAtMs;
  final int nextRunAtMs;
  final int? lastRunAtMs;
  final int runCount;
  final String? lastResultSummary;

  const AgentScheduledTask({
    required this.id,
    required this.name,
    required this.prompt,
    this.intervalMinutes = 60,
    this.oneShot = false,
    this.allowWrite = false,
    this.enabled = true,
    required this.createdAtMs,
    required this.nextRunAtMs,
    this.lastRunAtMs,
    this.runCount = 0,
    this.lastResultSummary,
  });

  AgentScheduledTask copyWith({
    String? name,
    String? prompt,
    int? intervalMinutes,
    bool? oneShot,
    bool? allowWrite,
    bool? enabled,
    int? nextRunAtMs,
    int? lastRunAtMs,
    int? runCount,
    String? lastResultSummary,
  }) =>
      AgentScheduledTask(
        id: id,
        name: name ?? this.name,
        prompt: prompt ?? this.prompt,
        intervalMinutes:
            (intervalMinutes ?? this.intervalMinutes).clamp(1, 10080),
        oneShot: oneShot ?? this.oneShot,
        allowWrite: allowWrite ?? this.allowWrite,
        enabled: enabled ?? this.enabled,
        createdAtMs: createdAtMs,
        nextRunAtMs: nextRunAtMs ?? this.nextRunAtMs,
        lastRunAtMs: lastRunAtMs ?? this.lastRunAtMs,
        runCount: runCount ?? this.runCount,
        lastResultSummary: lastResultSummary ?? this.lastResultSummary,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'prompt': prompt,
        'intervalMinutes': intervalMinutes,
        'oneShot': oneShot,
        'allowWrite': allowWrite,
        'enabled': enabled,
        'createdAtMs': createdAtMs,
        'nextRunAtMs': nextRunAtMs,
        'lastRunAtMs': ?lastRunAtMs,
        'runCount': runCount,
        'lastResultSummary': ?lastResultSummary,
      };

  factory AgentScheduledTask.fromJson(Map<String, dynamic> json) =>
      AgentScheduledTask(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? '定时自动化任务',
        prompt: json['prompt']?.toString() ?? '',
        intervalMinutes:
            ((json['intervalMinutes'] as num?)?.toInt() ?? 60).clamp(1, 10080),
        oneShot: json['oneShot'] as bool? ?? false,
        allowWrite: json['allowWrite'] as bool? ?? false,
        enabled: json['enabled'] as bool? ?? true,
        createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
        nextRunAtMs: (json['nextRunAtMs'] as num?)?.toInt() ?? 0,
        lastRunAtMs: (json['lastRunAtMs'] as num?)?.toInt(),
        runCount: (json['runCount'] as num?)?.toInt() ?? 0,
        lastResultSummary: json['lastResultSummary']?.toString(),
      );
}
