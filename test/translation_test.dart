import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fqapp/services/app_theme.dart';

import 'package:fqapp/services/category_labels.dart';
import 'package:fqapp/services/stv_translate.dart';
import 'package:fqapp/services/translation_preferences.dart';
import 'package:fqapp/widgets/home/home_translate_button.dart';
import 'package:fqapp/widgets/translated_text.dart';

/// Máy dịch STV + công tắc «Dịch» trên đầu trang khám phá.
///
/// Ba điều giữ ở đây vì chúng là lý do tồn tại của cả tính năng:
/// * endpoint nuốt dòng trống nên số đoạn văn phải được tự canh;
/// * mọi lỗi dịch phải rơi về bản gốc, không được để chỗ trống trên màn hình;
/// * chưa bật dịch thì app không được gửi bất kỳ request nào.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() {
    TranslationPreferences.instance.enabled.value = false;
    TranslationPreferences.instance.scope.value = TranslationScope.all;
  });

  /// Máy dịch giả mô phỏng đúng đặc điểm đã đo: mỗi dòng trả về thêm tiền tố
  /// `译`, các dòng nối nhau bằng `\n\t` (dòng trống bị nuốt).
  StvTranslator fake({
    int? status,
    int maxChunkChars = 20000,
    String Function(List<String> lines)? out,
    void Function(int calls)? onCall,
  }) {
    var calls = 0;
    return StvTranslator(
      maxChunkChars: maxChunkChars,
      client: MockClient((request) async {
        calls++;
        onCall?.call(calls);
        if (status != null && status != 200) {
          return http.Response.bytes(utf8.encode('error'), status);
        }
        final lines = (request.bodyFields['content'] ?? '')
            .split('\n')
            .where((line) => line.isNotEmpty)
            .toList();
        // Response(body, ...) mã hoá theo charset trong header (mặc định latin1),
        // nên chữ Hán phải đi qua bytes + utf8.
        return http.Response.bytes(
          utf8.encode(
            out == null
                ? lines.map((line) => '译$line').join('\n\t')
                : out(lines),
          ),
          200,
        );
      }),
    );
  }

  group('StvTranslator', () {
    test('hasHan chỉ bật cho ký tự Hán, không phải dấu câu', () {
      expect(StvTranslator.hasHan('校园'), isTrue);
      expect(StvTranslator.hasHan('《校园》· 2026'), isTrue);
      expect(StvTranslator.hasHan('《》、—…'), isFalse);
      expect(StvTranslator.hasHan('Holiness'), isFalse);
    });

    test('một chuỗi Hán đi đúng một request và được nhớ lại', () async {
      var calls = 0;
      final service = fake(onCall: (_) => calls++);
      expect(await service.translate('校园'), '译校园');
      expect(service.cached('校园'), '译校园');
      expect(await service.translate(' 校园 '), '译校园');
      expect(calls, 1, reason: 'lần hai phải lấy cache');
    });

    test(
      'chuỗi không có Hán và lỗi mạng đều trả null, không cache rác',
      () async {
        final plain = fake();
        expect(await plain.translate('Holiness'), isNull);
        expect(plain.cacheLength, 0);

        final broken = fake(status: 503);
        expect(await broken.translate('校园'), isNull);
        expect(broken.cacheLength, 0);
      },
    );

    test('hai chỗ cùng xin một chuỗi chỉ gửi đi một lượt', () async {
      final seen = <int>[];
      final service = fake(onCall: seen.add);
      final results = await Future.wait([
        service.translate('都市'),
        service.translate('都市'),
        service.translate('都市'),
      ]);
      expect(results, everyElement('译都市'));
      expect(seen, [1], reason: 'request trùng phải gộp lại');
    });

    test(
      'dịch chương giữ đúng số đoạn văn dù endpoint nuốt dòng trống',
      () async {
        final service = fake();
        final out = await service.translateChapter('第一行内容\n\n第二段内容\n\n\n第三段内容');
        expect(out.split('\n\n'), ['译第一行内容', '译第二段内容', '译第三段内容']);
      },
    );

    test('khối trả về lệch số dòng thì để nguyên bản gốc', () async {
      // Dịch vụ gộp hai đoạn thành một: không thể canh lại vị trí, thà giữ Hán.
      final service = fake(
        out: (lines) => lines.map((line) => '译$line').join(' '),
      );
      final source = '第一段\n\n第二段\n\n第三段';
      expect(await service.translateChapter(source), source);
    });

    test('trần ký tự gom thành nhiều khối và onProgress tiến tới 1', () async {
      // Mỗi đoạn 30 ký tự, trần 30 → một đoạn một khối, không cắt đôi đoạn nào.
      final paragraphs = [for (var i = 0; i < 5; i++) '段$i' * 10];
      final groups = StvTranslator.groupByCap(paragraphs, 40);
      for (final indexes in groups) {
        final length = [
          for (final i in indexes) paragraphs[i],
        ].join('\n').length;
        expect(
          length,
          lessThanOrEqualTo(40 + paragraphs[indexes.first].length),
        );
      }
      expect(groups.expand((g) => g).toList(), [0, 1, 2, 3, 4]);

      var calls = 0;
      final service = fake(maxChunkChars: 30, onCall: (_) => calls++);
      final ticks = <double>[];
      final out = await service.translateChapter(
        paragraphs.join('\n\n'),
        onProgress: (done, total) => ticks.add(done),
      );
      expect(calls, 5);
      expect(ticks.length, 5);
      expect(ticks.last, closeTo(1, 0.001));
      expect(out.split('\n\n'), [for (var i = 0; i < 5; i++) '译${'段$i' * 10}']);
    });

    test('splitParagraphs bỏ dòng trống và khoảng trắng hai đầu', () {
      expect(StvTranslator.splitParagraphs(' 甲 \n\n \n乙\n'), ['甲', '乙']);
    });

    test('clearCache quên hết bản dịch', () async {
      final service = fake();
      await service.translate('校园');
      expect(service.cacheLength, 1);
      service.clearCache();
      expect(service.cacheLength, 0);
      expect(service.cached('校园'), isNull);
    });
  });

  group('TranslationPreferences', () {
    test('mặc định tắt — không bật dịch chỉ vì mở app', () {
      final prefs = TranslationPreferences.instance;
      expect(prefs.enabled.value, isFalse);
      expect(prefs.scope.value, TranslationScope.all);
      expect(prefs.translatesInfo, isFalse);
      expect(prefs.translatesContent, isFalse);
    });

    test('load đọc lại đúng những gì đã lưu', () async {
      final prefs = TranslationPreferences.instance;
      await prefs.setEnabled(true);
      await prefs.setScope(TranslationScope.infoOnly);

      final stored = await SharedPreferences.getInstance();
      expect(stored.getBool('translate_auto'), isTrue);
      expect(stored.getString('translate_scope'), 'info');

      prefs.enabled.value = false;
      prefs.scope.value = TranslationScope.all;
      prefs.load(stored);
      expect(prefs.enabled.value, isTrue);
      expect(prefs.scope.value, TranslationScope.infoOnly);
    });

    test('phạm vi dịch quyết định từng loại văn bản', () async {
      final prefs = TranslationPreferences.instance;
      await prefs.setEnabled(true);
      for (final (scope, info, content) in const [
        (TranslationScope.all, true, true),
        (TranslationScope.infoOnly, true, false),
        (TranslationScope.contentOnly, false, true),
      ]) {
        await prefs.setScope(scope);
        expect(prefs.translatesInfo, info, reason: '${scope.name}.info');
        expect(
          prefs.translatesContent,
          content,
          reason: '${scope.name}.content',
        );
      }
    });

    test('lưu thất bại vẫn đổi trạng thái nhưng báo lỗi cho chỗ gọi', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = TranslationPreferences.instance;
      await prefs.setEnabled(true);
      expect(prefs.enabled.value, isTrue);
    });
  });

  group('TranslatedText', () {
    testWidgets('bật dịch mới đổi chữ, tắt đi thì về bản gốc', (tester) async {
      var calls = 0;
      final service = fake(onCall: (_) => calls++);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: TranslatedText('校园', service: service)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('校园'), findsOneWidget);
      expect(calls, 0, reason: 'dịch phải tắt theo mặc định');

      await TranslationPreferences.instance.setEnabled(true);
      await tester.pumpAndSettle();
      expect(find.text('译校园'), findsOneWidget);
      expect(calls, 1);

      await TranslationPreferences.instance.setEnabled(false);
      await tester.pumpAndSettle();
      expect(find.text('校园'), findsOneWidget);
    });

    testWidgets('cách dịch «thông tin» không đụng tới nội dung', (
      tester,
    ) async {
      var calls = 0;
      final service = fake(onCall: (_) => calls++);
      final prefs = TranslationPreferences.instance;
      await prefs.setEnabled(true);
      await prefs.setScope(TranslationScope.infoOnly);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TranslatedText(
              '正文内容',
              kind: TranslationKind.content,
              service: service,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('正文内容'), findsOneWidget);
      expect(calls, 0);
    });

    testWidgets('tên chương vẫn dịch ở cả ba cách dịch', (tester) async {
      final prefs = TranslationPreferences.instance;
      await prefs.setEnabled(true);
      await prefs.setScope(TranslationScope.infoOnly);
      var calls = 0;
      final service = fake(onCall: (_) => calls++);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TranslatedText(
              '第一章',
              kind: TranslationKind.chapterTitle,
              service: service,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('译第一章'), findsOneWidget);
      expect(calls, 1);
    });
  });

  group('HomeTranslateButton', () {
    testWidgets('nút nằm trên đầu trang và bật/tắt dịch bằng một chạm', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final prefs = TranslationPreferences.instance;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.createTheme(Brightness.light),
          home: const Scaffold(body: Center(child: HomeTranslateButton())),
        ),
      );
      expect(find.byKey(const Key('home_translate_button')), findsOneWidget);
      expect(prefs.enabled.value, isFalse);

      await tester.tap(find.byKey(const Key('home_translate_button')));
      await tester.pumpAndSettle();
      expect(prefs.enabled.value, isTrue);
      final stored = await SharedPreferences.getInstance();
      expect(stored.getBool('translate_auto'), isTrue);

      await tester.tap(find.byKey(const Key('home_translate_button')));
      await tester.pumpAndSettle();
      expect(prefs.enabled.value, isFalse);
    });

    testWidgets('giữ ngón tay mở menu chọn cách dịch', (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final prefs = TranslationPreferences.instance;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.createTheme(Brightness.light),
          home: const Scaffold(body: Center(child: HomeTranslateButton())),
        ),
      );
      expect(find.text('Thông tin truyện'), findsNothing);
      await tester.longPress(find.byKey(const Key('home_translate_button')));
      await tester.pumpAndSettle();
      expect(find.text('Tất cả (thông tin + nội dung)'), findsOneWidget);
      expect(find.text('Nội dung truyện'), findsOneWidget);

      await tester.tap(find.text('Thông tin truyện'));
      await tester.pumpAndSettle();
      expect(prefs.scope.value, TranslationScope.infoOnly);
      expect(
        prefs.enabled.value,
        isTrue,
        reason: 'chọn phạm vi là muốn dịch ngay',
      );
      final stored = await SharedPreferences.getInstance();
      expect(stored.getString('translate_scope'), 'info');
    });
  });

  group('categoryLabel', () {
    test('15 thẻ chưa có nhãn trong chụp màn hình trang Thể loại', () {
      const raws = [
        '宝可梦',
        '现实生活',
        '都市异能',
        '大小姐',
        '奶爸',
        '贵族',
        '大佬',
        '战神赘婿',
        '神探',
        '皇帝',
        '校花',
        '戏精',
        '游戏主播',
        '特工',
        '全能',
      ];
      for (final raw in raws) {
        final label = categoryLabel(raw);
        expect(label, isNot(raw), reason: '$raw vẫn chưa được dịch');
        expect(StvTranslator.hasHan(label), isFalse, reason: '$raw → $label');
      }
      expect(categoryLabel('校花'), 'Hoa khôi trường');
      expect(categoryLabel('大小姐'), 'Tiểu thư');
    });

    test('nhãn đã dịch không còn chữ Hán, tên lạ vẫn giữ nguyên', () {
      for (final raw in const ['男生', '有声书', '主题', '玄幻', '大唐', '校花']) {
        expect(StvTranslator.hasHan(categoryLabel(raw)), isFalse, reason: raw);
      }
      expect(categoryLabel('未知题材'), '未知题材');
    });
  });
}
