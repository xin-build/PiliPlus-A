import 'package:PiliPlus/models_new/creator/creator_models.dart';

/// B 站经典分区 & 新版分区 V2 目录、动态学习缓存与智能识别引擎
class PartitionEntry {
  final int tid;
  final String name;
  final int? parentTid;
  final String? parentName;
  final bool isV2;

  const PartitionEntry({
    required this.tid,
    required this.name,
    this.parentTid,
    this.parentName,
    this.isV2 = false,
  });

  String get displayPath =>
      (parentName != null && parentName!.isNotEmpty && parentName != name)
          ? '$parentName · $name'
          : name;
}

class PartitionSuggestion {
  final int tid;
  final String name;
  final String? parentName;
  final double score;
  final String matchedHint;

  const PartitionSuggestion({
    required this.tid,
    required this.name,
    this.parentName,
    required this.score,
    required this.matchedHint,
  });

  String get displayLabel =>
      (parentName != null && parentName!.isNotEmpty && parentName != name)
          ? '$parentName · $name'
          : name;
}

abstract final class PartitionCatalog {
  /// 运行时学习 + 在线同步缓存（优先于内置静态字典）
  static final Map<int, PartitionEntry> _learned = {};
  static List<ArchivePartitionNode> _liveTree = const [];
  static DateTime? _lastSyncedAt;

  static List<ArchivePartitionNode> get liveTree => _liveTree;
  static DateTime? get lastSyncedAt => _lastSyncedAt;

