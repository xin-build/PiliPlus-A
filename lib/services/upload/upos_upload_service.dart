import 'dart:async';
import 'dart:convert' show jsonDecode;
import 'dart:io' show File, Platform, RandomAccessFile;
import 'dart:math' show min;

import 'package:PiliPlus/ai_agent/proxy/agent_proxy_service.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/app_sign.dart';
import 'package:dio/dio.dart';

enum UposUploadPhase { preupload, init, uploadingChunks, merging, completed }

class UposUploadProgress {
  final UposUploadPhase phase;
  final int uploadedBytes;
  final int totalBytes;
  final int currentChunk;
  final int totalChunks;
  final double speedBytesPerSec;

  const UposUploadProgress({
    required this.phase,
    required this.uploadedBytes,
    required this.totalBytes,
    required this.currentChunk,
    required this.totalChunks,
    this.speedBytesPerSec = 0,
  });

  double get fraction => totalBytes > 0 ? uploadedBytes / totalBytes : 0;
}

class UposPreuploadInfo {
  final String uposUri;
  final String bizId;
  final String auth;
  final int chunkSize;
  final int chunkRetry;
  final int chunkRetryDelaySec;
  final int timeoutSec;
  final List<String> endpoints;

  const UposPreuploadInfo({
    required this.uposUri,
    required this.bizId,
    required this.auth,
    required this.chunkSize,
    required this.chunkRetry,
    required this.chunkRetryDelaySec,
    required this.timeoutSec,
    required this.endpoints,
  });

  factory UposPreuploadInfo.fromJson(Map<String, dynamic> json) {
    final endpoints = <String>[];
    final primary = json['endpoint']?.toString();
    if (primary != null && primary.isNotEmpty) {
      endpoints.add(primary);
    }
    final extras = json['endpoints'];
    if (extras is List) {
      for (final e in extras) {
        final s = e?.toString() ?? '';
        if (s.isNotEmpty && !endpoints.contains(s)) {
          endpoints.add(s);
        }
      }
    }
    return UposPreuploadInfo(
      uposUri: json['upos_uri']?.toString() ?? '',
      bizId: json['biz_id']?.toString() ?? '',
      auth: json['auth']?.toString() ?? '',
      chunkSize:
          int.tryParse(json['chunk_size']?.toString() ?? '') ?? (4 * 1024 * 1024),
      chunkRetry: int.tryParse(json['chunk_retry']?.toString() ?? '') ?? 10,
      chunkRetryDelaySec:
          int.tryParse(json['chunk_retry_delay']?.toString() ?? '') ?? 1,
      timeoutSec: int.tryParse(json['timeout']?.toString() ?? '') ?? 600,
      endpoints: endpoints,
    );
  }
}

class UposUploadResult {
  final String filename;
  final String uposUri;
  final String uploadId;
  final String bizId;

  const UposUploadResult({
    required this.filename,
    required this.uposUri,
    required this.uploadId,
    required this.bizId,
  });
}

/// B 站官方 4 步 UPOS 视频分片上传引擎（对应 APK `vb2/g -> vb2/e -> vb2/i -> vb2/f`）
class UposUploadService {
  UposUploadService({Dio? uposDio})
      : _uposDio = uposDio ??
            AgentProxyService.attachDynamicProxyAdapter(
              Dio(
                BaseOptions(
                  connectTimeout: const Duration(seconds: 30),
                  sendTimeout: const Duration(seconds: 120),
                  receiveTimeout: const Duration(seconds: 120),
                ),
              ),
              respectSystemProxy: true,
            );

  final Dio _uposDio;

  /// 将 `//upos-sz-...` + `upos://bucket/key.mp4` 规范化为 HTTPS URL（对齐 APK `UploadUtils.uploadUrl`）
  static String buildUploadUrl(String endpoint, String uposUri) {
    final cleanEndpoint = endpoint.startsWith('//')
        ? endpoint.substring(2)
        : endpoint.replaceFirst(RegExp(r'^https?://'), '');
    final cleanPath =
        uposUri.replaceFirst('upos://', '').replaceFirst(RegExp(r'^/+'), '');
    return 'https://$cleanEndpoint/$cleanPath';
  }

