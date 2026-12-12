import 'package:PiliPlus/grpc/bilibili/app/archive/middleware/v1.pb.dart';
import 'package:PiliPlus/grpc/bilibili/app/listener/v1.pb.dart';
import 'package:PiliPlus/grpc/bilibili/pagination.pb.dart';
import 'package:PiliPlus/grpc/grpc_req.dart';
import 'package:PiliPlus/grpc/url.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:fixnum/fixnum.dart';

abstract final class AudioGrpc {
  static Future<LoadingState<PlayURLResp>> audioPlayUrl({
    required Int64 oid,
    required List<Int64> subId,
    required int itemType,
    int qn = 80,
    int fnval = 4048,
  }) {
    return GrpcReq.request(
      GrpcUrl.audioPlayUrl,
      PlayURLReq(
        item: PlayItem(
          oid: oid,
          subId: subId,
          itemType: itemType,
        ),
        playerArgs: PlayerArgs(
          qn: Int64(qn),
          fnval: Int64(fnval),
          forceHost: Int64.TWO,
          voiceBalance: Int64.ONE,
        ),
      ),
      PlayURLResp.fromBuffer,
    );
  }

  static Future<LoadingState<PlaylistResp>> audioPlayList({
    PlaylistSource? from,
    required Int64 id,
    Int64? oid,
    List<Int64>? subId,
    int? itemType,
    PageOption? pageOpt,
    Int64? extraId,
    String? next,
    int qn = 80,
    int fnval = 4048,
    ListOrder order = ListOrder.ORDER_NORMAL,
  }) {
    return GrpcReq.request(
      GrpcUrl.audioPlayList,
      PlaylistReq(
        from: from,
        id: id,
        anchor: PlayItem(
          oid: oid,
          subId: subId,
          itemType: itemType,
        ),
        pageOpt: pageOpt,
        playerArgs: PlayerArgs(
          qn: Int64(qn),
          fnval: Int64(fnval),
          forceHost: Int64.TWO,
          voiceBalance: Int64.ONE,
        ),
        extraId: extraId,
        sortOpt: SortOption(order: order),
        pagination: Pagination(pageSize: 20, next: next),
      ),
      PlaylistResp.fromBuffer,
    );
  }

  static Future<LoadingState<ThumbUpResp>> audioThumbUp({
    required Int64 oid,
    required List<Int64> subId,
    required int itemType,
    required ThumbUpReq_ThumbType type,
  }) {
    return GrpcReq.request(
      GrpcUrl.audioThumbUp,
      ThumbUpReq(
        item: PlayItem(
          oid: oid,
          itemType: itemType,
          subId: subId,
        ),
        action: type,
      ),
      ThumbUpResp.fromBuffer,
    );
  }

  static Future<LoadingState<TripleLikeResp>> audioTripleLike({
    required Int64 oid,
    required List<Int64> subId,
    required int itemType,
  }) {
    return GrpcReq.request(
      GrpcUrl.audioTripleLike,
      TripleLikeReq(
        item: PlayItem(
          oid: oid,
          subId: subId,
          itemType: itemType,
        ),
      ),
      TripleLikeResp.fromBuffer,
    );
  }

  static Future<LoadingState<CoinAddResp>> audioCoinAdd({
    required Int64 oid,
    required List<Int64> subId,
    required int itemType,
    required int num,
    bool thumbUp = false,
  }) {
    return GrpcReq.request(
      GrpcUrl.audioCoinAdd,
      CoinAddReq(
        item: PlayItem(
          oid: oid,
          subId: subId,
          itemType: itemType,
        ),
        num: num,
        thumbUp: thumbUp,
      ),
      CoinAddResp.fromBuffer,
    );
  }

  static Future<LoadingState<PickFeedResp>> pickFeed({
    Int64? offset,
  }) {
    return GrpcReq.request(
      GrpcUrl.audioPickFeed,
      PickFeedReq(offset: offset),
      PickFeedResp.fromBuffer,
    );
  }

  static Future<LoadingState<PickCardDetailResp>> pickCardDetail({
    required Int64 cardId,
    required Int64 pickId,
  }) {
    return GrpcReq.request(
      GrpcUrl.audioPickCardDetail,
      PickCardDetailReq(cardId: cardId, pickId: pickId),
      PickCardDetailResp.fromBuffer,
    );
  }

