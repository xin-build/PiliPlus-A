import 'dart:convert';
import 'dart:math' show max;

import 'package:PiliPlus/ai_agent/tools/workspace_file_tools.dart';
import 'package:PiliPlus/grpc/dm.dart';
import 'package:PiliPlus/http/dynamics.dart';
import 'package:PiliPlus/http/fan.dart';
import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/follow.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/mall.dart';
import 'package:PiliPlus/http/pgc.dart';
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/http/share.dart';
import 'package:PiliPlus/http/sponsor_block.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/episode.dart' as pgc;
import 'package:PiliPlus/models_new/video/video_detail/page.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/services/share_card_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:collection/collection.dart';
import 'package:dio/dio.dart';
import 'package:get/get.dart';

/// 为 AI Agent 提供的深层 B 站生态能力扩展实现：
/// - 真字幕文本抓取与保存 + 15秒高能弹幕密度切片 + SponsorBlock 跳过片段
/// - 短链重定向 (`b23.tv`) + 专栏文章/图文动态全文解析
/// - 番剧追番/时间表 (`bili_pgc_bangumi`)
/// - 会员购商品检索与详情 (`bili_mall_query`)
/// - 关注/粉丝/互关图谱查询 (`bili_get_follow_and_fans`)
/// - 离线视频下载管理与入队 (`bili_download_video`)
/// - 官方分享卡片/QQ小程序 Ark 载荷生成 (`bili_generate_share_card`)
abstract final class BilibiliExtraTools {
  static String _fmtTime(num sec) {
    final s = sec.round().clamp(0, 86400);
    final m = (s ~/ 60).toString().padLeft(2, '0');
    final r = (s % 60).toString().padLeft(2, '0');
    return '$m:$r';
  }

