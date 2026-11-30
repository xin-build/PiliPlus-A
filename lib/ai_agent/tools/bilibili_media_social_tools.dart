import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/ai_agent/tools/workspace_file_tools.dart';
import 'package:PiliPlus/grpc/bilibili/app/im/v1.pb.dart'
    show PrivateId, SessionId, SessionPageType;
import 'package:PiliPlus/grpc/im.dart';
import 'package:PiliPlus/http/creator.dart';
import 'package:PiliPlus/http/danmaku_block.dart';
import 'package:PiliPlus/http/dynamics.dart';
import 'package:PiliPlus/http/garb.dart';
import 'package:PiliPlus/http/live.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/mall.dart';
import 'package:PiliPlus/http/member.dart';
import 'package:PiliPlus/http/msg.dart';
import 'package:PiliPlus/http/reply.dart';
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/http/workshop.dart';
import 'package:PiliPlus/models/common/reply/reply_option_type.dart';
import 'package:PiliPlus/models/common/search/search_type.dart';
import 'package:PiliPlus/models/dynamics/vote_model.dart';
import 'package:PiliPlus/models/search/result.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:fixnum/fixnum.dart';
import 'package:path/path.dart' as p;

typedef ToolResultTuple = ({String text, bool isError});

/// B 站扩展媒体上传、表情库、全类目搜索与精细社交互动/管理能力集
abstract final class BilibiliMediaSocialTools {
  static File? resolveLocalFile(String rawPath) {
    final trimmed = rawPath.trim();
    if (trimmed.isEmpty) return null;
    final safe = WorkspaceFileTools.resolveSafePath(trimmed);
    if (safe != null) {
      final f = File(safe.fullPath);
      if (f.existsSync()) return f;
    }
    final direct = File(trimmed);
    if (direct.existsSync()) return direct;
    return null;
  }

  static String _inferImageExt(String path) {
    final ext = p.extension(path).toLowerCase().replaceFirst('.', '');
    if (const {'jpg', 'jpeg', 'png', 'gif', 'webp'}.contains(ext)) {
      return ext == 'jpeg' ? 'jpg' : ext;
    }
    return 'jpg';
  }

  /// 批量上传本地图片至 BFS 图床，统一返回兼顾评论/动态 (`img_*`) 与私信 (`url`/`width`/`height`) 的载荷
  static Future<({List<Map<String, dynamic>> uploaded, String? error})>
  uploadPictures(List<dynamic> rawPaths, {required String biz}) async {
    final uploaded = <Map<String, dynamic>>[];
    for (final raw in rawPaths) {
      if (raw is Map) {
        final m = raw.cast<String, dynamic>();
        final url = (m['img_src'] ?? m['url'])?.toString() ?? '';
        if (url.isNotEmpty) {
          uploaded.add({
            'img_src': url,
            'img_width': ((m['img_width'] ?? m['width']) as num?)?.toInt() ?? 0,
            'img_height': ((m['img_height'] ?? m['height']) as num?)?.toInt() ?? 0,
            'img_size': ((m['img_size'] ?? m['size']) as num?)?.toDouble() ?? 0.0,
            'url': url,
            'width': ((m['width'] ?? m['img_width']) as num?)?.toInt() ?? 0,
            'height': ((m['height'] ?? m['img_height']) as num?)?.toInt() ?? 0,
            'size': ((m['size'] ?? m['img_size']) as num?)?.toDouble() ?? 0.0,
            'imageType': m['imageType']?.toString() ?? 'jpg',
          });
        }
        continue;
      }
      final file = resolveLocalFile(raw?.toString() ?? '');
      if (file == null) {
        return (uploaded: const <Map<String, dynamic>>[], error: '找不到本地图片文件: $raw');
      }
      final res = await MsgHttp.uploadBfs(
        path: file.path,
        category: 'daily',
        biz: biz,
      );
      if (res case Success(:final response)) {
        final url = response.imageUrl ?? '';
        if (url.isEmpty) {
          return (uploaded: const <Map<String, dynamic>>[], error: 'BFS 上传未返回图片 URL');
        }
        uploaded.add({
          'img_src': url,
          'img_width': response.imageWidth ?? 0,
          'img_height': response.imageHeight ?? 0,
          'img_size': response.imgSize ?? 0.0,
          'url': url,
          'width': response.imageWidth ?? 0,
          'height': response.imageHeight ?? 0,
          'size': response.imgSize ?? 0.0,
          'imageType': _inferImageExt(file.path),
        });
      } else {
        return (
          uploaded: const <Map<String, dynamic>>[],
          error: (res as Error).errMsg ?? '上传图片失败',
        );
      }
    }
    return (uploaded: uploaded, error: null);
  }

