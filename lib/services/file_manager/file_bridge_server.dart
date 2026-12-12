import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:mime/mime.dart';
import 'package:path/path.dart' as p;

class FileBridgeRoot {
  final String id;
  final String label;
  final String path;

  const FileBridgeRoot({
    required this.id,
    required this.label,
    required this.path,
  });
}

/// 跨平台外部访问桥接服务（HTTP 浏览器 + RFC-4918 WebDAV，供 Windows 资源管理器 / 外部 App / 局域网设备直接读写应用文件）
class FileBridgeServer {
  HttpServer? _server;
  List<FileBridgeRoot> _roots = const [];
  bool _allowLan = false;
  bool _readOnly = false;
  String? _authToken;
  List<String> _lanIps = const [];

  final ValueNotifier<bool> runningNotifier = ValueNotifier<bool>(false);

  bool get isRunning => _server != null;
  int get port => _server?.port ?? 0;
  bool get allowLan => _allowLan;
  bool get readOnly => _readOnly;
  String? get authToken => _authToken;

  List<String> get lanHttpUrls {
    if (_server == null) return const [];
    final tokenQ = _authToken != null ? '?token=$_authToken' : '';
    return _lanIps.map((ip) => 'http://$ip:${_server!.port}/$tokenQ').toList();
  }

  List<String> get lanWebDavUrls {
    if (_server == null) return const [];
    return _lanIps.map((ip) => 'http://$ip:${_server!.port}/dav/').toList();
  }

  String get httpUrl {
    if (_server == null) return '';
    final host = _server!.address.address == '0.0.0.0'
        ? '127.0.0.1'
        : _server!.address.address;
    final tokenQ = _authToken != null ? '?token=$_authToken' : '';
    return 'http://$host:${_server!.port}/$tokenQ';
  }

  String get webDavUrl {
    if (_server == null) return '';
    final host = _server!.address.address == '0.0.0.0'
        ? '127.0.0.1'
        : _server!.address.address;
    return 'http://$host:${_server!.port}/dav/';
  }

  Future<String> start({
    required List<FileBridgeRoot> roots,
    int port = 0,
    bool allowLan = false,
    bool readOnly = false,
    bool requireToken = false,
  }) async {
    await stop();
    _roots = List.unmodifiable(roots);
    _allowLan = allowLan;
    _readOnly = readOnly;
    _authToken = requireToken
        ? md5
            .convert(
              utf8.encode('${DateTime.now().microsecondsSinceEpoch}-$pid'),
            )
            .toString()
            .substring(0, 12)
        : null;
    if (allowLan) {
      try {
        final ifaces = await NetworkInterface.list(
          type: InternetAddressType.IPv4,
        );
        _lanIps = ifaces
            .expand((e) => e.addresses)
            .map((a) => a.address)
            .where((a) => !a.startsWith('127.'))
            .toSet()
            .toList();
      } catch (_) {
        _lanIps = const [];
      }
    } else {
      _lanIps = const [];
    }
    final bindAddr = allowLan
        ? InternetAddress.anyIPv4
        : InternetAddress.loopbackIPv4;
    _server = await HttpServer.bind(bindAddr, port);
    runningNotifier.value = true;
    unawaited(_serveLoop(_server!));
    return httpUrl;
  }

  Future<void> stop() async {
    final s = _server;
    _server = null;
    _lanIps = const [];
    runningNotifier.value = false;
    if (s != null) {
      await s.close(force: true);
    }
  }

  Future<void> _serveLoop(HttpServer server) async {
    await for (final req in server) {
      unawaited(_handleRequest(req));
    }
  }

  bool _authorized(HttpRequest req) {
    final tok = _authToken;
    if (tok == null || tok.isEmpty) return true;
    final qp = req.uri.queryParameters['token'];
    if (qp == tok) return true;
    final auth = req.headers.value(HttpHeaders.authorizationHeader) ?? '';
    if (auth == 'Bearer $tok') return true;
    if (auth.startsWith('Basic ')) {
      try {
        final decoded = utf8.decode(base64Decode(auth.substring(6)));
        if (decoded.endsWith(':$tok') || decoded == tok) return true;
      } catch (_) {}
    }
    return false;
  }

  FileBridgeRoot? _resolveRoot(String rootId) {
    for (final r in _roots) {
      if (r.id == rootId) return r;
    }
    return null;
  }

