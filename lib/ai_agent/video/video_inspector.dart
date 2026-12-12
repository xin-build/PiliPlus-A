import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:PiliPlus/ai_agent/models/agent_models.dart';
import 'package:PiliPlus/ai_agent/proxy/agent_proxy_service.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

class VideoInspectionOutcome {
  final String summaryJson;
  final List<AgentMessagePart> frames;
  final String? localVideoPath;
  final bool usedFfmpeg;

  const VideoInspectionOutcome({
    required this.summaryJson,
    this.frames = const [],
    this.localVideoPath,
    this.usedFfmpeg = false,
  });
}

/// 自适应“看视频”多模态采样与情报融合引擎
///
/// 能力：
/// 1. B 站元信息零成本预融合（标题/简介/分区/AI 总结/字幕与官方雪碧图）
/// 2. 桌面端 `ffmpeg` 直连 HTTP Range / 本地文件粗看抽帧
/// 3. 模型驱动的高密度局部细看 (`inspect_video_frames`: 自定义 start_sec/end_sec/fps/max_frames/focus_crop)
/// 4. 缓存严格落入项目 `.cache/agent_video/`（不污染 C 盘），定期清理过期帧
class VideoInspectorService {
  static bool? _ffmpegCached;
  static String? _ffmpegExe;

  static Directory cacheRootDir() {
    if (Platform.isWindows && Directory(r'F:\piliplus\.cache').existsSync()) {
      final d = Directory(r'F:\piliplus\.cache\agent_video');
      if (!d.existsSync()) d.createSync(recursive: true);
      return d;
    }
    final d = Directory(p.join(Directory.systemTemp.path, 'piliplus_agent_video'));
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  static void cleanupExpiredCache({Duration maxAge = const Duration(minutes: 45)}) {
    try {
      final root = cacheRootDir();
      final cutoff = DateTime.now().subtract(maxAge);
      for (final entity in root.listSync()) {
        final stat = entity.statSync();
        if (stat.modified.isBefore(cutoff)) {
          entity.deleteSync(recursive: true);
        }
      }
    } catch (_) {}
  }

  static Future<({bool available, String executable})> checkFfmpeg() async {
    if (_ffmpegCached != null) {
      return (available: _ffmpegCached!, executable: _ffmpegExe ?? 'ffmpeg');
    }
    if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      _ffmpegCached = false;
      return const (available: false, executable: 'ffmpeg');
    }
    final candidates = <String>[
      'ffmpeg',
      if (Platform.isWindows) ...[
        r'F:\piliplus\.cache\ffmpeg\bin\ffmpeg.exe',
        r'F:\ffmpeg\bin\ffmpeg.exe',
        r'C:\ffmpeg\bin\ffmpeg.exe',
      ],
    ];
    for (final cmd in candidates) {
      try {
        final res = await Process.run(
          cmd,
          const ['-version'],
          runInShell: Platform.isWindows && cmd == 'ffmpeg',
        ).timeout(const Duration(seconds: 4));
        if (res.exitCode == 0) {
          _ffmpegCached = true;
          _ffmpegExe = cmd;
          return (available: true, executable: cmd);
        }
      } catch (_) {}
    }
    _ffmpegCached = false;
    return const (available: false, executable: 'ffmpeg');
  }