  /// 内置完整 B 站经典分区字典 + 常见新版 V2 分区映射
  static const Map<int, PartitionEntry> builtinMap = {
    // ===== 动画 (1) =====
    1: PartitionEntry(tid: 1, name: '动画', parentTid: 1, parentName: '动画'),
    24: PartitionEntry(tid: 24, name: 'MAD·AMV', parentTid: 1, parentName: '动画'),
    25: PartitionEntry(tid: 25, name: 'MMD·3D', parentTid: 1, parentName: '动画'),
    47: PartitionEntry(tid: 47, name: '短片·手书', parentTid: 1, parentName: '动画'),
    210: PartitionEntry(tid: 210, name: '手办·模玩', parentTid: 1, parentName: '动画'),
    86: PartitionEntry(tid: 86, name: '特摄', parentTid: 1, parentName: '动画'),
    253: PartitionEntry(tid: 253, name: '动漫杂谈', parentTid: 1, parentName: '动画'),
    27: PartitionEntry(tid: 27, name: '综合', parentTid: 1, parentName: '动画'),
    1005: PartitionEntry(tid: 1005, name: '动画', parentTid: 1, parentName: '动画'),

    // ===== 番剧 (13) & 国创 (167) =====
    13: PartitionEntry(tid: 13, name: '番剧', parentTid: 13, parentName: '番剧'),
    33: PartitionEntry(tid: 33, name: '连载动画', parentTid: 13, parentName: '番剧'),
    32: PartitionEntry(tid: 32, name: '完结动画', parentTid: 13, parentName: '番剧'),
    51: PartitionEntry(tid: 51, name: '资讯', parentTid: 13, parentName: '番剧'),
    152: PartitionEntry(tid: 152, name: '官方延伸', parentTid: 13, parentName: '番剧'),
    167: PartitionEntry(tid: 167, name: '国创', parentTid: 167, parentName: '国创'),
    153: PartitionEntry(tid: 153, name: '国产动画', parentTid: 167, parentName: '国创'),
    168: PartitionEntry(tid: 168, name: '国产原创相关', parentTid: 167, parentName: '国创'),
    169: PartitionEntry(tid: 169, name: '布袋戏', parentTid: 167, parentName: '国创'),
    170: PartitionEntry(tid: 170, name: '资讯', parentTid: 167, parentName: '国创'),
    195: PartitionEntry(tid: 195, name: '动态漫·广播剧', parentTid: 167, parentName: '国创'),

    // ===== 音乐 (3) =====
    3: PartitionEntry(tid: 3, name: '音乐', parentTid: 3, parentName: '音乐'),
    28: PartitionEntry(tid: 28, name: '原创音乐', parentTid: 3, parentName: '音乐'),
    31: PartitionEntry(tid: 31, name: '翻唱', parentTid: 3, parentName: '音乐'),
    59: PartitionEntry(tid: 59, name: '演奏', parentTid: 3, parentName: '音乐'),
    30: PartitionEntry(tid: 30, name: 'VOCALOID·UTAU', parentTid: 3, parentName: '音乐'),
    193: PartitionEntry(tid: 193, name: 'MV', parentTid: 3, parentName: '音乐'),
    29: PartitionEntry(tid: 29, name: '音乐现场', parentTid: 3, parentName: '音乐'),
    130: PartitionEntry(tid: 130, name: '音乐综合', parentTid: 3, parentName: '音乐'),
    243: PartitionEntry(tid: 243, name: '乐评盘点', parentTid: 3, parentName: '音乐'),
    244: PartitionEntry(tid: 244, name: '音乐教学', parentTid: 3, parentName: '音乐'),
    1003: PartitionEntry(tid: 1003, name: '音乐', parentTid: 3, parentName: '音乐'),

    // ===== 舞蹈 (129) =====
    129: PartitionEntry(tid: 129, name: '舞蹈', parentTid: 129, parentName: '舞蹈'),
    20: PartitionEntry(tid: 20, name: '宅舞', parentTid: 129, parentName: '舞蹈'),
    198: PartitionEntry(tid: 198, name: '街舞', parentTid: 129, parentName: '舞蹈'),
    199: PartitionEntry(tid: 199, name: '明星舞蹈', parentTid: 129, parentName: '舞蹈'),
    200: PartitionEntry(tid: 200, name: '国风舞蹈', parentTid: 129, parentName: '舞蹈'),
    255: PartitionEntry(tid: 255, name: '颜值·网红舞', parentTid: 129, parentName: '舞蹈'),
    154: PartitionEntry(tid: 154, name: '舞蹈综合', parentTid: 129, parentName: '舞蹈'),
    156: PartitionEntry(tid: 156, name: '舞蹈教程', parentTid: 129, parentName: '舞蹈'),
    1004: PartitionEntry(tid: 1004, name: '舞蹈', parentTid: 129, parentName: '舞蹈'),

    // ===== 游戏 (4) =====
    4: PartitionEntry(tid: 4, name: '游戏', parentTid: 4, parentName: '游戏'),
    17: PartitionEntry(tid: 17, name: '单机游戏', parentTid: 4, parentName: '游戏'),
    171: PartitionEntry(tid: 171, name: '电子竞技', parentTid: 4, parentName: '游戏'),
    172: PartitionEntry(tid: 172, name: '手机游戏', parentTid: 4, parentName: '游戏'),
    65: PartitionEntry(tid: 65, name: '网络游戏', parentTid: 4, parentName: '游戏'),
    173: PartitionEntry(tid: 173, name: '桌游棋牌', parentTid: 4, parentName: '游戏'),
    121: PartitionEntry(tid: 121, name: 'GMV', parentTid: 4, parentName: '游戏'),
    136: PartitionEntry(tid: 136, name: '音游', parentTid: 4, parentName: '游戏'),
    19: PartitionEntry(tid: 19, name: 'Mugen', parentTid: 4, parentName: '游戏'),
    1008: PartitionEntry(tid: 1008, name: '游戏', parentTid: 4, parentName: '游戏'),

    // ===== 知识 (36) =====
    36: PartitionEntry(tid: 36, name: '知识', parentTid: 36, parentName: '知识'),
    201: PartitionEntry(tid: 201, name: '科学科普', parentTid: 36, parentName: '知识'),
    124: PartitionEntry(tid: 124, name: '社科·法律·心理', parentTid: 36, parentName: '知识'),
    228: PartitionEntry(tid: 228, name: '人文历史', parentTid: 36, parentName: '知识'),
    207: PartitionEntry(tid: 207, name: '财经商业', parentTid: 36, parentName: '知识'),
    208: PartitionEntry(tid: 208, name: '校园学习', parentTid: 36, parentName: '知识'),
    209: PartitionEntry(tid: 209, name: '职业职场', parentTid: 36, parentName: '知识'),
    258: PartitionEntry(tid: 258, name: '设计·创意', parentTid: 36, parentName: '知识'),
    122: PartitionEntry(tid: 122, name: '野生技能协会', parentTid: 36, parentName: '知识'),
    1010: PartitionEntry(tid: 1010, name: '知识', parentTid: 36, parentName: '知识'),

    // ===== 科技 (188) =====
    188: PartitionEntry(tid: 188, name: '科技', parentTid: 188, parentName: '科技'),
    95: PartitionEntry(tid: 95, name: '数码', parentTid: 188, parentName: '科技'),
    230: PartitionEntry(tid: 230, name: '软件应用', parentTid: 188, parentName: '科技'),
    231: PartitionEntry(tid: 231, name: '计算机技术', parentTid: 188, parentName: '科技'),
    232: PartitionEntry(tid: 232, name: '极客DIY', parentTid: 188, parentName: '科技'),
    233: PartitionEntry(tid: 233, name: '科工机械', parentTid: 188, parentName: '科技'),
    1012: PartitionEntry(tid: 1012, name: '科技', parentTid: 188, parentName: '科技'),

    // ===== 运动 (234) =====
    234: PartitionEntry(tid: 234, name: '运动', parentTid: 234, parentName: '运动'),
    235: PartitionEntry(tid: 235, name: '篮球', parentTid: 234, parentName: '运动'),
    249: PartitionEntry(tid: 249, name: '足球', parentTid: 234, parentName: '运动'),
    164: PartitionEntry(tid: 164, name: '健身', parentTid: 234, parentName: '运动'),
    236: PartitionEntry(tid: 236, name: '竞技体育', parentTid: 234, parentName: '运动'),
    237: PartitionEntry(tid: 237, name: '运动文化', parentTid: 234, parentName: '运动'),
    238: PartitionEntry(tid: 238, name: '运动综合', parentTid: 234, parentName: '运动'),
    1018: PartitionEntry(tid: 1018, name: '运动', parentTid: 234, parentName: '运动'),

    // ===== 汽车 (223) =====
    223: PartitionEntry(tid: 223, name: '汽车', parentTid: 223, parentName: '汽车'),
    2580: PartitionEntry(tid: 2580, name: '汽车生活', parentTid: 223, parentName: '汽车'),
    240: PartitionEntry(tid: 240, name: '赛车', parentTid: 223, parentName: '汽车'),
    245: PartitionEntry(tid: 245, name: '改装玩车', parentTid: 223, parentName: '汽车'),
    246: PartitionEntry(tid: 246, name: '新能源车', parentTid: 223, parentName: '汽车'),
    247: PartitionEntry(tid: 247, name: '房车', parentTid: 223, parentName: '汽车'),
    248: PartitionEntry(tid: 248, name: '摩托车', parentTid: 223, parentName: '汽车'),
    227: PartitionEntry(tid: 227, name: '购车攻略', parentTid: 223, parentName: '汽车'),
    1013: PartitionEntry(tid: 1013, name: '汽车', parentTid: 223, parentName: '汽车'),

    // ===== 生活 (160) =====
    160: PartitionEntry(tid: 160, name: '生活', parentTid: 160, parentName: '生活'),
    138: PartitionEntry(tid: 138, name: '搞笑', parentTid: 160, parentName: '生活'),
    239: PartitionEntry(tid: 239, name: '家居房产', parentTid: 160, parentName: '生活'),
    161: PartitionEntry(tid: 161, name: '手工', parentTid: 160, parentName: '生活'),
    162: PartitionEntry(tid: 162, name: '绘画', parentTid: 160, parentName: '生活'),
    21: PartitionEntry(tid: 21, name: '日常', parentTid: 160, parentName: '生活'),
    250: PartitionEntry(tid: 250, name: '出行', parentTid: 160, parentName: '生活'),
    251: PartitionEntry(tid: 251, name: '三农', parentTid: 160, parentName: '生活'),
    254: PartitionEntry(tid: 254, name: '亲子', parentTid: 160, parentName: '生活'),

    // ===== 美食 (211) =====
    211: PartitionEntry(tid: 211, name: '美食', parentTid: 211, parentName: '美食'),
    76: PartitionEntry(tid: 76, name: '美食制作', parentTid: 211, parentName: '美食'),
    212: PartitionEntry(tid: 212, name: '美食侦探', parentTid: 211, parentName: '美食'),
    213: PartitionEntry(tid: 213, name: '美食测评', parentTid: 211, parentName: '美食'),
    214: PartitionEntry(tid: 214, name: '美食记录', parentTid: 211, parentName: '美食'),
    215: PartitionEntry(tid: 215, name: '田园美食', parentTid: 211, parentName: '美食'),
    1020: PartitionEntry(tid: 1020, name: '美食', parentTid: 211, parentName: '美食'),

    // ===== 动物圈 (217) =====
    217: PartitionEntry(tid: 217, name: '动物圈', parentTid: 217, parentName: '动物圈'),
    218: PartitionEntry(tid: 218, name: '喵星人', parentTid: 217, parentName: '动物圈'),
    219: PartitionEntry(tid: 219, name: '汪星人', parentTid: 217, parentName: '动物圈'),
    220: PartitionEntry(tid: 220, name: '大熊猫', parentTid: 217, parentName: '动物圈'),
    221: PartitionEntry(tid: 221, name: '野生动物', parentTid: 217, parentName: '动物圈'),
    222: PartitionEntry(tid: 222, name: '爬宠', parentTid: 217, parentName: '动物圈'),
    75: PartitionEntry(tid: 75, name: '动物综合', parentTid: 217, parentName: '动物圈'),
    1024: PartitionEntry(tid: 1024, name: '动物', parentTid: 217, parentName: '动物圈'),

    // ===== 鬼畜 (119) =====
    119: PartitionEntry(tid: 119, name: '鬼畜', parentTid: 119, parentName: '鬼畜'),
    22: PartitionEntry(tid: 22, name: '鬼畜调教', parentTid: 119, parentName: '鬼畜'),
    26: PartitionEntry(tid: 26, name: '音MAD', parentTid: 119, parentName: '鬼畜'),
    126: PartitionEntry(tid: 126, name: '人力VOCALOID', parentTid: 119, parentName: '鬼畜'),
    216: PartitionEntry(tid: 216, name: '鬼畜剧场', parentTid: 119, parentName: '鬼畜'),
    127: PartitionEntry(tid: 127, name: '教程演示', parentTid: 119, parentName: '鬼畜'),
    1007: PartitionEntry(tid: 1007, name: '鬼畜', parentTid: 119, parentName: '鬼畜'),

    // ===== 时尚 (155) =====
    155: PartitionEntry(tid: 155, name: '时尚', parentTid: 155, parentName: '时尚'),
    157: PartitionEntry(tid: 157, name: '美妆护肤', parentTid: 155, parentName: '时尚'),
    252: PartitionEntry(tid: 252, name: '仿妆cos', parentTid: 155, parentName: '时尚'),
    158: PartitionEntry(tid: 158, name: '穿搭', parentTid: 155, parentName: '时尚'),
    159: PartitionEntry(tid: 159, name: '时尚潮流', parentTid: 155, parentName: '时尚'),
    1014: PartitionEntry(tid: 1014, name: '时尚', parentTid: 155, parentName: '时尚'),

    // ===== 资讯 (202) =====
    202: PartitionEntry(tid: 202, name: '资讯', parentTid: 202, parentName: '资讯'),
    203: PartitionEntry(tid: 203, name: '热点', parentTid: 202, parentName: '资讯'),
    204: PartitionEntry(tid: 204, name: '环球', parentTid: 202, parentName: '资讯'),
    205: PartitionEntry(tid: 205, name: '社会', parentTid: 202, parentName: '资讯'),
    206: PartitionEntry(tid: 206, name: '综合', parentTid: 202, parentName: '资讯'),

    // ===== 娱乐 (5) =====
    5: PartitionEntry(tid: 5, name: '娱乐', parentTid: 5, parentName: '娱乐'),
    241: PartitionEntry(tid: 241, name: '娱乐杂谈', parentTid: 5, parentName: '娱乐'),
    242: PartitionEntry(tid: 242, name: '粉丝创作', parentTid: 5, parentName: '娱乐'),
    137: PartitionEntry(tid: 137, name: '明星综合', parentTid: 5, parentName: '娱乐'),
    71: PartitionEntry(tid: 71, name: '综艺', parentTid: 5, parentName: '娱乐'),
    1002: PartitionEntry(tid: 1002, name: '娱乐', parentTid: 5, parentName: '娱乐'),

    // ===== 影视 (181) / 纪录片 / 电影 / 电视剧 =====
    181: PartitionEntry(tid: 181, name: '影视', parentTid: 181, parentName: '影视'),
    182: PartitionEntry(tid: 182, name: '影视杂谈', parentTid: 181, parentName: '影视'),
    183: PartitionEntry(tid: 183, name: '影视剪辑', parentTid: 181, parentName: '影视'),
    85: PartitionEntry(tid: 85, name: '小剧场', parentTid: 181, parentName: '影视'),
    184: PartitionEntry(tid: 184, name: '预告·资讯', parentTid: 181, parentName: '影视'),
    256: PartitionEntry(tid: 256, name: '短片', parentTid: 181, parentName: '影视'),
    1001: PartitionEntry(tid: 1001, name: '影视', parentTid: 181, parentName: '影视'),
    177: PartitionEntry(tid: 177, name: '纪录片', parentTid: 177, parentName: '纪录片'),
    37: PartitionEntry(tid: 37, name: '人文·历史', parentTid: 177, parentName: '纪录片'),
    178: PartitionEntry(tid: 178, name: '科学·探索·自然', parentTid: 177, parentName: '纪录片'),
    179: PartitionEntry(tid: 179, name: '军事', parentTid: 177, parentName: '纪录片'),
    180: PartitionEntry(tid: 180, name: '社会·美食·旅行', parentTid: 177, parentName: '纪录片'),
    23: PartitionEntry(tid: 23, name: '电影', parentTid: 23, parentName: '电影'),
    145: PartitionEntry(tid: 145, name: '欧美电影', parentTid: 23, parentName: '电影'),
    146: PartitionEntry(tid: 146, name: '日本电影', parentTid: 23, parentName: '电影'),
    147: PartitionEntry(tid: 147, name: '国产电影', parentTid: 23, parentName: '电影'),
    83: PartitionEntry(tid: 83, name: '其他国家', parentTid: 23, parentName: '电影'),
    11: PartitionEntry(tid: 11, name: '电视剧', parentTid: 11, parentName: '电视剧'),
    15: PartitionEntry(tid: 15, name: '国产剧', parentTid: 11, parentName: '电视剧'),
    34: PartitionEntry(tid: 34, name: '海外剧', parentTid: 11, parentName: '电视剧'),
    264: PartitionEntry(tid: 264, name: '综艺', parentTid: 264, parentName: '综艺'),

    // ===== 2024–2026 B站新版 V2 主分区（tid_v2）=====
    2001: PartitionEntry(tid: 2001, name: '番剧', parentTid: 2001, parentName: '番剧', isV2: true),
    2002: PartitionEntry(tid: 2002, name: '电影', parentTid: 2002, parentName: '电影', isV2: true),
    2003: PartitionEntry(tid: 2003, name: '国创', parentTid: 2003, parentName: '国创', isV2: true),
    2004: PartitionEntry(tid: 2004, name: '电视剧', parentTid: 2004, parentName: '电视剧', isV2: true),
    2005: PartitionEntry(tid: 2005, name: '综艺', parentTid: 2005, parentName: '综艺', isV2: true),
    2006: PartitionEntry(tid: 2006, name: '纪录片', parentTid: 2006, parentName: '纪录片', isV2: true),
    2007: PartitionEntry(tid: 2007, name: '动画', parentTid: 2007, parentName: '动画', isV2: true),
    2008: PartitionEntry(tid: 2008, name: '游戏', parentTid: 2008, parentName: '游戏', isV2: true),
    2009: PartitionEntry(tid: 2009, name: '鬼畜', parentTid: 2009, parentName: '鬼畜', isV2: true),
    2010: PartitionEntry(tid: 2010, name: '音乐', parentTid: 2010, parentName: '音乐', isV2: true),
    2011: PartitionEntry(tid: 2011, name: '舞蹈', parentTid: 2011, parentName: '舞蹈', isV2: true),
    2012: PartitionEntry(tid: 2012, name: '影视', parentTid: 2012, parentName: '影视', isV2: true),
    2013: PartitionEntry(tid: 2013, name: '娱乐', parentTid: 2013, parentName: '娱乐', isV2: true),
    2014: PartitionEntry(tid: 2014, name: '知识', parentTid: 2014, parentName: '知识', isV2: true),
    2015: PartitionEntry(tid: 2015, name: '科技数码', parentTid: 2015, parentName: '科技数码', isV2: true),
    2016: PartitionEntry(tid: 2016, name: '资讯', parentTid: 2016, parentName: '资讯', isV2: true),
    2017: PartitionEntry(tid: 2017, name: '美食', parentTid: 2017, parentName: '美食', isV2: true),
    2018: PartitionEntry(tid: 2018, name: '小剧场', parentTid: 2018, parentName: '小剧场', isV2: true),
    2019: PartitionEntry(tid: 2019, name: '汽车', parentTid: 2019, parentName: '汽车', isV2: true),
    2020: PartitionEntry(tid: 2020, name: '时尚美妆', parentTid: 2020, parentName: '时尚美妆', isV2: true),
    2021: PartitionEntry(tid: 2021, name: '体育运动', parentTid: 2021, parentName: '体育运动', isV2: true),
    2022: PartitionEntry(tid: 2022, name: '动物', parentTid: 2022, parentName: '动物', isV2: true),
    2023: PartitionEntry(tid: 2023, name: 'vlog', parentTid: 2023, parentName: 'vlog', isV2: true),
    2024: PartitionEntry(tid: 2024, name: '绘画', parentTid: 2024, parentName: '绘画', isV2: true),
    2025: PartitionEntry(tid: 2025, name: '人工智能', parentTid: 2025, parentName: '人工智能', isV2: true),
    2026: PartitionEntry(tid: 2026, name: '家装房产', parentTid: 2026, parentName: '家装房产', isV2: true),
    2027: PartitionEntry(tid: 2027, name: '户外潮流', parentTid: 2027, parentName: '户外潮流', isV2: true),
    2028: PartitionEntry(tid: 2028, name: '健身', parentTid: 2028, parentName: '健身', isV2: true),
    2029: PartitionEntry(tid: 2029, name: '手工', parentTid: 2029, parentName: '手工', isV2: true),
    2030: PartitionEntry(tid: 2030, name: '旅游出行', parentTid: 2030, parentName: '旅游出行', isV2: true),
    2031: PartitionEntry(tid: 2031, name: '三农', parentTid: 2031, parentName: '三农', isV2: true),
    2032: PartitionEntry(tid: 2032, name: '亲子', parentTid: 2032, parentName: '亲子', isV2: true),
    2033: PartitionEntry(tid: 2033, name: '健康', parentTid: 2033, parentName: '健康', isV2: true),
    2034: PartitionEntry(tid: 2034, name: '情感', parentTid: 2034, parentName: '情感', isV2: true),
    2035: PartitionEntry(tid: 2035, name: '生活兴趣', parentTid: 2035, parentName: '生活兴趣', isV2: true),
    2036: PartitionEntry(tid: 2036, name: '生活经验', parentTid: 2036, parentName: '生活经验', isV2: true),
    2037: PartitionEntry(tid: 2037, name: '神秘学', parentTid: 2037, parentName: '神秘学', isV2: true),
  };

