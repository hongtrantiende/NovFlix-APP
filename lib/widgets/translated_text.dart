import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services/category_labels.dart';
import '../services/stv_translate.dart';
import '../services/translation_preferences.dart';

/// Phần văn bản một chỗ hiển thị xin dịch — cùng ba loại `TranslationTextKind`
/// bên Novela-MD3.
enum TranslationKind {
  /// Tên truyện, tác giả, giới thiệu, thể loại, nhãn.
  info,

  /// Tên chương: luôn đi theo bản dịch, không phụ thuộc cách dịch.
  chapterTitle,

  /// Thân chương.
  content,
}

/// Chỗ cần bản dịch nhưng không tự vẽ `Text` — tên truyện trên trang chi tiết
/// là [CopyableText], phần thân chương là `RichText`…
///
/// [builder] luôn được gọi với chuỗi nên hiển thị: bản gốc khi chưa bật dịch,
/// phạm vi dịch không gồm loại này, chuỗi không còn chữ Hán, hoặc đang chờ mạng.
/// Nhờ vậy layout của chỗ gọi không đổi — cùng khuôn `rememberTranslatedText`
/// bên Novela-MD3: **đang dịch vẫn hiện bản gốc**, không placeholder.
class TranslatedString extends StatefulWidget {
  const TranslatedString(
    this.source, {
    super.key,
    this.kind = TranslationKind.info,
    this.service,
    required this.builder,
  });

  final String source;
  final TranslationKind kind;

  /// Cho test truyền máy dịch giả; mặc định dùng [StvTranslator.instance].
  final StvTranslator? service;

  final Widget Function(BuildContext context, String value) builder;

  @override
  State<TranslatedString> createState() => _TranslatedStringState();
}

class _TranslatedStringState extends State<TranslatedString> {
  String? _translated;
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    TranslationPreferences.instance.enabled.addListener(_onSettingsChanged);
    TranslationPreferences.instance.scope.addListener(_onSettingsChanged);
    _resolve();
  }

  @override
  void didUpdateWidget(TranslatedString oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source || oldWidget.kind != widget.kind) {
      _resolve();
    }
  }

  @override
  void dispose() {
    TranslationPreferences.instance.enabled.removeListener(_onSettingsChanged);
    TranslationPreferences.instance.scope.removeListener(_onSettingsChanged);
    super.dispose();
  }

  void _onSettingsChanged() => _resolve();

  StvTranslator get _service => widget.service ?? StvTranslator.instance;

  /// Phạm vi dịch có bao gồm loại văn bản này không.
  bool get _wanted {
    final settings = TranslationPreferences.instance;
    if (!settings.enabled.value) return false;
    return switch (widget.kind) {
      TranslationKind.info => settings.scope.value.translatesInfo,
      // Cách dịch «nội dung» vẫn đổi tên chương: lật trang mà đầu trang còn Hán
      // thì bản dịch mất ngữ cảnh.
      TranslationKind.chapterTitle => true,
      TranslationKind.content => settings.scope.value.translatesContent,
    };
  }

  void _resolve() {
    if (!mounted) return;
    if (!_wanted || !StvTranslator.hasHan(widget.source)) {
      if (_translated != null) setState(() => _translated = null);
      return;
    }
    final cached = _service.cached(widget.source);
    if (cached != null) {
      if (cached != _translated) setState(() => _translated = cached);
      return;
    }
    final request = ++_requestId;
    unawaited(
      _service.translate(widget.source).then((value) {
        if (!mounted || request != _requestId || value == null) return;
        setState(() => _translated = value);
      }),
    );
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _translated ?? widget.source);
}

/// Chữ hiển thị bằng bản dịch STV khi người dùng bật dịch, ngược lại là bản gốc.
///
/// Mặc định tắt nên mọi màn hình và mọi test đang có không đổi hành vi; chỉ khi
/// bật nút «Dịch» trên đầu trang chủ các chuỗi Hán mới được gửi đi.
class TranslatedText extends StatelessWidget {
  const TranslatedText(
    this.source, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow,
    this.textAlign,
    this.kind = TranslationKind.info,
    this.service,
  });

  final String source;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;
  final TranslationKind kind;
  final StvTranslator? service;

  @override
  Widget build(BuildContext context) => TranslatedString(
    source,
    kind: kind,
    service: service,
    builder: (context, value) => Text(
      value,
      maxLines: maxLines,
      overflow: overflow,
      textAlign: textAlign,
      style: style,
    ),
  );
}