  /// 一阶全局看视频：融合文本情报 + 官方雪碧图/封面 + 粗粒度关键帧采样
  Future<VideoInspectionOutcome> inspectOverview({
    required String videoRef,
    int coarseFrames = 8,
    bool includeImages = true,
    bool downloadSampleClipIfNoFfmpeg = false,
  }) async {
    cleanupExpiredCache();
    final trimmed = videoRef.trim();
    final localFile = File(trimmed);
    final ffmpeg = await checkFfmpeg();

    if (localFile.existsSync()) {
      final durationSec = await _probeDurationSec(
        trimmed,
        ffmpegExe: ffmpeg.available ? ffmpeg.executable : null,
      );
      final frames = (includeImages && ffmpeg.available)
          ? await _extractFramesWithFfmpeg(
              ffmpegExe: ffmpeg.executable,
              inputSource: trimmed,
              isNetwork: false,
              durationSec: durationSec ?? 60.0,
              startSec: 0,
              endSec: durationSec ?? 60.0,
              targetCount: coarseFrames.clamp(2, 16),
              scaleWidth: 960,
            )
          : const <AgentMessagePart>[];
      return VideoInspectionOutcome(
        summaryJson: jsonEncode({
          'source_type': 'local_file',
          'file_path': localFile.path,
          'size_bytes': localFile.lengthSync(),
          'duration_sec': durationSec,
          'ffmpeg_available': ffmpeg.available,
          'extracted_frames_count': frames.length,
          'hint': frames.isNotEmpty
              ? '已提取全局粗看关键帧。如发现细节/文字/快切镜头不够清晰，请调用 inspect_video_frames 指定 start_sec/end_sec 并提高 fps 细看。'
              : '未检测到可用 ffmpeg 或当前跳过图像抽取。',
        }),
        frames: frames,
        localVideoPath: localFile.path,
        usedFfmpeg: frames.isNotEmpty,
      );
    }

    // 解析 B 站 BV/AV/URL
    final resolved = _parseBiliRef(trimmed);
    if (resolved.bvid == null && resolved.aid == null) {
      return VideoInspectionOutcome(
        summaryJson: jsonEncode({
          'error': '无法识别视频引用，请提供有效的 B 站 BV/AV 号、视频链接或本地文件路径',
          'input': videoRef,
        }),
      );
    }

    final bvid = resolved.bvid ?? IdUtils.av2bv(resolved.aid!);
    final introRes = await VideoHttp.videoIntro(bvid: bvid);
    if (introRes case Error(:final errMsg)) {
      return VideoInspectionOutcome(
        summaryJson: jsonEncode({'error': '获取视频信息失败: $errMsg', 'bvid': bvid}),
      );
    }

    final intro = (introRes as Success).response;
    final aid = intro.aid ?? resolved.aid ?? IdUtils.bv2av(bvid);
    final cid = intro.pages?.firstOrNull?.cid ?? 0;
    final durationSec = (intro.duration ?? 60).toDouble();

    // 并行拉取 AI 总结与官方雪碧图预览
    String? aiSummaryText;
    List<String> videoShotImages = const [];
    int pvPointCount = 0;

    final futures = <Future<void>>[
      () async {
        try {
          final aiRes = await VideoHttp.aiConclusion(
            bvid: bvid,
            cid: cid,
            upMid: intro.owner?.mid,
          );
          if (aiRes case Success(:final response)) {
            final resData = response.modelResult;
            if (resData != null) {
              final sb = StringBuffer();
              if (resData.summary?.isNotEmpty == true) {
                sb.writeln(resData.summary);
              }
              for (final outline in (resData.outline ?? const [])) {
                sb.writeln('• ${outline.title ?? ''}');
                for (final part in (outline.partOutline ?? const [])) {
                  sb.writeln(
                    '  [${_fmtSec((part.timestamp ?? 0).toDouble())}] ${part.content ?? ''}',
                  );
                }
              }
              aiSummaryText = sb.toString().trim();
            }
          }
        } catch (_) {}
      }(),
      () async {
        try {
          final shot = await VideoHttp.videoshot(bvid: bvid, cid: cid);
          if (shot case Success(:final response)) {
            if (response.image.isNotEmpty) {
              videoShotImages = response.image
                  .whereType<String>()
                  .map((e) => e.startsWith('//') ? 'https:$e' : e)
                  .toList();
            }
            pvPointCount = response.index.length;
          }
        } catch (_) {}
      }(),
    ];
    await Future.wait(futures);

    List<AgentMessagePart> frames = const [];
    bool usedFfmpeg = false;
    String? streamNote;

    if (includeImages) {
      if (ffmpeg.available && cid > 0) {
        final streamUrl = await _resolvePlayableVideoStream(
          aid: aid,
          bvid: bvid,
          cid: cid,
        );
        if (streamUrl != null) {
          frames = await _extractFramesWithFfmpeg(
            ffmpegExe: ffmpeg.executable,
            inputSource: streamUrl,
            isNetwork: true,
            durationSec: durationSec,
            startSec: 0,
            endSec: durationSec,
            targetCount: coarseFrames.clamp(2, 16),
            scaleWidth: 960,
          );
          usedFfmpeg = frames.isNotEmpty;
          streamNote = usedFfmpeg
              ? 'ffmpeg 直连视频流粗采样成功 (${frames.length} 张带时间戳关键帧)'
              : 'ffmpeg 拉流超时或编码受限，已自动回退雪碧图/封面';
        }
      }

      if (frames.isEmpty && videoShotImages.isNotEmpty) {
        frames = await _fetchFallbackImages(
          videoShotImages.take(4).toList(),
          captionPrefix: 'B站官方视频预览雪碧图（按时间顺序网格拼图）',
        );
        streamNote ??= '已拉取 B 站官方 VideoShot 预览雪碧图 (${frames.length} 组)';
      }

      if (frames.isEmpty && (intro.pic?.isNotEmpty ?? false)) {
        frames = await _fetchFallbackImages(
          [intro.pic!],
          captionPrefix: '视频封面',
        );
      }
    }

    return VideoInspectionOutcome(
      summaryJson: jsonEncode({
        'source_type': 'bilibili',
        'aid': aid,
        'bvid': bvid,
        'cid': cid,
        'title': intro.title,
        'tname': intro.tname,
        'tid': intro.tid,
        'owner': {
          'mid': intro.owner?.mid,
          'name': intro.owner?.name,
        },
        'duration_sec': durationSec,
        'desc': intro.desc,
        'stat': {
          'view': intro.stat?.view,
          'like': intro.stat?.like,
          'danmaku': intro.stat?.danmaku,
          'reply': intro.stat?.reply,
          'favorite': intro.stat?.favorite,
          'coin': intro.stat?.coin,
        },
        if (aiSummaryText != null && aiSummaryText!.isNotEmpty)
          'official_ai_conclusion': aiSummaryText,
        'videoshot_grid_count': videoShotImages.length,
        'videoshot_keyframe_index_count': pvPointCount,
        'ffmpeg_available': ffmpeg.available,
        'sampling_mode': streamNote ?? 'metadata_only',
        'extracted_frames_count': frames.length,
        'zoom_hint':
            '若需要更仔细看某段动作、屏幕文字或闪现细节，请立即调用 inspect_video_frames(video_ref: "$bvid", start_sec: ..., end_sec: ..., fps: 2.0~4.0, max_frames: 12, focus_crop: "center|bottom|top|full") 提高采样率细看！',
      }),
      frames: frames,
      usedFfmpeg: usedFfmpeg,
    );
  }

