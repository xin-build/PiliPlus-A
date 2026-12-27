typedef SponsorBlockServerPreset = ({String name, String url, String desc});

abstract final class SponsorBlockApi {
  static const String server = 'https://bsb-mesh01.mumudada.xyz';
  static const String bsbUrl = 'https://github.com/MUMU-DADA/bsb-mesh';

  /// Former official BilibiliSponsorBlock hosts that stopped serving.
  static const Set<String> deprecatedServers = {
    'https://www.bsbsb.top',
    'https://bsbsb.top',
  };

  /// Built-in community / decentralized anchor nodes supporting the BSB v1 API.
  static const List<SponsorBlockServerPreset> presetServers = [
    (
      name: 'bsb-mesh 锚点 01（默认）',
      url: 'https://bsb-mesh01.mumudada.xyz',
      desc: 'MUMU-DADA 去中心化主节点 · Bilibili / YouTube',
    ),
    (
      name: 'bsb-mesh 锚点 02',
      url: 'https://bsb-mesh02.mumudada.xyz',
      desc: 'MUMU-DADA 去中心化锚点节点 · Bilibili / YouTube',
    ),
    (
      name: 'bsb-mesh 锚点 03',
      url: 'https://bsb-mesh03.mumudada.xyz',
      desc: 'MUMU-DADA 去中心化锚点节点 · Bilibili / YouTube',
    ),
    (
      name: 'PRTS 社区镜像',
      url: 'https://bsb.prts.cc',
      desc: '第三方 BSB 兼容节点（备用）',
    ),
  ];

  static String normalizeServerUrl(String raw) =>
      raw.trim().replaceFirst(RegExp(r'/+$'), '');

  static const String meshNodesPath = '/mesh/v1/nodes';

  static const String skipSegments = 'skipSegments';
  static const String voteOnSponsorTime = 'voteOnSponsorTime';
  static const String viewedVideoSponsorTime = 'viewedVideoSponsorTime';
  static const String portVideo = 'portVideo';

  static const String userInfo = 'userInfo';
  static const String ready = 'ready';
}
