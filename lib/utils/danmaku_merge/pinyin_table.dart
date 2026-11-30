import 'package:flutter/services.dart' show rootBundle;

/// 轻量中文拼音声韵母查找表（面向 Pakku 弹幕合并的近音与同音聚合，零三方依赖且可直接运行于 Worker Isolate）
abstract final class PinyinTable {
  static Map<int, String>? _customDict;

  /// 若存在 `assets/danmaku_merge/pinyin_dict.txt` 扩展词典则按需异步加载，格式 `U+XXXX pinyin` 或 `汉\tpinyin`
  static Future<Map<int, String>?> loadAssetDictionary() async {
    if (_customDict != null) return _customDict;
    try {
      final raw = await rootBundle.loadString('assets/danmaku_merge/pinyin_dict.txt');
      final parsed = parseDictionaryText(raw);
      if (parsed.isNotEmpty) {
        _customDict = parsed;
      }
      return _customDict;
    } catch (_) {
      return null;
    }
  }

  static Map<int, String> parseDictionaryText(String raw) {
    final map = <int, String>{};
    for (final line in raw.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
      final parts = trimmed.split(RegExp(r'[\s:=]+'));
      if (parts.length < 2) continue;
      final keyToken = parts[0];
      final val = _normalizeSyllable(parts[1]);
      if (val.isEmpty) continue;
      int? codeUnit;
      if (keyToken.startsWith('U+') || keyToken.startsWith('u+')) {
        codeUnit = int.tryParse(keyToken.substring(2), radix: 16);
      } else if (keyToken.runes.length == 1) {
        codeUnit = keyToken.runes.first;
      }
      if (codeUnit != null) {
        map[codeUnit] = val;
      }
    }
    return map;
  }

  /// 将拼音规范化为便于容错近音匹配的声韵母键（合并平翘舌 z/c/s ~ zh/ch/sh、前后鼻音 in/ing、en/eng 等高频口误/谐音）
  static String _normalizeSyllable(String s) {
    var py = s.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    if (py.isEmpty) return '';
    if (py.startsWith('zh') || py.startsWith('ch') || py.startsWith('sh')) {
      py = py[0] + py.substring(2);
    }
    if (py.endsWith('ing')) {
      py = py.substring(0, py.length - 1);
    } else if (py.endsWith('eng')) {
      py = py.substring(0, py.length - 1);
    }
    if (py.startsWith('l')) {
      py = 'n${py.substring(1)}';
    }
    return py;
  }

  /// 获取单个字符的模糊拼音键（优先外部扩展词典，再查内置高频 B 站弹幕字库）
  static String? lookupPhonetic(int rune, [Map<int, String>? externalDict]) {
    final ext = externalDict?[rune];
    if (ext != null) return ext;
    return _corePhoneticMap[rune];
  }

  /// 将文本转为音节序列字符串（用于中文字句谐音/近音对比）
  static String toPhoneticKey(String text, [Map<int, String>? externalDict]) {
    final buf = StringBuffer();
    for (final rune in text.runes) {
      final py = lookupPhonetic(rune, externalDict);
      if (py != null) {
        buf.write(py);
      } else if ((rune >= 0x30 && rune <= 0x39) ||
          (rune >= 0x61 && rune <= 0x7A)) {
        buf.writeCharCode(rune);
      }
    }
    return buf.toString();
  }