  /// 从 `upos_uri` / `key` 提取用于 `/x/vu/app/add` 的 `filename`（对齐 `UploadUtils.getFileNameFromUrl`）
  static String extractArchiveFilename(String uriOrKey) {
    if (uriOrKey.isEmpty) return '';
    final normalized = uriOrKey.replaceAll('\\', '/');
    final slashIdx = normalized.lastIndexOf('/');
    final dotIdx = normalized.lastIndexOf('.');
    if (slashIdx >= 0 && dotIdx > slashIdx) {
      return normalized.substring(slashIdx + 1, dotIdx);
    }
    if (slashIdx >= 0) {
      return normalized.substring(slashIdx + 1);
    }
    return dotIdx > 0 ? normalized.substring(0, dotIdx) : normalized;
  }

  Future<UposPreuploadInfo> preupload(
    File file, {
    String profile = 'ugcupos/bup',
  }) async {
    final fileSize = await file.length();
    final fileName = file.uri.pathSegments.isNotEmpty
        ? file.uri.pathSegments.last
        : 'video.mp4';
    final account = Accounts.main;
    final params = <String, dynamic>{
      'r': 'upos',
      'profile': profile,
      'build': 8090300,
      'mobi_app': 'android',
      'name': fileName,
      'path': file.path,
      'size': fileSize.toString(),
      'os_version': Platform.operatingSystemVersion,
      'device': 'PiliPlus|${Platform.operatingSystem}',
      'version': '8.9.0',
      if (account.isLogin && (account.accessKey?.isNotEmpty ?? false))
        'access_key': account.accessKey!,
      if (account.isLogin && account.mid > 0) 'mid': account.mid.toString(),
    };
    AppSign.appSign(params);

    final res = await Request().get(
      '${HttpString.memberBaseUrl}/preupload',
      queryParameters: params,
      options: Options(headers: {'user-agent': Constants.userAgentApp}),
    );
    final raw = res.data is String ? jsonDecode(res.data as String) : res.data;
    if (raw is! Map) {
      throw StateError('PreUpload 响应格式异常: $raw');
    }
    final map = raw.cast<String, dynamic>();
    if ((map['upos_uri']?.toString() ?? '').isEmpty ||
        (map['auth']?.toString() ?? '').isEmpty) {
      throw StateError(
        'PreUpload 失败(${map['code']}): ${map['message'] ?? map}',
      );
    }
    return UposPreuploadInfo.fromJson(map);
  }