  /// 二阶/三阶特写细看 (`inspect_video_frames`)：按模型指定时间窗与高 FPS 密集抽帧
  Future<VideoInspectionOutcome> inspectFramesRange({
    required String videoRef,
    required double startSec,
    required double endSec,
    double fps = 2.0,
    int maxFrames = 12,
    int scaleWidth = 1280,
    String focusCrop = 'full',
  }) async {
    cleanupExpiredCache();
    final ffmpeg = await checkFfmpeg();
    if (!ffmpeg.available) {
      return VideoInspectionOutcome(
        summaryJson: jsonEncode({
          'error': '当前运行环境未找到可用 ffmpeg，无法执行高密度局部抽帧（已可使用官方雪碧图与 AI 总结）',
          'video_ref': videoRef,
        }),
      );
    }

    final safeStart = max(0.0, startSec);
    final safeEnd = max(safeStart + 0.5, min(safeStart + 90.0, endSec));
    final safeFps = fps.clamp(0.25, 6.0);
    final safeMaxFrames = maxFrames.clamp(1, 24);
    final safeWidth = scaleWidth.clamp(480, 1920);

    String? inputSource;
    bool isNetwork = false;
    final trimmed = videoRef.trim();
    if (File(trimmed).existsSync()) {
      inputSource = trimmed;
    } else {
      final parsed = _parseBiliRef(trimmed);
      if (parsed.bvid != null || parsed.aid != null) {
        final bvid = parsed.bvid ?? IdUtils.av2bv(parsed.aid!);
        final introRes = await VideoHttp.videoIntro(bvid: bvid);
        if (introRes case Success(:final response)) {
          final aid = response.aid ?? parsed.aid ?? IdUtils.bv2av(bvid);
          final cid = response.pages?.firstOrNull?.cid ?? 0;
          if (cid > 0) {
            inputSource = await _resolvePlayableVideoStream(
              aid: aid,
              bvid: bvid,
              cid: cid,
            );
            isNetwork = inputSource != null;
          }
        }
      }
    }

    if (inputSource == null) {
      return VideoInspectionOutcome(
        summaryJson: jsonEncode({
          'error': '未能解析出可供高密度采样的视频流或本地文件',
          'video_ref': videoRef,
        }),
      );
    }

    final frames = await _extractFramesWithFfmpeg(
      ffmpegExe: ffmpeg.executable,
      inputSource: inputSource,
      isNetwork: isNetwork,
      durationSec: safeEnd,
      startSec: safeStart,
      endSec: safeEnd,
      explicitFps: safeFps,
      targetCount: safeMaxFrames,
      scaleWidth: safeWidth,
      focusCrop: focusCrop,
    );

    return VideoInspectionOutcome(
      summaryJson: jsonEncode({
        'video_ref': videoRef,
        'window': {'start_sec': safeStart, 'end_sec': safeEnd},
        'requested_fps': safeFps,
        'focus_crop': focusCrop,
        'scale_width': safeWidth,
        'extracted_frames_count': frames.length,
        'timestamps_sec': frames
            .map((e) => e.startSec)
            .whereType<double>()
            .toList(),
      }),
      frames: frames,
      usedFfmpeg: true,
    );
  }