  static Future<LoadingState<RcmdPlaylistResp>> rcmdPlaylist({
    RcmdPlaylistReq_RcmdFrom from = RcmdPlaylistReq_RcmdFrom.INDEX_ENTRY,
    Int64? id,
    bool needHistory = true,
    bool needTopCards = true,
    String next = '',
    int pageSize = 20,
    int qn = 64,
    int fnval = 4048,
  }) {
    return GrpcReq.request(
      GrpcUrl.audioRcmdPlaylist,
      RcmdPlaylistReq(
        from: from,
        id: id,
        needHistory: needHistory,
        needTopCards: needTopCards,
        page: Pagination(pageSize: pageSize, next: next),
        playerArgs: PlayerArgs(
          qn: Int64(qn),
          fnval: Int64(fnval),
          forceHost: Int64.TWO,
          voiceBalance: Int64.ONE,
        ),
      ),
      RcmdPlaylistResp.fromBuffer,
    );
  }

  static Future<LoadingState<PlayHistoryResp>> playHistory({
    String next = '',
    int pageSize = 20,
    Int64? localTodayZero,
  }) {
    return GrpcReq.request(
      GrpcUrl.audioPlayHistory,
      PlayHistoryReq(
        pagination: Pagination(pageSize: pageSize, next: next),
        localTodayZero: localTodayZero,
      ),
      PlayHistoryResp.fromBuffer,
    );
  }

  static Future<LoadingState<FavFolderListResp>> favFolderList({
    List<int>? folderTypes,
  }) {
    return GrpcReq.request(
      GrpcUrl.audioFavFolderList,
      FavFolderListReq(folderTypes: folderTypes),
      FavFolderListResp.fromBuffer,
    );
  }

  static Future<LoadingState<FavFolderDetailResp>> favFolderDetail({
    required Int64 fid,
    required int folderType,
    FavItem? lastItem,
    int pageSize = 20,
    bool needFolderInfo = true,
  }) {
    return GrpcReq.request(
      GrpcUrl.audioFavFolderDetail,
      FavFolderDetailReq(
        fid: fid,
        folderType: folderType,
        lastItem: lastItem,
        pageSize: pageSize,
        needFolderInfo: needFolderInfo,
      ),
      FavFolderDetailResp.fromBuffer,
    );
  }

  static Future<LoadingState<MainFavMusicMenuListResp>> mainFavMusicMenuList({
    int tabType = 0,
    String offset = '',
  }) {
    return GrpcReq.request(
      GrpcUrl.audioMainFavMusicMenuList,
      MainFavMusicMenuListReq(tabType: tabType, offset: offset),
      MainFavMusicMenuListResp.fromBuffer,
    );
  }

  static Future<LoadingState<MedialistResp>> medialist({
    required Int64 listType,
    required Int64 bizId,
    String offset = '',
  }) {
    return GrpcReq.request(
      GrpcUrl.audioMedialist,
      MedialistReq(listType: listType, bizId: bizId, offset: offset),
      MedialistResp.fromBuffer,
    );
  }

  static Future<LoadingState<PlaylistResp>> playlistAdd({
    required List<PlayItem> items,
    PlayItem? after,
    bool head = false,
    bool tail = false,
  }) {
    return GrpcReq.request(
      GrpcUrl.audioPlaylistAdd,
      PlaylistAddReq(
        items: items,
        after: after,
        head: after == null && head ? true : null,
        tail: after == null && !head && tail ? true : null,
      ),
      PlaylistResp.fromBuffer,
    );
  }

  static Future<LoadingState<PlaylistResp>> playlistDel({
    List<PlayItem>? items,
    bool truncate = false,
  }) {
    return GrpcReq.request(
      GrpcUrl.audioPlaylistDel,
      PlaylistDelReq(items: items, truncate: truncate),
      PlaylistResp.fromBuffer,
    );
  }

  static Future<LoadingState<PlayHistoryResp>> playHistoryDel({
    List<PlayItem>? items,
    bool truncate = false,
  }) {
    return GrpcReq.request(
      GrpcUrl.audioPlayHistoryDel,
      PlayHistoryDelReq(items: items, truncate: truncate),
      PlayHistoryResp.fromBuffer,
    );
  }

  static Future<LoadingState<EventResp>> playHistoryAdd({
    required PlayItem item,
    Int64? progress,
    Int64? duration,
    int playStyle = 0,
  }) {
    return GrpcReq.request(
      GrpcUrl.audioPlayHistoryAdd,
      PlayHistoryAddReq(
        item: item,
        progress: progress,
        duration: duration,
        playStyle: playStyle,
      ),
      EventResp.fromBuffer,
    );
  }
}
