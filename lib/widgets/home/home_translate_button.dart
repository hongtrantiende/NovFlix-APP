import 'package:material_ui/material_ui.dart';
import 'package:flutter_lucide/flutter_lucide.dart';

import '../../services/stv_translate.dart';
import '../../services/translation_preferences.dart';
import 'home_design.dart';

/// Nút «Dịch» cạnh nút Thể loại trên đầu trang khám phá.
///
/// Một chạm bật/tắt dịch máy STV cho toàn ứng dụng; giữ ngón tay (hoặc bấm mũi
/// tên ở menu) để chọn **cách dịch** — tách công tắc và phạm vi như bảng Dịch
/// bên Novela-MD3, nên tắt rồi bật lại không mất lựa chọn.
///
/// Cùng khuôn [HomeThemeButton]: `ValueListenableBuilder` đọc thẳng preference,
/// không cần provider hay setState ở màn gọi.
class HomeTranslateButton extends StatelessWidget {
  const HomeTranslateButton({super.key});

  static const _scopes = [
    (TranslationScope.all, 'Tất cả (thông tin + nội dung)'),
    (TranslationScope.infoOnly, 'Thông tin truyện'),
    (TranslationScope.contentOnly, 'Nội dung truyện'),
  ];

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final settings = TranslationPreferences.instance;
    return ValueListenableBuilder<bool>(
      valueListenable: settings.enabled,
      builder: (context, on, _) => ValueListenableBuilder<TranslationScope>(
        valueListenable: settings.scope,
        builder: (context, scope, _) => MenuAnchor(
          menuChildren: [
            for (final (value, label) in _scopes)
              RadioMenuButton<TranslationScope>(
                value: value,
                groupValue: scope,
                onChanged: (picked) async {
                  if (picked == null) return;
                  await settings.setScope(picked);
                  if (!on) await settings.setEnabled(true);
                },
                child: Text(label),
              ),
            const Divider(height: 1),
            MenuItemButton(
              onPressed: () => StvTranslator.instance.clearCache(),
              child: const Text('Quên các bản dịch đã nhớ'),
            ),
          ],
          builder: (context, controller, _) => Semantics(
            label: on ? 'Tắt dịch tự động' : 'Bật dịch tự động',
            child: IconButton(
              key: const Key('home_translate_button'),
              tooltip: on
                  ? 'Đang dịch: ${_scopeLabel(scope)}'
                  : 'Dịch chữ Hán sang tiếng Việt',
              onPressed: () => _toggle(context, on),
              onLongPress: controller.open,
              style: IconButton.styleFrom(
                fixedSize: const Size.square(44),
                padding: EdgeInsets.zero,
                shape: palette.isMinimal
                    ? RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(color: palette.line, width: 0.6),
                      )
                    : const CircleBorder(),
                backgroundColor: on
                    ? HomePalette.accentOf(context).withValues(alpha: .16)
                    : palette.searchBar,
                foregroundColor: on
                    ? HomePalette.accentOf(context)
                    : (palette.isMinimal ? palette.muted : palette.ink),
              ),
              icon: const Icon(LucideIcons.languages, size: 18),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _toggle(BuildContext context, bool on) async {
    try {
      await TranslationPreferences.instance.setEnabled(!on);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Đã bật dịch nhưng không lưu được lựa chọn'),
          ),
        );
      }
    }
  }

  static String _scopeLabel(TranslationScope scope) =>
      _scopes.firstWhere((entry) => entry.$1 == scope).$2;
}