  static Future<ToolResultTuple> uploadImage(Map<String, dynamic> args) async {
    if (!Accounts.main.isLogin) {
      return (text: jsonEncode({'error': '未登录 B 站账号'}), isError: true);
    }
    final purpose = args['purpose']?.toString() ?? 'dynamic';
    final path = args['path']?.toString() ?? '';
    final file = resolveLocalFile(path);
    if (file == null) {
      return (text: jsonEncode({'error': '图片文件不存在: $path'}), isError: true);
    }

    if (purpose == 'cover') {
      final res = await CreatorHttp.uploadCover(file);
      if (res case Success(:final response)) {
        return (
          text: jsonEncode({
            'success': true,
            'purpose': 'cover',
            'cover_url': response,
            'url': response,
          }),
          isError: false,
        );
      }
      return (
        text: jsonEncode({'error': (res as Error).errMsg ?? '上传封面失败'}),
        isError: true,
      );
    }

    if (purpose == 'draw') {
      final res = await MsgHttp.uploadImage(
        path: file.path,
        bucket: 'openplatform',
        dir: 'article',
      );
      if (res case Success(:final response)) {
        return (
          text: jsonEncode({'success': true, 'purpose': 'draw', 'data': response}),
          isError: false,
        );
      }
      return (
        text: jsonEncode({'error': (res as Error).errMsg ?? '上传专栏图失败'}),
        isError: true,
      );
    }

    final biz = switch (purpose) {
      'dm' || 'im' => 'im',
      'vote' => 'vote',
      'reply' => 'reply',
      _ => 'new_dyn',
    };
    final up = await uploadPictures([file.path], biz: biz);
    if (up.error != null) {
      return (text: jsonEncode({'error': up.error}), isError: true);
    }
    return (
      text: jsonEncode({
        'success': true,
        'purpose': purpose,
        'biz': biz,
        'image': up.uploaded.first,
      }),
      isError: false,
    );
  }

  static Future<ToolResultTuple> getEmotes(Map<String, dynamic> args) async {
    final business = args['business']?.toString() ?? 'reply';
    final roomId = (args['room_id'] as num?)?.toInt();
    final filter = args['query']?.toString().trim().toLowerCase() ?? '';
    final limit = ((args['limit'] as num?)?.toInt() ?? 40).clamp(1, 100);

    if (business == 'live' || (roomId != null && roomId > 0)) {
      final rid = roomId ?? 0;
      if (rid <= 0) {
        return (text: jsonEncode({'error': '查询直播表情包请提供有效 room_id'}), isError: true);
      }
      final res = await LiveHttp.getLiveEmoticons(roomId: rid);
      if (res case Success(:final response)) {
        final items = <Map<String, dynamic>>[];
        for (final pkg in (response ?? const [])) {
          for (final e in (pkg.emoticons ?? const [])) {
            final label = e.emoji ?? e.emoticonUnique ?? '';
            if (filter.isNotEmpty && !label.toLowerCase().contains(filter)) {
              continue;
            }
            items.add({
              'emoji': e.emoji,
              'emoticon_unique': e.emoticonUnique,
              'url': e.url,
              'width': e.width,
              'height': e.height,
              'pkg_type': pkg.pkgType,
            });
            if (items.length >= limit) break;
          }
          if (items.length >= limit) break;
        }
        return (
          text: jsonEncode({
            'business': 'live',
            'room_id': rid,
            'count': items.length,
            'emotes': items,
          }),
          isError: false,
        );
      }
      return (text: jsonEncode({'error': (res as Error).errMsg}), isError: true);
    }

    final res = await ReplyHttp.getEmoteList(
      business: business == 'dynamic' ? 'dynamic' : 'reply',
    );
    if (res case Success(:final response)) {
      final emotes = <Map<String, dynamic>>[];
      for (final pkg in (response ?? const [])) {
        for (final e in (pkg.emote ?? const [])) {
          final txt = e.text ?? '';
          final alias = e.meta?.alias ?? '';
          if (filter.isNotEmpty &&
              !txt.toLowerCase().contains(filter) &&
              !alias.toLowerCase().contains(filter)) {
            continue;
          }
          emotes.add({
            'token': txt,
            if (alias.isNotEmpty) 'alias': alias,
            'pkg_type': pkg.type,
            'size': e.meta?.size,
            'url': e.url,
          });
          if (emotes.length >= limit) break;
        }
        if (emotes.length >= limit) break;
      }
      return (
        text: jsonEncode({
          'business': business,
          'package_count': response?.length ?? 0,
          'count': emotes.length,
          'emotes': emotes,
        }),
        isError: false,
      );
    }
    return (text: jsonEncode({'error': (res as Error).errMsg}), isError: true);
  }

