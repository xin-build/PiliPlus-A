/// Pakku 风格弹幕文本归一器：全半角、大小写、简繁折叠、语气词/标点剥离与拉长叠词收敛
abstract final class DanmakuNormalizer {
  static final RegExp _trailingPunct = RegExp(
    r'''[!！?？~～.。,，、·…—\-_+=*/\\'"`()\[\]{}【】「」『』\s]+$''',
  );
  static final RegExp _leadingPunct = RegExp(
    r'''^[!！?？~～.。,，、·…—\-_+=*/\\'"`()\[\]{}【】「」『』\s]+''',
  );
  static final RegExp _innerPunct = RegExp(
    r'''[!！?？~～.。,，、·…\s]+''',
  );
  static const String _moodParticles = '啊呀呢吧嘛哦哇啦咯嘞呗';

  static String foldTraditionalAndWidth(String input) {
    final buf = StringBuffer();
    for (final rune in input.runes) {
      int r = rune;
      if (r == 0x3000) {
        r = 0x20;
      } else if (r >= 0xFF01 && r <= 0xFF5E) {
        r = r - 0xFEE0;
      }
      if (r >= 0x41 && r <= 0x5A) {
        r += 32;
      }
      r = _tradToSimp[r] ?? r;
      buf.writeCharCode(r);
    }
    return buf.toString();
  }

  /// 将连续重复字符折叠（如「哈哈哈哈哈」->「哈哈」，「666666」->「66」，「awwwww」->「aww」）
  static String collapseRepeats(String text, {int maxRun = 2}) {
    final runes = text.runes.toList();
    if (runes.length <= maxRun) return text;
    final buf = StringBuffer();
    int? prev;
    int run = 0;
    for (final r in runes) {
      if (r == prev) {
        run++;
        if (run <= maxRun) {
          buf.writeCharCode(r);
        }
      } else {
        prev = r;
        run = 1;
        buf.writeCharCode(r);
      }
    }
    return buf.toString();
  }

  /// 生成核心归一化键：
  /// - [sensitivity] 0 = 仅小写+全半角+首尾标点
  /// - [sensitivity] 1/2 = 同时折叠繁体、连续重复字与末尾语气助词
  static String normalize(String raw, {int sensitivity = 1}) {
    var s = foldTraditionalAndWidth(raw).trim();
    if (s.isEmpty) return '';
    s = s.replaceAll(_leadingPunct, '').replaceAll(_trailingPunct, '');
    if (sensitivity >= 1) {
      s = s.replaceAll(_innerPunct, '');
      s = collapseRepeats(s, maxRun: sensitivity >= 2 ? 1 : 2);
      if (s.runes.length > 2) {
        while (s.runes.length > 2) {
          final last = String.fromCharCode(s.runes.last);
          if (_moodParticles.contains(last)) {
            final runes = s.runes.toList();
            s = String.fromCharCodes(runes.sublist(0, runes.length - 1));
          } else {
            break;
          }
        }
      }
    }
    return s.isEmpty ? raw.trim().toLowerCase() : s;
  }

  static bool containsCjk(String text) {
    for (final r in text.runes) {
      if (r >= 0x4E00 && r <= 0x9FFF) return true;
    }
    return false;
  }

  static const Map<int, int> _tradToSimp = {
    0x9019: 0x8FD9, // 這->这
    0x55CE: 0x5417, // 嗎->吗
    0x88E1: 0x91CC, // 裡->里
    0x8AAA: 0x8BF4, // 說->说
    0x5011: 0x4EEC, // 們->们
    0x9EBD: 0x4E48, // 麼->么
    0x500B: 0x4E2A, // 個->个
    0x9EDE: 0x70B9, // 點->点
    0x5C0D: 0x5BF9, // 對->对
    0x9084: 0x8FD8, // 還->还
    0x570B: 0x56FD, // 國->国
    0x6642: 0x65F6, // 時->时
    0x6703: 0x4F1A, // 會->会
    0x4F86: 0x6765, // 來->来
    0x904E: 0x8FC7, // 過->过
    0x52D5: 0x52A8, // 動->动
    0x7D93: 0x7ECF, // 經->经
    0x982D: 0x5934, // 頭->头
    0x9EB5: 0x9762, // 麵->面
    0x8ECA: 0x8F66, // 車->车
    0x6A5F: 0x673A, // 機->机
    0x95DC: 0x5173, // 關->关
    0x96FB: 0x7535, // 電->电
    0x5B78: 0x5B66, // 學->学
    0x6A02: 0x4E50, // 樂->乐
    0x5BE6: 0x5B9E, // 實->实
    0x5BEB: 0x5199, // 寫->写
    0x898B: 0x89C1, // 見->见
    0x554F: 0x95EE, // 問->问
    0x611B: 0x7231, // 愛->爱
    0x6C23: 0x6C14, // 氣->气
    0x7D05: 0x7EA2, // 紅->红
    0x9EC3: 0x9EC4, // 黃->黄
    0x85CD: 0x84DD, // 藍->蓝
    0x7DA0: 0x7EFF, // 綠->绿
    0x842C: 0x4E07, // 萬->万
    0x5104: 0x4EBF, // 億->亿
    0x96D9: 0x53CC, // 雙->双
    0x55AE: 0x5355, // 單->单
    0x865F: 0x53F7, // 號->号
    0x7DDA: 0x7EBF, // 線->线
    0x7DB2: 0x7F51, // 網->网
    0x8072: 0x58F0, // 聲->声
    0x807D: 0x542C, // 聽->听
    0x8A71: 0x8BDD, // 話->话
    0x8A9E: 0x8BED, // 語->语
    0x8B80: 0x8BFB, // 讀->读
    0x8CB7: 0x4E70, // 買->买
    0x8CE3: 0x5356, // 賣->卖
    0x9322: 0x94B1, // 錢->钱
    0x98DB: 0x98DE, // 飛->飞
    0x9B5A: 0x9C7C, // 魚->鱼
    0x9CE5: 0x9E1F, // 鳥->鸟
    0x9F8D: 0x9F99, // 龍->龙
    0x9CF3: 0x51E4, // 鳳->凤
    0x96F2: 0x4E91, // 雲->云
    0x98A8: 0x98CE, // 風->风
    0x5922: 0x68A6, // 夢->梦
    0x6DDA: 0x6CEA, // 淚->泪
    0x6BBA: 0x6740, // 殺->杀
    0x6230: 0x6218, // 戰->战
    0x7121: 0x65E0, // 無->无
    0x8207: 0x4E0E, // 與->与
    0x70BA: 0x4E3A, // 為->为
    0x5F9E: 0x4ECE, // 從->从
    0x9032: 0x8FDB, // 進->进
    0x958B: 0x5F00, // 開->开
    0x9580: 0x95E8, // 門->门
    0x9577: 0x957F, // 長->长
    0x7E3D: 0x603B, // 總->总
    0x5F37: 0x5F3A, // 強->强
    0x96E3: 0x96BE, // 難->难
    0x61C9: 0x5E94, // 應->应
    0x8A72: 0x8BE5, // 該->该
    0x8B93: 0x8BA9, // 讓->让
    0x7D66: 0x7ED9, // 給->给
    0x5C07: 0x5C06, // 將->将
    0x6709: 0x6709,
    0x6C92: 0x6CA1, // 沒->没
    0x89BA: 0x89C9, // 覺->觉
    0x5E79: 0x5E72, // 幹->干
    0x81E5: 0x5367, // 臥->卧
    0x767C: 0x53D1, // 發->发
  };
}