  static Future<Map<String, dynamic>> fetchDanmakuSubtitleAndSponsor({
    required String bvid,
    required int aid,
    int segmentIndex = 1,
    int danmakuLimit = 40,
    bool fetchSubtitle = true,
    double? subStartSec,
    double? subEndSec,
    int maxChars = 6000,
    String? saveTranscriptPath,
  }) async {
    final introRes = await VideoHttp.videoIntro(bvid: bvid);
    if (introRes is! Success) {
      return {'error': (introRes as Error).errMsg};
    }
    final detail = (introRes as Success).response;
    final cid = detail.cid ?? detail.pages?.firstOrNull?.cid ?? 0;
    if (cid <= 0) {
      return {'error': '无法获取有效分P cid'};
    }

    ({String total, String count})? online;
    List<Map<String, dynamic>> danmakuSample = const [];
    List<Map<String, dynamic>> danmakuHotspots = const [];
    List<Map<String, dynamic>> subtitlesMeta = const [];
    List<dynamic> subtitleUrls = const [];
    List<Map<String, dynamic>> sponsorSegments = const [];
    String? aiSummary;

    await Future.wait([
      VideoHttp.onlineTotalDetailed(aid: aid, bvid: bvid, cid: cid)
          .then((r) {
            if (r case Success(:final response)) online = response;
          })
          .catchError((_) {}),
      DmGrpc.dmSegMobile(cid: cid, segmentIndex: segmentIndex)
          .then((r) {
            if (r case Success(:final response)) {
              final allElems = response.elems;
              danmakuSample = allElems.take(danmakuLimit).map((e) {
                return {
                  'progress_sec': (e.progress / 1000.0).toStringAsFixed(1),
                  'content': e.content,
                  'weight': e.weight,
                };
              }).toList();

              // 15 秒滑窗统计弹幕密度，定位高能时刻
              final bins = <int, List<String>>{};
              for (final e in allElems) {
                final bucket = (e.progress ~/ 15000) * 15;
                (bins[bucket] ??= <String>[]).add(e.content);
              }
              final sorted = bins.entries.toList()
                ..sort((a, b) => b.value.length.compareTo(a.value.length));
              danmakuHotspots = sorted.take(5).map((entry) {
                return {
                  'window': '${_fmtTime(entry.key)}~${_fmtTime(entry.key + 15)}',
                  'start_sec': entry.key,
                  'count': entry.value.length,
                  'samples': entry.value.take(4).toList(),
                };
              }).toList();
            }
          })
          .catchError((_) {}),
      DmGrpc.dmView(aid, cid)
          .then((r) {
            if (r case Success(:final response)) {
              final subs = DmGrpc.dmViewToSubtitle(response) ?? const [];
              subtitlesMeta = subs
                  .map(
                    (s) => {
                      'lan': s.lan,
                      'lan_doc': s.lanDoc,
                      'is_ai': s.isAi,
                      'url': s.subtitleUrl,
                    },
                  )
                  .toList();
              subtitleUrls = subs;
            }
          })
          .catchError((_) {}),
      VideoHttp.aiConclusion(
        bvid: bvid,
        cid: cid,
        upMid: detail.owner?.mid,
      ).then((r) {
        if (r case Success(:final response)) {
          aiSummary = response.modelResult?.summary;
        }
      }).catchError((_) {}),
      SponsorBlock.getSkipSegments(bvid: bvid, cid: cid)
          .then((r) {
            if (r case Success(:final response)) {
              sponsorSegments = response
                  .map(
                    (s) {
                      final startSec =
                          s.segment.isNotEmpty ? s.segment.first / 1000.0 : 0.0;
                      final endSec =
                          s.segment.length > 1 ? s.segment[1] / 1000.0 : startSec;
                      return {
                        'category': s.category,
                        'start_sec': startSec,
                        'end_sec': endSec,
                        'window': '${_fmtTime(startSec)}~${_fmtTime(endSec)}',
                        'votes': s.votes,
                      };
                    },
                  )
                  .toList();
            }
          })
          .catchError((_) {}),
    ]);

    String? transcriptText;
    String? savedTranscriptUri;
    int transcriptLineCount = 0;

    if (fetchSubtitle && subtitlesMeta.isNotEmpty) {
      final rawUrl = subtitlesMeta.first['url']?.toString() ?? '';
      if (rawUrl.isNotEmpty) {
        final fullUrl = rawUrl.startsWith('//') ? 'https:$rawUrl' : rawUrl;
        try {
          final subRes = await Request()
              .get(fullUrl, options: Options(responseType: ResponseType.json))
              .timeout(const Duration(seconds: 6));
          final data = subRes.data is String
              ? jsonDecode(subRes.data as String)
              : subRes.data;
          if (data is Map && data['body'] is List) {
            final lines = <String>[];
            for (final item in data['body'] as List) {
              if (item is! Map) continue;
              final from = (item['from'] as num?)?.toDouble() ?? 0.0;
              if (subStartSec != null && from < subStartSec) continue;
              if (subEndSec != null && from > subEndSec) continue;
              final text = item['content']?.toString().trim() ?? '';
              if (text.isEmpty) continue;
              lines.add('[${_fmtTime(from)}] $text');
            }
            transcriptLineCount = lines.length;
            final joined = lines.join('\n');
            if (saveTranscriptPath != null &&
                saveTranscriptPath.trim().isNotEmpty &&
                joined.isNotEmpty) {
              final writeOut = await WorkspaceFileTools.writeFile({
                'path': saveTranscriptPath.trim(),
                'content': '# ${detail.title} ($bvid)\n\n$joined\n',
                'mode': 'overwrite',
              });
              final decoded = jsonDecode(writeOut);
              if (decoded is Map && decoded['success'] == true) {
                savedTranscriptUri = decoded['uri']?.toString();
              }
            }
            transcriptText = joined.length > maxChars
                ? '${joined.substring(0, maxChars)}\n...（共 $transcriptLineCount 行，已截断；可用 save_transcript_path 导出或指定 sub_start_sec/sub_end_sec 分段读取）'
                : joined;
          }
        } catch (_) {}
      }
    }

    return {
      'bvid': bvid,
      'aid': aid,
      'cid': cid,
      'title': detail.title,
      'tname': detail.resolvedTname,
      if (online != null)
        'online_watching': {
          'total': online!.total,
          'web_count': online!.count,
        },
      if (aiSummary != null && aiSummary!.isNotEmpty) 'ai_summary': aiSummary,
      if (sponsorSegments.isNotEmpty) 'sponsor_segments': sponsorSegments,
      if (danmakuHotspots.isNotEmpty) 'danmaku_hotspots': danmakuHotspots,
      'subtitles': subtitlesMeta,
      'subtitle_track_count': subtitleUrls.length,
      if (transcriptText != null && transcriptText.isNotEmpty) ...{
        'transcript_line_count': transcriptLineCount,
        'transcript_text': transcriptText,
      },
        'saved_transcript_uri': ?savedTranscriptUri,
      'danmaku_segment': segmentIndex,
      'danmaku_sample_count': danmakuSample.length,
      'danmaku_samples': danmakuSample,
    };
  }

