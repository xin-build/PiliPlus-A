import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:hive_ce/hive.dart';
import 'package:path/path.dart' as p;

/// 内置 + 用户自定义 SKILL.md 渐进加载注册表
class SkillRegistry {
  static const List<String> builtinAssetPaths = [
    'assets/agent_skills/bilibili-deep-video-analyst/SKILL.md',
    'assets/agent_skills/bilibili-creator-growth/SKILL.md',
    'assets/agent_skills/bilibili-comment-community-ops/SKILL.md',
    'assets/agent_skills/bilibili-burst-triage/SKILL.md',
    'assets/agent_skills/bilibili-autonomous-persona/SKILL.md',
  ];

  final List<AgentSkillInfo> _skills = [];

  List<AgentSkillInfo> get skills => List.unmodifiable(_skills);

  static String userSkillsRootDir() {
    try {
      return p.join(appSupportDirPath, 'agent_skills');
    } catch (_) {
      return p.join(Directory.systemTemp.path, 'piliplus_agent_skills');
    }
  }

  Future<void> reload() async {
    final loaded = <String, AgentSkillInfo>{};

    // 1. 加载内置随包打包 SKILL.md（仅依赖资产清单，不扫描整个磁盘）
    for (final assetPath in builtinAssetPaths) {
      try {
        final raw = await rootBundle.loadString(assetPath);
        final parsed = parseSkillMarkdown(
          raw,
          source: 'builtin',
          path: assetPath,
          fallbackName: p.basename(p.dirname(assetPath)),
        );
        loaded[parsed.name] = parsed;
      } catch (_) {}
    }

    // 2. 加载用户目录（同名优先覆盖内置版本，支持热修改）
    try {
      final dir = Directory(userSkillsRootDir());
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      for (final entity in dir.listSync()) {
        if (entity is Directory) {
          final skillFile = File(p.join(entity.path, 'SKILL.md'));
          if (skillFile.existsSync()) {
            final parsed = parseSkillMarkdown(
              skillFile.readAsStringSync(),
              source: 'user',
              path: skillFile.path,
              fallbackName: p.basename(entity.path),
            );
            loaded[parsed.name] = parsed;
          }
        }
      }
    } catch (_) {}

    _skills
      ..clear()
      ..addAll(loaded.values)
      ..sort((a, b) => a.name.compareTo(b.name));
  }

  AgentSkillInfo? findByName(String name) {
    final q = name.trim().toLowerCase();
    for (final s in _skills) {
      if (s.name.toLowerCase() == q) return s;
    }
    return null;
  }

  Future<AgentSkillInfo> saveUserSkill({
    required String name,
    required String description,
    required String body,
  }) async {
    final safeName = name
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\-_]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final finalName = safeName.isEmpty ? 'custom-skill' : safeName;
    final dir = Directory(p.join(userSkillsRootDir(), finalName))
      ..createSync(recursive: true);
    final file = File(p.join(dir.path, 'SKILL.md'));
    final content = '''---
name: $finalName
description: ${description.trim().replaceAll('\n', ' ')}
---

${body.trim()}
''';
    file.writeAsStringSync(content);
    await reload();
    return findByName(finalName) ??
        AgentSkillInfo(
          name: finalName,
          description: description,
          source: 'user',
          path: file.path,
          content: content,
        );
  }

  Future<bool> deleteUserSkill(String name) async {
    final safeName = name
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\-_]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    if (safeName.isEmpty) return false;
    final dir = Directory(p.join(userSkillsRootDir(), safeName));
    if (!dir.existsSync()) return false;
    try {
      dir.deleteSync(recursive: true);
      await reload();
      return true;
    } catch (_) {
      return false;
    }
  }

  static AgentSkillInfo parseSkillMarkdown(
    String raw, {
    required String source,
    required String path,
    required String fallbackName,
  }) {
    var name = fallbackName;
    var description = '自定义 Agent 技能';
    var body = raw.trim();

    final fmMatch = RegExp(
      r'^---\s*\r?\n([\s\S]*?)\r?\n---\s*\r?\n?([\s\S]*)$',
    ).firstMatch(raw.trimLeft());
    if (fmMatch != null) {
      final yaml = fmMatch.group(1) ?? '';
      body = (fmMatch.group(2) ?? '').trim();
      for (final line in const LineSplitter().convert(yaml)) {
        final idx = line.indexOf(':');
        if (idx <= 0) continue;
        final k = line.substring(0, idx).trim().toLowerCase();
        final v = line.substring(idx + 1).trim();
        if (k == 'name' && v.isNotEmpty) name = v;
        if (k == 'description' && v.isNotEmpty) description = v;
      }
    }

    return AgentSkillInfo(
      name: name,
      description: description,
      source: source,
      path: path,
      content: body,
    );
  }
}

class AgentMemoryItem {
  final String key;
  final String value;
  final List<String> tags;
  final int updatedAtMs;

  const AgentMemoryItem({
    required this.key,
    required this.value,
    this.tags = const [],
    required this.updatedAtMs,
  });

  Map<String, dynamic> toJson() => {
        'key': key,
        'value': value,
        'tags': tags,
        'updatedAtMs': updatedAtMs,
      };

  factory AgentMemoryItem.fromJson(Map<String, dynamic> json) =>
      AgentMemoryItem(
        key: json['key']?.toString() ?? '',
        value: json['value']?.toString() ?? '',
        tags: (json['tags'] as List?)?.map((e) => '$e').toList() ?? const [],
        updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
      );
}

/// 跨会话持久化长期记忆存储（记忆账号人设、好友熟人偏好、已处理上下文）
class AgentMemoryStore {
  final Box<dynamic>? _box;
  final Map<String, AgentMemoryItem> _fallbackMem = {};

  AgentMemoryStore([this._box]);

  List<AgentMemoryItem> listAll() {
    final map = _readMap();
    final items = map.values.toList()
      ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    return items;
  }

  AgentMemoryItem? read(String key) => _readMap()[key.trim()];

  void write({
    required String key,
    required String value,
    List<String> tags = const [],
  }) {
    final k = key.trim();
    if (k.isEmpty) return;
    final map = _readMap();
    map[k] = AgentMemoryItem(
      key: k,
      value: value.trim(),
      tags: tags,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _saveMap(map);
  }

  bool delete(String key) {
    final map = _readMap();
    final removed = map.remove(key.trim()) != null;
    if (removed) _saveMap(map);
    return removed;
  }

  List<AgentMemoryItem> search(String query, {int limit = 12}) {
    final q = query.trim().toLowerCase();
    final all = listAll();
    if (q.isEmpty) return all.take(limit).toList();
    return all
        .where(
          (e) =>
              e.key.toLowerCase().contains(q) ||
              e.value.toLowerCase().contains(q) ||
              e.tags.any((t) => t.toLowerCase().contains(q)),
        )
        .take(limit)
        .toList();
  }

  Map<String, AgentMemoryItem> _readMap() {
    if (_box == null) return _fallbackMem;
    final raw = _box.get('agent_long_term_memories');
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return decoded.map(
            (k, v) => MapEntry(
              '$k',
              AgentMemoryItem.fromJson((v as Map).cast<String, dynamic>()),
            ),
          );
        }
      } catch (_) {}
    }
    return {};
  }

  void _saveMap(Map<String, AgentMemoryItem> map) {
    if (_box == null) {
      if (!identical(map, _fallbackMem)) {
        _fallbackMem
          ..clear()
          ..addAll(map);
      }
      return;
    }
    _box.put(
      'agent_long_term_memories',
      jsonEncode(map.map((k, v) => MapEntry(k, v.toJson()))),
    );
  }
}
