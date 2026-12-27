import 'package:PiliPlus/models/dynamics/dyn_filter.dart';
import 'package:PiliPlus/models/dynamics/result.dart';

import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/pages/dynamics/submission_feed.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

DynamicItemModel _video({
  int? aid,
  String? bvid,
  String title = 'video',
  int mid = 1,
  String type = 'DYNAMIC_TYPE_AV',
  bool repost = false,
}) {
  final item = DynamicItemModel.fromJson({
    'type': type,
    'orig': repost ? <String, dynamic>{'type': 'DYNAMIC_TYPE_WORD'} : null,
    'modules': {
      'module_author': {'mid': mid, 'name': 'creator'},
      'module_dynamic': {
        'major': {
          'archive': {
            'aid': aid,
            'bvid': bvid,
            'title': title,
            'cover': 'https://example.invalid/$title.jpg',
          },
        },
      },
    },
  });
  item.modules.moduleDynamic?.major?.archive?.bvid = bvid ?? '';
  return item;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('pili-submission-feed-');
    Hive.init(tempDir.path);
    GStorage.setting = await Hive.openBox('setting', bytes: Uint8List(0));
  });
  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  group('submission feed playlist conversion', () {
    test('preserves source order, rejects non-videos and deduplicates aid', () {
      final actual = SubmissionFeed.fromPosts([
        _video(aid: 42, title: 'first'),
        _video(aid: 42, title: 'duplicate'),
        _video(aid: 43, title: 'second', type: 'DYNAMIC_TYPE_UGC_SEASON'),
        _video(aid: 44, title: 'third'),
      ]);

      expect(actual.map((e) => e.title), ['first', 'third']);
      expect(actual.map((e) => e.aid), [42, 44]);
      expect(actual.every((e) => e.bvid.startsWith('BV')), isTrue);
    });

    test(
      'requires an id it can actually play and tolerates malformed BVID',
      () {
        final generatedBvid = IdUtils.av2bv(46);
        expect(IdUtils.bvRegexExact.hasMatch(generatedBvid), isTrue);
        expect(IdUtils.bv2av(generatedBvid), 46);
        final actual = SubmissionFeed.fromPosts([
          _video(title: 'missing both'),
          _video(bvid: 'not-a-bvid', title: 'bad bvid'),
          _video(bvid: generatedBvid, title: 'bvid only'),
          _video(aid: 47, bvid: 'bad-bvid', title: 'aid is enough'),
        ]);

        expect(actual.map((e) => e.title), ['bvid only', 'aid is enough']);
        expect(actual.last.bvid.startsWith('BV'), isTrue);
      },
    );

    test('the captured exact criteria retain author and repost filtering', () {
      final criteria = const DynamicFilterCriteria(
        mediaType: DynamicFilterMediaType.video,
        originalOnly: true,
        onlyUpMid: 7,
      );
      final source = [
        _video(aid: 1, title: 'wrong creator', mid: 8),
        _video(aid: 2, title: 'repost', mid: 7, repost: true),
        _video(aid: 3, title: 'kept', mid: 7),
      ];

      expect(
        SubmissionFeed.fromPosts(criteria.apply(source)).map((e) => e.title),
        ['kept'],
      );
    });
  });
}