  String? _resolveSafePath(String rootDir, List<String> subSegments) {
    final normalizedRoot = p.normalize(p.absolute(rootDir));
    final joined = subSegments.isEmpty
        ? normalizedRoot
        : p.normalize(p.joinAll([normalizedRoot, ...subSegments]));
    if (joined != normalizedRoot && !p.isWithin(normalizedRoot, joined)) {
      return null;
    }
    return joined;
  }

  Future<void> _handleRequest(HttpRequest req) async {
    final res = req.response;
    try {
      res.headers.set('Access-Control-Allow-Origin', '*');
      res.headers.set(
        'Access-Control-Allow-Methods',
        'GET, HEAD, POST, PUT, DELETE, OPTIONS, PROPFIND, MKCOL, MOVE, COPY',
      );
      res.headers.set(
        'Access-Control-Allow-Headers',
        'Authorization, Content-Type, Depth, Destination, Overwrite',
      );

      if (req.method == 'OPTIONS') {
        res.statusCode = HttpStatus.ok;
        res.headers.set('DAV', '1, 2');
        res.headers.set(
          'Allow',
          'OPTIONS, GET, HEAD, POST, PUT, DELETE, PROPFIND, MKCOL, MOVE, COPY',
        );
        await res.close();
        return;
      }

      if (!_authorized(req)) {
        res.statusCode = HttpStatus.unauthorized;
        res.headers.set(
          HttpHeaders.wwwAuthenticateHeader,
          'Basic realm="PiliPlus File Bridge"',
        );
        res.write('Unauthorized: missing or invalid token');
        await res.close();
        return;
      }

      final segs = req.uri.pathSegments.map(Uri.decodeComponent).toList();
      if (segs.isNotEmpty && segs.first == 'dav') {
        await _handleWebDav(req, res, segs.sublist(1));
        return;
      }

      if (req.uri.path == '/api/upload' && req.method == 'POST') {
        await _handleRawUpload(req, res);
        return;
      }

      if (req.uri.path == '/raw' && req.method == 'GET') {
        await _handleRawDownload(req, res);
        return;
      }

      await _handleHtmlBrowser(req, res);
    } catch (e) {
      try {
        res.statusCode = HttpStatus.internalServerError;
        res.write('FileBridge error: $e');
        await res.close();
      } catch (_) {}
    }
  }

