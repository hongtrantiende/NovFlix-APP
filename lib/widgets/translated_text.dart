import 'dart:async';

import 'package:material_ui/material_ui.dart';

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
