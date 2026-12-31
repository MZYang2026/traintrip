// 双语（zh / en）字符串表与线路内容英文化
//
//   · 语言按 languageCode 解析：仅 en 生效，其余回退中文
//   · UI 字符串：zh / en 两种取值互不相同且非空
//   · 线路 JSON：en 模式下取 nameEn / titleEn 等英文字段，
//     zh 模式回退中文；两种模式下 validate() 均 0 问题

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';

import 'package:kuangdang/core/i18n.dart';
import 'package:kuangdang/core/journey/journey.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() => S.lang = AppLang.zh);

  group('S 语言解析', () {
    test('en → 英文，其他 → 中文回退', () {
      S.initFromLanguageCode('en');
      expect(S.lang, AppLang.en);
      expect(S.settings, 'Settings');

      S.initFromLanguageCode('zh');
      expect(S.lang, AppLang.zh);
      expect(S.settings, '设置');

      S.initFromLanguageCode('ja');
      expect(S.lang, AppLang.zh);

      S.initFromLanguageCode('EN-us');
      expect(S.lang, AppLang.en);
    });

    test('核心 UI 字符串双语非空且互不相同', () {
      final keys = <String>[];
      S.lang = AppLang.zh;
      final zh = {
        for (final k in [
          S.brand,
          S.settings,
          S.startJourney,
          S.continueWatching,
          S.overallProgress,
          S.restorePurchases,
          S.fullJourney,
          S.completedBadge,
        ])
          k: k
      };
      keys.clear();
      S.lang = AppLang.en;
      final en = {
        S.brand,
        S.settings,
        S.startJourney,
        S.continueWatching,
        S.overallProgress,
        S.restorePurchases,
        S.fullJourney,
        S.completedBadge,
      };
      for (final v in zh.keys) {
        expect(v, isNotEmpty, reason: 'zh 值不应为空');
      }
      for (final v in en) {
        expect(v, isNotEmpty, reason: 'en 值不应为空');
        expect(zh.containsKey(v), isFalse, reason: 'en 值不应与 zh 相同：$v');
      }
    });

    test('插值字符串两种语言都可用', () {
      S.lang = AppLang.zh;
      expect(S.minutes(8), '8 分钟');
      expect(S.completedCount(2, 5), '已看完 2 / 5 段');
      expect(S.watchingPct(42), '观看中 42%');
      S.lang = AppLang.en;
      expect(S.minutes(8), '8 min');
      expect(S.completedCount(2, 5), '2 / 5 completed');
      expect(S.watchingPct(42), 'Watching 42%');
    });
  });

  group('线路内容英文化', () {
    late Journey zhJourney;
    late Journey enJourney;

    setUpAll(() async {
      S.lang = AppLang.zh;
      final raw =
          await rootBundle.loadString('assets/journeys/xiamen-shenzhen.json');
      zhJourney = Journey.decode(raw);
      S.lang = AppLang.en;
      enJourney = Journey.decode(raw);
    });

    tearDown(() => S.lang = AppLang.zh);

    test('zh 模式取中文名', () {
      S.lang = AppLang.zh; // 名称是按访问时语言动态解析的，须显式设定
      expect(zhJourney.name, '厦门 → 深圳');
      expect(zhJourney.segments.first.name, '厦门湾 · 出发');
      expect(zhJourney.segments.first.subscenes.first.title, '湾口晨光');
    });

    test('en 模式取英文名，节点与解说随语言', () {
      S.lang = AppLang.en;
      expect(enJourney.name, 'Xiamen → Shenzhen');
      expect(enJourney.subtitle, contains('coast'));
      expect(enJourney.segments.first.name, 'Xiamen Bay · Departure');
      expect(
        enJourney.segments.first.subscenes.first.title,
        'Morning light at the bay mouth',
      );
      expect(enJourney.segments.first.narration, contains('Morning light'));
    });

    test('成都线 en 模式同样英文化且 validate 通过', () async {
      final raw =
          await rootBundle.loadString('assets/journeys/chengdu-lhasa.json');
      S.lang = AppLang.en;
      final j = Journey.decode(raw);
      expect(j.name, 'Chengdu → Lhasa');
      expect(j.segments.first.name, 'Chengdu Plain');
      expect(j.validate(), isEmpty);
      S.lang = AppLang.zh;
      final jZh = Journey.decode(raw);
      expect(jZh.name, '成都 → 拉萨');
      expect(jZh.validate(), isEmpty);
    });
  });
}