  Future<void> _handleWebDav(
    HttpRequest req,
    HttpResponse res,
    List<String> relSegs,
  ) async {
    if (relSegs.isEmpty) {
      if (req.method == 'PROPFIND') {
        final buf = StringBuffer()
          ..writeln('<?xml version="1.0" encoding="utf-8"?>')
          ..writeln('<D:multistatus xmlns:D="DAV:">')
          ..writeln(_davCollectionResponse('/dav/', 'PiliPlus Files'));
        final depth = req.headers.value('Depth') ?? '1';
        if (depth != '0') {
          for (final r in _roots) {
            buf.writeln(_davCollectionResponse('/dav/${Uri.encodeComponent(r.id)}/', r.label));
          }
        }
        buf.writeln('</D:multistatus>');
        res.statusCode = 207;
        res.headers.contentType = ContentType('application', 'xml', charset: 'utf-8');
        res.write(buf.toString());
        await res.close();
        return;
      }
      res.statusCode = HttpStatus.ok;
      res.write('PiliPlus WebDAV Root (${_roots.length} mounts)');
      await res.close();
      return;
    }

    final root = _resolveRoot(relSegs.first);
    if (root == null) {
      res.statusCode = HttpStatus.notFound;
      await res.close();
      return;
    }
    final targetPath = _resolveSafePath(root.path, relSegs.sublist(1));
    if (targetPath == null) {
      res.statusCode = HttpStatus.forbidden;
      await res.close();
      return;
    }

    switch (req.method) {
      case 'PROPFIND':
        final entityType = FileSystemEntity.typeSync(targetPath);
        if (entityType == FileSystemEntityType.notFound) {
          res.statusCode = HttpStatus.notFound;
          await res.close();
          return;
        }
        final reqPath = req.uri.path.endsWith('/') || entityType == FileSystemEntityType.file
            ? req.uri.path
            : '${req.uri.path}/';
        final buf = StringBuffer()
          ..writeln('<?xml version="1.0" encoding="utf-8"?>')
          ..writeln('<D:multistatus xmlns:D="DAV:">');
        if (entityType == FileSystemEntityType.directory) {
          buf.writeln(_davCollectionResponse(reqPath, p.basename(targetPath)));
          final depth = req.headers.value('Depth') ?? '1';
          if (depth != '0') {
            for (final child in Directory(targetPath).listSync()) {
              final childName = p.basename(child.path);
              final childHref =
                  '$reqPath${Uri.encodeComponent(childName)}${child is Directory ? '/' : ''}';
              if (child is Directory) {
                buf.writeln(_davCollectionResponse(childHref, childName));
              } else if (child is File) {
                final st = child.statSync();
                buf.writeln(_davFileResponse(childHref, childName, st.size, st.modified));
              }
            }
          }
        } else {
          final f = File(targetPath);
          final st = f.statSync();
          buf.writeln(_davFileResponse(reqPath, p.basename(targetPath), st.size, st.modified));
        }
        buf.writeln('</D:multistatus>');
        res.statusCode = 207;
        res.headers.contentType = ContentType('application', 'xml', charset: 'utf-8');
        res.write(buf.toString());
        await res.close();
        return;

      case 'GET':
      case 'HEAD':
        final f = File(targetPath);
        if (!f.existsSync()) {
          res.statusCode = HttpStatus.notFound;
          await res.close();
          return;
        }
        await _streamFile(req, res, f, headOnly: req.method == 'HEAD');
        return;

      case 'PUT':
        if (_readOnly) {
          res.statusCode = HttpStatus.forbidden;
          await res.close();
          return;
        }
        final f = File(targetPath);
        final existed = f.existsSync();
        f.parent.createSync(recursive: true);
        final sink = f.openWrite();
        await req.cast<List<int>>().pipe(sink);
        res.statusCode = existed ? HttpStatus.noContent : HttpStatus.created;
        await res.close();
        return;

      case 'MKCOL':
        if (_readOnly) {
          res.statusCode = HttpStatus.forbidden;
          await res.close();
          return;
        }
        Directory(targetPath).createSync(recursive: true);
        res.statusCode = HttpStatus.created;
        await res.close();
        return;

      case 'DELETE':
        if (_readOnly) {
          res.statusCode = HttpStatus.forbidden;
          await res.close();
          return;
        }
        final type = FileSystemEntity.typeSync(targetPath);
        if (type == FileSystemEntityType.notFound) {
          res.statusCode = HttpStatus.notFound;
        } else if (type == FileSystemEntityType.directory) {
          Directory(targetPath).deleteSync(recursive: true);
          res.statusCode = HttpStatus.noContent;
        } else {
          File(targetPath).deleteSync();
          res.statusCode = HttpStatus.noContent;
        }
        await res.close();
        return;

      case 'MOVE':
      case 'COPY':
        if (_readOnly) {
          res.statusCode = HttpStatus.forbidden;
          await res.close();
          return;
        }
        final destHeader = req.headers.value('Destination') ?? '';
        final destUri = Uri.tryParse(destHeader);
        final destSegs = destUri?.pathSegments.map(Uri.decodeComponent).toList() ?? [];
        if (destSegs.length < 2 || destSegs.first != 'dav') {
          res.statusCode = HttpStatus.badRequest;
          await res.close();
          return;
        }
        final destRoot = _resolveRoot(destSegs[1]);
        final destPath = destRoot == null
            ? null
            : _resolveSafePath(destRoot.path, destSegs.sublist(2));
        if (destPath == null) {
          res.statusCode = HttpStatus.forbidden;
          await res.close();
          return;
        }
        final srcType = FileSystemEntity.typeSync(targetPath);
        if (srcType == FileSystemEntityType.file) {
          File(destPath).parent.createSync(recursive: true);
          if (req.method == 'MOVE') {
            File(targetPath).renameSync(destPath);
          } else {
            File(targetPath).copySync(destPath);
          }
          res.statusCode = HttpStatus.created;
        } else if (srcType == FileSystemEntityType.directory && req.method == 'MOVE') {
          Directory(targetPath).renameSync(destPath);
          res.statusCode = HttpStatus.created;
        } else {
          res.statusCode = HttpStatus.notImplemented;
        }
        await res.close();
        return;

      default:
        res.statusCode = HttpStatus.methodNotAllowed;
        await res.close();
    }
  }

