import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_lucide/flutter_lucide.dart';

import '../services/core_library_manager.dart';
import '../services/desktop_platform.dart' show isIOSPlatform, isWindowsDesktop;
import '../widgets/home/home_design.dart';
import '../widgets/settings/settings_widgets.dart';
import '../widgets/settings/settings_presentation.dart';

class CoreLibraryPage extends StatefulWidget {
  const CoreLibraryPage({super.key});

  @override
  State<CoreLibraryPage> createState() => _CoreLibraryPageState();
}

class _CoreLibraryPageState extends State<CoreLibraryPage> {
  final _manager = CoreLibraryManager.instance;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_manager.refreshState());
  }

  Future<void> _import() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await _manager.pickAndImportCore();
      if (result == null || !mounted) return;
      final choice = await showDialog<_CoreActivationChoice>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text('Đã xác minh thư viện lõi'),
          content: const Text('Hãy chọn thời điểm áp dụng lõi vừa nhập. Lõi đang chạy sẽ không bị thay thế.'),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.pop(context, _CoreActivationChoice.nextLaunch),
              child: const Text('Có hiệu lực lần mở sau'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(context, _CoreActivationChoice.restart),
              child: const Text('Khởi động lại để áp dụng ngay'),
            ),
          ],
        ),
      );
      if (!mounted || choice == null) return;
      if (choice == _CoreActivationChoice.nextLaunch) {
        _showMessage('Đã lưu lõi nhập vào, sẽ có hiệu lực lần mở App sau');
        return;
      }
      final restarted = await _manager.restartNow();
      if (!restarted && mounted) {
        _showMessage('Nền tảng này không tự khởi động lại an toàn được, lõi nhập vào sẽ áp dụng ở lần mở sau');
      }
    } on CoreLibraryImportException catch (error) {
      if (mounted) _showMessage(error.message);
    } catch (_) {
      if (mounted) _showMessage('Nhập thư viện lõi thất bại, hãy chọn tệp đúng nền tảng');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _manager.restoreBundledCore();
      if (mounted) _showMessage('Đã khôi phục lõi tích hợp, sẽ có hiệu lực lần mở App sau');
    } catch (_) {
      if (mounted) _showMessage('Khôi phục lõi tích hợp thất bại, hãy thử lại sau');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<CoreLibraryState>(
      valueListenable: _manager.state,
      builder: (context, state, _) {
        final page = SettingsScaffold(
          title: 'Nhân lõi',
          showBack: Navigator.of(context).canPop(),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              SettingsGroupCard(
                children: [
                  SettingsRow(
                    icon: CupertinoIcons.square_stack_3d_up,
                    iconTile: true,
                    title: 'Nhân lõi hiện tại',
                    subtitle: state.version == null
                        ? state.activeSourceLabel
                        : '${state.activeSourceLabel} · ${state.version}',
                    trailing: state.pendingRestart ? const Text('Chờ khởi động lại') : null,
                  ),
                  if (state.pendingRestart)
                    SettingsRow(
                      icon: LucideIcons.info,
                      iconTile: true,
                      title: 'Lõi nhập vào đã xác minh',
                      subtitle: 'Chỉ bật sau khi chọn "Khởi động lại để áp dụng ngay" hoặc "Có hiệu lực lần mở sau"',
                      showChevron: false,
                    ),
                  if (!isIOSPlatform)
                    SettingsRow(
                      icon: CupertinoIcons.folder_badge_plus,
                      iconTile: true,
                      title: _busy ? 'Đang kiểm tra…' : 'Nhập nhân lõi',
                      subtitle: 'Kiểm tra theo nền tảng, kiến trúc, giao diện và khả năng nạp của máy',
                      onTap: _busy ? null : _import,
                    ),
                  if (state.source == CoreLibrarySource.imported)
                    SettingsRow(
                      icon: CupertinoIcons.arrow_counterclockwise,
                      iconTile: true,
                      title: 'Khôi phục nhân lõi tích hợp',
                      subtitle: 'Tắt và xóa tệp lõi đã nhập',
                      onTap: _busy ? null : _restore,
                    ),
                ],
              ),
              SizedBox(height: isWindowsDesktop ? 14 : 16),
              Text(
                isIOSPlatform
                    ? 'Trên iOS lõi được liên kết tĩnh cùng App, không hỗ trợ nhập hay đổi lúc chạy. Muốn cập nhật lõi hãy cài bản App mới.'
                    : 'Lõi nhập vào chỉ lưu trong thư mục riêng của App. Trên macOS nếu chính sách ký của hệ thống từ chối, hệ thống sẽ giữ lõi tích hợp.',
                style: TextStyle(
                  color: HomePalette.of(context).muted,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
            ],
          ),
        );
        return isWindowsDesktop ? page : SettingsPresentation(child: page);
      },
    );
  }
}

enum _CoreActivationChoice { restart, nextLaunch }
