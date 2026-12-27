import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Resolved media handed to an isolated player window. The child deliberately
/// never opens the main Hive profile, agent, downloads or application services.
class DesktopVideoSource {
  const DesktopVideoSource(this.title, this.video, [this.audio]);
  final String title;
  final String video;
  final String? audio;

  static bool _validUrl(String text) {
    final uri = Uri.tryParse(text);
    return uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        !text.contains(RegExp(r'[\x00-\x20]'));
  }

  static DesktopVideoSource? decode(String json) {
    if (utf8.encode(json).length > 65536) return null;
    try {
      final data = jsonDecode(json);
      if (data is! Map) return null;
      final title = data['title'], video = data['video'], audio = data['audio'];
      if (title is! String ||
          title.length > 160 ||
          title.contains(RegExp(r'[\x00-\x1f\x7f]')) ||
          video is! String ||
          !_validUrl(video) ||
          (audio != null && (audio is! String || !_validUrl(audio))))
        return null;
      return DesktopVideoSource(title, video, audio as String?);
    } on FormatException {
      return null;
    }
  }

  String encode() =>
      jsonEncode({'title': title, 'video': video, 'audio': ?audio});
  String get media {
    final sound = audio;
    if (sound == null) return video;
    String entry(String url) => '%${utf8.encode(url).length}%$url';
    return 'edl://!no_chapters;${entry(video)};!new_stream;!no_chapters;${entry(sound)}';
  }
}

class DesktopWindowCommand {
  const DesktopWindowCommand.resize(this.width, this.height)
    : title = null,
      close = false;
  const DesktopWindowCommand.rename(this.title)
    : width = null,
      height = null,
      close = false;
  const DesktopWindowCommand.exit()
    : width = null,
      height = null,
      title = null,
      close = true;
  final double? width, height;
  final String? title;
  final bool close;

  static DesktopWindowCommand? decode(String line) {
    if (utf8.encode(line).length > 4096) return null;
    try {
      final value = jsonDecode(line);
      if (value is! Map) return null;
      switch (value['type']) {
        case 'resize':
          final w = value['width'], h = value['height'];
          if (w is num &&
              h is num &&
              w.isFinite &&
              h.isFinite &&
              w >= 480 &&
              w <= 3840 &&
              h >= 320 &&
              h <= 2160) {
            return DesktopWindowCommand.resize(w.toDouble(), h.toDouble());
          }
          break;
        case 'title':
          final title = value['title'];
          if (title is String &&
              title.isNotEmpty &&
              title.length <= 160 &&
              !title.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
            return DesktopWindowCommand.rename(title);
          }
          break;
        case 'exit':
          return const DesktopWindowCommand.exit();
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  String encode() => jsonEncode({
    if (close)
      'type': 'exit'
    else if (title != null) ...{
      'type': 'title',
      'title': title,
    } else ...{
      'type': 'resize',
      'width': width,
      'height': height,
    },
  });
}

abstract final class DesktopVideoLaunch {
  static const marker = '--pili-video';
  static const _flag = 'PILIPLUS_PLAYER_WINDOW';
  static const ready = 'PILI_PLAYER_READY';
  static List<int> encodePipeLine(String line) => utf8.encode('$line\n');
  static bool isChild(List<String> args) =>
      args.contains(marker) || Platform.environment[_flag] == '1';
  static final Map<int, Process> _children = {};

  static Stream<String> _lines(Stream<List<int>> bytes) async* {
    var pending = '';
    await for (final chunk in bytes.transform(const Utf8Decoder())) {
      pending += chunk;
      while (true) {
        final index = pending.indexOf('\n');
        if (index < 0) break;
        var line = pending.substring(0, index);
        if (line.endsWith('\r')) line = line.substring(0, line.length - 1);
        if (utf8.encode(line).length > 65536) return;
        yield line;
        pending = pending.substring(index + 1);
      }
      if (utf8.encode(pending).length > 65536) return;
    }
  }

  static Future<(DesktopVideoSource, Stream<String>)?> readLaunch(
    Stream<List<int>> pipe,
  ) async {
    final iterator = StreamIterator<String>(_lines(pipe));
    if (!await iterator.moveNext()) {
      await iterator.cancel();
      return null;
    }
    final source = DesktopVideoSource.decode(iterator.current);
    if (source == null) {
      await iterator.cancel();
      return null;
    }
    return (source, _remaining(iterator));
  }

  static Stream<String> _remaining(StreamIterator<String> iterator) async* {
    try {
      while (await iterator.moveNext()) {
        yield iterator.current;
      }
    } finally {
      await iterator.cancel();
    }
  }

  static Future<bool> open(DesktopVideoSource source) async {
    final payload = source.encode();
    if (utf8.encode(payload).length > 65536 ||
        DesktopVideoSource.decode(payload) == null)
      return false;
    Process? child;
    try {
      child = await Process.start(
        Platform.resolvedExecutable,
        const [marker],
        environment: const {_flag: '1'},
      );
      _children[child.pid] = child;
      final started = Completer<bool>();
      void finish(bool ok) {
        if (!started.isCompleted) started.complete(ok);
      }

      child.stderr.listen((_) {}, onError: (_) => finish(false));
      child.stdout
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen(
            (line) {
              if (line.trim() == ready) finish(true);
            },
            onError: (_) => finish(false),
            onDone: () => finish(false),
          );
      final process = child;
      unawaited(
        process.exitCode.then((_) {
          _children.remove(process.pid);
          finish(false);
        }),
      );
      child.stdin.add(encodePipeLine(payload));
      await child.stdin.flush();
      if (await started.future.timeout(
        const Duration(seconds: 15),
        onTimeout: () => false,
      ))
        return true;
    } on Exception {}
    if (child != null) {
      _children.remove(child.pid);
      child.kill();
    }
    return false;
  }

  static Future<void> resizeLatest(double width, double height) async {
    if (_children.isEmpty) return;
    await send(_children.keys.last, DesktopWindowCommand.resize(width, height));
  }

  static Future<void> renameLatest(String title) async {
    if (_children.isEmpty) return;
    await send(_children.keys.last, DesktopWindowCommand.rename(title));
  }

  static Future<void> send(int pid, DesktopWindowCommand command) async {
    final child = _children[pid];
    if (child == null) return;
    try {
      final line = command.encode();
      if (utf8.encode(line).length > 4096) return;
      child.stdin.add(encodePipeLine(line));
      await child.stdin.flush();
      if (command.close) await child.stdin.close();
    } on Exception {
      _children.remove(pid);
    }
  }

  static Future<void> closeAll() async {
    final entries = _children.entries.toList();
    for (final entry in entries) {
      await send(entry.key, const DesktopWindowCommand.exit());
    }
    for (final entry in entries) {
      try {
        await entry.value.exitCode.timeout(const Duration(seconds: 2));
      } on TimeoutException {
        entry.value.kill();
      } on Exception {
        entry.value.kill();
      }
    }
  }
}