  static Future<ToolResultTuple> getExtendedSocialInfo(
    Map<String, dynamic> args,
  ) async {
    final mode = args['mode']?.toString() ?? 'follow_groups';
    switch (mode) {
      case 'danmaku_blocks':
        if (!Accounts.main.isLogin) {
          return (text: jsonEncode({'error': '未登录 B 站账号'}), isError: true);
        }
        final res = await DanmakuFilterHttp.danmakuFilter();
        if (res case Success(:final response)) {
          return (
            text: jsonEncode({
              'mode': mode,
              'rules': response.rule
                  .map(
                    (r) => {
                      'id': r.id,
                      'type': r.type,
                      'filter': r.filter,
                    },
                  )
                  .toList(),
            }),
            isError: false,
          );
        }
        return (text: jsonEncode({'error': (res as Error).errMsg}), isError: true);

      case 'im_block_keywords':
        final res = await ImGrpc.keywordBlockingList();
        if (res case Success(:final response)) {
          return (
            text: jsonEncode({
              'mode': mode,
              'keywords': response.items.map((e) => e.keyword).toList(),
            }),
            isError: false,
          );
        }
        return (text: jsonEncode({'error': (res as Error).errMsg}), isError: true);

      case 'follow_groups':
        if (!Accounts.main.isLogin) {
          return (text: jsonEncode({'error': '未登录 B 站账号'}), isError: true);
        }
        final res = await MemberHttp.followUpTags();
        if (res case Success(:final response)) {
          return (
            text: jsonEncode({
              'mode': mode,
              'groups': response
                  .map(
                    (g) => {
                      'tagid': g.tagid,
                      'name': g.name,
                      'count': g.count,
                      'tip': g.tip,
                    },
                  )
                  .toList(),
            }),
            isError: false,
          );
        }
        return (text: jsonEncode({'error': (res as Error).errMsg}), isError: true);

      case 'follow_group_members':
        final tagid = (args['tagid'] as num?)?.toInt() ?? 0;
        final page = (args['page'] as num?)?.toInt() ?? 1;
        final mid = (args['mid'] as num?)?.toInt() ?? Accounts.main.mid;
        final res = await MemberHttp.followUpGroup(
          mid: mid,
          tagid: tagid,
          pn: page,
          ps: (args['limit'] as num?)?.toInt().clamp(1, 50) ?? 20,
        );
        if (res case Success(:final response)) {
          return (
            text: jsonEncode({
              'mode': mode,
              'tagid': tagid,
              'users': (response.list ?? const [])
                  .map(
                    (u) => {
                      'mid': u.mid,
                      'uname': u.uname,
                      'sign': u.sign,
                    },
                  )
                  .toList(),
            }),
            isError: false,
          );
        }
        return (text: jsonEncode({'error': (res as Error).errMsg}), isError: true);

      case 'mentions':
        final res = await DynamicsHttp.dynMention(
          keyword: args['keyword']?.toString(),
        );
        if (res case Success(:final response)) {
          return (
            text: jsonEncode({
              'mode': mode,
              'groups': (response ?? const [])
                  .map(
                    (g) => {
                      'group_name': g.groupName,
                      'users': (g.items ?? const [])
                          .take(20)
                          .map((u) => {'uid': u.uid, 'name': u.name})
                          .toList(),
                    },
                  )
                  .toList(),
            }),
            isError: false,
          );
        }
        return (text: jsonEncode({'error': (res as Error).errMsg}), isError: true);

      case 'msg_like_detail':
        final cardId = args['card_id'];
        if (cardId == null) {
          return (text: jsonEncode({'error': '缺少 card_id'}), isError: true);
        }
        final res = await MsgHttp.msgLikeDetail(
          cardId: cardId,
          pn: (args['page'] as num?)?.toInt() ?? 1,
        );
        if (res case Success(:final response)) {
          return (
            text: jsonEncode({
              'mode': mode,
              'users': (response.items ?? const [])
                  .take(25)
                  .map(
                    (i) => {
                      'mid': i.user?.mid,
                      'nickname': i.user?.nickname,
                      'like_time': i.likeTime,
                    },
                  )
                  .toList(),
            }),
            isError: false,
          );
        }
        return (text: jsonEncode({'error': (res as Error).errMsg}), isError: true);

      case 'creator_recommend_tags':
        final tid = (args['tid'] as num?)?.toInt() ?? 17;
        final title = args['title']?.toString() ?? '';
        final res = await CreatorHttp.recommendTags(
          typeId: tid,
          title: title,
          desc: args['desc']?.toString() ?? '',
        );
        if (res case Success(:final response)) {
          return (
            text: jsonEncode({'mode': mode, 'tid': tid, 'tags': response}),
            isError: false,
          );
        }
        return (text: jsonEncode({'error': (res as Error).errMsg}), isError: true);

      case 'live_fans_medals':
        final res = await LiveHttp.fansMedalPanel(
          page: (args['page'] as num?)?.toInt() ?? 1,
        );
        if (res case Success(:final response)) {
          return (
            text: jsonEncode({
              'mode': mode,
              'total_number': response.totalNumber,
              'has_more': response.hasMore,
              'medals': (response.list ?? const [])
                  .take(30)
                  .map(
                    (m) => {
                      'medal_id': m.uinfoMedal.id,
                      'name': m.uinfoMedal.name,
                      'level': m.uinfoMedal.level,
                      'target_id': m.uinfoMedal.ruid,
                      'anchor_name': m.anchorInfo.nickName,
                      'wearing': m.medal.wearingStatus == 1,
                      'intimacy': m.medal.intimacy,
                      'next_intimacy': m.medal.nextIntimacy,
                    },
                  )
                  .toList(),
            }),
            isError: false,
          );
        }
        return (text: jsonEncode({'error': (res as Error).errMsg}), isError: true);

      case 'vote_info':
        final voteId = args['vote_id'];
        if (voteId == null) {
          return (text: jsonEncode({'error': '缺少 vote_id'}), isError: true);
        }
        final res = await DynamicsHttp.voteInfo(voteId);
        if (res case Success(:final response)) {
          return (
            text: jsonEncode({
              'mode': mode,
              'vote_id': response.voteId,
              'title': response.title,
              'choice_cnt': response.choiceCnt,
              'join_num': response.joinNum,
              'my_votes': response.myVotes,
              'options': response.options
                  .map(
                    (o) => {
                      'opt_idx': o.optIdx,
                      'desc': o.optDesc,
                      'cnt': o.cnt,
                    },
                  )
                  .toList(),
            }),
            isError: false,
          );
        }
        return (text: jsonEncode({'error': (res as Error).errMsg}), isError: true);

      case 'reserve_info':
        final sid = args['sid'];
        if (sid == null) {
          return (text: jsonEncode({'error': '缺少 sid'}), isError: true);
        }
        final res = await DynamicsHttp.reserveInfo(sid: sid);
        if (res case Success(:final response)) {
          return (
            text: jsonEncode({
              'mode': mode,
              'sid': response.id,
              'title': response.title,
              'live_plan_start_time': response.livePlanStartTime,
            }),
            isError: false,
          );
        }
        return (text: jsonEncode({'error': (res as Error).errMsg}), isError: true);

      default:
        return (text: jsonEncode({'error': '不支持的扩展查询 mode: $mode'}), isError: true);
    }
  }

