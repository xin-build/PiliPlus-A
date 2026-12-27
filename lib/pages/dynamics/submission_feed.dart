import 'package:PiliPlus/models/dynamics/dyn_filter.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/models_new/story/story_models.dart';
import 'package:PiliPlus/pages/dynamics_tab/controller.dart';
import 'package:PiliPlus/utils/id_utils.dart';

/// An explicit playlist: never mix follow-only submissions with recommendations.
class SubmissionFeed {
  SubmissionFeed(this._source)
    : _mid = _source.dynamicsController.hostMid,
      _criteria = _source.dynamicsController.filterCriteria.value;

  final DynamicsTabController _source;
  final int _mid;
  final DynamicFilterCriteria _criteria;
  bool _exhausted = false;

  bool get ended =>
      _exhausted ||
      _source.isClosed ||
      _source.isEnd ||
      _source.dynamicsController.hostMid != _mid;

  // Keep the exact immutable filter snapshot and the backend's current order.
  List<StoryItem> get items => fromPosts(
    _criteria.apply(_source.loadingState.value.dataOrNull ?? const []),
  );

  Future<List<StoryItem>> loadMore() async {
    if (ended) return const [];
    final before = _source.loadingState.value.dataOrNull?.length ?? 0;
    try {
      await _source.onLoadMore();
    } catch (_) {
      _exhausted = true;
      return const [];
    }
    if (_source.isClosed || _source.dynamicsController.hostMid != _mid) {
      _exhausted = true;
      return const [];
    }
    final after = _source.loadingState.value.dataOrNull?.length ?? before;
    if (after <= before && _source.isEnd) _exhausted = true;
    return items;
  }

  static List<StoryItem> fromPosts(Iterable<DynamicItemModel> posts) {
    final seen = <int>{};
    final result = <StoryItem>[];
    for (final post in posts) {
      final video = post.modules.moduleDynamic?.major?.archive;
      if (video == null || post.type != 'DYNAMIC_TYPE_AV') continue;
      final bv = video.bvid ?? '';
      final validBvid = IdUtils.bvRegexExact.hasMatch(bv);
      var parsedAid = video.aid ?? 0;
      if (parsedAid <= 0 && validBvid) {
        try {
          parsedAid = IdUtils.bv2av(bv);
        } catch (_) {
          parsedAid = 0;
        }
      }
      if (parsedAid <= 0 || !seen.add(parsedAid)) continue;
      var playableBvid = IdUtils.av2bv(parsedAid);
      if (validBvid) {
        try {
          if (IdUtils.bv2av(bv) == parsedAid) playableBvid = bv;
        } catch (_) {}
      }
      final author = post.modules.moduleAuthor;
      result.add(
        StoryItem(
          aid: parsedAid,
          cid: 0,
          bvid: playableBvid,
          title: video.title ?? '',
          cover: video.cover ?? '',
          ownerMid: author?.mid ?? 0,
          ownerName: author?.name ?? '',
          ownerFace: author?.face ?? '',
        ),
      );
    }
    return result;
  }
}