  /// 高频弹幕词汇与常用汉字声韵母表（覆盖 700+ 高频字与 B 站梗/情感词同音字）
  static const Map<int, String> _corePhoneticMap = {
    // a
    0x554A: 'a',  0x963F: 'a',
    // ai
    0x7231: 'ai',  0x54C0: 'ai',  0x5509: 'ai',  0x611B: 'ai',  0x77EE: 'ai',
    // an
    0x5B89: 'an',  0x6697: 'an',  0x6309: 'an',  0x5CB8: 'an',
    // ao
    0x5965: 'ao',  0x50B2: 'ao',  0x71AC: 'ao',  0x55F7: 'ao',
    // ba
    0x5427: 'ba',  0x628A: 'ba',  0x516B: 'ba',  0x7238: 'ba',  0x9738: 'ba',
    // bai
    0x767D: 'bai',  0x767E: 'bai',  0x62DC: 'bai',  0x8D25: 'bai',  0x6446: 'bai',
    // ban
    0x73ED: 'ban',  0x7248: 'ban',  0x534A: 'ban',  0x529E: 'ban',  0x626E: 'ban',
    // bang
    0x5E2E: 'bang',  0x68D2: 'bang',  0x699C: 'bang',
    // bao
    0x62A5: 'bao',  0x7206: 'bao',  0x5B9D: 'bao',  0x62B1: 'bao',  0x4FDD: 'bao',
    // bei
    0x5317: 'bei',  0x88AB: 'bei',  0x60B2: 'bei',  0x676F: 'bei',  0x500D: 'bei',  0x80CC: 'bei',
    // ben
    0x672C: 'ben',  0x7B28: 'ben',  0x5954: 'ben',
    // beng
    0x5D29: 'ben',  0x8E66: 'ben',
    // bi
    0x6BD4: 'bi',  0x5FC5: 'bi',  0x7B14: 'bi',  0x907F: 'bi',  0x95ED: 'bi',  0x903C: 'bi',
    // bian
    0x53D8: 'bian',  0x8FB9: 'bian',  0x904D: 'bian',  0x4FBF: 'bian',
    // biao
    0x8868: 'biao',  0x6807: 'biao',
    // bie
    0x522B: 'bie',  0x618B: 'bie',
    // bin / bing
    0x5175: 'bin',  0x51B0: 'bin',  0x75C5: 'bin',  0x5E76: 'bin',
    // bo
    0x6CE2: 'bo',  0x64AD: 'bo',  0x535A: 'bo',
    // bu
    0x4E0D: 'bu',  0x6B65: 'bu',  0x8865: 'bu',  0x90E8: 'bu',  0x5E03: 'bu',
    // cai (z/c/s)
    0x624D: 'cai',  0x83DC: 'cai',  0x731C: 'cai',  0x8D22: 'cai',  0x8E29: 'cai',
    // can
    0x60E8: 'can',  0x53C2: 'can',  0x6B8B: 'can',
    // cang
    0x85CF: 'cang',  0x4ED3: 'cang',
    // cao
    0x8349: 'cao',  0x64CD: 'cao',  0x69FD: 'cao',
    // ce
    0x6D4B: 'ce',  0x7B56: 'ce',  0x4FA7: 'ce',  0x5395: 'ce',
    // cha
    0x5DEE: 'ca',  0x63D2: 'ca',  0x67E5: 'ca',  0x8336: 'ca',
    // chai
    0x62C6: 'cai',  0x67F4: 'cai',
    // chan
    0x4EA7: 'can',  0x98A4: 'can',
    // chang
    0x573A: 'cang',  0x957F: 'cang',  0x5531: 'cang',  0x5E38: 'cang',
    // chao
    0x8D85: 'cao',  0x7092: 'cao',  0x5435: 'cao',  0x671D: 'cao',  0x6F6E: 'cao',
    // che
    0x8F66: 'ce',  0x64A4: 'ce',  0x626F: 'ce',
    // chen
    0x6C89: 'cen',  0x8D81: 'cen',  0x5C18: 'cen',
    // cheng
    0x6210: 'cen',  0x57CE: 'cen',  0x79F0: 'cen',  0x6491: 'cen',  0x7A0B: 'cen',
    // chi
    0x5403: 'ci',  0x8FDF: 'ci',  0x6C60: 'ci',  0x6301: 'ci',  0x55E4: 'ci',  0x75F4: 'ci',  0x6B21: 'ci',  0x6B64: 'ci',  0x523A: 'ci',  0x8BCD: 'ci',
    // chong / cong
    0x51B2: 'cong',  0x91CD: 'cong',  0x866B: 'cong',  0x4ECE: 'cong',  0x806A: 'cong',
    // chou / cou
    0x62BD: 'cou',  0x4E11: 'cou',  0x81ED: 'cou',  0x4EC7: 'cou',  0x51D1: 'cou',
    // chu / cu
    0x51FA: 'cu',  0x521D: 'cu',  0x5904: 'cu',  0x89E6: 'cu',  0x9664: 'cu',  0x7C97: 'cu',  0x918B: 'cu',
    // chuan / cuan
    0x4F20: 'cuan',  0x7A7F: 'cuan',  0x8239: 'cuan',  0x4E32: 'cuan',  0x8E7F: 'cuan',
    // chuang / chui / chun / cuo
    0x521B: 'cuang',  0x7A97: 'cuang',  0x5439: 'cui',  0x9524: 'cui',  0x6625: 'cun',  0x7EAF: 'cun',  0x5B58: 'cun',  0x6751: 'cun',  0x9519: 'cuo',  0x6413: 'cuo',
    // da
    0x5927: 'da',  0x6253: 'da',  0x8FBE: 'da',  0x7B54: 'da',  0x642D: 'da',
    // dai
    0x5E26: 'dai',  0x4EE3: 'dai',  0x5F85: 'dai',  0x5446: 'dai',  0x888B: 'dai',
    // dan
    0x4F46: 'dan',  0x5355: 'dan',  0x5F39: 'dan',  0x6DE1: 'dan',  0x86CB: 'dan',
    // dang
    0x5F53: 'dang',  0x6321: 'dang',  0x515A: 'dang',  0x6863: 'dang',
    // dao
    0x5230: 'dao',  0x9053: 'dao',  0x5012: 'dao',  0x5200: 'dao',  0x5C9B: 'dao',  0x5BFC: 'dao',
    // de
    0x7684: 'de',  0x5F97: 'de',  0x5730: 'di',
    // deng
    0x7B49: 'den',  0x706F: 'den',  0x767B: 'den',  0x51F3: 'den',
    // di
    0x4F4E: 'di',  0x7B2C: 'di',  0x5E95: 'di',  0x654C: 'di',  0x9012: 'di',  0x6EF4: 'di',  0x5F1F: 'di',
    // dian
    0x70B9: 'dian',  0x7535: 'dian',  0x5E97: 'dian',  0x766B: 'dian',  0x57AB: 'dian',  0x5178: 'dian',
    // diao
    0x6389: 'diao',  0x8C03: 'diao',  0x540A: 'diao',  0x96D5: 'diao',
    // die
    0x7239: 'die',  0x8DCC: 'die',  0x53E0: 'die',
    // ding
    0x9876: 'din',  0x5B9A: 'din',  0x8BA2: 'din',  0x76EF: 'din',  0x4E01: 'din',
    // diu
    0x4E22: 'diu',
    // dong
    0x52A8: 'dong',  0x61C2: 'dong',  0x4E1C: 'dong',  0x51AC: 'dong',  0x6D1E: 'dong',
    // dou
    0x90FD: 'dou',  0x6597: 'dou',  0x9017: 'dou',  0x6296: 'dou',  0x8C46: 'dou',
    // du
    0x5EA6: 'du',  0x8BFB: 'du',  0x72EC: 'du',  0x6BD2: 'du',  0x8D4C: 'du',  0x5835: 'du',
    // duan / dui / dun / duo
    0x6BB5: 'duan',  0x65AD: 'duan',  0x77ED: 'duan',  0x5BF9: 'dui',  0x961F: 'dui',  0x5806: 'dui',
    0x76FE: 'dun',  0x8E72: 'dun',  0x987F: 'dun',  0x591A: 'duo',  0x8EB2: 'duo',  0x6735: 'duo',  0x593A: 'duo',
    // e / er
    0x997F: 'e',  0x6076: 'e',  0x5443: 'e',  0x9E45: 'e',  0x800C: 'er',  0x4E8C: 'er',  0x8033: 'er',  0x513F: 'er',
    // fa / fan / fang
    0x53D1: 'fa',  0x6CD5: 'fa',  0x7F5A: 'fa',  0x7FFB: 'fan',  0x53CD: 'fan',  0x996D: 'fan',  0x70E6: 'fan',  0x72AF: 'fan',
    0x653E: 'fang',  0x65B9: 'fang',  0x9632: 'fang',  0x623F: 'fang',
    // fei / fen / feng
    0x98DE: 'fei',  0x975E: 'fei',  0x8D39: 'fei',  0x5E9F: 'fei',  0x80A5: 'fei',
    0x5206: 'fen',  0x7C89: 'fen',  0x4EFD: 'fen',  0x594B: 'fen',
    0x98CE: 'fen',  0x75AF: 'fen',  0x5C01: 'fen',  0x5CF0: 'fen',  0x9022: 'fen',
    // fo / fu
    0x4F5B: 'fo',  0x670D: 'fu',  0x798F: 'fu',  0x8D1F: 'fu',  0x590D: 'fu',  0x7236: 'fu',  0x592B: 'fu',  0x526F: 'fu',  0x4ED8: 'fu',  0x6D6E: 'fu',
    // ga / gai / gan / gang / gao
    0x5C2C: 'ga',  0x560E: 'ga',  0x8BE5: 'gai',  0x6539: 'gai',  0x76D6: 'gai',  0x6982: 'gai',
    0x5E72: 'gan',  0x611F: 'gan',  0x6562: 'gan',  0x8D76: 'gan',  0x7518: 'gan',
    0x521A: 'gang',  0x94A2: 'gang',  0x6E2F: 'gang',
    0x9AD8: 'gao',  0x641E: 'gao',  0x544A: 'gao',  0x7CD5: 'gao',
    // ge / gei / gen / geng
    0x4E2A: 'ge',  0x54E5: 'ge',  0x6B4C: 'ge',  0x683C: 'ge',  0x5272: 'ge',  0x5404: 'ge',  0x9694: 'ge',
    0x7ED9: 'gei',  0x8DDF: 'gen',  0x6839: 'gen',  0x66F4: 'gen',  0x6897: 'gen',  0x8015: 'gen',
    // gong / gou / gu / gua / guai / guan / guang / gui / gun / guo
    0x5DE5: 'gong',  0x516C: 'gong',  0x5171: 'gong',  0x653B: 'gong',  0x529F: 'gong',
    0x591F: 'gou',  0x72D7: 'gou',  0x8D2D: 'gou',  0x52FE: 'gou',
    0x6545: 'gu',  0x53E4: 'gu',  0x9AA8: 'gu',  0x9F13: 'gu',  0x4F30: 'gu',
    0x74DC: 'gua',  0x6302: 'gua',  0x602A: 'guai',  0x4E56: 'guai',  0x62D0: 'guai',
    0x5173: 'guan',  0x89C2: 'guan',  0x7BA1: 'guan',  0x60EF: 'guan',  0x9986: 'guan',  0x51A0: 'guan',
    0x5149: 'guang',  0x5E7F: 'guang',  0x901B: 'guang',
    0x9B3C: 'gui',  0x89C4: 'gui',  0x5F52: 'gui',  0x8D35: 'gui',  0x8DEA: 'gui',
    0x6EDA: 'gun',  0x8FC7: 'guo',  0x56FD: 'guo',  0x679C: 'guo',  0x9505: 'guo',
    // ha / hai / han / hang / hao
    0x54C8: 'ha',  0x8FD8: 'hai',  0x6D77: 'hai',  0x5BB3: 'hai',  0x5B69: 'hai',  0x55E8: 'hai',
    0x558A: 'han',  0x5BD2: 'han',  0x6C49: 'han',  0x6C57: 'han',  0x542B: 'han',
    0x884C: 'hang',  0x822A: 'hang',  0x597D: 'hao',  0x53F7: 'hao',  0x6BEB: 'hao',  0x8C6A: 'hao',
    // he / hei / hen / heng
    0x548C: 'he',  0x559D: 'he',  0x5408: 'he',  0x6CB3: 'he',  0x6838: 'he',  0x76D2: 'he',
    0x9ED1: 'hei',  0x563F: 'hei',  0x5F88: 'hen',  0x72E0: 'hen',  0x6068: 'hen',  0x6A2A: 'hen',  0x6052: 'hen',
    // hong / hou / hu / hua / huai / huan / huang / hui / hun / huo
    0x7EA2: 'hong',  0x8F70: 'hong',  0x5F18: 'hong',  0x540E: 'hou',  0x5019: 'hou',  0x7334: 'hou',  0x539A: 'hou',
    0x4E4E: 'hu',  0x62A4: 'hu',  0x547C: 'hu',  0x72D0: 'hu',  0x7CCA: 'hu',  0x6E56: 'hu',  0x864E: 'hu',
    0x8BDD: 'hua',  0x753B: 'hua',  0x82B1: 'hua',  0x5316: 'hua',  0x6ED1: 'hua',  0x574F: 'huai',  0x6000: 'huai',
    0x6362: 'huan',  0x6B22: 'huan',  0x73AF: 'huan',  0x5E7B: 'huan',  0x7F13: 'huan',
    0x9EC4: 'huang',  0x614C: 'huang',  0x8352: 'huang',  0x7687: 'huang',
    0x4F1A: 'hui',  0x56DE: 'hui',  0x6BC1: 'hui',  0x7070: 'hui',  0x6094: 'hui',  0x60E0: 'hui',
    0x6DF7: 'hun',  0x9B42: 'hun',  0x5A5A: 'hun',  0x6D3B: 'huo',  0x706B: 'huo',  0x6216: 'huo',  0x8D27: 'huo',  0x7978: 'huo',
    // ji / jia / jian / jiang / jiao / jie / jin / jing / jiu / ju / juan / jue / jun
    0x51E0: 'ji',  0x673A: 'ji',  0x57FA: 'ji',  0x6025: 'ji',  0x5DF1: 'ji',  0x7EA7: 'ji',  0x6781: 'ji',  0x8BB0: 'ji',  0x8BA1: 'ji',  0x96C6: 'ji',  0x5BC4: 'ji',  0x9E21: 'ji',  0x6280: 'ji',  0x5B63: 'ji',  0x65E2: 'ji',  0x7EE7: 'ji',
    0x5BB6: 'jia',  0x52A0: 'jia',  0x5047: 'jia',  0x4EF7: 'jia',  0x67B6: 'jia',  0x7532: 'jia',
    0x89C1: 'jian',  0x4EF6: 'jian',  0x95F4: 'jian',  0x7B80: 'jian',  0x5251: 'jian',  0x5EFA: 'jian',  0x5C16: 'jian',  0x575A: 'jian',  0x68C0: 'jian',  0x51CF: 'jian',  0x8D31: 'jian',
    0x5C06: 'jiang',  0x8BB2: 'jiang',  0x5956: 'jiang',  0x964D: 'jiang',  0x9171: 'jiang',
    0x53EB: 'jiao',  0x6559: 'jiao',  0x4EA4: 'jiao',  0x89D2: 'jiao',  0x811A: 'jiao',  0x80F6: 'jiao',
    0x63A5: 'jie',  0x7ED3: 'jie',  0x89E3: 'jie',  0x8282: 'jie',  0x59D0: 'jie',  0x501F: 'jie',  0x754C: 'jie',  0x4ECB: 'jie',  0x8857: 'jie',
    0x8FDB: 'jin',  0x8FD1: 'jin',  0x4ECA: 'jin',  0x5C3D: 'jin',  0x7D27: 'jin',  0x91D1: 'jin',  0x4EC5: 'jin',  0x7981: 'jin',  0x52B2: 'jin',  0x7ECF: 'jin',  0x60CA: 'jin',  0x7CBE: 'jin',  0x666F: 'jin',  0x8B66: 'jin',  0x9759: 'jin',  0x955C: 'jin',  0x51C0: 'jin',  0x7ADE: 'jin',
    0x5C31: 'jiu',  0x4E45: 'jiu',  0x6551: 'jiu',  0x65E7: 'jiu',  0x4E5D: 'jiu',  0x7A76: 'jiu',  0x9152: 'jiu',
    0x5C40: 'ju',  0x53E5: 'ju',  0x4E3E: 'ju',  0x5DE8: 'ju',  0x5267: 'ju',  0x8DDD: 'ju',  0x636E: 'ju',  0x805A: 'ju',  0x5177: 'ju',
    0x5377: 'juan',  0x6350: 'juan',  0x89C9: 'jue',  0x51B3: 'jue',  0x7EDD: 'jue',  0x5D1B: 'jue',
    0x519B: 'jun',  0x541B: 'jun',  0x5747: 'jun',
    // ka / kai / kan / kang / kao / ke / ken / kong / kou / ku / kua / kuai / kuan / kuang / kui / kun / kuo
    0x5361: 'ka',  0x5F00: 'kai',  0x51EF: 'kai',  0x770B: 'kan',  0x780D: 'kan',  0x582A: 'kan',  0x5EB7: 'kang',  0x6297: 'kang',
    0x9760: 'kao',  0x8003: 'kao',  0x70E4: 'kao',  0x53EF: 'ke',  0x5BA2: 'ke',  0x523B: 'ke',  0x8BFE: 'ke',  0x79D1: 'ke',  0x9897: 'ke',  0x6E34: 'ke',
    0x80AF: 'ken',  0x5751: 'ken',  0x7A7A: 'kong',  0x6050: 'kong',  0x63A7: 'kong',  0x53E3: 'kou',  0x6263: 'kou',
    0x54ED: 'ku',  0x9177: 'ku',  0x82E6: 'ku',  0x5E93: 'ku',  0x88E4: 'ku',  0x5938: 'kua',  0x57AE: 'kua',
    0x5FEB: 'kuai',  0x5757: 'kuai',  0x6B3E: 'kuan',  0x5BBD: 'kuan',  0x72C2: 'kuang',  0x51B5: 'kuang',  0x6846: 'kuang',  0x77FF: 'kuang',
    0x4E8F: 'kui',  0x56F0: 'kun',  0x6269: 'kuo',
    // la / lai / lan / lang / lao / le / lei / leng / li / lian / liang / liao / lie / lin / ling / liu / long / lou / lu / luan / lun / luo (n~l merged via _normalizeSyllable!)
    0x62C9: 'na',  0x5566: 'na',  0x5783: 'na',  0x8FA3: 'na',  0x8721: 'na',
    0x6765: 'nai',  0x8D56: 'nai',  0x84DD: 'nan',  0x70C2: 'nan',  0x61D2: 'nan',  0x6D6A: 'nang',  0x72FC: 'nang',
    0x8001: 'nao',  0x4F6C: 'nao',  0x635E: 'nao',  0x4E86: 'ne',  0x4E50: 'ne',  0x7D2F: 'nei',  0x6CEA: 'nei',  0x96F7: 'nei',  0x7C7B: 'nei',
    0x51B7: 'nen',  0x695E: 'nen',  0x91CC: 'ni',  0x7406: 'ni',  0x529B: 'ni',  0x79BB: 'ni',  0x7ACB: 'ni',  0x5386: 'ni',  0x5229: 'ni',  0x4F8B: 'ni',  0x7C92: 'ni',  0x4FEA: 'ni',
    0x8FDE: 'nian',  0x8138: 'nian',  0x7EC3: 'nian',  0x604B: 'nian',  0x4E24: 'niang',  0x4EAE: 'niang',  0x91CF: 'niang',  0x826F: 'niang',
     0x804A: 'niao',  0x6599: 'niao',  0x7597: 'niao',  0x5217: 'nie',  0x730E: 'nie',  0x88C2: 'nie',
    0x4E34: 'nin',  0x6797: 'nin',  0x96F6: 'nin',  0x7075: 'nin',  0x9886: 'nin',  0x53E6: 'nin',  0x4EE4: 'nin',
    0x6D41: 'niu',  0x7559: 'niu',  0x516D: 'niu',  0x67F3: 'niu',  0x9F99: 'nong',  0x7B3C: 'nong',  0x697C: 'nou',  0x6F0F: 'nou',
    0x8DEF: 'nu',  0x5F55: 'nu',  0x9732: 'nu',  0x7089: 'nu',  0x9E7F: 'nu',  0x4E71: 'nuan',  0x8BBA: 'nun',  0x8F6E: 'nun',  0x843D: 'nuo',  0x6D1B: 'nuo',  0x7F57: 'nuo',  0x88F8: 'nuo',
    0x7EFF: 'nu',  0x7387: 'nu',  0x8651: 'nu',  0x7565: 'nue',
    // ma / mai / man / mang / mao / me / mei / men / meng / mi / mian / miao / mie / min / ming / mo / mou / mu
    0x5417: 'ma',  0x5988: 'ma',  0x9A6C: 'ma',  0x9A82: 'ma',  0x561B: 'ma',
    0x4E70: 'mai',  0x5356: 'mai',  0x8FC8: 'mai',  0x57CB: 'mai',  0x6EE1: 'man',  0x6162: 'man',  0x6F2B: 'man',  0x86EE: 'man',  0x5FD9: 'mang',  0x76F2: 'mang',
    0x732B: 'mao',  0x6BDB: 'mao',  0x5192: 'mao',  0x5E3D: 'mao',  0x4E48: 'me',
    0x6CA1: 'mei',  0x7F8E: 'mei',  0x6BCF: 'mei',  0x59B9: 'mei',  0x7164: 'mei',
    0x4EEC: 'men',  0x95E8: 'men',  0x95F7: 'men',  0x68A6: 'men',  0x840C: 'men',  0x731B: 'men',
    0x7C73: 'mi',  0x8FF7: 'mi',  0x79D8: 'mi',  0x5BC6: 'mi',  0x9762: 'mian',  0x514D: 'mian',  0x7720: 'mian',
    0x79D2: 'miao',  0x5999: 'miao',  0x55B5: 'miao',  0x706D: 'mie',  0x4E5C: 'mie',
    0x6C11: 'min',  0x660E: 'min',  0x540D: 'min',  0x547D: 'min',  0x9E23: 'min',
    0x6478: 'mo',  0x9B54: 'mo',  0x672B: 'mo',  0x9ED8: 'mo',  0x819C: 'mo',  0x67D0: 'mou',  0x6BCD: 'mu',  0x76EE: 'mu',  0x6728: 'mu',  0x5E55: 'mu',  0x5893: 'mu',
    // na / nai / nan / nang / nao / ne / nei / nen / neng / ni / nian / niang / niao / nie / nin / ning / niu / nong / nu / nuan / nuo
    0x90A3: 'na',  0x62FF: 'na',  0x54EA: 'na',  0x4E43: 'nai',  0x5976: 'nai',  0x8010: 'nai',  0x5948: 'nai',
    0x96BE: 'nan',  0x7537: 'nan',  0x5357: 'nan',  0x8111: 'nao',  0x95F9: 'nao',  0x5462: 'ne',  0x5185: 'nei',  0x80FD: 'nen',
    0x4F60: 'ni',  0x6CE5: 'ni',  0x9006: 'ni',  0x5E74: 'nian',  0x5FF5: 'nian',  0x5A18: 'niang',  0x9E1F: 'niao',  0x5C3F: 'niao',
    0x634F: 'nie',  0x60A8: 'nin',  0x5B81: 'nin',  0x725B: 'niu',  0x626D: 'niu',  0x5F04: 'nong',  0x6D53: 'nong',  0x52AA: 'nu',  0x6012: 'nu',  0x6696: 'nuan',
    // o / ou
    0x54E6: 'o',  0x5594: 'o',  0x6B27: 'ou',  0x5076: 'ou',
    // pa / pai / pan / pang / pao / pei / pen / peng / pi / pian / piao / pie / pin / ping / po / pou / pu
    0x6015: 'pa',  0x722C: 'pa',  0x62CD: 'pai',  0x6392: 'pai',  0x724C: 'pai',  0x6D3E: 'pai',  0x76D8: 'pan',  0x5224: 'pan',  0x76FC: 'pan',
    0x65C1: 'pang',  0x80D6: 'pang',  0x8DD1: 'pao',  0x6CE1: 'pao',  0x70AE: 'pao',  0x629B: 'pao',
    0x914D: 'pei',  0x966A: 'pei',  0x8D54: 'pei',  0x55B7: 'pen',  0x78B0: 'pen',  0x670B: 'pen',  0x6367: 'pen',
    0x76AE: 'pi',  0x6279: 'pi',  0x5C41: 'pi',  0x5339: 'pi',  0x75B2: 'pi',  0x7247: 'pian',  0x9A97: 'pian',  0x504F: 'pian',  0x7BC7: 'pian',
    0x7968: 'piao',  0x6F02: 'piao',  0x6487: 'pie',  0x62FC: 'pin',  0x54C1: 'pin',  0x8D2B: 'pin',  0x9891: 'pin',
    0x5E73: 'pin',  0x8BC4: 'pin',  0x5C4F: 'pin',  0x74F6: 'pin',  0x51ED: 'pin',
    0x7834: 'po',  0x8FEB: 'po',  0x6CFC: 'po',  0x5A46: 'po',  0x666E: 'pu',  0x94FA: 'pu',  0x6251: 'pu',  0x8C31: 'pu',
    // qi / qia / qian / qiang / qiao / qie / qin / qing / qiong / qiu / qu / quan / que / qun
    0x8D77: 'qi',  0x6C14: 'qi',  0x5947: 'qi',  0x671F: 'qi',  0x4E03: 'qi',  0x59BB: 'qi',  0x6B67: 'qi',  0x9A91: 'qi',  0x5176: 'qi',  0x68CB: 'qi',  0x5F03: 'qi',  0x542F: 'qi',  0x6CE3: 'qi',
     0x6070: 'qia',  0x94B1: 'qian',  0x524D: 'qian',  0x5343: 'qian',  0x6B20: 'qian',  0x7B7E: 'qian',  0x6D45: 'qian',  0x7275: 'qian',
    0x5F3A: 'qiang',  0x62A2: 'qiang',  0x67AA: 'qiang',  0x5899: 'qiang',
    0x5DE7: 'qiao',  0x6572: 'qiao',  0x6865: 'qiao',  0x7FD8: 'qiao',  0x6084: 'qiao',  0x5207: 'qie',  0x4E14: 'qie',  0x7A83: 'qie',
    0x4EB2: 'qin',  0x79E6: 'qin',  0x7434: 'qin',  0x4FB5: 'qin',  0x8BF7: 'qin',  0x60C5: 'qin',  0x6E05: 'qin',  0x8F7B: 'qin',  0x9752: 'qin',  0x5E86: 'qin',
    0x7A77: 'qiong',  0x6C42: 'qiu',  0x7403: 'qiu',  0x79CB: 'qiu',  0x4E18: 'qiu',
    0x53BB: 'qu',  0x53D6: 'qu',  0x533A: 'qu',  0x8DA3: 'qu',  0x66F2: 'qu',  0x9A71: 'qu',  0x5168: 'quan',  0x529D: 'quan',  0x5708: 'quan',  0x6743: 'quan',  0x62F3: 'quan',
    0x786E: 'que',  0x96C0: 'que',  0x7F3A: 'que',  0x5374: 'que',  0x7FA4: 'qun',  0x88D9: 'qun',
    // ran / rang / rao / re / ren / reng / ri / rong / rou / ru / ruan / rui / run / ruo
    0x7136: 'ran',  0x67D3: 'ran',  0x8BA9: 'rang',  0x56B7: 'rang',  0x7ED5: 'rao',  0x70ED: 're',  0x60F9: 're',
    0x4EBA: 'ren',  0x8BA4: 'ren',  0x4EFB: 'ren',  0x5FCD: 'ren',  0x4ECD: 'ren',  0x6254: 'ren',
    0x65E5: 'ri',  0x5BB9: 'rong',  0x878D: 'rong',  0x8363: 'rong',  0x8089: 'rou',  0x67D4: 'rou',
    0x5982: 'ru',  0x5165: 'ru',  0x8FB1: 'ru',  0x4E73: 'ru',  0x8F6F: 'ruan',  0x745E: 'rui',  0x9510: 'rui',  0x6DA6: 'run',  0x82E5: 'ruo',  0x5F31: 'ruo',
    // sa / sai / san / sang / sao / se / sen / seng / sha / shai / shan / shang / shao / she / shen / sheng / shi / shou / shu / shua / shuai / shuan / shuang / shui / shun / shuo / si / song / sou / su / suan / sui / sun / suo
    0x6492: 'sa',  0x8D5B: 'sai',  0x4E09: 'san',  0x6563: 'san',  0x4F1E: 'san',  0x4E27: 'sang',  0x626B: 'sao',  0x9A9A: 'sao',  0x5AC2: 'sao',  0x8272: 'se',  0x6DA9: 'se',
    0x68EE: 'sen',  0x50E7: 'sen',
    0x6740: 'sa',  0x50BB: 'sa',  0x5565: 'sa',  0x6C99: 'sa',  0x6652: 'sai',
    0x5C71: 'san',  0x95EA: 'san',  0x5584: 'san',  0x5220: 'san',  0x6247: 'san',
    0x4E0A: 'sang',  0x4F24: 'sang',  0x8D4F: 'sang',  0x5546: 'sang',  0x5C1A: 'sang',
    0x5C11: 'sao',  0x70E7: 'sao',  0x7ECD: 'sao',  0x8BBE: 'se',  0x820D: 'se',  0x5C04: 'se',  0x6D89: 'se',  0x86C7: 'se',
    0x795E: 'sen',  0x6DF1: 'sen',  0x8EAB: 'sen',  0x751A: 'sen',  0x5BA1: 'sen',  0x614E: 'sen',
    0x58F0: 'sen',  0x751F: 'sen',  0x80DC: 'sen',  0x7701: 'sen',  0x5347: 'sen',  0x5269: 'sen',  0x5723: 'sen',
    0x662F: 'si',  0x4E8B: 'si',  0x65F6: 'si',  0x5B9E: 'si',  0x98DF: 'si',  0x5E08: 'si',  0x8BD5: 'si',  0x89C6: 'si',  0x4F7F: 'si',  0x59CB: 'si',  0x53F2: 'si',  0x8BC6: 'si',  0x5F0F: 'si',  0x4E16: 'si',  0x52BF: 'si',  0x793A: 'si',  0x5BA4: 'si',  0x901D: 'si',  0x5C4E: 'si',  0x6B7B: 'si',  0x56DB: 'si',  0x601D: 'si',  0x4F3C: 'si',  0x79C1: 'si',  0x6495: 'si',  0x4E1D: 'si',  0x53F8: 'si',  0x5BFA: 'si',
    0x6536: 'sou',  0x624B: 'sou',  0x53D7: 'sou',  0x9996: 'sou',  0x5B88: 'sou',  0x552E: 'sou',  0x7626: 'sou',  0x517D: 'sou',  0x641C: 'sou',
    0x4E66: 'su',  0x6570: 'su',  0x8F93: 'su',  0x5C5E: 'su',  0x672F: 'su',  0x6811: 'su',  0x719F: 'su',  0x901F: 'su',  0x7D20: 'su',  0x82CF: 'su',  0x4FD7: 'su',  0x8BC9: 'su',  0x5BBF: 'su',
    0x5237: 'sua',  0x800D: 'sua',  0x5E05: 'suai',  0x6454: 'suai',  0x53CC: 'suang',  0x723D: 'suang',
    0x6C34: 'sui',  0x7761: 'sui',  0x8C01: 'sui',  0x7A0E: 'sui',  0x987A: 'sun',  0x77AC: 'sun',  0x8BF4: 'suo',  0x7855: 'suo',  0x6240: 'suo',  0x7D22: 'suo',  0x9501: 'suo',  0x7F29: 'suo',
    0x9001: 'song',  0x677E: 'song',  0x7B97: 'suan',  0x9178: 'suan',  0x968F: 'sui',  0x788E: 'sui',  0x5C81: 'sui',  0x867D: 'sui',  0x635F: 'sun',  0x5B59: 'sun',
    // ta / tai / tan / tang / tao / te / teng / ti / tian / tiao / tie / ting / tong / tou / tu / tuan / tui / tun / tuo
    0x4ED6: 'ta',  0x5979: 'ta',  0x5B83: 'ta',  0x5854: 'ta',  0x8E0F: 'ta',  0x592A: 'tai',  0x6001: 'tai',  0x53F0: 'tai',  0x62AC: 'tai',
    0x8C08: 'tan',  0x63A2: 'tan',  0x8D2A: 'tan',  0x53F9: 'tan',  0x644A: 'tan',  0x6C64: 'tang',  0x8EBA: 'tang',  0x7CD6: 'tang',  0x5802: 'tang',  0x5510: 'tang',
    0x5957: 'tao',  0x9003: 'tao',  0x8BA8: 'tao',  0x638F: 'tao',  0x7279: 'te',  0x75BC: 'ten',  0x817E: 'ten',
    0x63D0: 'ti',  0x9898: 'ti',  0x4F53: 'ti',  0x66FF: 'ti',  0x8E22: 'ti',  0x5929: 'tian',  0x751C: 'tian',  0x586B: 'tian',  0x6DFB: 'tian',  0x8214: 'tian',
    0x8DF3: 'tiao',  0x6761: 'tiao',  0x6311: 'tiao',  0x94C1: 'tie',  0x8D34: 'tie',  0x542C: 'tin',  0x505C: 'tin',  0x5385: 'tin',  0x633A: 'tin',
    0x540C: 'tong',  0x901A: 'tong',  0x75DB: 'tong',  0x7EDF: 'tong',  0x7AE5: 'tong',  0x5934: 'tou',  0x6295: 'tou',  0x900F: 'tou',  0x5077: 'tou',
    0x56FE: 'tu',  0x571F: 'tu',  0x7A81: 'tu',  0x5154: 'tu',  0x5410: 'tu',  0x6D82: 'tu',  0x5C60: 'tu',
    0x56E2: 'tuan',  0x9000: 'tui',  0x63A8: 'tui',  0x817F: 'tui',  0x541E: 'tun',  0x62D6: 'tuo',  0x8131: 'tuo',  0x59A5: 'tuo',  0x6258: 'tuo',
    // wa / wai / wan / wang / wei / wen / weng / wo / wu
    0x54C7: 'wa',  0x6316: 'wa',  0x5A03: 'wa',  0x5916: 'wai',  0x6B6A: 'wai',
    0x4E07: 'wan',  0x5B8C: 'wan',  0x73A9: 'wan',  0x665A: 'wan',  0x5F2F: 'wan',  0x7897: 'wan',
    0x738B: 'wang',  0x671B: 'wang',  0x5FD8: 'wang',  0x7F51: 'wang',  0x5F80: 'wang',  0x6C6A: 'wang',
    0x4E3A: 'wei',  0x4F4D: 'wei',  0x5473: 'wei',  0x536B: 'wei',  0x56F4: 'wei',  0x5582: 'wei',  0x5C3E: 'wei',  0x672A: 'wei',  0x5371: 'wei',  0x5A01: 'wei',  0x4F2A: 'wei',  0x59D4: 'wei',  0x5FAE: 'wei',
    0x95EE: 'wen',  0x6587: 'wen',  0x95FB: 'wen',  0x7A33: 'wen',  0x543B: 'wen',  0x6E29: 'wen',  0x7FC1: 'wen',
    0x6211: 'wo',  0x5367: 'wo',  0x63E1: 'wo',  0x7A9D: 'wo',
    0x65E0: 'wu',  0x4E94: 'wu',  0x7269: 'wu',  0x8BEF: 'wu',  0x6B66: 'wu',  0x821E: 'wu',  0x52A1: 'wu',  0x5C4B: 'wu',  0x545C: 'wu',  0x609F: 'wu',  0x6C61: 'wu',  0x96FE: 'wu',
    // xi / xia / xian / xiang / xiao / xie / xin / xing / xiong / xiu / xu / xuan / xue / xun
    0x897F: 'xi',  0x559C: 'xi',  0x606F: 'xi',  0x7EC6: 'xi',  0x7CFB: 'xi',  0x620F: 'xi',  0x5438: 'xi',  0x6D17: 'xi',  0x4E60: 'xi',  0x5E0C: 'xi',  0x7A00: 'xi',  0x5915: 'xi',
    0x4E0B: 'xia',  0x5413: 'xia',  0x778E: 'xia',  0x590F: 'xia',  0x4FA0: 'xia',
    0x5148: 'xian',  0x73B0: 'xian',  0x7EBF: 'xian',  0x9650: 'xian',  0x663E: 'xian',  0x9C9C: 'xian',  0x9669: 'xian',  0x5ACC: 'xian',  0x95F2: 'xian',  0x4ED9: 'xian',  0x732E: 'xian',
    0x60F3: 'xiang',  0x50CF: 'xiang',  0x5411: 'xiang',  0x9879: 'xiang',  0x76F8: 'xiang',  0x54CD: 'xiang',  0x9999: 'xiang',  0x4EAB: 'xiang',  0x8BE6: 'xiang',  0x7BB1: 'xiang',
    0x5C0F: 'xiao',  0x7B11: 'xiao',  0x6548: 'xiao',  0x6D88: 'xiao',  0x6821: 'xiao',  0x9500: 'xiao',  0x5578: 'xiao',  0x8096: 'xiao',
    0x4E9B: 'xie',  0x5199: 'xie',  0x8C22: 'xie',  0x978B: 'xie',  0x8840: 'xie',  0x90AA: 'xie',  0x6B47: 'xie',
    0x65B0: 'xin',  0x5FC3: 'xin',  0x4FE1: 'xin',  0x8F9B: 'xin',  0x6B23: 'xin',  0x661F: 'xin',  0x578B: 'xin',  0x5174: 'xin',  0x6027: 'xin',  0x9192: 'xin',  0x59D3: 'xin',  0x5E78: 'xin',
    0x5144: 'xiong',  0x80F8: 'xiong',  0x51F6: 'xiong',  0x718A: 'xiong',  0x96C4: 'xiong',
    0x4FEE: 'xiu',  0x79C0: 'xiu',  0x4F11: 'xiu',  0x7F9E: 'xiu',
    0x9700: 'xu',  0x8BB8: 'xu',  0x7EED: 'xu',  0x865A: 'xu',  0x5E8F: 'xu',  0x987B: 'xu',
    0x9009: 'xuan',  0x5BA3: 'xuan',  0x60AC: 'xuan',  0x7384: 'xuan',  0x5B66: 'xue',  0x96EA: 'xue',  0x524A: 'xue',  0x5BFB: 'xun',  0x8BAD: 'xun',  0x8FC5: 'xun',  0x5DE1: 'xun',
    // ya / yan / yang / yao / ye / yi / yin / ying / yong / you / yu / yuan / yue / yun
    0x5440: 'ya',  0x538B: 'ya',  0x9E2D: 'ya',  0x7259: 'ya',  0x54D1: 'ya',  0x4E9A: 'ya',
    0x773C: 'yan',  0x8A00: 'yan',  0x6F14: 'yan',  0x989C: 'yan',  0x4E25: 'yan',  0x7814: 'yan',  0x9A8C: 'yan',  0x70DF: 'yan',  0x538C: 'yan',  0x5BB4: 'yan',
    0x6837: 'yang',  0x517B: 'yang',  0x9633: 'yang',  0x6D0B: 'yang',  0x7F8A: 'yang',  0x592E: 'yang',  0x75D2: 'yang',
    0x8981: 'yao',  0x836F: 'yao',  0x54AC: 'yao',  0x8000: 'yao',  0x9065: 'yao',  0x6447: 'yao',  0x5996: 'yao',
    0x4E5F: 'ye',  0x8036: 'ye',  0x591C: 'ye',  0x4E1A: 'ye',  0x7237: 'ye',  0x91CE: 'ye',  0x53F6: 'ye',  0x9875: 'ye',
    0x4E00: 'yi',  0x5DF2: 'yi',  0x4EE5: 'yi',  0x610F: 'yi',  0x5F02: 'yi',  0x7591: 'yi',  0x4EBF: 'yi',  0x8BAE: 'yi',  0x5937: 'yi',  0x79FB: 'yi',  0x5B9C: 'yi',  0x4F9D: 'yi',  0x76CA: 'yi',  0x5FC6: 'yi',  0x827A: 'yi',  0x6613: 'yi',  0x8863: 'yi',  0x533B: 'yi',  0x6905: 'yi',  0x4EEA: 'yi',  0x4E49: 'yi',
    0x56E0: 'yin',  0x97F3: 'yin',  0x5F15: 'yin',  0x94F6: 'yin',  0x5370: 'yin',  0x9690: 'yin',  0x996E: 'yin',  0x9634: 'yin',
    0x5E94: 'yin',  0x5F71: 'yin',  0x8D62: 'yin',  0x786C: 'yin',  0x8425: 'yin',  0x8FCE: 'yin',  0x6620: 'yin',  0x9E70: 'yin',  0x6A31: 'yin',
    0x7528: 'yong',  0x6C38: 'yong',  0x52C7: 'yong',  0x62E5: 'yong',  0x6D8C: 'yong',
    0x6709: 'you',  0x53C8: 'you',  0x53CB: 'you',  0x7531: 'you',  0x6E38: 'you',  0x53F3: 'you',  0x4F18: 'you',  0x6CB9: 'you',  0x5E7C: 'you',  0x8BF1: 'you',  0x5FE7: 'you',
    0x4E0E: 'yu',  0x4E8E: 'yu',  0x8BED: 'yu',  0x96E8: 'yu',  0x9C7C: 'yu',  0x9884: 'yu',  0x9047: 'yu',  0x80B2: 'yu',  0x6B32: 'yu',  0x7389: 'yu',  0x57DF: 'yu',  0x611A: 'yu',  0x4F59: 'yu',  0x6108: 'yu',  0x5B87: 'yu',  0x7FBD: 'yu',
    0x5143: 'yuan',  0x539F: 'yuan',  0x8FDC: 'yuan',  0x613F: 'yuan',  0x56ED: 'yuan',  0x5458: 'yuan',  0x5706: 'yuan',  0x6E90: 'yuan',  0x7F18: 'yuan',  0x6028: 'yuan',
    0x6708: 'yue',  0x8D8A: 'yue',  0x7EA6: 'yue',  0x8DC3: 'yue',  0x9605: 'yue',  0x4E91: 'yun',  0x8FD0: 'yun',  0x5141: 'yun',  0x6655: 'yun',  0x97F5: 'yun',
    // za / zai / zan / zang / zao / ze / zei / zen / zeng / zha / zhai / zhan / zhang / zhao / zhe / zhen / zheng / zhi / zhong / zhou / zhu / zhua / zhuai / zhuan / zhuang / zhui / zhun / zhuo / zi / zong / zou / zu / zuan / zui / zun / zuo
    0x6742: 'za',  0x7838: 'za',  0x5728: 'zai',  0x518D: 'zai',  0x8F7D: 'zai',  0x707E: 'zai',  0x54B1: 'zan',  0x8D5E: 'zan',  0x6682: 'zan',  0x810F: 'zang',  0x846C: 'zang',
    0x65E9: 'zao',  0x9020: 'zao',  0x7CDF: 'zao',  0x566A: 'zao',  0x5219: 'ze',  0x8D23: 'ze',  0x62E9: 'ze',  0x8D3C: 'zei',  0x600E: 'zen',  0x589E: 'zen',
    0x70B8: 'za',  0x624E: 'za',  0x6E23: 'za',  0x6458: 'zai',  0x7A84: 'zai',  0x503A: 'zai',
    0x7AD9: 'zan',  0x6218: 'zan',  0x5360: 'zan',  0x5C55: 'zan',  0x65A9: 'zan',  0x5F20: 'zang',  0x638C: 'zang',  0x6DA8: 'zang',  0x4E08: 'zang',
    0x627E: 'zao',  0x7167: 'zao',  0x7740: 'zao',  0x62DB: 'zao',  0x8D75: 'zao',  0x8FD9: 'ze',  0x8005: 'ze',  0x906E: 'ze',  0x6298: 'ze',
    0x771F: 'zen',  0x9547: 'zen',  0x9635: 'zen',  0x9488: 'zen',  0x9707: 'zen',
    0x6B63: 'zen',  0x6574: 'zen',  0x8BC1: 'zen',  0x653F: 'zen',  0x4E89: 'zen',  0x6323: 'zen',  0x5E27: 'zen',
    0x4E4B: 'zi',  0x53EA: 'zi',  0x77E5: 'zi',  0x76F4: 'zi',  0x5236: 'zi',  0x6307: 'zi',  0x81F3: 'zi',  0x6CBB: 'zi',  0x5FD7: 'zi',  0x503C: 'zi',  0x8D28: 'zi',  0x804C: 'zi',  0x7EB8: 'zi',  0x6B62: 'zi',  0x7F6E: 'zi',
    0x5B57: 'zi',  0x81EA: 'zi',  0x5B50: 'zi',  0x7D2B: 'zi',  0x8D44: 'zi',  0x59FF: 'zi',  0x4ED4: 'zi',
    0x4E2D: 'zong',  0x79CD: 'zong',  0x4F17: 'zong',  0x7EC8: 'zong',  0x603B: 'zong',  0x7EB5: 'zong',
    0x5468: 'zou',  0x6D32: 'zou',  0x821F: 'zou',  0x8D70: 'zou',  0x594F: 'zou',
    0x4E3B: 'zu',  0x4F4F: 'zu',  0x52A9: 'zu',  0x6CE8: 'zu',  0x732A: 'zu',  0x7EC4: 'zu',  0x8DB3: 'zu',  0x7956: 'zu',  0x963B: 'zu',  0x65CF: 'zu',  0x79DF: 'zu',
    0x6293: 'zua',  0x8F6C: 'zuan',  0x4E13: 'zuan',  0x8D5A: 'zuan',  0x94BB: 'zuan',
    0x88C5: 'zuang',  0x72B6: 'zuang',  0x649E: 'zuang',  0x58EE: 'zuang',
    0x8FFD: 'zui',  0x5760: 'zui',  0x6700: 'zui',  0x5634: 'zui',  0x9189: 'zui',  0x7F6A: 'zui',
    0x51C6: 'zun',  0x5C0A: 'zun',  0x9075: 'zun',
    0x684C: 'zuo',  0x6349: 'zuo',  0x62D9: 'zuo',  0x505A: 'zuo',  0x4F5C: 'zuo',  0x5750: 'zuo',  0x5DE6: 'zuo',  0x6628: 'zuo',
  };
}