  String _xmlEscape(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  String _davCollectionResponse(String href, String displayName) =>
      '''<D:response>
  <D:href>${_xmlEscape(href)}</D:href>
  <D:propstat>
    <D:prop>
      <D:displayname>${_xmlEscape(displayName)}</D:displayname>
      <D:resourcetype><D:collection/></D:resourcetype>
    </D:prop>
    <D:status>HTTP/1.1 200 OK</D:status>
  </D:propstat>
</D:response>''';

  String _davFileResponse(
    String href,
    String displayName,
    int size,
    DateTime modified,
  ) =>
      '''<D:response>
  <D:href>${_xmlEscape(href)}</D:href>
  <D:propstat>
    <D:prop>
      <D:displayname>${_xmlEscape(displayName)}</D:displayname>
      <D:resourcetype/>
      <D:getcontentlength>$size</D:getcontentlength>
      <D:getlastmodified>${HttpDate.format(modified.toUtc())}</D:getlastmodified>
    </D:prop>
    <D:status>HTTP/1.1 200 OK</D:status>
  </D:propstat>
</D:response>''';

  Future<void> _streamFile(
    HttpRequest req,
    HttpResponse res,
    File file, {
    bool headOnly = false,
    bool forceAttachment = false,
  }) async {
    final len = await file.length();
    final mime = lookupMimeType(file.path) ?? 'application/octet-stream';
    res.headers.contentType = ContentType.parse(mime);
    res.headers.set('Accept-Ranges', 'bytes');
    if (forceAttachment) {
      res.headers.set(
        'Content-Disposition',
        'attachment; filename*=UTF-8\'\'${Uri.encodeComponent(p.basename(file.path))}',
      );
    }

    final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
    if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
      final parts = rangeHeader.substring(6).split('-');
      final start = int.tryParse(parts.first) ?? 0;
      final end = (parts.length > 1 && parts[1].isNotEmpty)
          ? (int.tryParse(parts[1]) ?? (len - 1)).clamp(start, len - 1)
          : len - 1;
      if (start >= len || start < 0) {
        res.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        res.headers.set('Content-Range', 'bytes */$len');
        await res.close();
        return;
      }
      res.statusCode = HttpStatus.partialContent;
      res.headers.contentLength = end - start + 1;
      res.headers.set('Content-Range', 'bytes $start-$end/$len');
      if (!headOnly) {
        await res.addStream(file.openRead(start, end + 1));
      }
      await res.close();
      return;
    }

    res.statusCode = HttpStatus.ok;
    res.headers.contentLength = len;
    if (!headOnly) {
      await res.addStream(file.openRead());
    }
    await res.close();
  }

  Future<void> _handleRawDownload(HttpRequest req, HttpResponse res) async {
    final rootId = req.uri.queryParameters['root'] ?? '';
    final rel = req.uri.queryParameters['path'] ?? '';
    final root = _resolveRoot(rootId);
    if (root == null) {
      res.statusCode = HttpStatus.notFound;
      await res.close();
      return;
    }
    final resolved = _resolveSafePath(
      root.path,
      rel.split('/').where((e) => e.isNotEmpty).toList(),
    );
    if (resolved == null || !File(resolved).existsSync()) {
      res.statusCode = HttpStatus.notFound;
      await res.close();
      return;
    }
    await _streamFile(
      req,
      res,
      File(resolved),
      forceAttachment: req.uri.queryParameters['dl'] == '1',
    );
  }

  Future<void> _handleRawUpload(HttpRequest req, HttpResponse res) async {
    if (_readOnly) {
      res.statusCode = HttpStatus.forbidden;
      res.write('Read-only bridge');
      await res.close();
      return;
    }
    final rootId = req.uri.queryParameters['root'] ?? '';
    final relDir = req.uri.queryParameters['dir'] ?? '';
    final fileName = req.uri.queryParameters['name'] ?? 'upload.bin';
    final root = _resolveRoot(rootId);
    if (root == null) {
      res.statusCode = HttpStatus.badRequest;
      await res.close();
      return;
    }
    final safeName = p.basename(fileName).replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_');
    final segs = [...relDir.split('/').where((e) => e.isNotEmpty), safeName];
    final target = _resolveSafePath(root.path, segs);
    if (target == null) {
      res.statusCode = HttpStatus.forbidden;
      await res.close();
      return;
    }
    final f = File(target);
    f.parent.createSync(recursive: true);
    await req.cast<List<int>>().pipe(f.openWrite());
    res.statusCode = HttpStatus.ok;
    res.headers.contentType = ContentType.json;
    res.write(jsonEncode({'ok': true, 'path': target}));
    await res.close();
  }

