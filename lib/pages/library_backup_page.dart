// Two presentations, one backup service.
//
// Archive keeps the Wenku8 rev ebcd7f1 `ArchiveFeaturePage` shell from #291
// (`ArchiveSection` + `ContentPanel` + `GlassTextButton`); classic restores the
// pre-#291 `settingsAppBar` layout from fqapp-backup@f329399
// (`DataTransferHeader` + `SettingsGroupCard` + fixed bottom action).
//
// fqapp's `LibraryBackupService` / `LibraryBackup` model, the snackbar/scroll
// feedback, the AI-compatible export options (whole backup and per-book AI
// assets), the group counts and the 番茄 import route are shared by both.
import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_lucide/flutter_lucide.dart';

import '../models/library_backup.dart';
import '../services/app_theme_style.dart';
import '../services/library_backup_service.dart';
import '../services/linux_platform.dart';
import '../services/pending_local_marks_store.dart';
import '../services/shelf_group_store.dart';
import '../services/shelf_store.dart';
import '../widgets/app_ui/app_ui_scope.dart';
import '../widgets/data_transfer_widgets.dart';
import '../widgets/home/home_design.dart';
import '../widgets/settings/settings_adaptive.dart';
import '../widgets/settings/settings_archive_page.dart';
import '../widgets/settings/settings_scroll_anchor.dart';
import '../widgets/wenku/wenku_ui.dart';
import 'ai_reading/settings/ai_settings_widgets.dart';
import 'fanqie_history_import_page.dart';
import 'local_marks_rebind_page.dart';
import 'multi_device_sync_page.dart';
import 'webdav_sync_page.dart';
import '../services/sync/multi_device_sync_service.dart';

class LibraryBackupPage extends StatefulWidget {
  const LibraryBackupPage({super.key});

  @override
  State<LibraryBackupPage> createState() => _LibraryBackupPageState();
}

class _LibraryBackupPageState extends State<LibraryBackupPage> {
  final _service = LibraryBackupService();
  ({LibraryBackup backup, ({int bookmarks, int underlines})? marks})? _preview;
  String? _busy;
  String? _message;
  bool _error = false;

  /// Expanded state of the "备份包含哪些内容？" block. Owned by the page, not the
  /// card: the card's shell changes with the presentation and the list item is
  /// disposed once it scrolls out of view.
  bool _helpExpanded = false;
  int _pendingLocalMarksBooks = 0;
  final _previewKey = GlobalKey();
  final _messageKey = GlobalKey();

  /// One list for both presentations, so the scroll position survives the
  /// shell switch and the visible section can be re-anchored.
  final _scroll = ScrollController();
  late final _anchor = SettingsScrollAnchor(_scroll);

  @override
  void initState() {
    super.initState();
    PendingLocalMarksStore.instance.changes.addListener(
      _refreshPendingLocalMarks,
    );
    unawaited(_refreshPendingLocalMarks());
  }

  Future<void> _refreshPendingLocalMarks() async {
    try {
      final count = await PendingLocalMarksStore.instance.count();
      if (!mounted || count == _pendingLocalMarksBooks) return;
      setState(() => _pendingLocalMarksBooks = count);
    } catch (_) {
      // Pending local marks are optional and must not disturb backup UI.
    }
  }