  static Future<Map<String, dynamic>> readArticleOrDynamic(
    Map<String, dynamic> args,
  ) async {
    var target = (args['url_or_id'] ?? args['dyn_id'] ?? args['cv_id'] ?? '')
        .toString()
        .trim();
    if (target.isEmpty) {
      return {'error': '请提供 b23.tv 短链、opus/专栏链接、cv 号或动态 ID'};
    }

    String? resolvedUrl;
    if (target.contains('b23.tv')) {
      final urlMatch = RegExp(r'https?://[^\s]+').firstMatch(target);
      final shortUrl = urlMatch?.group(0) ?? target;
      try {
        final res = await Request().get(
          shortUrl,
          options: Options(
            followRedirects: false,
            validateStatus: (s) => s != null && s < 400,
          ),
        );
        resolvedUrl = res.headers.value('location') ?? shortUrl;
        target = resolvedUrl;
      } catch (_) {}
    }

    final cvMatch = RegExp(r'cv(\d+)', caseSensitive: false).firstMatch(target);
    if (cvMatch != null) {
      final cvId = int.parse(cvMatch.group(1)!);
      final res = await DynamicsHttp.articleView(cvId: cvId);
      if (res case Success(:final response)) {
        final paragraphs = <String>[];
        for (final op in (response.ops ?? const [])) {
          if (op.insert is String) {
            final text = (op.insert as String).trim();
            if (text.isNotEmpty) paragraphs.add(text);
          }
        }
        final fullBody = paragraphs.isNotEmpty
            ? paragraphs.join('\n')
            : (response.content ?? '');
        return {
          'kind': 'article',
          'cv_id': cvId,
          'resolved_url': ?resolvedUrl,
          'title': response.title,
          'author': response.author?.name,
          'dyn_id': response.dynIdStr,
          'content': fullBody.length > 6000
              ? '${fullBody.substring(0, 6000)}...'
              : fullBody,
        };
      }
      return {'error': (res as Error).errMsg};
    }

    final opusMatch = RegExp(r'opus/(\d+)').firstMatch(target);
    final rawNum = opusMatch?.group(1) ??
        RegExp(r'(\d{6,})').firstMatch(target)?.group(1) ??
        target;
    if (opusMatch != null) {
      final res = await DynamicsHttp.opusDetail(opusId: rawNum);
      if (res case Success(:final response)) {
        final mod = response.modules.moduleDynamic;
        final opus = mod?.major?.opus;
        return {
          'kind': 'opus',
          'id': rawNum,
          'resolved_url': ?resolvedUrl,
          'author': response.modules.moduleAuthor?.name,
          'mid': response.modules.moduleAuthor?.mid,
          'title': opus?.title,
          'text': opus?.summary?.text ?? mod?.desc?.text ?? '',
        };
      }
    }

    final dynRes = await DynamicsHttp.dynamicDetail(id: rawNum);
    if (dynRes case Success(:final response)) {
      final mod = response.modules.moduleDynamic;
      final bvMatch = RegExp(r'BV[0-9A-Za-z]{10}').firstMatch(target);
      return {
        'kind': 'dynamic',
        'id': response.idStr,
        'resolved_url': ?resolvedUrl,
        if (bvMatch != null) 'bvid': bvMatch.group(0),
        'author': response.modules.moduleAuthor?.name,
        'mid': response.modules.moduleAuthor?.mid,
        'desc': mod?.desc?.text,
        'archive_title': mod?.major?.archive?.title,
        'archive_bvid': mod?.major?.archive?.bvid,
      };
    }

    return {
      'resolved_url': ?resolvedUrl,
      'error': (dynRes as Error).errMsg,
    };
  }