  Future<UposUploadResult> uploadVideoFile(
    File file, {
    String profile = 'ugcupos/bup',
    CancelToken? cancelToken,
    void Function(UposUploadProgress progress)? onProgress,
  }) async {
    if (!await file.exists()) {
      throw ArgumentError('文件不存在: ${file.path}');
    }
    final totalBytes = await file.length();
    if (totalBytes <= 0) {
      throw ArgumentError('视频文件为空: ${file.path}');
    }

    onProgress?.call(
      UposUploadProgress(
        phase: UposUploadPhase.preupload,
        uploadedBytes: 0,
        totalBytes: totalBytes,
        currentChunk: 0,
        totalChunks: 1,
      ),
    );
    final info = await preupload(file, profile: profile);
    if (info.endpoints.isEmpty) {
      throw StateError('未返回可用的 UPOS 上传节点');
    }

    final uploadUrls =
        info.endpoints.map((ep) => buildUploadUrl(ep, info.uposUri)).toList();
    final authHeaders = {'X-Upos-Auth': info.auth};

    // Step 2: Init multipart upload (?uploads&output=json)
    final chunkSize = info.chunkSize > 0 ? info.chunkSize : (4 * 1024 * 1024);
    final totalChunks = (totalBytes + chunkSize - 1) ~/ chunkSize;

    onProgress?.call(
      UposUploadProgress(
        phase: UposUploadPhase.init,
        uploadedBytes: 0,
        totalBytes: totalBytes,
        currentChunk: 0,
        totalChunks: totalChunks,
      ),
    );

    final initRes = await _uposDio.post(
      uploadUrls.first,
      queryParameters: {'uploads': '', 'output': 'json'},
      options: Options(headers: authHeaders),
      cancelToken: cancelToken,
    );
    final initMap =
        (initRes.data is String ? jsonDecode(initRes.data as String) : initRes.data)
            as Map;
    final uploadId = initMap['upload_id']?.toString() ?? '';
    final key = initMap['key']?.toString() ?? '';
    if (uploadId.isEmpty) {
      throw StateError('UPOS 初始化上传失败: $initMap');
    }

    // Step 3: Put Chunks with retry + endpoint rotation
    final RandomAccessFile raf = await file.open();
    var uploadedBase = 0;
    final startWatch = Stopwatch()..start();
    try {
      for (var chunkIdx = 0; chunkIdx < totalChunks; chunkIdx++) {
        if (cancelToken?.isCancelled ?? false) {
          throw DioException.requestCancelled(
            requestOptions: RequestOptions(path: uploadUrls.first),
            reason: '用户取消上传',
          );
        }
        final offset = chunkIdx * chunkSize;
        final length = min(chunkSize, totalBytes - offset);
        await raf.setPosition(offset);
        final chunkBytes = await raf.read(length);

        Object? lastError;
        var chunkDone = false;
        for (var attempt = 0; attempt <= info.chunkRetry; attempt++) {
          if (attempt > 0) {
            await Future<void>.delayed(
              Duration(seconds: info.chunkRetryDelaySec),
            );
          }
          final urlIndex =
              (attempt >= 2 && attempt % 2 == 0) ? (attempt ~/ 2) % uploadUrls.length : 0;
          final targetUrl = uploadUrls[urlIndex];
          try {
            await _uposDio.put(
              targetUrl,
              queryParameters: {
                'partNumber': chunkIdx + 1,
                'uploadId': uploadId,
              },
              data: Stream.fromIterable([chunkBytes]),
              options: Options(
                headers: {
                  ...authHeaders,
                  'Content-Length': chunkBytes.length,
                  'Content-Type': 'application/octet-stream',
                },
                sendTimeout: Duration(seconds: info.timeoutSec),
              ),
              cancelToken: cancelToken,
              onSendProgress: (sent, _) {
                final elapsedSec =
                    startWatch.elapsedMilliseconds / 1000.0;
                final currentUploaded = uploadedBase + sent;
                onProgress?.call(
                  UposUploadProgress(
                    phase: UposUploadPhase.uploadingChunks,
                    uploadedBytes: min(currentUploaded, totalBytes),
                    totalBytes: totalBytes,
                    currentChunk: chunkIdx + 1,
                    totalChunks: totalChunks,
                    speedBytesPerSec:
                        elapsedSec > 0 ? currentUploaded / elapsedSec : 0,
                  ),
                );
              },
            );
            chunkDone = true;
            break;
          } catch (e) {
            if (cancelToken?.isCancelled ?? false) rethrow;
            lastError = e;
          }
        }

        if (!chunkDone) {
          throw StateError(
            '分片 ${chunkIdx + 1}/$totalChunks 上传失败: $lastError',
          );
        }
        uploadedBase += length;
      }
    } finally {
      await raf.close();
    }

    // Step 4: Merge chunks
    onProgress?.call(
      UposUploadProgress(
        phase: UposUploadPhase.merging,
        uploadedBytes: totalBytes,
        totalBytes: totalBytes,
        currentChunk: totalChunks,
        totalChunks: totalChunks,
      ),
    );
    await _uposDio.post(
      uploadUrls.first,
      queryParameters: {
        'uploadId': uploadId,
        'profile': profile,
        'from': '1',
        'biz_id': info.bizId,
        'output': 'json',
      },
      options: Options(headers: authHeaders),
      cancelToken: cancelToken,
    );

    final filename = extractArchiveFilename(
      key.isNotEmpty ? key : info.uposUri,
    );
    onProgress?.call(
      UposUploadProgress(
        phase: UposUploadPhase.completed,
        uploadedBytes: totalBytes,
        totalBytes: totalBytes,
        currentChunk: totalChunks,
        totalChunks: totalChunks,
      ),
    );
    return UposUploadResult(
      filename: filename,
      uposUri: info.uposUri,
      uploadId: uploadId,
      bizId: info.bizId,
    );
  }
}