  /// 全类型全站搜索（视频 / UP主 / 专栏文章 / 番剧 / 直播间）
  static Future<ToolResultTuple> searchContent(Map<String, dynamic> args) async {
    final keyword = args['keyword']?.toString().trim() ?? '';
    final typeRaw = args['type']?.toString() ?? 'video';
    final page = (args['page'] as num?)?.toInt() ?? 1;
    final searchType = SearchType.values.firstWhere(
      (e) => e.name == typeRaw,
      orElse: () => SearchType.video,
    );

    switch (searchType) {
      case SearchType.bili_user:
        final res = await SearchHttp.searchByType<SearchUserData>(
          searchType: SearchType.bili_user,
          keyword: keyword,
          page: page,
          onSuccess: (_) {},
        );
        if (res case Success(:final response)) {
          return (
            text: jsonEncode({
              'type': 'bili_user',
              'results': (response.list ?? const <SearchUserItemModel>[])
                  .take(15)
                  .map(
                    (u) => {
                      'mid': u.mid,
                      'uname': u.uname,
                      'fans': u.fans,
                      'videos': u.videos,
                      'sign': u.usign,
                    },
                  )
                  .toList(),
            }),
            isError: false,
          );
        }
        return (text: jsonEncode({'error': (res as Error).errMsg}), isError: true);

      case SearchType.article:
        final res = await SearchHttp.searchByType<SearchArticleData>(
          searchType: SearchType.article,
          keyword: keyword,
          page: page,
          onSuccess: (_) {},
        );
        if (res case Success(:final response)) {
          return (
            text: jsonEncode({
              'type': 'article',
              'results': (response.list ?? const <SearchArticleItemModel>[])
                  .take(15)
                  .map(
                    (a) => {
                      'id': a.id,
                      'cv_id': 'cv${a.id}',
                      'title': a.subTitle ?? a.title.map((e) => e.text).join(),
                      'mid': a.mid,
                      'view': a.view,
                      'like': a.like,
                      'reply': a.reply,
                      'category': a.categoryName,
                      'desc': a.desc,
                    },
                  )
                  .toList(),
            }),
            isError: false,
          );
        }
        return (text: jsonEncode({'error': (res as Error).errMsg}), isError: true);

      case SearchType.media_bangumi:
      case SearchType.media_ft:
        final res = await SearchHttp.searchByType<SearchPgcData>(
          searchType: searchType,
          keyword: keyword,
          page: page,
          onSuccess: (_) {},
        );
        if (res case Success(:final response)) {
          return (
            text: jsonEncode({
              'type': searchType.name,
              'results': (response.list ?? const <SearchPgcItemModel>[])
                  .take(15)
                  .map(
                    (p) => {
                      'season_id': p.seasonId,
                      'media_id': p.mediaId,
                      'title': p.title.map((e) => e.text).join(),
                      'season_type': p.seasonTypeName,
                      'styles': p.styles,
                      'areas': p.areas,
                      'index_show': p.indexShow,
                      'score': p.mediaScore?['score'],
                      'desc': p.desc,
                    },
                  )
                  .toList(),
            }),
            isError: false,
          );
        }
        return (text: jsonEncode({'error': (res as Error).errMsg}), isError: true);

      case SearchType.live_room:
        final res = await SearchHttp.searchByType<SearchLiveData>(
          searchType: SearchType.live_room,
          keyword: keyword,
          page: page,
          onSuccess: (_) {},
        );
        if (res case Success(:final response)) {
          return (
            text: jsonEncode({
              'type': 'live_room',
              'results': (response.list ?? const <SearchLiveItemModel>[])
                  .take(15)
                  .map(
                    (l) => {
                      'room_id': l.roomid,
                      'uid': l.uid,
                      'uname': l.uname,
                      'title': l.title.map((e) => e.text).join(),
                      'online': l.online,
                      'cate_name': l.cateName,
                    },
                  )
                  .toList(),
            }),
            isError: false,
          );
        }
        return (text: jsonEncode({'error': (res as Error).errMsg}), isError: true);

      default:
        final res = await SearchHttp.searchByType<SearchVideoData>(
          searchType: SearchType.video,
          keyword: keyword,
          page: page,
          onSuccess: (_) {},
        );
        if (res case Success(:final response)) {
          return (
            text: jsonEncode({
              'type': typeRaw,
              'results': (response.list ?? const <SearchVideoItemModel>[])
                  .take(15)
                  .map(
                    (v) => {
                      'aid': v.aid,
                      'bvid': v.bvid,
                      'title': v.title,
                      'author': v.owner.name,
                      'author_mid': v.owner.mid,
                      'view': v.stat.view,
                      'duration_sec': v.duration,
                      'tname': v.tname,
                    },
                  )
                  .toList(),
            }),
            isError: false,
          );
        }
        return (text: jsonEncode({'error': (res as Error).errMsg}), isError: true);
    }
  }

