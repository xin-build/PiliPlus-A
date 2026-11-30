import 'dart:collection';
import 'dart:io' show File;

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/grpc/dm.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/danmaku_merge/pakku_clusterer.dart';
import 'package:PiliPlus/utils/danmaku_merge/pinyin_table.dart';
import 'package:PiliPlus/utils/danmaku_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:path/path.dart' as path;

class PlDanmakuController {
  PlDanmakuController(
    this._cid,
    this._plPlayerController,
    this._isFileSource,
  ) : _mergeDanmaku = _plPlayerController.mergeDanmaku;

  final int _cid;
  final PlPlayerController _plPlayerController;
  final bool _mergeDanmaku;
  final bool _isFileSource;
  bool _disposed = false;

  late final _isLogin = Accounts.main.isLogin;

  final Map<int, List<DanmakuElem>> _dmSegMap = HashMap();
  // 已请求的段落标记
  late final Set<int> _requestedSeg = HashSet();

  void dispose() {
    _disposed = true;
    _dmSegMap.clear();
    _requestedSeg.clear();
  }

  Future<void> queryDanmaku(int segmentIndex) async {
    if (_isFileSource) {
      return;
    }
    if (_requestedSeg.contains(segmentIndex)) {
      return;
    }
    _requestedSeg.add(segmentIndex);
    final res = await DmGrpc.dmSegMobile(
      cid: _cid,
      segmentIndex: segmentIndex + 1,
    );

    if (res case Success(:final response)) {
      if (response.state == 1) {
        _plPlayerController.dmState.add(_cid);
      }
      await handleDanmaku(response.elems);
    } else {
      _requestedSeg.remove(segmentIndex);
    }
  }

  Future<void> handleDanmaku(List<DanmakuElem> elems) async {
    if (elems.isEmpty || _disposed) return;

    final filters = _plPlayerController.filters;
    final shouldFilter = filters.count != 0;
    final List<DanmakuElem> filtered = <DanmakuElem>[];

    for (final element in elems) {
      if (_isLogin) {
        element.isSelf = element.midHash == _plPlayerController.midHash;
      }

      if (!element.isSelf && shouldFilter && filters.remove(element)) {
        continue;
      }
      filtered.add(element);
    }

    if (filtered.isEmpty || _disposed) return;

    if (!_mergeDanmaku) {
      for (final element in filtered) {
        final int pos = element.progress ~/ 100; //每0.1秒存储一次
        (_dmSegMap[pos] ??= []).add(element);
      }
      return;
    }

    final inputs = <DanmakuMergeInput>[
      for (int i = 0; i < filtered.length; i++)
        DanmakuMergeInput(
          id: i,
          progressMs: filtered[i].progress,
          mode: filtered[i].mode,
          content: filtered[i].content,
          isSelf: filtered[i].isSelf,
        ),
    ];
    final config = DanmakuMergeConfig(
      smartMerge: Pref.danmakuMergeSmart,
      windowMs: Pref.danmakuMergeWindowSec * 1000,
      sensitivity: Pref.danmakuMergeSensitivity,
      enablePinyin: Pref.danmakuMergeEnablePinyin,
    );
    final pinyinDict = config.enablePinyin
        ? await PinyinTable.loadAssetDictionary()
        : null;
    final clusters = await PakkuDanmakuMerger.mergeBatch(
      inputs,
      config,
      pinyinDict: pinyinDict,
    );
    if (_disposed) return;

    for (final cluster in clusters) {
      if (cluster.representativeId < 0 ||
          cluster.representativeId >= filtered.length) {
        continue;
      }
      final element = filtered[cluster.representativeId]..count = cluster.count;
      final int pos = element.progress ~/ 100;
      (_dmSegMap[pos] ??= []).add(element);
    }
  }

  List<DanmakuElem>? getCurrentDanmaku(int progress) {
    if (_isFileSource) {
      initFileDmIfNeeded();
    } else {
      final int segmentIndex = DmUtils.calcSegment(progress);
      if (!_requestedSeg.contains(segmentIndex)) {
        queryDanmaku(segmentIndex);
        return null;
      }
    }
    return _dmSegMap[progress ~/ 100];
  }

  bool _fileDmLoaded = false;

  void initFileDmIfNeeded() {
    if (_fileDmLoaded) return;
    _fileDmLoaded = true;
    _initFileDm();
  }

  @pragma('vm:notify-debugger-on-exception')
  Future<void> _initFileDm() async {
    try {
      final file = File(
        path.join(
          (_plPlayerController.dataSource as FileSource).dir,
          PathUtils.danmakuName,
        ),
      );
      if (!file.existsSync()) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return;
      final elem = DmSegMobileReply.fromBuffer(bytes).elems;
      handleDanmaku(elem);
    } catch (e, s) {
      Utils.reportError(e, s);
    }
  }
}
