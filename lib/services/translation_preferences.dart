import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Cách dịch — cùng semantics `TranslationScope` bên Novela-MD3: công tắc "dịch"
/// và "dịch phần nào" là hai việc tách rời, nên bật/tắt không làm mất lựa chọn.
enum TranslationScope {
  /// Dịch cả thông tin truyện lẫn nội dung chương.
  all('all', translatesContent: true, translatesInfo: true),

  /// Chỉ tên truyện, tác giả, giới thiệu, thể loại, nhãn, tên chương.
  infoOnly('info', translatesContent: false, translatesInfo: true),

  /// Chỉ thân chương (+ tên chương, vì lật trang mà tên vẫn Hán thì vô nghĩa).
  contentOnly('content', translatesContent: true, translatesInfo: false);

  const TranslationScope(
    this.storedValue, {
    required this.translatesContent,
    required this.translatesInfo,
  });

  final String storedValue;
  final bool translatesContent;
  final bool translatesInfo;

  static TranslationScope fromStored(String? value) => values.firstWhere(
    (scope) => scope.storedValue == value,
    orElse: () => all,
  );
}

/// Bật/tắt dịch máy toàn ứng dụng + phạm vi dịch.
///
/// Một nguồn trạng thái duy nhất cho mọi chỗ (nút trên đầu trang, widget
/// [TranslatedText], hàng đợi dịch chương) — giống `DramaFeaturePreferences`:
/// `ValueNotifier` để UI rebuild, `SharedPreferences` để nhớ qua lần mở app.
class TranslationPreferences {
  TranslationPreferences._();

  static final instance = TranslationPreferences._();

  static const _enabledKey = 'translate_auto';
  static const _scopeKey = 'translate_scope';

  final ValueNotifier<bool> enabled = ValueNotifier(false);
  final ValueNotifier<TranslationScope> scope = ValueNotifier(
    TranslationScope.all,
  );

  void load(SharedPreferences preferences) {
    enabled.value = preferences.getBool(_enabledKey) ?? false;
    scope.value = TranslationScope.fromStored(preferences.getString(_scopeKey));
  }

  bool get translatesInfo => enabled.value && scope.value.translatesInfo;

  bool get translatesContent => enabled.value && scope.value.translatesContent;

  Future<void> setEnabled(bool value) => _write(
    () => SharedPreferences.getInstance().then(
      (preferences) => preferences.setBool(_enabledKey, value),
    ),
    () => enabled.value = value,
  );

  Future<void> setScope(TranslationScope value) => _write(
    () => SharedPreferences.getInstance().then(
      (preferences) => preferences.setString(_scopeKey, value.storedValue),
    ),
    () => scope.value = value,
  );

  /// Trạng thái vẫn đổi được khi ghi đĩa hỏng — cùng xử lý với các preference
  /// khác trong app: người dùng thấy kết quả ngay, báo lỗi ở phía gọi.
  Future<void> _write(
    Future<bool> Function() save,
    void Function() apply,
  ) async {
    apply();
    final ok = await save();
    if (!ok) throw StateError('Không lưu được thiết lập dịch');
  }
}
