import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../services/boss_key_service.dart';
import '../services/playback_hotkey_preferences.dart';
import '../services/playback_hotkey_service.dart';
import '../services/platform_capabilities.dart';
import '../widgets/settings/desktop_hotkey_recorder.dart';
import '../widgets/settings/settings_archive_rows.dart';
import 'settings_category_page.dart';

class PlaybackHotkeySettingsPage extends StatefulWidget {
  const PlaybackHotkeySettingsPage({super.key});

  @override
  State<PlaybackHotkeySettingsPage> createState() =>
      _PlaybackHotkeySettingsPageState();
}

class _PlaybackHotkeySettingsPageState
    extends State<PlaybackHotkeySettingsPage> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(PlaybackHotkeyPreferences.instance.load());
  }

  Future<void> _apply(Future<BossKeyApplyResult> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await action();
      if (!result.ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(result.errorMessage ?? 'Đặt phím tắt thất bại')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefs = PlaybackHotkeyPreferences.instance;
    final service = PlaybackHotkeyService.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([
        prefs.enabled,
        prefs.shortcut,
        service.status,
      ]),
      builder: (context, _) => SettingsCategoryPage(
        title: 'Phím tắt phát toàn cục',
        code: 'SYSTEM / PLAYBACK HOTKEY',
        items: [
          SettingsItem(
            icon: CupertinoIcons.playpause,
            title: 'Bật phát/tạm dừng toàn cục',
            rowBuilder: (_) => SettingsToggleRow(
              key: const ValueKey('settings-playback-hotkey-toggle'),
              icon: CupertinoIcons.playpause,
              title: 'Bật phát/tạm dừng toàn cục',
              description: supportsSystemTts
                  ? 'Đổi phát/tạm dừng cho nghe sách, đọc hệ thống hoặc video gần nhất khi đang ở ứng dụng khác hoặc mất tiêu điểm; không có phiên phát thì không làm gì'
                  : 'Đổi phát/tạm dừng cho nghe sách hoặc video gần nhất khi ở ứng dụng khác hoặc mất tiêu điểm; không có phiên phát thì không làm gì',
              value: prefs.enabled.value,
              optimistic: false,
              onChanged: _busy
                  ? null
                  : (value) => _apply(() => service.setEnabled(value)),
            ),
          ),
          SettingsItem(
            icon: CupertinoIcons.keyboard,
            title: 'Phím tắt tùy chỉnh',
            subtitle: 'Sẽ báo khi trùng với phím ẩn nhanh hoặc ứng dụng khác, và giữ phím tắt cũ',
            trailing: Text(prefs.shortcut.value.formatLabel()),
            onTap: _busy
                ? null
                : (context, _) => showDialog<Object>(
                    context: context,
                    builder: (_) => DesktopHotkeyRecorderDialog(
                      initialShortcut: prefs.shortcut.value,
                      playback: true,
                    ),
                  ),
          ),
          SettingsItem(
            icon: CupertinoIcons.arrow_counterclockwise,
            title: 'Khôi phục phím tắt mặc định',
            subtitle: PlaybackHotkeyPreferences.defaultShortcut.formatLabel(),
            onTap: _busy
                ? null
                : (_, _) => _apply(
                    () => service.updateShortcut(
                      PlaybackHotkeyPreferences.defaultShortcut,
                    ),
                  ),
          ),
          SettingsItem(
            icon: CupertinoIcons.info,
            title: 'Hướng dẫn sử dụng',
            rowBuilder: (_) => SettingsHint(
              service.status.value.errorMessage ??
                  (service.status.value.registered
                      ? 'Đang nghe toàn cục; đổi phím tắt có hiệu lực ngay, nhấn lại để chuyển phát hoặc tạm dừng.'
                      : 'Mặc định tắt. Bật xong phím tắt dùng được cả trong lẫn ngoài ứng dụng; tắt hoặc thoát ứng dụng sẽ giải phóng đăng ký.'),
            ),
          ),
        ],
      ),
    );
  }
}
