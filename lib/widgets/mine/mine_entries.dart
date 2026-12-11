import '../../services/drama_feature_preferences.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../pages/about_page.dart';
import '../../pages/cached_books_page.dart';
import '../../pages/cached_dramas_page.dart';
import '../../pages/library_backup_page.dart';
import '../../pages/settings_page.dart';
import '../../services/app_style_tokens.dart';
import '../home/home_sheet.dart';
import '../wenku/wenku_ui.dart';

/// “我的”页的入口卡片，顺序沿用 Wenku8 Flutter 的设置／数据分层。
class MineEntries extends StatelessWidget {
  const MineEntries({super.key});

  @override
  Widget build(BuildContext context) {
    final style = AppStyleTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FeatureEntry(
          key: const ValueKey('mine-settings'),
          title: 'Cài đặt',
          subtitle: 'Đọc, diện mạo, phát và dữ liệu cục bộ',
          icon: CupertinoIcons.settings,
          onTap: () => _push(context, const SettingsPage()),
        ),
        SizedBox(height: style.entryGap),
        FeatureEntry(
          key: const ValueKey('mine-cache'),
          title: 'Bộ nhớ ngoại tuyến',
          subtitle: 'Quản lý nội dung ngoại tuyến đã tải',
          icon: CupertinoIcons.tray_arrow_down,
          onTap: () => _showCacheChoices(context),
        ),
        SizedBox(height: style.entryGap),
        FeatureEntry(
          key: const ValueKey('mine-backup'),
          title: 'Sao lưu & Nhập',
          subtitle: 'Sao lưu, khôi phục trên máy và nhập giá sách ngoài',
          icon: CupertinoIcons.archivebox,
          onTap: () => _push(context, const LibraryBackupPage()),
        ),
        SizedBox(height: style.entryGap),
        // 上游“关于”副标题显示版本与更新状态；fqapp 没有 AppUpdates 模块，
        // 这里用静态说明替代。
        FeatureEntry(
          key: const ValueKey('mine-about'),
          title: 'Giới thiệu ứng dụng',
          subtitle: 'Phiên bản & thông tin ứng dụng',
          icon: CupertinoIcons.info_circle,
          onTap: () => _push(context, const AboutPage()),
        ),
      ],
    );
  }
}

void _push(BuildContext context, Widget page) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

/// 小说与短剧使用两套缓存存储，入口仍先让用户选择要管理的类型。
Future<void> _showCacheChoices(BuildContext context) async {
  if (!DramaFeaturePreferences.visible) {
    _push(context, const CachedBooksPage());
    return;
  }
  final style = AppStyleTokens.of(context);
  await showHomeSheet<void>(
    context: context,
    title: 'Bộ nhớ ngoại tuyến',
    contentPadding: EdgeInsets.fromLTRB(
      style.pageGutter,
      4,
      style.pageGutter,
      style.panelPadding,
    ),
    children: [
      FeatureEntry(
        title: 'Bộ nhớ ngoại tuyến truyện',
        subtitle: 'Đọc tiếp ngoại tuyến, xem dung lượng và dọn bộ nhớ tạm',
        icon: CupertinoIcons.book,
        onTap: () {
          Navigator.pop(context);
          _push(context, const CachedBooksPage());
        },
      ),
      SizedBox(height: style.entryGap),
      FeatureEntry(
        title: 'Bộ nhớ ngoại tuyến phim',
        subtitle: 'Tải phim ngắn, phát ngoại tuyến và dọn bộ nhớ tạm',
        icon: CupertinoIcons.play_rectangle,
        onTap: () {
          Navigator.pop(context);
          _push(context, const CachedDramasPage());
        },
      ),
      const SizedBox(height: 8),
    ],
  );
}