  static Future<ToolResultTuple> manageReplyAction({
    required String action,
    required int oid,
    required int type,
    required int rpid,
    int reasonType = 1,
    bool banUid = false,
    String? reasonDesc,
    int? subjectAction,
  }) async {
    late LoadingState<void> res;
    switch (action) {
      case 'pin':
      case 'unpin':
        res = await ReplyHttp.replyTop(
          oid: oid,
          type: type,
          rpid: rpid,
          isUpTop: action == 'unpin',
        );
      case 'dislike':
      case 'cancel_dislike':
        res = await ReplyHttp.hateReply(
          type: type,
          action: action == 'dislike' ? 1 : 0,
          oid: oid,
          rpid: rpid,
        );
      case 'report':
        res = await ReplyHttp.report(
          rpid: rpid,
          oid: oid,
          reasonType: reasonType,
          banUid: banUid,
          reasonDesc: reasonDesc,
        );
      case 'modify_subject':
        res = await ReplyHttp.replySubjectModify(
          oid: oid,
          type: type,
          action: subjectAction ?? 1,
        );
      default:
        return (text: jsonEncode({'error': '不支持的评论管理操作: $action'}), isError: true);
    }
    final ok = res is Success;
    return (
      text: jsonEncode({
        'success': ok,
        'action': action,
        'oid': oid,
        'rpid': rpid,
        if (res is Error) 'error': res.errMsg,
      }),
      isError: !ok,
    );
  }

  static ReplyOptionType? parseReplyOption(String? raw) => switch (raw) {
    'close' => ReplyOptionType.close,
    'choose' => ReplyOptionType.choose,
    'allow' => ReplyOptionType.allow,
    _ => null,
  };

