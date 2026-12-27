import 'dart:async';
import 'dart:convert';

import 'package:PiliPlus/utils/desktop_video_launch.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a standalone player is selected by an exact argument only', () {
    expect(DesktopVideoLaunch.isChild(['--pili-video']), isTrue);
    expect(DesktopVideoLaunch.isChild(['piliplus://x/--pili-video']), isFalse);
  });

  test('private pipe preserves split UTF-8 and DASH byte lengths', () {
    const source = DesktopVideoSource(
      '标题',
      'https://example.org/a;视频',
      'https://example.org/b',
    );
    expect(
      DesktopVideoSource.decode(source.encode())?.media,
      'edl://!no_chapters;%${utf8.encode(source.video).length}%${source.video};!new_stream;!no_chapters;%21%https://example.org/b',
    );
  });

  test('private-pipe lines are UTF-8 on every desktop platform', () {
    const line = '{"title":"标题"}';
    expect(
      utf8.decode(DesktopVideoLaunch.encodePipeLine(line)),
      '$line\n',
    );
  });

  test('first line is launch payload and following lines remain IPC', () async {
    final pipe = StreamController<List<int>>();
    final launchFuture = DesktopVideoLaunch.readLaunch(pipe.stream);
    const source = DesktopVideoSource('标题', 'https://example.org/video');
    final bytes = utf8.encode('${source.encode()}\n');
    for (final byte in bytes) {
      pipe.add([byte]);
    }
    final launch = await launchFuture;
    expect(launch?.$1.title, '标题');
    final commandFuture = launch!.$2.first;
    pipe.add(utf8.encode('{"type":"title","title":"新标题"}\n'));
    expect(await commandFuture, '{"type":"title","title":"新标题"}');
    await pipe.close();
  });

  test('muxed video needs no edl or profile', () {
    const source = DesktopVideoSource('test', 'https://example.org/file');
    expect(DesktopVideoSource.decode(source.encode())?.media, source.video);
  });

  test('window IPC accepts only bounded resize, title and exit schemas', () {
    final resize = DesktopWindowCommand.decode(
      '{"type":"resize","width":1280,"height":720}',
    );
    expect(resize?.width, 1280);
    expect(resize?.height, 720);
    expect(
      DesktopWindowCommand.decode('{"type":"resize","width":479,"height":720}'),
      isNull,
    );
    expect(
      DesktopWindowCommand.decode('{"type":"resize","width":480,"height":320}'),
      isNotNull,
    );
    expect(
      DesktopWindowCommand.decode(
        '{"type":"resize","width":3840,"height":2160}',
      ),
      isNotNull,
    );
    expect(
      DesktopWindowCommand.decode(
        '{"type":"resize","width":3841,"height":720}',
      ),
      isNull,
    );
    expect(
      DesktopWindowCommand.decode(
        '{"type":"resize","width":1e999,"height":720}',
      ),
      isNull,
    );
    expect(
      DesktopWindowCommand.decode('{"type":"title","title":"video"}')?.title,
      'video',
    );
    expect(
      DesktopWindowCommand.decode('{"type":"title","title":"bad\nname"}'),
      isNull,
    );
    expect(
      DesktopWindowCommand.decode('{"type":"title","title":"${'x' * 161}"}'),
      isNull,
    );
    expect(DesktopWindowCommand.decode('{"type":"exit"}')?.close, isTrue);
    expect(DesktopWindowCommand.decode('x' * 4097), isNull);
    expect(DesktopWindowCommand.decode('{"type":"unknown"}'), isNull);
  });

  test('invalid source URLs and oversized launch lines are rejected', () async {
    for (final url in [
      'file:///local',
      'edl://bad',
      'https://',
      'https://a/\n',
    ]) {
      expect(
        DesktopVideoSource.decode(DesktopVideoSource('', url).encode()),
        isNull,
      );
    }
    expect(DesktopVideoSource.decode('bad'), isNull);
    final pipe = StreamController<List<int>>();
    final result = DesktopVideoLaunch.readLaunch(pipe.stream);
    pipe.add(List.filled(65537, 1));
    await pipe.close();
    expect(await result, isNull);
  });
}