  /// 从任意 API 返回中动态学习未知 `(tid, tname)` / `(tid_v2, tname_v2)`
  /// （不覆盖内置权威子分区名称；仅 [absorbTree] 使用 [force] 更新线上权威树）
  static void learn({
    int? tid,
    String? tname,
    int? tidV2,
    String? tnameV2,
    int? parentTid,
    String? parentName,
    bool force = false,
  }) {
    final cleanTname = tname?.trim();
    if (tid != null &&
        tid > 0 &&
        cleanTname != null &&
        cleanTname.isNotEmpty &&
        (force || !builtinMap.containsKey(tid))) {
      _learned[tid] = PartitionEntry(
        tid: tid,
        name: cleanTname,
        parentTid: parentTid ?? _learned[tid]?.parentTid ?? builtinMap[tid]?.parentTid,
        parentName: parentName ?? _learned[tid]?.parentName ?? builtinMap[tid]?.parentName,
      );
    }
    final cleanTnameV2 = tnameV2?.trim();
    if (tidV2 != null &&
        tidV2 > 0 &&
        cleanTnameV2 != null &&
        cleanTnameV2.isNotEmpty &&
        (force || !builtinMap.containsKey(tidV2))) {
      _learned[tidV2] = PartitionEntry(
        tid: tidV2,
        name: cleanTnameV2,
        parentTid: parentTid ?? _learned[tidV2]?.parentTid ?? builtinMap[tidV2]?.parentTid,
        parentName: parentName ?? _learned[tidV2]?.parentName ?? builtinMap[tidV2]?.parentName,
        isV2: true,
      );
    }
  }