  static Future<ToolResultTuple> manageDynamicAction(
    Map<String, dynamic> args,
  ) async {
    final action = args['action']?.toString() ?? '';
    final dynId = args['dyn_id']?.toString() ?? '';
    switch (action) {
      case 'edit':
        if (dynId.isEmpty) {
          return (text: jsonEncode({'error': 'edit 动态需要 dyn_id'}), isError: true);
        }
        List<Map<String, dynamic>>? pics;
        final rawImgPaths = args['image_paths'] as List?;
        if (rawImgPaths != null && rawImgPaths.isNotEmpty) {
          final up = await uploadPictures(rawImgPaths, biz: 'new_dyn');
          if (up.error != null) {
            return (text: jsonEncode({'error': up.error}), isError: true);
          }
          pics = up.uploaded;
        }
        final res = await DynamicsHttp.editDyn(
          dynId: dynId,
          repostDynId: args['repost_dyn_id'],
          rawText: args['text']?.toString(),
          pics: pics,
          title: args['title']?.toString(),
          privatePub: (args['private_pub'] as num?)?.toInt(),
          replyOption: parseReplyOption(args['reply_option']?.toString()),
        );
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, 'dyn_id': dynId, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'pin':
      case 'unpin':
        if (dynId.isEmpty) {
          return (text: jsonEncode({'error': '需要 dyn_id'}), isError: true);
        }
        final res = action == 'pin'
            ? await DynamicsHttp.setTop(dynamicId: dynId)
            : await DynamicsHttp.rmTop(dynamicId: dynId);
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, 'action': action, 'dyn_id': dynId, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'set_private':
      case 'set_public':
        if (dynId.isEmpty) {
          return (text: jsonEncode({'error': '需要 dyn_id'}), isError: true);
        }
        final res = await DynamicsHttp.dynPrivatePubSetting(
          dynId: dynId,
          dynType: (args['dyn_type'] as num?)?.toInt(),
          action: action == 'set_private' ? 'private_pub' : 'public_pub',
        );
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, 'action': action, 'dyn_id': dynId, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'vote_create':
        final title = args['title']?.toString().trim() ?? '';
        final opts = (args['options'] as List? ?? const [])
            .map((e) => Option(optDesc: e.toString(), imgUrl: ''))
            .where((o) => (o.optDesc ?? '').isNotEmpty)
            .toList();
        if (title.isEmpty || opts.length < 2) {
          return (text: jsonEncode({'error': '创建投票需提供 title 和至少 2 个 options'}), isError: true);
        }
        final res = await DynamicsHttp.createVote(
          VoteInfo(
            title: title,
            desc: args['desc']?.toString() ?? '',
            type: 0,
            choiceCnt: (args['choice_cnt'] as num?)?.toInt() ?? 1,
            duration: (args['duration_sec'] as num?)?.toInt() ?? 86400 * 7,
            options: opts,
            onlyFansLevel: 0,
            votePublisher: Accounts.main.mid,
          ),
        );
        if (res case Success(:final response)) {
          return (
            text: jsonEncode({'success': true, 'vote_id': response}),
            isError: false,
          );
        }
        return (text: jsonEncode({'error': (res as Error).errMsg}), isError: true);

      case 'vote_cast':
        final voteId = (args['vote_id'] as num?)?.toInt() ?? 0;
        final votes = (args['votes'] as List? ?? const [])
            .map((e) => (e as num).toInt())
            .toList();
        if (voteId <= 0 || votes.isEmpty) {
          return (text: jsonEncode({'error': '投票需提供 vote_id 与 votes 选项索引数组'}), isError: true);
        }
        final res = await DynamicsHttp.doVote(
          voteId: voteId,
          votes: votes,
          anonymous: args['anonymous'] as bool? ?? false,
          dynamicId: int.tryParse(dynId),
        );
        if (res case Success(:final response)) {
          return (
            text: jsonEncode({
              'success': true,
              'vote_id': voteId,
              'my_votes': response.myVotes,
            }),
            isError: false,
          );
        }
        return (text: jsonEncode({'error': (res as Error).errMsg}), isError: true);

      case 'reserve_create':
        final title = args['title']?.toString().trim() ?? '';
        final startTime = (args['live_plan_start_time'] as num?)?.toInt() ??
            (DateTime.now().add(const Duration(hours: 2)).millisecondsSinceEpoch ~/ 1000);
        if (title.isEmpty) {
          return (text: jsonEncode({'error': '创建直播预约需要 title'}), isError: true);
        }
        final res = await DynamicsHttp.createReserve(
          subType: (args['sub_type'] as num?)?.toInt() ?? 0,
          title: title,
          livePlanStartTime: startTime,
        );
        if (res case Success(:final response)) {
          return (
            text: jsonEncode({'success': true, 'sid': response}),
            isError: false,
          );
        }
        return (text: jsonEncode({'error': (res as Error).errMsg}), isError: true);

      case 'reserve_toggle':
        final sid = args['sid'];
        final cancel = args['cancel'] as bool? ?? false;
        if (sid == null) {
          return (text: jsonEncode({'error': '预约操作需要 sid'}), isError: true);
        }
        final res = await UserHttp.spaceReserve(sid: sid, isFollow: cancel);
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, 'sid': sid, 'cancelled': cancel, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'report':
        final mid = (args['up_mid'] as num?)?.toInt() ?? 0;
        if (dynId.isEmpty || mid <= 0) {
          return (text: jsonEncode({'error': '举报动态需提供 dyn_id 和 up_mid'}), isError: true);
        }
        final res = await UserHttp.dynamicReport(
          mid: mid,
          dynId: dynId,
          reasonType: (args['reason_type'] as num?)?.toInt() ?? 4,
          reasonDesc: args['reason_desc']?.toString(),
        );
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      default:
        return (text: jsonEncode({'error': '不支持的动态操作: $action'}), isError: true);
    }
  }