  static Future<Map<String, dynamic>> pgcBangumi(
    Map<String, dynamic> args, {
    required bool allowWrite,
  }) async {
    final mode = args['mode']?.toString() ?? 'timeline';
    switch (mode) {
      case 'timeline':
        final types = (args['types'] as num?)?.toInt() ?? 1;
        final res = await PgcHttp.pgcTimeline(
          types: types,
          before: 1,
          after: 3,
        );
        if (res case Success(:final response)) {
          return {
            'mode': 'timeline',
            'days': (response ?? const []).map((d) {
              return {
                'date': d.date,
                'is_today': d.isToday == 1,
                'episodes': (d.episodes ?? const []).take(15).map((e) {
                  return {
                    'season_id': e.seasonId,
                    'episode_id': e.episodeId,
                    'title': e.title,
                    'pub_index': e.pubIndex,
                    'pub_time': e.pubTime,
                  };
                }).toList(),
              };
            }).toList(),
          };
        }
        return {'error': (res as Error).errMsg};

      case 'my_follows':
        if (!Accounts.main.isLogin) return {'error': '未登录 B 站账号'};
        final type = (args['pgc_type'] as num?)?.toInt() ?? 1; // 1追番 2追剧
        final res = await FavHttp.favPgc(type: type, pn: 1);
        if (res case Success(:final response)) {
          return {
            'mode': 'my_follows',
            'total': response.total ?? 0,
            'items': (response.list ?? const []).take(20).map((it) {
              return {
                'season_id': it.seasonId,
                'title': it.title,
                'badge': it.badge,
                'progress': it.progress,
                'is_finish': it.isFinish == 1,
                'latest_ep': it.newEp?.indexShow,
              };
            }).toList(),
          };
        }
        return {'error': (res as Error).errMsg};

      case 'detail':
        final seasonId = (args['season_id'] as num?)?.toInt();
        final epId = (args['ep_id'] as num?)?.toInt();
        final res = await SearchHttp.pgcInfo(seasonId: seasonId, epId: epId);
        if (res case Success(:final response)) {
          return {
            'mode': 'detail',
            'season_id': response.seasonId,
            'title': response.title,
            'subtitle': response.subtitle,
            'evaluate': response.evaluate,
            'rating_score': response.rating?.score,
            'latest': response.newEp?.desc,
            'episode_count': response.episodes?.length ?? 0,
          };
        }
        return {'error': (res as Error).errMsg};

      case 'follow':
      case 'unfollow':
        if (!allowWrite) return {'error': '当前未开放番剧订阅写权限'};
        if (!Accounts.main.isLogin) return {'error': '未登录 B 站账号'};
        final seasonId = (args['season_id'] as num?)?.toInt();
        if (seasonId == null || seasonId <= 0) {
          return {'error': '请提供有效的 season_id'};
        }
        final res = mode == 'follow'
            ? await VideoHttp.pgcAdd(seasonId: seasonId)
            : await VideoHttp.pgcDel(seasonId: seasonId);
        if (res case Success(:final response)) {
          return {'success': true, 'season_id': seasonId, 'message': response};
        }
        return {'success': false, 'error': (res as Error).errMsg};

      default:
        return {'error': '未知模式: $mode'};
    }
  }