  /// 用线上抓取到的分区树更新实时字典（来自 `/x/vupre/app/archive/pre/v2` 或 `/x/v2/channel/region/list`）
  static void absorbTree(List<ArchivePartitionNode> nodes) {
    if (nodes.isEmpty) return;
    _liveTree = List<ArchivePartitionNode>.unmodifiable(nodes);
    _lastSyncedAt = DateTime.now();
    for (final parent in nodes) {
      if (parent.id > 0 && parent.name.trim().isNotEmpty) {
        learn(
          tid: parent.id,
          tname: parent.name,
          parentTid: parent.id,
          parentName: parent.name,
          force: true,
        );
      }
      for (final child in parent.children) {
        if (child.id > 0 && child.name.trim().isNotEmpty) {
          learn(
            tid: child.id,
            tname: child.name,
            parentTid: parent.id,
            parentName: parent.name,
            force: true,
          );
        }
      }
    }
  }

  static PartitionEntry? lookup(int? tid, {int? tidV2}) {
    if (tid != null && tid > 0) {
      final hit = _learned[tid] ?? builtinMap[tid];
      if (hit != null) return hit;
    }
    if (tidV2 != null && tidV2 > 0) {
      return _learned[tidV2] ?? builtinMap[tidV2];
    }
    return null;
  }