  Future<void> _handleHtmlBrowser(HttpRequest req, HttpResponse res) async {
    final rootId = req.uri.queryParameters['root'] ??
        (_roots.isNotEmpty ? _roots.first.id : '');
    final rel = req.uri.queryParameters['dir'] ?? '';
    final root = _resolveRoot(rootId) ?? (_roots.isNotEmpty ? _roots.first : null);
    final tokParam = _authToken != null ? '&token=$_authToken' : '';

    final buf = StringBuffer()
      ..writeln('<!DOCTYPE html><html lang="zh-CN"><head><meta charset="utf-8">')
      ..writeln('<meta name="viewport" content="width=device-width,initial-scale=1">')
      ..writeln('<title>PiliPlus 文件外部访问桥</title>')
      ..writeln(
        '<style>body{font-family:system-ui,sans-serif;background:#121318;color:#e6e6eb;margin:0;padding:20px}'
        '.bar{display:flex;gap:10px;flex-wrap:wrap;margin-bottom:16px}'
        'a.pill{padding:6px 12px;border-radius:999px;background:#222634;color:#8cc8ff;text-decoration:none;font-size:13px}'
        'a.pill.active{background:#fb7299;color:#fff;font-weight:700}'
        'table{width:100%;border-collapse:collapse;background:#191b22;border-radius:12px;overflow:hidden}'
        'th,td{padding:10px 12px;border-bottom:1px solid #262936;text-align:left;font-size:14px}'
        'a{color:#9ad0ff;text-decoration:none}code{background:#232736;padding:2px 6px;border-radius:6px}</style></head><body>',
      )
      ..writeln('<h2>📁 PiliPlus 外部文件访问桥（HTTP + WebDAV）</h2>')
      ..writeln('<p>WebDAV 地址: <code>${_xmlEscape(webDavUrl)}</code> · 权限: ${_readOnly ? '只读' : '可读写'}</p>')
      ..writeln('<div class="bar">');
    for (final r in _roots) {
      final cls = root != null && r.id == root.id ? 'pill active' : 'pill';
      buf.writeln(
        '<a class="$cls" href="/?root=${Uri.encodeQueryComponent(r.id)}$tokParam">${_xmlEscape(r.label)}</a>',
      );
    }
    buf.writeln('</div>');

    if (root != null) {
      final dirPath = _resolveSafePath(
        root.path,
        rel.split('/').where((e) => e.isNotEmpty).toList(),
      );
      if (dirPath != null && Directory(dirPath).existsSync()) {
        final entries = Directory(dirPath).listSync()
          ..sort((a, b) {
            final da = a is Directory ? 0 : 1;
            final db = b is Directory ? 0 : 1;
            if (da != db) return da.compareTo(db);
            return p.basename(a.path).toLowerCase().compareTo(
              p.basename(b.path).toLowerCase(),
            );
          });
        buf.writeln('<table><tr><th>名称</th><th>大小</th><th>操作</th></tr>');
        if (rel.isNotEmpty) {
          final parentRel = p.posix.dirname(rel) == '.' ? '' : p.posix.dirname(rel);
          buf.writeln(
            '<tr><td><a href="/?root=${Uri.encodeQueryComponent(root.id)}&dir=${Uri.encodeQueryComponent(parentRel)}$tokParam">⬆ .. (上一级)</a></td><td>-</td><td></td></tr>',
          );
        }
        for (final ent in entries) {
          final name = p.basename(ent.path);
          final nextRel = rel.isEmpty ? name : '$rel/$name';
          if (ent is Directory) {
            buf.writeln(
              '<tr><td>📂 <a href="/?root=${Uri.encodeQueryComponent(root.id)}&dir=${Uri.encodeQueryComponent(nextRel)}$tokParam">${_xmlEscape(name)}/</a></td><td>目录</td><td><a href="/dav/${Uri.encodeComponent(root.id)}/${Uri.encodeComponent(nextRel)}/">WebDAV</a></td></tr>',
            );
          } else if (ent is File) {
            final sz = ent.lengthSync();
            final rawUrl =
                '/raw?root=${Uri.encodeQueryComponent(root.id)}&path=${Uri.encodeQueryComponent(nextRel)}$tokParam';
            buf.writeln(
              '<tr><td>📄 <a href="$rawUrl" target="_blank">${_xmlEscape(name)}</a></td><td>${_formatSize(sz)}</td><td><a href="$rawUrl&dl=1">下载</a></td></tr>',
            );
          }
        }
        buf.writeln('</table>');
      }
    }
    buf.writeln('</body></html>');
    res.statusCode = HttpStatus.ok;
    res.headers.contentType = ContentType.html;
    res.write(buf.toString());
    await res.close();
  }

  static String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}