/// Một dòng thông tin phụ gồm nhiều mảnh: `tác giả · thể loại · trạng thái`.
///
/// Từng mảnh tra từ điển tĩnh rồi mới xin máy dịch, sau đó ghép lại thành
/// **một** `Text.rich` duy nhất. Hai lý do không đi tắt:
/// * gửi cả chuỗi «都市脑洞 · Đang ra» sang STV thì bản dịch viết lại luôn cả
///   nhãn Việt đã đúng ở cạnh bên;
/// * vẽ mỗi mảnh một widget riêng sẽ mất `maxLines` + ellipsis của cả dòng —
///   thứ các thẻ danh sách dựa vào để giữ chiều cao ô.
///
/// Mảnh nào sau khi tra từ điển không còn chữ Hán thì không tốn request nào.
class TranslatedMetaLine extends StatefulWidget {
  const TranslatedMetaLine({
    super.key,
    required this.parts,
    this.style,
    this.maxLines,
    this.overflow,
    this.textAlign,
    this.separator = ' \u00b7 ',
    this.service,
  });

  final List<String> parts;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;
  final String separator;

  /// Cho test truyền máy dịch giả.
  final StvTranslator? service;

  @override
  State<TranslatedMetaLine> createState() => _TranslatedMetaLineState();
}

class _TranslatedMetaLineState extends State<TranslatedMetaLine> {
  final Map<String, String> _translated = {};
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    TranslationPreferences.instance.enabled.addListener(_onSettingsChanged);
    TranslationPreferences.instance.scope.addListener(_onSettingsChanged);
    _resolve();
  }

  @override
  void didUpdateWidget(TranslatedMetaLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_sameParts(oldWidget.parts, widget.parts)) _resolve();
  }

  @override
  void dispose() {
    TranslationPreferences.instance.enabled.removeListener(_onSettingsChanged);
    TranslationPreferences.instance.scope.removeListener(_onSettingsChanged);
    super.dispose();
  }

  void _onSettingsChanged() => _resolve();

  StvTranslator get _service => widget.service ?? StvTranslator.instance;

  /// Dòng meta là thông tin tác phẩm, không phải tên chương: chỉ dịch khi phạm
  /// vi dịch gồm «thông tin».
  bool get _wanted =>
      TranslationPreferences.instance.enabled.value &&
      TranslationPreferences.instance.scope.value.translatesInfo;

  /// Nhãn sẽ hiển thị, đã qua từ điển và cắt khoảng trắng thừa.
  List<String> get _display => [
    for (final part in widget.parts)
      if (categoryLabel(part).trim().isNotEmpty) categoryLabel(part).trim(),
  ];

  static bool _sameParts(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _resolve() {
    if (!mounted) return;
    final parts = _display;
    if (!_wanted) {
      if (_translated.isNotEmpty) setState(_translated.clear);
      return;
    }
    final request = ++_requestId;
    var changed = false;
    for (final source in parts) {
      if (!StvTranslator.hasHan(source)) continue;
      final cached = _service.cached(source);
      if (cached != null && _translated[source] != cached) {
        _translated[source] = cached;
        changed = true;
      }
    }
    if (changed) setState(() {});
    for (final source in parts) {
      if (!StvTranslator.hasHan(source) || _translated.containsKey(source)) {
        continue;
      }
      unawaited(
        _service.translate(source).then((value) {
          if (!mounted || request != _requestId || value == null) return;
          setState(() => _translated[source] = value);
        }),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final parts = _display;
    if (parts.isEmpty) return const SizedBox.shrink();
    return Text.rich(
      TextSpan(
        children: [
          for (final (index, part) in parts.indexed) ...[
            if (index > 0) TextSpan(text: widget.separator, style: widget.style),
            TextSpan(text: _translated[part] ?? part, style: widget.style),
          ],
        ],
      ),
      maxLines: widget.maxLines,
      overflow: widget.overflow,
      textAlign: widget.textAlign,
      style: widget.style,
    );
  }
}