  static Future<Map<String, dynamic>> queryMall(
    Map<String, dynamic> args,
  ) async {
    final mode = args['mode']?.toString() ?? 'search';
    final limit = ((args['limit'] as num?)?.toInt() ?? 12).clamp(1, 30);
    switch (mode) {
      case 'detail':
        final itemsId = (args['items_id'] as num?)?.toInt() ?? 0;
        if (itemsId <= 0) return {'error': '请提供有效的 items_id'};
        final res = await MallHttp.getItemDetail(itemsId);
        if (res case Success(:final response)) {
          return {
            'items_id': response.itemsId,
            'name': response.name,
            'price': response.priceDesc,
            'max_price': response.maxPriceDesc,
            'shop_id': response.shopId,
            'shop_name': response.shopName,
            'delivery': response.deliveryDesc,
            'skus': response.skus
                .take(15)
                .map((s) => {'sku_id': s.skuId, 'name': s.specLabel, 'price': s.priceDesc, 'stock': s.stock})
                .toList(),
            'attachments_count': response.attachments.length,
          };
        }
        return {'error': (res as Error).errMsg};

      case 'wishlist':
        if (!Accounts.main.isLogin) return {'error': '未登录 B 站账号'};
        final res = await MallHttp.favGoods(page: 1, pageSize: limit);
        if (res case Success(:final response)) {
          return {
            'count': response.length,
            'items': response
                .take(limit)
                .map((g) => {'items_id': g.itemsId, 'name': g.name, 'price': g.priceDesc, 'shop': g.shopName})
                .toList(),
          };
        }
        return {'error': (res as Error).errMsg};

      case 'recommend':
        final res = await MallHttp.homeFeedList(pageNum: 1, pageSize: limit);
        if (res case Success(:final response)) {
          return {
            'count': response.length,
            'items': response
                .take(limit)
                .map((g) => {'items_id': g.itemsId, 'name': g.name, 'price': g.priceDesc, 'shop': g.shopName, 'sub_type': g.subType})
                .toList(),
          };
        }
        return {'error': (res as Error).errMsg};

      default:
        final keyword = args['keyword']?.toString() ?? '手办';
        final shopId = args['shop_id']?.toString();
        final res = await MallHttp.searchGoods(
          keyword: keyword,
          pageSize: limit,
          shopId: shopId,
        );
        if (res case Success(:final response)) {
          return {
            'keyword': keyword,
            'count': response.length,
            'items': response
                .take(limit)
                .map((g) => {'items_id': g.itemsId, 'name': g.name, 'price': g.priceDesc, 'shop': g.shopName, 'shop_id': g.shopId})
                .toList(),
          };
        }
        return {'error': (res as Error).errMsg};
    }
  }

  static Future<Map<String, dynamic>> queryFollowAndFans(
    Map<String, dynamic> args,
  ) async {
    if (!Accounts.main.isLogin) return {'error': '未登录 B 站账号'};
    final mode = args['mode']?.toString() ?? 'followings';
    final vmid = (args['mid'] as num?)?.toInt() ?? Accounts.main.mid;
    final page = ((args['page'] as num?)?.toInt() ?? 1).clamp(1, 50);
    final limit = ((args['limit'] as num?)?.toInt() ?? 20).clamp(1, 50);
    final res = mode == 'fans'
        ? await FanHttp.fans(vmid: vmid, pn: page, ps: limit)
        : await FollowHttp.followings(vmid: vmid, pn: page, ps: limit);
    if (res case Success(:final response)) {
      return {
        'mode': mode,
        'vmid': vmid,
        'total': response.total ?? 0,
        'users': (response.list ?? const []).map((u) {
          return {
            'mid': u.mid,
            'uname': u.uname,
            'sign': u.sign,
            'is_mutual': u.attribute == 6,
            'attribute': u.attribute,
          };
        }).toList(),
      };
    }
    return {'error': (res as Error).errMsg};
  }

