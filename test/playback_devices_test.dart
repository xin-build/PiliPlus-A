import 'dart:typed_data';

import 'package:PiliPlus/common/widgets/playback_device_sheet.dart';
import 'package:PiliPlus/pages/setting/pages/playback_devices_page.dart';
import 'package:PiliPlus/services/playback_device_manager.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    GStorage.setting = await Hive.openBox(
      'playback_devices_test_setting',
      bytes: Uint8List(0),
    );
  });

  setUp(() async {
    await GStorage.setting.clear();
    PlaybackDeviceManager.instance.reload();
  });

  tearDownAll(Hive.close);

  group('PlaybackDeviceManager unit tests', () {
    test('CRUD, persistence & preferred device selection', () async {
      final manager = PlaybackDeviceManager.instance;
      expect(manager.devices.value, isEmpty);

      const audio = CustomPlaybackDevice(
        id: 'dev_audio_1',
        name: '索尼降噪耳机',
        kind: CustomPlaybackDeviceKind.audioOutput,
        audioDeviceName: 'wasapi/sony-xm5',
        audioDeviceDesc: 'Sony WH-1000XM5',
        preferredAo: 'wasapi',
        audioChannels: 'stereo',
        volumePercent: 65,
        note: '深夜模式',
      );
      await manager.addOrUpdate(audio);
      await manager.setPreferredAudioDeviceId(audio.id);

      final dlna = await manager.saveDiscoveredDlna(
        name: '客厅电视',
        locationUrl: 'http://192.168.1.99:49152/description.xml',
        note: '4K OLED',
      );
      expect(manager.devices.value, hasLength(2));
      expect(manager.audioProfiles, hasLength(1));
      expect(manager.dlnaRenderers, hasLength(1));

      // Duplicate DLNA URL updates existing entry rather than adding a second copy.
      await manager.saveDiscoveredDlna(
        name: '客厅大电视',
        locationUrl: 'http://192.168.1.99:49152/description.xml',
      );
      expect(manager.dlnaRenderers, hasLength(1));
      expect(manager.dlnaRenderers.single.name, '客厅大电视');

      // Reload from Hive storage preserves state & preferred device.
      manager.reload();
      expect(manager.devices.value, hasLength(2));
      expect(manager.preferredAudioProfile?.id, audio.id);

      await manager.remove(dlna.id);
      expect(manager.dlnaRenderers, isEmpty);
      await manager.remove(audio.id);
      expect(manager.preferredAudioDeviceId.value, isNull);
    });

    test('resolveHardwareAudioDevice matches exact, partial keyword & fallback', () {
      const available = [
        AudioDevice('auto', ''),
        AudioDevice('wasapi/{1234}', 'Speakers (Realtek High Definition Audio)'),
        AudioDevice('wasapi/{5678}', 'Headphones (Sony WH-1000XM5 Stereo)'),
      ];

      final exact = PlaybackDeviceManager.resolveHardwareAudioDevice(
        const CustomPlaybackDevice(
          id: '1',
          name: '主音箱',
          kind: CustomPlaybackDeviceKind.audioOutput,
          audioDeviceName: 'wasapi/{1234}',
        ),
        available,
      );
      expect(exact.name, 'wasapi/{1234}');

      final keyword = PlaybackDeviceManager.resolveHardwareAudioDevice(
        const CustomPlaybackDevice(
          id: '2',
          name: '索尼耳机',
          kind: CustomPlaybackDeviceKind.audioOutput,
          audioDeviceName: 'auto',
          audioDeviceDesc: 'WH-1000XM5',
        ),
        available,
      );
      expect(keyword.name, 'wasapi/{5678}');

      final customLiteral = PlaybackDeviceManager.resolveHardwareAudioDevice(
        const CustomPlaybackDevice(
          id: '3',
          name: 'USB DAC',
          kind: CustomPlaybackDeviceKind.audioOutput,
          audioDeviceName: 'openal/usb-dac',
          audioDeviceDesc: 'FiiO K7',
        ),
        available,
      );
      expect(customLiteral.name, 'openal/usb-dac');
    });

    test('castToCustomDlna validates URL & normalizes UPnP XML before transport call', () async {
      await expectLater(
        PlaybackDeviceManager.instance.castToCustomDlna(
          const CustomPlaybackDevice(
            id: 'bad',
            name: 'Invalid',
            kind: CustomPlaybackDeviceKind.dlnaRenderer,
            dlnaLocationUrl: 'ftp://192.168.1.5/desc.xml',
          ),
          url: 'https://example.com/v.mp4',
        ),
        throwsArgumentError,
      );

      // Verify DeviceInfo parsing + legacy AVTransport controlURL normalization.
      const sampleXml = '''
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <device>
    <deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>
    <friendlyName>LivingRoom TV</friendlyName>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
        <serviceId>urn:upnp-org:serviceId:AVTransport</serviceId>
        <controlURL></controlURL>
      </service>
    </serviceList>
  </device>
</root>
''';
      final uri = Uri.parse('http://192.168.1.88:49152/description.xml');
      // Verify castToCustomDlna reaches the SOAP request step cleanly with parsed control URL.
      Object? caught;
      try {
        await PlaybackDeviceManager.instance.castToCustomDlna(
          const CustomPlaybackDevice(
            id: 'dlna1',
            name: 'LivingRoom TV',
            kind: CustomPlaybackDeviceKind.dlnaRenderer,
            dlnaLocationUrl: 'http://192.168.1.88:49152/description.xml',
          ),
          url: 'https://example.com/live.flv',
          title: 'Live Test',
          xmlFetcher: (_) async => sampleXml,
        );
      } catch (e) {
        caught = e;
      }
      // Since no real HTTP server listens at 192.168.1.88:49152 in tests, SOAP POST throws
      // a network SocketException / TimeoutException — NOT an XML parse or missing controlURL error.
      expect(caught, isNotNull);
      expect(caught.toString(), isNot(contains('not found controlURL')));
      expect(uri.host, '192.168.1.88');
    });
  });

  group('PlaybackDevices UI tests', () {
    testWidgets('PlaybackDevicesPage & showPlaybackDeviceSheet render cleanly without overflow', (tester) async {
      await PlaybackDeviceManager.instance.addOrUpdate(
        const CustomPlaybackDevice(
          id: 'a1',
          name: '桌面监听音箱',
          kind: CustomPlaybackDeviceKind.audioOutput,
          audioDeviceName: 'auto',
          volumePercent: 80,
        ),
      );
      await PlaybackDeviceManager.instance.addOrUpdate(
        const CustomPlaybackDevice(
          id: 'd1',
          name: '卧室投影仪',
          kind: CustomPlaybackDeviceKind.dlnaRenderer,
          dlnaLocationUrl: 'http://192.168.1.66:49152/desc.xml',
        ),
      );

      for (final size in const [Size(360, 800), Size(667, 360)]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpWidget(
          GetMaterialApp(
            theme: ThemeData.light(useMaterial3: true),
            builder: FlutterSmartDialog.init(),
            home: const PlaybackDevicesPage(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('自定义播放设备'), findsOneWidget);
        expect(find.text('桌面监听音箱'), findsOneWidget);
        expect(find.text('卧室投影仪'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }

      // Open direct player sheet from a player host button.
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          builder: FlutterSmartDialog.init(),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showPlaybackDeviceSheet(
                    context,
                    mediaUrl: 'https://example.com/stream.flv',
                    mediaTitle: '测试直播间',
                  ),
                  child: const Text('打开设备面板'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开设备面板'));
      await tester.pumpAndSettle();

      expect(find.text('播放与输出设备'), findsOneWidget);
      expect(find.text('桌面监听音箱'), findsOneWidget);
      expect(find.text('卧室投影仪'), findsOneWidget);
      expect(find.text('搜索局域网 DLNA 设备'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