  /// 优先返回显式 `tname` / `tnameV2`，否则回退到实时学习库与内置完整字典
  static String? resolveDisplayName({
    int? tid,
    int? tidV2,
    String? tname,
    String? tnameV2,
  }) {
    final direct = tname?.trim();
    if (direct != null && direct.isNotEmpty) {
      learn(tid: tid, tname: direct, tidV2: tidV2, tnameV2: tnameV2);
      return direct;
    }
    final directV2 = tnameV2?.trim();
    if (directV2 != null && directV2.isNotEmpty) {
      learn(tid: tid, tname: direct, tidV2: tidV2, tnameV2: directV2);
      return directV2;
    }
    return lookup(tid, tidV2: tidV2)?.name;
  }

  /// 返回完整分区路径（如 `科技 · 计算机技术`）
  static String? resolveFullPath({
    int? tid,
    int? tidV2,
    String? tname,
    String? tnameV2,
  }) {
    final hit = lookup(tid, tidV2: tidV2);
    if (hit != null) return hit.displayPath;
    return resolveDisplayName(
      tid: tid,
      tidV2: tidV2,
      tname: tname,
      tnameV2: tnameV2,
    );
  }

  static const Map<int, List<String>> _keywordRules = {
    231: ['flutter', 'dart', 'python', 'java', 'c++', 'rust', 'linux', 'docker', 'git', 'ai', 'llm', 'agent', 'gpt', 'claude', 'gemini', '编程', '代码', '源码', '算法', '教程', '前端', '后端', '架构', '数据库', '开发', '运维', '服务器'],
    230: ['软件', '插件', '脚本', 'office', 'excel', '剪映', 'ps', 'pr', 'ae', 'blender', '效率工具', '装机软件', 'apk', '安装'],
    95: ['显卡', 'gpu', 'cpu', 'nvidia', 'amd', 'intel', 'rtx', '手机', 'iphone', '安卓', '平板', 'ipad', '相机', '耳机', '键盘', '显示器', '笔记本', '测评', '开箱', '数码'],
    232: ['diy', '3d打印', '树莓派', 'esp32', '单片机', '焊接', '改装', '客制化', 'nas', '极客', '硬件制作'],
    17: ['单机', 'steam', '黑神话', '艾尔登', '塞尔达', '独立游戏', 'rpg', '魂系', '通关', '实况', '试玩', '全收集'],
    171: ['lol', '英雄联盟', '无畏契约', 'cs2', 'dota', '王者', 'kpl', '电竞', '排位', '冠军', '职业赛'],
    172: ['原神', '星穹铁道', '崩坏', '明日方舟', '鸣潮', '绝区零', '手游', '抽卡', '攻略', '深渊'],
    65: ['魔兽', 'ff14', '网游', 'mmo', '副本'],
    136: ['音游', 'phigros', 'maimai', 'arcaea', 'pjsk', 'fc', 'ap'],
    201: ['科普', '物理', '化学', '生物', '天文', '宇宙', '量子', '实验', '原理', '为什么'],
    228: ['历史', '朝代', '三国', '二战', '考古', '博物馆', '人文', '古代'],
    124: ['心理学', '法律', '哲学', '社会学', '案件', '逻辑'],
    207: ['财经', '金融', '股票', '基金', '商业', '创业', '经济', '理财'],
    208: ['考研', '高数', '英语', '四六级', '高考', '刷题', '笔记', '网课'],
    28: ['原创音乐', '作词', '作曲', '编曲', 'demo', '原曲'],
    31: ['翻唱', 'cover', '合唱', '清唱'],
    59: ['演奏', '钢琴', '吉他', '小提琴', '电吉他', '古筝', '指弹'],
    30: ['vocaloid', '洛天依', '初音', 'miku', 'utau', 'synthesizer v'],
    24: ['mad', 'amv', '静止系', '误解向'],
    25: ['mmd', '渲染', '三渲二'],
    47: ['手书', '同人动画', '配音', '短片动画'],
    210: ['手办', '高达', '乐高', '积木', '模玩', '拼装', '涂装'],
    182: ['影评', '影视杂谈', '拉片', '解说', '电影', '电视剧', '豆瓣'],
    183: ['混剪', '踩点', '名场面'],
    76: ['做饭', '食谱', '烘焙', '家常菜', '下厨房', '教程', '煎', '炒', '炖'],
    212: ['探店', '夜市', '打卡', '美食测评', '吃播'],
    218: ['猫', '猫咪', '布偶', '狸花', '奶牛猫', '小猫'],
    219: ['狗', '金毛', '柯基', '柴犬', '哈士奇', '修勾'],
    22: ['鬼畜', '鬼畜调教', '全明星', '人力'],
    26: ['音mad', 'ytpmv'],
    138: ['搞笑', '整活', '沙雕', '段子', '反转'],
    21: ['vlog', '日常', '生活记录', '周末'],
    250: ['旅游', '旅行', '自驾', '露营', '徒步', '攻略'],
    164: ['健身', '减脂', '增肌', '训练', '跑步', '拉伸'],
    235: ['nba', '篮球', '投篮', '扣篮'],
    157: ['美妆', '护肤', '化妆', '防晒', '粉底'],
    158: ['穿搭', 'ootd', '搭配', '衣柜'],
    246: ['新能源', '电动车', '智驾', '充电', 'tesla', '比亚迪', '小米汽车'],
    245: ['改装', '漂移', '声浪'],
  };