  static Future<Map<String, dynamic>> manageDownloads(
    Map<String, dynamic> args, {
    required bool allowWrite,
  }) async {
    final svc = Get.isRegistered<DownloadService>()
        ? Get.find<DownloadService>()
        : null;
    if (svc == null) {
      return {
        'service_registered': false,
        'message': '当前运行模式未挂载 DownloadService',
      };
    }
    await svc.waitForInitialization;
    final action = args['action']?.toString() ?? 'status';
    if (action == 'download_video') {
      if (!allowWrite) return {'error': '当前模式不允许发起下载写操作'};
      final bvid = args['bvid']?.toString() ?? '';
      if (bvid.isEmpty) return {'error': '请提供有效 bvid'};
      final introRes = await VideoHttp.videoIntro(bvid: bvid);
      if (introRes is! Success) return {'error': (introRes as Error).errMsg};
      final detail = (introRes as Success).response;
      final pageNum = max(1, (args['page'] as num?)?.toInt() ?? 1);
      final pages = detail.pages ?? const <Part>[];
      if (pages.isEmpty) return {'error': '未找到分P信息'};
      final part = pageNum <= pages.length ? pages[pageNum - 1] : pages.first;
      final qCode = (args['quality_code'] as num?)?.toInt() ?? 80;
      svc.downloadVideo(
        page: part,
        videoDetail: detail,
        videoQuality: VideoQuality.fromCode(qCode),
      );
      return {
        'success': true,
        'bvid': bvid,
        'title': detail.title,
        'part_title': part.part,
        'quality_code': qCode,
      };
    }

    if (action == 'download_bangumi') {
      if (!allowWrite) return {'error': '当前模式不允许发起下载写操作'};
      final seasonId = (args['season_id'] as num?)?.toInt();
      final epId = (args['ep_id'] as num?)?.toInt();
      if ((seasonId == null || seasonId <= 0) && (epId == null || epId <= 0)) {
        return {'error': '下载番剧分集请提供 season_id 或 ep_id'};
      }
      final res = await SearchHttp.pgcInfo(seasonId: seasonId, epId: epId);
      if (res is! Success) return {'error': (res as Error).errMsg};
      final pgcInfo = (res as Success).response;
      final episodes = pgcInfo.episodes ?? const <pgc.EpisodeItem>[];
      if (episodes.isEmpty) return {'error': '该番剧暂无可下载分集'};
      final epIdxParam = ((args['episode_index'] as num?)?.toInt() ?? 1) - 1;
      var targetIdx = epId != null && epId > 0
          ? episodes.indexWhere((e) => e.epId == epId)
          : epIdxParam.clamp(0, episodes.length - 1);
      if (targetIdx < 0) targetIdx = 0;
      final targetEp = episodes[targetIdx];
      if (targetEp.cid == null) return {'error': '所选分集缺少 cid'};
      final qCode = (args['quality_code'] as num?)?.toInt() ?? 80;
      svc.downloadBangumi(
        index: targetIdx,
        pgcItem: pgcInfo,
        episode: targetEp,
        quality: VideoQuality.fromCode(qCode),
      );
      return {
        'success': true,
        'title': pgcInfo.title,
        'ep_id': targetEp.epId,
        'ep_title': targetEp.longTitle ?? targetEp.title,
        'quality_code': qCode,
      };
    }

    if (action == 'cancel') {
      if (!allowWrite) return {'error': '当前模式不允许取消下载'};
      final isDelete = args['is_delete'] as bool? ?? false;
      await svc.cancelDownload(isDelete: isDelete, downloadNext: true);
      return {'success': true, 'action': 'cancel', 'is_delete': isDelete};
    }

    if (action == 'delete') {
      if (!allowWrite) return {'error': '当前模式不允许删除缓存'};
      final cid = (args['cid'] as num?)?.toInt();
      final bvid = args['bvid']?.toString() ?? '';
      final inQueue = svc.waitDownloadQueue.firstWhereOrNull(
        (e) =>
            (cid != null && e.cid == cid) ||
            (bvid.isNotEmpty && e.bvid == bvid),
      );
      if (inQueue != null) {
        await svc.deleteDownload(entry: inQueue, removeQueue: true);
        return {'success': true, 'deleted_from': 'queue', 'cid': inQueue.cid};
      }
      final inDone = svc.downloadList.firstWhereOrNull(
        (e) =>
            (cid != null && e.cid == cid) ||
            (bvid.isNotEmpty && e.bvid == bvid),
      );
      if (inDone != null) {
        await svc.deleteDownload(entry: inDone, removeList: true);
        return {'success': true, 'deleted_from': 'list', 'cid': inDone.cid};
      }
      final cur = svc.curDownload.value;
      if (cur != null &&
          ((cid != null && cur.cid == cid) ||
              (bvid.isNotEmpty && cur.bvid == bvid))) {
        await svc.cancelDownload(isDelete: true, downloadNext: true);
        return {'success': true, 'deleted_from': 'current', 'cid': cur.cid};
      }
      return {'success': false, 'error': '未找到匹配的下载任务 (请传入 cid 或 bvid)'};
    }

    return {
      'service_registered': true,
      'queued_count': svc.waitDownloadQueue.length,
      'completed_count': svc.downloadList.length,
      'current': svc.curDownload.value == null
          ? null
          : {
              'title': svc.curDownload.value!.title,
              'bvid': svc.curDownload.value!.bvid,
              'status': svc.curDownload.value!.status.name,
              'downloaded_bytes': svc.curDownload.value!.downloadedBytes,
              'total_bytes': svc.curDownload.value!.totalBytes,
            },
      'recent_downloads': svc.downloadList
          .take(15)
          .map(
            (e) => {
              'title': e.title,
              'bvid': e.bvid,
              'cid': e.cid,
              'completed': e.isCompleted,
              'quality': e.qualityPithyDescription,
            },
          )
          .toList(),
    };
  }