  static Future<String?> _resolvePlayableVideoStream({
    required int aid,
    required String bvid,
    required int cid,
  }) async {
    try {
      // 优先请求 720P(64) / 1080P(80) 以兼顾清字与极速抽取速度
      final qn = min(80, max(64, Pref.defaultVideoQa));
      final urlRes = await VideoHttp.videoUrl(
        avid: aid,
        bvid: bvid,
        cid: cid,
        qn: qn,
        tryLook: true,
        videoType: VideoType.ugc,
      );
      if (urlRes case Success(:final response)) {
        final dash = response.dash;
        if (dash?.video?.isNotEmpty == true) {
          final (_, _, _, vi) = VideoUtils.findTargetVideo(
            dash!.video!,
            qn,
            response.acceptQuality,
            response.supportFormats ?? const [],
            Pref.preferCodecs,
          );
          return VideoUtils.getCdnUrl(
            vi.playUrls,
            defaultCDNService: Pref.defaultCDNService,
          );
        }
        if (response.durl?.isNotEmpty == true) {
          final d = response.durl!.first;
          final urls = <String>[
            if (d.url?.isNotEmpty == true) d.url!,
            ...?d.backupUrl,
          ];
          if (urls.isNotEmpty) {
            return VideoUtils.getCdnUrl(
              urls,
              defaultCDNService: Pref.defaultCDNService,
            );
          }
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<double?> _probeDurationSec(
    String path, {
    String? ffmpegExe,
  }) async {
    if (ffmpegExe == null) return null;
    try {
      final ffprobe = ffmpegExe.toLowerCase().endsWith('ffmpeg.exe')
          ? '${ffmpegExe.substring(0, ffmpegExe.length - 10)}ffprobe.exe'
          : 'ffprobe';
      final res = await Process.run(
        ffprobe,
        [
          '-v',
          'error',
          '-show_entries',
          'format=duration',
          '-of',
          'default=noprint_wrappers=1:nokey=1',
          path,
        ],
        runInShell: Platform.isWindows && ffprobe == 'ffprobe',
      ).timeout(const Duration(seconds: 6));
      if (res.exitCode == 0) {
        return double.tryParse(res.stdout.toString().trim());
      }
    } catch (_) {}
    return null;
  }

  static Future<List<AgentMessagePart>> _extractFramesWithFfmpeg({
    required String ffmpegExe,
    required String inputSource,
    required bool isNetwork,
    required double durationSec,
    required double startSec,
    required double endSec,
    double? explicitFps,
    required int targetCount,
    required int scaleWidth,
    String focusCrop = 'full',
  }) async {
    final safeDuration = max(1.0, endSec - startSec);
    final timestamps = computeFrameTimestamps(
      startSec: startSec,
      endSec: startSec + safeDuration,
      fps: explicitFps,
      maxFrames: targetCount,
      totalDurationSec: durationSec,
    );
    if (timestamps.isEmpty) return const [];

    final jobDir = Directory(
      p.join(
        cacheRootDir().path,
        'job_${DateTime.now().microsecondsSinceEpoch}',
      ),
    )..createSync(recursive: true);

    final vfParts = <String>[];
    final cropExpr = switch (focusCrop.toLowerCase()) {
      'center' => 'crop=iw*0.65:ih*0.65:iw*0.175:ih*0.175',
      'bottom' => 'crop=iw*0.85:ih*0.40:iw*0.075:ih*0.60',
      'top' => 'crop=iw*0.85:ih*0.40:iw*0.075:0',
      'left' => 'crop=iw*0.55:ih*0.85:0:ih*0.075',
      'right' => 'crop=iw*0.55:ih*0.85:iw*0.45:ih*0.075',
      _ => null,
    };
    if (cropExpr != null) vfParts.add(cropExpr);
    vfParts.add("scale='min($scaleWidth,iw)':-2");
    final vf = vfParts.join(',');

    final headers = isNetwork
        ? 'Referer: https://www.bilibili.com/\r\nUser-Agent: ${Constants.userAgent}\r\n'
        : null;

    // 针对小范围密集窗口使用单次分段 fps 批抽（快且精准）；针对全局粗看使用快速 seek 并行抓帧
    if (explicitFps != null && timestamps.length > 2 && safeDuration <= 45) {
      final outPattern = p.join(jobDir.path, 'frame_%03d.jpg');
      final args = <String>[
        '-hide_banner',
        '-loglevel',
        'error',
        if (headers != null) ...['-headers', headers],
        '-ss',
        startSec.toStringAsFixed(2),
        '-t',
        safeDuration.toStringAsFixed(2),
        '-i',
        inputSource,
        '-vf',
        'fps=${explicitFps.toStringAsFixed(2)},$vf',
        '-frames:v',
        '$targetCount',
        '-q:v',
        '4',
        outPattern,
      ];
      try {
        await Process.run(
          ffmpegExe,
          args,
          runInShell: Platform.isWindows && ffmpegExe == 'ffmpeg',
        ).timeout(const Duration(seconds: 35));
      } catch (_) {}

      final files = jobDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.jpg'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      final out = <AgentMessagePart>[];
      for (int i = 0; i < files.length; i++) {
        final bytes = files[i].readAsBytesSync();
        final ts = startSec + i / explicitFps;
        out.add(
          AgentMessagePart.imageBase64(
            base64Data: base64Encode(bytes),
            mimeType: 'image/jpeg',
            caption: '特写帧 #${i + 1} [时间戳 ${_fmtSec(ts)} (${ts.toStringAsFixed(2)}s), crop=$focusCrop]',
            filePath: files[i].path,
          ).copyWithTime(ts),
        );
      }
      if (out.isNotEmpty) return out;
    }

    // 快速随机 Seek 单帧抽取（受限于 3 并发以控制 IO/带宽）
    final parts = <AgentMessagePart>[];
    for (int i = 0; i < timestamps.length; i++) {
      final ts = timestamps[i];
      final outFile = p.join(jobDir.path, 'seek_${i.toString().padLeft(3, '0')}.jpg');
      final args = <String>[
        '-hide_banner',
        '-loglevel',
        'error',
        if (headers != null) ...['-headers', headers],
        '-ss',
        ts.toStringAsFixed(2),
        '-i',
        inputSource,
        '-frames:v',
        '1',
        '-vf',
        vf,
        '-q:v',
        '5',
        outFile,
      ];
      try {
        await Process.run(
          ffmpegExe,
          args,
          runInShell: Platform.isWindows && ffmpegExe == 'ffmpeg',
        ).timeout(const Duration(seconds: 15));
        final f = File(outFile);
        if (f.existsSync() && f.lengthSync() > 0) {
          parts.add(
            AgentMessagePart.imageBase64(
              base64Data: base64Encode(f.readAsBytesSync()),
              mimeType: 'image/jpeg',
              caption: '视频帧 #${parts.length + 1} [时间戳 ${_fmtSec(ts)} (${ts.toStringAsFixed(2)}s)]',
              filePath: outFile,
            ).copyWithTime(ts),
          );
        }
      } catch (_) {}
    }
    return parts;
  }

  /// 纯算法抽帧时间点计算器（便于单测与精准步长控制）
  static List<double> computeFrameTimestamps({
    required double startSec,
    required double endSec,
    double? fps,
    required int maxFrames,
    double? totalDurationSec,
  }) {
    final safeMax = maxFrames.clamp(1, 32);
    final lo = max(0.0, startSec);
    var hi = max(lo + 0.5, endSec);
    if (totalDurationSec != null && totalDurationSec > 1.0) {
      hi = min(hi, totalDurationSec - 0.2);
      if (hi <= lo) hi = min(totalDurationSec, lo + 0.5);
    }

    if (fps != null && fps > 0) {
      final step = 1.0 / fps;
      final out = <double>[];
      double t = lo;
      while (t <= hi + 0.001 && out.length < safeMax) {
        out.add(double.parse(t.toStringAsFixed(2)));
        t += step;
      }
      return out;
    }

    if (safeMax == 1) {
      return [double.parse(((lo + hi) / 2).toStringAsFixed(2))];
    }
    final step = (hi - lo) / safeMax;
    return List<double>.generate(
      safeMax,
      (i) => double.parse((lo + step * (i + 0.5)).toStringAsFixed(2)),
    );
  }

  static Future<List<AgentMessagePart>> _fetchFallbackImages(
    List<String> urls, {
    required String captionPrefix,
  }) async {
    final dio = AgentProxyService.instance.createProxiedDio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 12),
        responseType: ResponseType.bytes,
        headers: {'referer': 'https://www.bilibili.com/'},
      ),
    );
    final out = <AgentMessagePart>[];
    try {
      for (int i = 0; i < urls.length; i++) {
        var u = urls[i].trim();
        if (u.startsWith('//')) u = 'https:$u';
        if (u.startsWith('http://')) u = 'https://${u.substring(7)}';
        try {
          final res = await dio.get<List<int>>(u);
          final bytes = res.data;
          if (bytes != null && bytes.isNotEmpty) {
            out.add(
              AgentMessagePart.imageBase64(
                base64Data: base64Encode(bytes),
                mimeType: 'image/jpeg',
                caption: '$captionPrefix #${i + 1}',
              ),
            );
          }
        } catch (_) {}
      }
    } finally {
      dio.close();
    }
    return out;
  }

  static ({String? bvid, int? aid}) _parseBiliRef(String raw) {
    final bvMatch = RegExp(r'(BV[0-9A-Za-z]{10})').firstMatch(raw);
    if (bvMatch != null) {
      final bvid = bvMatch.group(1)!;
      return (bvid: bvid, aid: IdUtils.bv2av(bvid));
    }
    final avMatch = RegExp(r'(?:av|AV)?(\d{4,})').firstMatch(raw);
    if (avMatch != null) {
      final aid = int.tryParse(avMatch.group(1)!);
      if (aid != null && aid > 0) {
        return (bvid: IdUtils.av2bv(aid), aid: aid);
      }
    }
    return const (bvid: null, aid: null);
  }

  static String _fmtSec(double sec) {
    final s = sec.floor().clamp(0, 359999);
    final m = (s ~/ 60).toString().padLeft(2, '0');
    final rem = (s % 60).toString().padLeft(2, '0');
    return '$m:$rem';
  }
}

extension _AgentPartTimingExt on AgentMessagePart {
  AgentMessagePart copyWithTime(double sec) => AgentMessagePart(
        type: type,
        text: text,
        toolCallId: toolCallId,
        toolName: toolName,
        arguments: arguments,
        mimeType: mimeType,
        base64Data: base64Data,
        filePath: filePath,
        videoBvid: videoBvid,
        startSec: sec,
        endSec: endSec,
        isError: isError,
        metadata: metadata,
      );
}