  static Future<ToolResultTuple> manageDmAndNotices(
    Map<String, dynamic> args,
  ) async {
    final action = args['action']?.toString() ?? '';
    final talkerId = (args['talker_id'] as num?)?.toInt() ?? 0;
    final pageType = switch (args['page_type']?.toString()) {
      'stranger' => SessionPageType.SESSION_PAGE_TYPE_STRANGER,
      'unfollowed' => SessionPageType.SESSION_PAGE_TYPE_UNFOLLOWED,
      'dustbin' => SessionPageType.SESSION_PAGE_TYPE_DUSTBIN,
      _ => SessionPageType.SESSION_PAGE_TYPE_HOME,
    };

    switch (action) {
      case 'ack':
        if (talkerId > 0 && args['ack_seqno'] != null) {
          final res = await MsgHttp.ackSessionMsg(
            talkerId: talkerId,
            ackSeqno: (args['ack_seqno'] as num).toInt(),
          );
          final ok = res is Success;
          return (
            text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
            isError: !ok,
          );
        }
        final res = await ImGrpc.clearUnread(pageType: pageType);
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'pin':
      case 'unpin':
        if (talkerId <= 0) {
          return (text: jsonEncode({'error': '需要 talker_id'}), isError: true);
        }
        final sid = SessionId(privateId: PrivateId(talkerUid: Int64(talkerId)));
        final res = action == 'pin'
            ? await ImGrpc.pinSession(sessionId: sid)
            : await ImGrpc.unpinSession(sessionId: sid);
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, 'talker_id': talkerId, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'remove_session':
        if (talkerId <= 0) {
          return (text: jsonEncode({'error': '需要 talker_id'}), isError: true);
        }
        final res = await MsgHttp.removeMsg(talkerId);
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, 'talker_id': talkerId, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'delete_session_list':
        final res = await ImGrpc.deleteSessionList(pageType: pageType);
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'set_dnd':
        if (talkerId <= 0) {
          return (text: jsonEncode({'error': '需要 talker_id'}), isError: true);
        }
        final res = await MsgHttp.setMsgDnd(
          uid: Accounts.main.mid,
          setting: (args['mute'] as bool? ?? true) ? 1 : 0,
          dndUid: talkerId,
        );
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'set_push':
        if (talkerId <= 0) {
          return (text: jsonEncode({'error': '需要 talker_id'}), isError: true);
        }
        final res = await MsgHttp.setPushSs(
          setting: (args['setting'] as num?)?.toInt() ?? 1,
          talkerUid: talkerId,
        );
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'add_block_keyword':
      case 'del_block_keyword':
        final kw = args['keyword']?.toString().trim() ?? '';
        if (kw.isEmpty) {
          return (text: jsonEncode({'error': '需要 keyword'}), isError: true);
        }
        final res = action == 'add_block_keyword'
            ? await ImGrpc.keywordBlockingAdd(kw)
            : await ImGrpc.keywordBlockingDelete(kw);
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, 'keyword': kw, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'del_msg_feed':
        final id = args['id'];
        if (id == null) {
          return (text: jsonEncode({'error': '需要通知条目 id'}), isError: true);
        }
        final res = await MsgHttp.delMsgfeed(
          (args['tp'] as num?)?.toInt() ?? 0,
          id,
        );
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'del_sys_msg':
        final id = args['id'];
        if (id == null) {
          return (text: jsonEncode({'error': '需要系统通知 id'}), isError: true);
        }
        final res = await MsgHttp.delSysMsg(id);
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'report_dm':
        if (talkerId <= 0) {
          return (text: jsonEncode({'error': '需要 talker_id'}), isError: true);
        }
        final res = await MsgHttp.imMsgReport(
          accusedUid: talkerId,
          reasonType: (args['reason_type'] as num?)?.toInt() ?? 1,
          reasonDesc: args['reason_desc']?.toString() ?? '',
          comment: {
            'msg_key': args['msg_key']?.toString() ?? '',
            'msg_content': args['content']?.toString() ?? '',
          },
          extra: {'uid': Accounts.main.mid},
        );
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      default:
        return (text: jsonEncode({'error': '不支持的私信通知管理操作: $action'}), isError: true);
    }
  }

  static Future<ToolResultTuple> manageLive(Map<String, dynamic> args) async {
    final action = args['action']?.toString() ?? '';
    final roomId = (args['room_id'] as num?)?.toInt() ?? 0;

    switch (action) {
      case 'like_room':
        if (roomId <= 0) {
          return (text: jsonEncode({'error': '需要 room_id'}), isError: true);
        }
        final res = await LiveHttp.liveLikeReport(
          clickTime: (args['click_time'] as num?)?.toInt() ?? 10,
          roomId: roomId,
          uid: Accounts.main.mid,
          anchorId: args['anchor_id'],
        );
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'wear_medal':
        final medalId = args['medal_id'];
        if (medalId == null) {
          return (text: jsonEncode({'error': '需要 medal_id'}), isError: true);
        }
        final res = await LiveHttp.wearFansMedal(medalId: medalId);
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'take_off_medal':
        final res = await LiveHttp.takeOffFansMedal();
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'del_medal':
        final medalId = args['medal_id'];
        if (medalId == null) {
          return (text: jsonEncode({'error': '需要 medal_id'}), isError: true);
        }
        final res = await LiveHttp.delFansMedal(medalId: medalId);
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'add_shield_keyword':
      case 'del_shield_keyword':
        final kw = args['keyword']?.toString().trim() ?? '';
        if (kw.isEmpty) {
          return (text: jsonEncode({'error': '需要 keyword'}), isError: true);
        }
        final res = action == 'add_shield_keyword'
            ? await LiveHttp.addShieldKeyword(keyword: kw)
            : await LiveHttp.delShieldKeyword(keyword: kw);
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, 'keyword': kw, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'shield_user':
        final uid = (args['uid'] as num?)?.toInt() ?? 0;
        if (uid <= 0 || roomId <= 0) {
          return (text: jsonEncode({'error': '需要 uid 与 room_id'}), isError: true);
        }
        final res = await LiveHttp.liveShieldUser(
          uid: uid,
          roomid: roomId,
          type: (args['shield'] as bool? ?? true) ? 1 : 0,
        );
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'set_silent':
        final res = await LiveHttp.liveSetSilent(
          type: args['silent_type']?.toString() ?? 'level',
          level: (args['level'] as num?)?.toInt() ?? 0,
        );
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      default:
        return (text: jsonEncode({'error': '不支持的直播管理操作: $action'}), isError: true);
    }
  }