  /// 根据标题 / 简介 / 标签智能识别并推荐最匹配的投稿分区（Top N）
  static List<PartitionSuggestion> predictPartitions({
    required String title,
    String desc = '',
    List<String> tags = const [],
    List<ArchivePartitionNode>? candidateTree,
    int limit = 3,
  }) {
    final text = '${title.toLowerCase()} ${tags.join(' ').toLowerCase()} ${desc.toLowerCase()}'.trim();
    if (text.isEmpty) return const [];

    final tree = (candidateTree != null && candidateTree.isNotEmpty)
        ? candidateTree
        : _liveTree;

    final lookupByTid = <int, PartitionEntry>{...builtinMap, ..._learned};
    if (tree.isNotEmpty) {
      for (final p in tree) {
        lookupByTid[p.id] = PartitionEntry(
          tid: p.id,
          name: p.name,
          parentTid: p.id,
          parentName: p.name,
        );
        for (final c in p.children) {
          lookupByTid[c.id] = PartitionEntry(
            tid: c.id,
            name: c.name,
            parentTid: p.id,
            parentName: p.name,
          );
        }
      }
    }

    final scores = <int, double>{};
    final hints = <int, String>{};

    // 1. 直接关键词特征打分
    _keywordRules.forEach((tid, kws) {
      if (!lookupByTid.containsKey(tid)) return;
      double s = 0;
      String? bestKw;
      for (final kw in kws) {
        if (text.contains(kw)) {
          final inTitleOrTag = title.toLowerCase().contains(kw) ||
              tags.any((t) => t.toLowerCase().contains(kw));
          final delta = inTitleOrTag ? 3.0 : 1.2;
          s += delta;
          bestKw ??= kw;
        }
      }
      if (s > 0) {
        scores[tid] = (scores[tid] ?? 0) + s;
        if (bestKw != null) hints[tid] = bestKw;
      }
    });

    // 2. 分区名/子分区名命中打分（涵盖在线动态同步的所有细分分区）
    lookupByTid.forEach((tid, entry) {
      if (tid >= 1000) return; // 排行虚拟ID/V2父ID不作为投稿可选子分区
      final tokens = entry.name
          .toLowerCase()
          .split(RegExp(r'[·・\s/]+'))
          .where((e) => e.length >= 2);
      for (final tok in tokens) {
        if (text.contains(tok)) {
          scores[tid] = (scores[tid] ?? 0) + 2.6;
          hints.putIfAbsent(tid, () => entry.name);
        }
      }
    });

    final sorted = scores.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return sorted.take(limit).map((e) {
      final info = lookupByTid[e.key]!;
      return PartitionSuggestion(
        tid: e.key,
        name: info.name,
        parentName: info.parentName,
        score: e.value,
        matchedHint: hints[e.key] ?? info.name,
      );
    }).toList();
  }
}
