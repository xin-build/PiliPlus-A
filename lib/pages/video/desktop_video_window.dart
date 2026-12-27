import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/utils/desktop_video_launch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:nativeapi/nativeapi.dart' as nativeapi;
import 'package:window_manager/window_manager.dart' as wm;

Future<void> runDesktopVideoWindow() async {
  try {
    final launch = await DesktopVideoLaunch.readLaunch(stdin)
        .timeout(const Duration(seconds: 8));
    if (launch == null) exit(2);
    final (source, commands) = launch;
    final player = await Player.create(
      configuration: const PlayerConfiguration(
        options: {
          'demuxer-max-bytes': '33554432',
          'demuxer-max-back-bytes': '8388608',
        },
      ),
    );
    final controller = await VideoController.create(player);
    final appStream = [source.video, ?source.audio].any(
      (url) =>
          url.contains('platform=android') ||
          url.contains('mobi_app=android') ||
          url.contains('build=8090300'),
    );
    player.setMediaHeader(
      userAgent: appStream
          ? 'bili-universal/8090300 os/android model/22081212C mobi_app/android build/8090300 osVer/14'
          : BrowserUa.pc,
      referer: appStream ? '' : HttpString.baseUrl,
    );
    final window = wm.WindowManager.instance.getCurrent();
    window
      ?..title = source.title
      ..isVisibleInTaskbar = true
      ..titleBarStyle = wm.TitleBarStyle.normal;
    runApp(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(),
        home: Scaffold(
          backgroundColor: Colors.black,
          body: Video(
            controller: controller,
            pauseUponEnteringBackgroundMode: false,
          ),
        ),
      ),
    );
    await WidgetsBinding.instance.endOfFrame;
    window
      ?..show()
      ..focus();
    await player.open(Media(source.media));
    stdout.writeln(DesktopVideoLaunch.ready);
    await stdout.flush();
    await for (final line in commands) {
      final command = DesktopWindowCommand.decode(line);
      if (command == null) continue;
      if (command.close) break;
      if (command.title case final title?) {
        window?.title = title;
      }
      final width = command.width;
      final height = command.height;
      if (width != null && height != null) {
        window?.setSize(nativeapi.Size(width: width, height: height), false);
      }
    }
    await player.dispose();
    exit(0);
  } catch (_) {
    // The parent will fall back when the process closes without a ready line.
    exit(1);
  }
}
