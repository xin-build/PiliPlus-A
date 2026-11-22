import 'package:PiliPlus/grpc/bilibili/app/playurl/v1.pb.dart';
import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('PlayUrlModel.fromPlayViewReply constructs complete valid model for player', () {
    final reply = PlayViewReply(
      videoInfo: VideoInfo(
        quality: 116,
        format: 'dash',
        timelength: Int64(120000),
        videoCodecid: 7,
        streamList: [
          Stream(
            streamInfo: StreamInfo(
              quality: 116,
              description: '高清 1080P60',
              format: 'dash',
              displayDesc: '1080P60',
            ),
            dashVideo: DashVideo(
              baseUrl: 'https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/123.m4s',
              backupUrl: ['https://upos-sz-mirrorcosb.bilivideo.com/upgcxcode/123.m4s'],
              bandwidth: 3000000,
              codecid: 7,
              frameRate: '60',
              width: 1920,
              height: 1080,
            ),
          ),
          Stream(
            streamInfo: StreamInfo(
              quality: 80,
              description: '高清 1080P',
              format: 'dash',
              displayDesc: '1080P',
            ),
            dashVideo: DashVideo(
              baseUrl: 'https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/456.m4s',
              bandwidth: 1500000,
              codecid: 7,
              frameRate: '30',
              width: 1920,
              height: 1080,
            ),
          ),
        ],
        dashAudio: [
          DashItem(
            id: 30280,
            baseUrl: 'https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/audio.m4s',
            bandwidth: 192000,
            codecid: 0,
          ),
        ],
      ),
    );

    final model = PlayUrlModel.fromPlayViewReply(reply);

    expect(model.quality, 116);
    expect(model.timeLength, 120000);
    expect(model.acceptQuality, [116, 80]);
    expect(model.supportFormats, isNotNull);
    expect(model.supportFormats!.length, 2);

    // 验证 supportFormats 的 codecs 非空
    final sf116 = model.supportFormats!.firstWhere((e) => e.quality == 116);
    expect(sf116.codecs, isNotNull);
    expect(sf116.codecs!.isNotEmpty, isTrue);

    // 验证 VideoUtils.selectCodec 可以正常选择解码格式
    final preferCodecs = [VideoDecodeFormatType.AVC, VideoDecodeFormatType.HEVC];
    final selectedFormat = VideoUtils.selectCodec(sf116.codecs!, preferCodecs);
    expect(selectedFormat, VideoDecodeFormatType.AVC);

    // 验证 Dash Video 列表有效性
    expect(model.dash?.video, isNotNull);
    expect(model.dash!.video!.length, 2);
    final video116 = model.dash!.video!.firstWhere((e) => e.quality.code == 116);
    expect(video116.codecs, isNotNull);
    expect(video116.codecs!.startsWith('avc1'), isTrue);
    expect(video116.playUrls.isNotEmpty, isTrue);

    VideoUtils.cdnService = CDNService.baseUrl;
    VideoUtils.disableAudioCDN = false;
    final cdnUrl = VideoUtils.getCdnUrl(video116.playUrls, defaultCDNService: CDNService.baseUrl);
    expect(cdnUrl.isNotEmpty, isTrue);

    // 验证 Dash Audio 列表有效性
    expect(model.dash?.audio, isNotNull);
    expect(model.dash!.audio!.length, 1);
    final audio = model.dash!.audio!.first;
    expect(audio.playUrls.isNotEmpty, isTrue);
    expect(audio.codecs, 'mp4a.40.2');

    final audioCdnUrl = VideoUtils.getCdnUrl(audio.playUrls, isAudio: true, defaultCDNService: CDNService.baseUrl);
    expect(audioCdnUrl.isNotEmpty, isTrue);
  });
}