  static Future<ToolResultTuple> manageWorkshopAndGarb(
    Map<String, dynamic> args,
  ) async {
    final action = args['action']?.toString() ?? '';
    switch (action) {
      case 'fav_workshop':
      case 'unfav_workshop':
        final itemsId = (args['items_id'] as num?)?.toInt() ?? 0;
        if (itemsId <= 0) {
          return (text: jsonEncode({'error': '需要有效 items_id'}), isError: true);
        }
        final res = await WorkshopHttp.setWorkshopFav(
          itemsId: itemsId,
          fav: action == 'fav_workshop',
        );
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, 'items_id': itemsId, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'toggle_wish':
        final itemsId = (args['items_id'] as num?)?.toInt() ?? 0;
        if (itemsId <= 0) {
          return (text: jsonEncode({'error': '需要有效 items_id'}), isError: true);
        }
        final res = await MallHttp.toggleWishGood(
          itemsId: itemsId,
          wish: args['wish'] as bool? ?? true,
        );
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, 'items_id': itemsId, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'cart_add':
        final itemsId = (args['items_id'] as num?)?.toInt() ?? 0;
        final skuId = (args['sku_id'] as num?)?.toInt() ?? 0;
        if (itemsId <= 0 || skuId <= 0) {
          return (text: jsonEncode({'error': '需要有效 items_id 与 sku_id'}), isError: true);
        }
        final res = await MallHttp.cartAddSku(
          itemsId: itemsId,
          skuId: skuId,
          shopId: (args['shop_id'] as num?)?.toInt() ?? 0,
          count: (args['count'] as num?)?.toInt() ?? 1,
        );
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'cart_del':
        final ids = (args['cart_ids'] as List? ?? const [])
            .map((e) => (e as num).toInt())
            .toList();
        if (ids.isEmpty) {
          return (text: jsonEncode({'error': '需要 cart_ids 列表'}), isError: true);
        }
        final res = await MallHttp.cartDelete(ids);
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'receive_coupon':
        final couponId =
            (args['source_authority_id'] ?? args['coupon_id'])?.toString() ??
            '';
        final sourceId =
            (args['coupon_source_id'] ?? args['source_id'])?.toString() ?? '';
        if (couponId.isEmpty && sourceId.isEmpty) {
          return (text: jsonEncode({'error': '需要 coupon_id / source_id'}), isError: true);
        }
        final res = await MallHttp.receiveCoupon(
          sourceId: sourceId.isNotEmpty ? sourceId : couponId,
          sourceAuthorityId: couponId.isNotEmpty ? couponId : sourceId,
        );
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'cancel_order':
      case 'confirm_receipt':
        final orderId = (args['order_id'] as num?)?.toInt() ?? 0;
        if (orderId <= 0) {
          return (text: jsonEncode({'error': '需要有效 order_id'}), isError: true);
        }
        final res = action == 'cancel_order'
            ? await MallHttp.cancelOrder(orderId)
            : await MallHttp.confirmOrderReceipt(orderId);
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, 'order_id': orderId, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'dress_garb':
        final garbId = args['garb_id']?.toString() ?? '';
        final imageId = args['image_id']?.toString() ?? '';
        if (garbId.isEmpty || imageId.isEmpty) {
          return (text: jsonEncode({'error': '换装需要 garb_id 与 image_id'}), isError: true);
        }
        final res = await GarbHttp.dressSpaceGarb(
          garbId: garbId,
          imageId: imageId,
        );
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      case 'take_off_garb':
        final res = await GarbHttp.takeOffSpaceGarb();
        final ok = res is Success;
        return (
          text: jsonEncode({'success': ok, if (res is Error) 'error': res.errMsg}),
          isError: !ok,
        );

      default:
        return (text: jsonEncode({'error': '不支持的工坊/小店/装扮操作: $action'}), isError: true);
    }
  }
}