  static Future<Map<String, dynamic>> generateShareCard(
    Map<String, dynamic> args,
  ) async {
    final bvid = args['bvid']?.toString() ?? '';
    final aid = (args['aid'] as num?)?.toInt() ??
        (bvid.isNotEmpty ? IdUtils.bv2av(bvid) : null);
    final channel = args['channel']?.toString() ?? ShareHttp.channelQq;
    final title = args['title']?.toString() ?? '';
    final originUrl = args['url']?.toString() ??
        (bvid.isNotEmpty ? 'https://www.bilibili.com/video/$bvid' : '');

    final cardRes = await ShareHttp.fetchOfficialShareCard(
      aid: aid,
      bvid: bvid.isNotEmpty ? bvid : null,
      channel: channel,
      fallbackTitle: title,
      fallbackLink: originUrl,
    );
    if (cardRes case Success(:final response)) {
      return {
        'channel': response.channel,
        'title': response.title,
        'content': response.content,
        'link': response.link,
        'picture': response.picture,
        'mini_program_text': ShareCardService.buildMiniProgramCardText(response),
        'qq_ark_json': ShareCardService.buildQqArkPayloadJson(response),
        if (originUrl.isNotEmpty)
          'desktop_qq_connect_url':
              ShareCardService.buildDesktopQqConnectUrl(response),
      };
    }
    return {'error': (cardRes as Error).errMsg};
  }
}