  @override
  void dispose() {
    PendingLocalMarksStore.instance.changes.removeListener(
      _refreshPendingLocalMarks,
    );
    _anchor.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _run(
    String label,
    Future<void> Function() action, {
    bool restoring = false,
  }) async {
    if (_busy != null) return;
    setState(() {
      _busy = label;
      _message = null;
      _error = false;
    });
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = true;
        _message = restoring
            ? 'Khôi phục chưa hoàn tất, một số bản ghi có thể đã được ghi. Có thể chạy lại cùng tệp, dữ liệu đã có vẫn được giữ.'
            : switch (error) {
                FormatException() => error.message,
                StateError() => error.message,
                PlatformException() => error.message ?? 'Thao tác tệp thất bại, hãy thử lại',
                MissingPluginException() => 'Môi trường hiện tại không hỗ trợ hộp chọn tệp hệ thống',
                _ => 'Không hoàn tất được, hãy xác nhận dữ liệu máy đã nạp và còn đủ dung lượng',
              };
      });
    } finally {
      if (mounted) {
        setState(() => _busy = null);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final target =
              (_message != null ? _messageKey : _previewKey).currentContext;
          if (target != null) {
            unawaited(
              Scrollable.ensureVisible(
                target,
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                alignment: .1,
              ),
            );
          }
        });
      }
    }
  }

  Future<void> _export() async {
    var hasAiAssets = false;
    try {
      hasAiAssets = (await _service.aiBookIds()).isNotEmpty;
    } catch (_) {
      // AI storage may be locked; the shelf backup remains usable.
    }
    if (!mounted) return;
    final confirmed =
        !hasAiAssets ||
        (await showDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('Bản sao lưu gồm những dữ liệu AI nào?'),
                content: const Text(
                  'Gồm bốn loại phản hồi hiệu đính kèm lịch sử sửa, cách sửa được chấp nhận và bảo vệ văn bản gốc, câu lệnh cùng ứng viên,'
                  'tóm lượt thử nghiệm, tổng hợp mức dùng và đoạn nội dung mà phản hồi tham chiếu.\n\n'
                  'Không gồm API Key, dòng yêu cầu gốc, chi tiết chạy và đầu ra thô của thử nghiệm.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Hủy'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Tiếp tục xuất'),
                  ),
                ],
              ),
            )) ==
            true;
    if (!confirmed || !mounted) return;
    await _run('Đang xuất, hãy chọn nơi lưu trong cửa sổ hệ thống…', () async {
      final backup = await _service.capture(includeReadingMarks: true);
      if (!mounted) return;
      final groupsReady = ShelfGroupStore.instance.isReady;
      final saved = await _service.export(backup);
      if (!mounted) return;
      setState(() {
        _message = saved
            ? 'Đã lưu tệp sao lưu: ${_counts(backup)}.\n'
                  'Phản hồi, bảo vệ, câu lệnh và mức dùng AI đã được xuất cùng; API Key không nằm trong tệp.\n'
                  'Chuyển tệp này sang thiết bị mới, ở trang này chọn nhập là được.'
                  '${_service.lastAiExportNote == null ? '' : '\n${_service.lastAiExportNote}'}'
                  '${_service.lastReadingMarksExportNote == null ? '' : '\n${_service.lastReadingMarksExportNote}'}'
                  '${backup.excludedLocalRecords > 0 ? '\n已排除 ${backup.excludedLocalRecords} 条本地书籍相关记录。' : ''}'
                  '${groupsReady ? '' : '\nBản sao lưu lần này không gồm nhóm trong giá sách.'}'
            : 'Đã hủy xuất';
      });
    });
  }

  Future<void> _exportBook() async {
    final Set<String> ids;
    try {
      ids = await _service.aiBookIds();
    } catch (error) {
      if (mounted) aiShowSnack(context, 'Đọc tài sản AI thất bại: $error');
      return;
    }
    if (!mounted) return;
    if (ids.isEmpty) {
      aiShowSnack(context, 'Máy chưa có tài sản AI nào để xuất');
      return;
    }
    final sorted = ids.toList()..sort();
    final titles = {
      for (final record in ShelfStore.instance.records())
        if (record.item.kind == 'book')
          record.item.seriesId ?? record.item.id: record.item.title,
    };
    final selected = await showAiChoiceDialog(
      context,
      title: 'Xuất tài sản AI theo sách',
      message: 'Mỗi sách một tệp sao lưu; tệp vẫn gồm giá sách và tiến độ, nhập theo thứ tự là khôi phục.',
      options: [
        for (final id in sorted)
          (
            key: id,
            label: titles[id]?.trim().isNotEmpty == true
                ? '${titles[id]}（$id）'
                : 'Sách không nằm trên giá ($id)',
            selected: false,
          ),
      ],
    );
    if (selected == null || !mounted) return;
    await _run('Đang xuất theo từng sách…', () async {
      final backup = await _service.capture(aiBookId: selected);
      if (!mounted) return;
      final saved = await _service.export(backup);
      if (!mounted) return;
      setState(() {
        _message = saved
            ? '已按书导出：$selected。${_service.lastAiExportNote == null ? '' : '\n${_service.lastAiExportNote}'}'
            : 'Đã hủy xuất';
      });
    });
  }

  Future<void> _pick() => _run('Hãy chọn tệp sao lưu, sau khi đọc sẽ hiện xem trước…', () async {
    setState(() => _preview = null);
    final backup = await _service.pick();
    if (!mounted) return;
    if (backup == null) {
      setState(() => _message = 'Đã bỏ chọn');
      return;
    }
    final marks = await _service.previewReadingMarks(backup);
    if (!mounted) return;
    setState(() {
      _preview = (backup: backup, marks: marks);
    });
  });

  Future<void> _restore() async {
    final backup = _preview?.backup;
    if (backup == null) return;
    await _run('Đang khôi phục, vui lòng chờ…', () async {
      final result = await _service.restore(backup);
      if (!mounted) return;
      setState(() {
        _preview = null;
        final groups = backup.groupsIncluded
            ? ', ${result.groups} nhóm (${result.assignments} phân loại)'
            : '';
        final ai = _service.lastAiRestore;
        final marks = _service.lastReadingMarksRestore;
        final pendingLocal = _service.lastPendingLocalMarksRestore;
        _message =
            'Khôi phục xong: thêm mới ${result.shelf} mục yêu thích, ${result.history} tiến độ,'
            '${result.episodes} tập đã đánh dấu xem$groups.\n'
            'Giữ yêu thích/tiến độ đã có trên máy'
            '${backup.shelf.length + backup.history.length - result.shelf - result.history} mục.'
            '${marks == null ? '' : '\nThêm ${marks.bookmarks} thẻ đánh dấu và ${marks.underlines} vạch gạch.'}'
            '${pendingLocal == null ? '' : '\nCòn ${pendingLocal.marks} đánh dấu của ${pendingLocal.books} sách cục bộ đang chờ liên kết; nhập sách cục bộ xong có thể gắn lại trong "Thẻ chờ liên kết".'}'
            '${ai == null ? '' : '\n${ai.summary}'}';
      });
    }, restoring: true);
  }

  static String _counts(LibraryBackup backup) =>
      '${backup.shelf.length} mục yêu thích, ${backup.history.length} tiến độ,'
      '${backup.episodeCount} tập đã xem'
      '${backup.groupsIncluded ? '、${backup.groupCount} 个分组（${backup.assignmentCount} 条分类归属）' : ''}'
      '${_markCounts(backup)}';

  static String _markCounts(LibraryBackup backup) {
    final marks = backup.readingMarks;
    return marks == null
        ? ''
        : ', ${marks.bookmarks.length} đánh dấu, ${marks.underlineCount} gạch chân';
  }

  @override
  Widget build(BuildContext context) {
    final style = AppUiScope.of(context);
    final classic = style != AppThemeStyle.archive;
    _anchor.track(style);
    final scheme = Theme.of(context).colorScheme;
    final palette = HomePalette.of(context);
    final preview = _preview?.backup;
    final enabled = _busy == null;
    final exportedAt = preview?.createdAt.toLocal().toString().split('.').first;
    final muted = TextStyle(
      fontSize: 13,
      height: 1.7,
      color: classic ? palette.ink : scheme.onSurfaceVariant,
    );
    final content = <Widget>[
      KeyedSubtree(
        key: _anchor.keyFor('heading'),
        child: const SettingsHeading(
          title: 'Giá sách theo bạn',
          subtitle:
              'Sao lưu yêu thích và tiến độ trên máy, hoặcbring lại giá sách từ Fanqie. Chỉ bổ sung phần thiếu,'
              'giữ nguyên bản ghi đã có trên máy.',
        ),
      ),
      const SizedBox(height: 24),
      KeyedSubtree(
        key: _anchor.keyFor('local'),
        child: const SettingsSection(
          key: ValueKey('backup-local-section'),
          title: 'Dữ liệu trên máy',
          code: 'BACKUP / LOCAL',
        ),
      ),
      const SizedBox(height: 14),
      SettingsCard(
        archiveDividers: false,
        children: [
          SettingsActionRow(
            key: const ValueKey('backup-export'),
            icon: CupertinoIcons.tray_arrow_down,
            classicIcon: LucideIcons.download,
            title: 'Xuất bản sao lưu',
            subtitle: 'Lưu yêu thích, tiến độ, đánh dấu, gạch chân và tập đã xem',
            enabled: enabled,
            onPressed: _export,
          ),
          SettingsActionRow(
            key: const ValueKey('backup-export-ai'),
            icon: CupertinoIcons.doc_on_doc,
            classicIcon: LucideIcons.files,
            title: 'Xuất tài sản AI theo sách',
            subtitle: 'Dùng khi một tệp sao lưu vẫn vượt 16 MB; mỗi sách một tệp',
            enabled: enabled,
            onPressed: _exportBook,
          ),
          SettingsActionRow(
            key: const ValueKey('backup-import'),
            icon: CupertinoIcons.tray_arrow_up,
            classicIcon: LucideIcons.file_input,
            title: 'Khôi phục từ tệp sao lưu',
            subtitle: preview == null
                ? 'Chọn tệp sao lưu FQApp, xem trước rồi mới gộp'
                : 'Chọn lại tệp sao lưu FQApp khác',
            enabled: enabled,
            onPressed: _pick,
          ),
          if (_pendingLocalMarksBooks > 0)
            SettingsActionRow(
              key: const ValueKey('backup-local-marks-rebind'),
              icon: CupertinoIcons.bookmark,
              classicIcon: LucideIcons.bookmark,
              title: 'Cần gắn lại sách cục bộ',
              subtitle: '$_pendingLocalMarksBooks sách cục bộ đang chờ liên kết đánh dấu hoặc gạch chân',
              enabled: enabled,
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => const LocalMarksRebindPage(),
                  ),
                );
              },
            ),
        ],
      ),
      const SizedBox(height: 24),
      KeyedSubtree(
        key: _anchor.keyFor('webdav'),
        child: const SettingsSection(title: 'Đồng bộ đám mây', code: 'SYNC'),
      ),
      const SizedBox(height: 14),
      ListenableBuilder(
        listenable: MultiDeviceSyncService.instance,
        builder: (context, _) =>
            !MultiDeviceSyncService.instance.hasSelectedSyncBackend
            ? SettingsEntryCard(
                key: const ValueKey('backup-webdav'),
                icon: LucideIcons.cloud,
                title: 'Đồng bộ WebDAV',
                subtitle: 'Nâng cấp bảo mật bản cũ, hãy xem trước rồi bật đồng bộ đa thiết bị',
                enabled: enabled,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => const WebDavSyncPage(),
                  ),
                ),
              )
            : SettingsEntryCard(
                key: const ValueKey('backup-multi-device'),
                icon: LucideIcons.cloud,
                title: 'Đồng bộ đa thiết bị',
                subtitle: 'Mở cài đặt đồng bộ đa thiết bị',
                enabled: enabled,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => const MultiDeviceSyncPage(),
                  ),
                ),
              ),
      ),
      const SizedBox(height: 24),
      KeyedSubtree(
        key: _anchor.keyFor('sources'),
        child: const SettingsSection(
          title: 'Nguồn khác',
          code: 'BACKUP / OTHER SOURCES',
        ),
      ),
      const SizedBox(height: 14),
      SettingsEntryCard(
        key: const ValueKey('backup-fanqie'),
        icon: LucideIcons.book_open,
        title: 'Nhập giá sách Fanqie',
        subtitle: isLinuxDesktop ? 'Chỉ hỗ trợ tệp JSON lịch sử đã lưu' : 'Đăng nhập web, lần thu gần nhất và tệp lịch sử bản cũ',
        enabled: enabled,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => const FanqieHistoryImportPage(),
          ),
        ),
      ),
      if (preview != null) ...[
        const SizedBox(height: 28),
        KeyedSubtree(
          key: _anchor.keyFor('preview'),
          child: SettingsSection(
            key: _previewKey,
            title: 'Xem trước khôi phục',
            code: 'BACKUP / MERGED PREVIEW',
          ),
        ),
        const SizedBox(height: 14),
        SettingsCard(
          classicDividers: false,
          children: [
            SettingsCardRow(
              classicPadding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Sao lưu lúc $exportedAt',
                    style: TextStyle(
                      fontSize: 12,
                      color: classic ? palette.muted : scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  SettingsStats(
                    values: {
                      '收藏': preview.shelf.length,
                      '进度': preview.history.length,
                      '已看剧集': preview.episodeCount,
                      if (preview.groupsIncluded) ...{
                        '分组': preview.groupCount,
                        '归属': preview.assignmentCount,
                      },
                      if (preview.readingMarks case final marks?) ...{
                        '书签': marks.bookmarks.length,
                        '划线': marks.underlineCount,
                      },
                    },
                  ),
                  const SizedBox(height: 14),
                  Text(
                    preview.groupsIncluded
                        ? 'Chỉ bổ sung yêu thích, tiến độ và nhóm còn thiếu; giữ nhóm và bản ghi đã có trên máy.'
                              'Các tập đã xem sẽ được gộp, có thể nhập nhiều lần.'
                        : 'Chỉ bổ sung yêu thích và tiến độ còn thiếu, giữ bản ghi đã có trên máy.'
                              'Các tập đã xem sẽ được gộp, có thể nhập nhiều lần.',
                    style: muted.copyWith(fontSize: 12),
                  ),
                  if (_preview?.marks case final marks?) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Dự kiến thêm ${marks.bookmarks} đánh dấu, ${marks.underlines} gạch chân.'
                      'Vị trí đã có sẽ bỏ qua.'
                      '${preview.readingMarks?.hasLocalMarks == true ? '本地电子书的标记会暂存为待绑定，导入对应本地书后可重新绑定。' : ''}',
                      style: muted.copyWith(fontSize: 12),
                    ),
                  ],
                  if (preview.excludedLocalRecords > 0) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Bản sao lưu này không gồm ${preview.excludedLocalRecords} bản ghi sách cục bộ.',
                      style: TextStyle(
                        fontSize: 12,
                        color: classic
                            ? palette.muted
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  // Classic keeps the restore action in the fixed bottom bar,
                  // exactly like the pre-#291 page.
                  if (!classic) ...[
                    const SizedBox(height: 16),
                    SettingsAction(
                      key: const ValueKey('backup-restore'),
                      label: 'Xác nhận khôi phục lên máy này',
                      onPressed: enabled ? _restore : null,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ],
      if (!classic && _busy != null) ...[
        const SizedBox(height: 24),
        AppText(_busy!, style: muted.copyWith(fontSize: 13)),
        const SizedBox(height: 10),
        const LinearProgressIndicator(minHeight: 2),
      ],
      if (_message case final message?) ...[
        const SizedBox(height: 20),
        KeyedSubtree(
          key: _messageKey,
          child: SettingsMessage(message: message, error: _error),
        ),
      ],
      const SizedBox(height: 24),
      KeyedSubtree(
        key: _anchor.keyFor('help'),
        child: SettingsCard(
          classicDividers: false,
          children: [
            SettingsDisclosure(
              key: const ValueKey('backup-help'),
              title: 'Bản sao lưu gồm những nội dung nào?',
              expanded: _helpExpanded,
              onExpandedChanged: (value) =>
                  setState(() => _helpExpanded = value),
              children: [
                Text(
                  'Gồm yêu thích của truyện online, nghe sách, truyện tranh, phim ngắn, truyện động cùng tiến độ đã lưu,'
                  'các tập đã xem, nhóm giá sách, đánh dấu và gạch chân.\n\n'
                  'Tệp gốc TXT / EPUB cục bộ, bộ nhớ đệm tải về, thời gian đọc và cài đặt ứng dụng cần giữ riêng.\n\n'
                  'Trước khi xuất hãy thoát trang đọc hoặc tạm dừng phát để lưu tiến độ; đổi thiết bị thì chuyển tệp sao lưu rồi khôi phục ở đây.',
                  style: muted.copyWith(fontSize: 13),
                ),
              ],
            ),
          ],
        ),
      ),
    ];
    return PopScope(
      canPop: enabled,
      child: SettingsArchivePage(
        title: 'Sao lưu & Nhập',
        code: 'SYSTEM / DATA TRANSFER',
        classicBottomBar: classic && (_busy != null || _preview != null)
            ? _classicBottomBar(context)
            : null,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: classic ? 640 : 760),
            child: ListView(
              key: const ValueKey('backup-scroll'),
              controller: _scroll,
              padding: featurePadding(context),
              children: content,
            ),
          ),
        ),
      ),
    );
  }

  /// Classic fixed action bar: busy progress or the restore confirmation.
  Widget _classicBottomBar(BuildContext context) {
    final palette = HomePalette.of(context);
    return SafeArea(
      top: false,
      child: Container(
        color: palette.canvas,
        padding: const EdgeInsets.all(16),
        child: _busy == null
            ? DataTransferAction(
                label: 'Xác nhận khôi phục lên máy này',
                onPressed: _preview == null ? null : _restore,
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const LinearProgressIndicator(),
                  const SizedBox(height: 10),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _busy!,
                      style: TextStyle(color: palette.ink, fontSize: 13),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
