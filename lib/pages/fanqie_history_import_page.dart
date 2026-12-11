// Two presentations, one import pipeline.
//
// Archive keeps the Wenku8 rev ebcd7f1 `ArchiveFeaturePage` shell from #291
// (`ArchiveSection` + `ContentPanel` + `GlassTextButton`, inline busy panel);
// classic restores the pre-#291 layout from fqapp-backup@f329399
// (`DataTransferHeader` + `SettingsGroupCard` rows + fixed bottom action bar).
//
// fqapp's 番茄 login / capture / preview / merge services, the private capture
// cache, the raw-data export and the error mapping are shared by both. No
// legacy-save directory picker is rendered: fqapp imports 番茄 data instead.
import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'package:flutter_lucide/flutter_lucide.dart';

import '../models/fanqie_library_capture.dart';
import '../services/backend_transport.dart';
import '../services/fanqie_history_import_service.dart';
import '../services/fanqie_library_capture_service.dart';
import '../services/app_theme_style.dart';
import '../services/fanqie_library_import_service.dart';
import '../services/linux_platform.dart';
import '../widgets/app_ui/app_ui_scope.dart';
import '../widgets/data_transfer_widgets.dart';
import '../widgets/home/home_design.dart';
import '../widgets/settings/settings_adaptive.dart';
import '../widgets/settings/settings_archive_page.dart';
import '../widgets/settings/settings_scroll_anchor.dart';
import '../widgets/wenku/wenku_ui.dart';

class FanqieHistoryImportPage extends StatefulWidget {
  const FanqieHistoryImportPage({super.key, this.collector});

  /// Test seam for the capture service. Production leaves it null and uses the
  /// native login + local backend; the page's progress/cancel wiring is the
  /// same service API either way.
  @visibleForTesting
  final FanqieLibraryCaptureService? collector;

  @override
  State<FanqieHistoryImportPage> createState() =>
      _FanqieHistoryImportPageState();
}

class _FanqieHistoryImportPageState extends State<FanqieHistoryImportPage> {
  final _service = FanqieHistoryImportService();
  late final _collector = widget.collector ?? FanqieLibraryCaptureService();
  FanqieLibraryCapture? _capture;
  final _libraryImporter = FanqieLibraryImportService();
  FanqieImportPreview? _libraryPreview;
  String? _captureProgress;
  BackendRequest? _request;
  bool _error = false;
  bool _loadingLatest = true;
  String _previewSource = 'Thu thập gần đây';
  bool _busy = false;
  String? _message;

  /// Expanded state of the capture details block; the page owns it so a shell
  /// switch or a scroll-out does not collapse the block.
  bool _captureExpanded = false;
  final _previewKey = GlobalKey();
  final _messageKey = GlobalKey();

  /// One list for both presentations, so the shell switch keeps the scroll
  /// position and the visible section can be re-anchored.
  final _scroll = ScrollController();
  late final _anchor = SettingsScrollAnchor(_scroll);

  @override
  void initState() {
    super.initState();
    if (isLinuxDesktop) {
      _loadingLatest = false;
    } else {
      unawaited(_loadLatest());
    }
  }

  @override
  void dispose() {
    _cancelRead();
    _anchor.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _cancelRead() {
    if (_request == null) return;
    _request!.cancel();
    unawaited(_service.cancelLogin());
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
      _error = false;
    });
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = true;
        _message = switch (error) {
          FormatException() => error.message,
          BackendRequestAborted() => '读取已取消，未导入本机',
          MissingPluginException() =>
            isLinuxDesktop
                ? 'Môi trường hiện tại không chọn được tệp, hãy kiểm tra trình chọn tệp trên máy tính rồi thử lại'
                : 'Môi trường hiện tại không hỗ trợ thao tác này, hãy dùng ứng dụng Android',
          // Never display raw platform/network exceptions containing account data.
          PlatformException() =>
            isLinuxDesktop ? '文件操作未完成，请重试' : 'Đăng nhập hoặc thao tác tệp chưa hoàn tất, thử lại',
          _ =>
            isLinuxDesktop
                ? 'Đọc hoặc nhập tệp chưa hoàn tất, hãy kiểm tra tệp rồi thử lại. Nếu đang gộp, một số bản ghi có thể đã ghi, nhập lại được.'
                : 'Thao tác chưa hoàn tất, hãy kiểm tra mạng rồi thử lại. Nếu đang gộp, một số bản ghi có thể đã ghi, nhập lại được.',
        };
      });
    } finally {
      _request = null;
      if (mounted) {
        setState(() {
          _busy = false;
          _captureProgress = null;
        });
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

  Future<void> _collect() => _run(() async {
    setState(() {
      _libraryPreview = null;
      _captureProgress = 'Đang chờ bạn hoàn tất đăng nhập trên trang chính thức';
    });
    final request = BackendRequest();
    _request = request;
    final scheme = Theme.of(context).colorScheme;
    final capture = await _collector.collect(
      request,
      (message) {
        if (mounted) setState(() => _captureProgress = message);
      },
      dark: scheme.brightness == Brightness.dark,
      // Read the app-level e-ink flag, not the page's WenkuAppearance: this
      // State sits above the ArchiveFeaturePage/WenkuScope that registers the
      // extension, and the native login page needs the real global setting.
      eink: HomePalette.of(context).eink,
    );
    if (mounted) {
      setState(() {
        if (capture != null) _capture = capture;
        _captureProgress = null;
      });
    }
    if (capture == null || capture.sources.isEmpty) {
      if (mounted) setState(() => _message = 'Đã hủy thu thập, chưa lưu tệp mới');
      return;
    }
    // Keep the in-memory result available for export even if private storage
    // fails. A partial capture is useful evidence and never merges itself.
    try {
      final saved = await _collector.save(capture);
      if (mounted) {
        setState(
          () => _message = saved ? '书架数据已保存，解析后即可预览并导入' : '本机保存未完成，当前数据仍可导出',
        );
      }
    } on PlatformException {
      if (mounted) setState(() => _message = 'Lưu trên máy thất bại, dữ liệu hiện tại vẫn xuất được');
    }
  });

  Future<void> _pick() => _run(() async {
    setState(() => _libraryPreview = null);
    final preview = await _service.pickFile();
    if (!mounted) return;
    setState(() {
      if (preview == null) {
        _message = 'Đã bỏ chọn';
      } else {
        _previewSource = 'Tệp lịch sử';
        _libraryPreview = FanqieImportPreview(
          [
            for (final record in preview.validated.history)
              {
                ...record,
                'author': record['author'] ?? '',
                'fanqieImported': true,
              },
          ],
          0,
          0,
          preview.sourceCount - preview.validated.history.length,
          shelfIds: const {},
        );
      }
    });
  });

  Future<void> _resumeMetadata() => _run(() async {
    final seed = _capture;
    if (seed == null) return;
    setState(() => _libraryPreview = null);
    final request = BackendRequest();
    _request = request;
    final capture = await _collector.completeMetadata(seed, request, (message) {
      if (mounted) setState(() => _captureProgress = message);
    });
    if (mounted) setState(() => _capture = capture);
    final saved = await _collector.save(capture);
    if (mounted) {
      setState(
        () => _message = saved ? '补取结果已保存，可导出完整分卷包；未修改本机书架' : '保存未完成，请先导出当前结果',
      );
    }
  });

  Future<void> _prepareLibrary() => _run(() async {
    final capture = _capture;
    if (capture == null) return;
    setState(() => _libraryPreview = null);
    final request = BackendRequest();
    _request = request;
    final preview = await _libraryImporter.prepare(capture, request, (message) {
      if (mounted) setState(() => _captureProgress = message);
    });
    if (mounted) {
      setState(() {
        _libraryPreview = preview;
        _previewSource = 'Giá sách Fanqie';
      });
    }
  });

  Future<void> _mergeLibrary() => _run(() async {
    final preview = _libraryPreview;
    if (preview == null) return;
    final result = await _libraryImporter.merge(preview);
    if (mounted) {
      setState(() {
        _libraryPreview = null;
        _message = result.shelf > 0
            ? 'Đã gộp ${result.shelf} cuốn vào giá sách, ${result.history} cuốn vào lịch sử;'
                  'Giữ vị trí đọc mới hơn trên máy. Nhập lại nhiều lần không tạo sách trùng.'
            : 'Đã gộp ${result.history} cuốn vào lịch sử (không thêm vào giá sách);'
                  'Giữ vị trí đọc mới hơn trên máy. Nhập lại nhiều lần không tạo sách trùng.';
      });
    }
  });

  String _previewSummary(FanqieImportPreview parsed) {
    if ((_previewSource == '历史文件' || _previewSource == 'Tệp lịch sử')) {
      return 'Tệp lịch sử chỉ có bản ghi đọc, sẽ nhập toàn bộ ${parsed.records.length} cuốn vào lịch sử xem,'
          'không đưa lên giá sách; giữ vị trí đọc mới hơn trên máy.';
    }
    if (parsed.shelfCount == 0 && parsed.shelfSourceFailed) {
      return 'API giá sách thu không thành công, lần này chỉ nhập ${parsed.records.length} cuốn vào lịch sử xem,'
          'không ghi lên giá sách; giữ vị trí đọc mới hơn trên máy.';
    }
    if (parsed.shelfCount == 0) {
      return 'Giá sách tài khoản Fanqie chưa có truyện, lần này chỉ nhập ${parsed.records.length} cuốn vào lịch sử xem;'
          'giữ vị trí đọc mới hơn trên máy.';
    }
    return 'Chỉ đưa ${parsed.shelfCount} cuốn từ giá sách Fanqie lên giá sách trên máy,'
        'toàn bộ ${parsed.records.length} cuốn vào lịch sử xem, giữ vị trí đọc mới hơn.';
  }

  String _mergeButtonLabel(FanqieImportPreview parsed) => parsed.shelfCount > 0
      ? 'Nhập giá sách ${parsed.shelfCount} cuốn, lịch sử ${parsed.records.length} cuốn'
      : 'Nhập ${parsed.records.length} cuốn vào lịch sử xem';

  Future<void> _loadLatest() async {
    try {
      final capture = await _collector.latest();
      if (mounted) setState(() => _capture = capture);
    } on Exception {
      // The online and file paths stay available if no private capture exists.
    } finally {
      if (mounted) setState(() => _loadingLatest = false);
    }
  }

  Future<void> _logout() => _run(() async {
    await _service.clearSession();
    if (mounted) setState(() => _message = 'Đã đăng xuất Fanqie trên web trong ứng dụng này, dữ liệu đã thu thập vẫn được giữ');
  });

  @override
  Widget build(BuildContext context) {
    final style = AppUiScope.of(context);
    final classic = style != AppThemeStyle.archive;
    _anchor.track(style);
    final scheme = Theme.of(context).colorScheme;
    final palette = HomePalette.of(context);
    final parsed = _libraryPreview;
    final capture = _capture;
    final enabled = !_busy && !_loadingLatest;
    final muted = TextStyle(
      fontSize: 13,
      height: 1.7,
      color: classic ? palette.ink : scheme.onSurfaceVariant,
    );
    final subtle = muted.copyWith(
      fontSize: 12,
      color: classic ? palette.muted : scheme.onSurfaceVariant,
    );
    final captureInfo =
        '${capture?.received ?? 0} phản hồi đã lưu · không cần đăng nhập lại'
        '${capture != null && capture.stopReason.isNotEmpty ? ' · 部分采集' : ''}';
    final content = <Widget>[
      KeyedSubtree(
        key: _anchor.keyFor('heading'),
        child: SettingsHeading(
          icon: LucideIcons.book_open,
          title: 'Giá sách và tiến độ, cùng mang về',
          subtitle: isLinuxDesktop
              ? 'Linux chỉ hỗ trợ nhập tệp JSON lịch sử Fanqie đã lưu, xem trước rồi gộp vào lịch sử xem trên máy.'
              : 'Chỉ nhập truyện trong giá sách tài khoản lên giá sách máy, toàn bộ truyện đưa vào lịch sử xem.',
        ),
      ),
      const SizedBox(height: 24),
      KeyedSubtree(
        key: _anchor.keyFor('sources'),
        child: const SettingsSection(
          key: ValueKey('fanqie-sources-section'),
          title: 'Chọn nguồn nhập',
          code: 'MIGRATION / SOURCE',
        ),
      ),
      const SizedBox(height: 14),
      SettingsCard(
        archiveDividers: false,
        children: [
          if (!isLinuxDesktop)
            SettingsActionRow(
              key: const ValueKey('fanqie-collect'),
              icon: CupertinoIcons.globe,
              classicIcon: LucideIcons.globe,
              title: 'Đọc từ tài khoản Fanqie',
              subtitle: 'Mở trang chính thức để đăng nhập, giữ nguyên trạng thái đăng nhập trên máy',
              enabled: enabled,
              onPressed: _collect,
            ),
          SettingsActionRow(
            key: const ValueKey('fanqie-pick'),
            icon: CupertinoIcons.doc_text,
            classicIcon: LucideIcons.file_input,
            title: 'Nhập từ tệp lịch sử',
            subtitle: 'Tương thích tệp JSON lịch sử Fanqie đã lưu trước đó',
            enabled: enabled,
            onPressed: _pick,
          ),
        ],
      ),
      if (_loadingLatest)
        const Padding(
          padding: EdgeInsets.only(top: 20),
          child: LinearProgressIndicator(minHeight: 2),
        ),
      if (!classic && _busy) ...[
        const SizedBox(height: 20),
        ContentPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                liveRegion: true,
                child: AppText(
                  _captureProgress ?? 'Đang xử lý, vui lòng chờ…',
                  style: muted.copyWith(fontSize: 13),
                ),
              ),
              const SizedBox(height: 10),
              const LinearProgressIndicator(minHeight: 2),
              if (_request != null)
                GlassTextButton(
                  onPressed: _cancelRead,
                  child: const AppText('Hủy đọc'),
                ),
            ],
          ),
        ),
      ],
      if (capture != null) ...[
        const SizedBox(height: 28),
        KeyedSubtree(
          key: _anchor.keyFor('capture'),
          child: const SettingsSection(
            title: 'Lần thu thập gần nhất',
            code: 'MIGRATION / CAPTURED',
          ),
        ),
        const SizedBox(height: 14),
        SettingsCard(
          classicDividers: false,
          children: [
            if (!classic)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: AppText(
                  captureInfo,
                  style: muted.copyWith(fontSize: 13),
                ),
              ),
            SettingsActionRow(
              key: const ValueKey('fanqie-use-capture'),
              icon: CupertinoIcons.clock,
              classicIcon: LucideIcons.clock,
              title: 'Dùng dữ liệu giá sách đã lưu',
              subtitle: classic ? captureInfo : null,
              enabled: enabled,
              onPressed: _prepareLibrary,
            ),
            _captureDetails(capture, classic: classic, muted: muted),
          ],
        ),
      ],
      if (parsed != null) ...[
        const SizedBox(height: 28),
        KeyedSubtree(
          key: _anchor.keyFor('preview'),
          child: SettingsSection(
            key: _previewKey,
            title: 'Xem trước nhập · $_previewSource',
            code: 'MIGRATION / PREVIEW',
            subtitle: parsed.records.isEmpty
                ? ''
                : 'Tổng ${parsed.records.length} cuốn',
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
                  SettingsStats(
                    values: {
                      '加入书架': parsed.shelfCount,
                      '加入历史': parsed.records.length,
                      '章节已定位': parsed.matched,
                      '待重试': parsed.unresolved,
                    },
                  ),
                  const SizedBox(height: 14),
                  Text(
                    _previewSummary(parsed),
                    style: muted.copyWith(fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  Text('Tác phẩm chưa lấy được chương sẽ bắt đầu lại; tác phẩm đã định vị sẽ đọc tiếp từ đầu chương đó.', style: subtle),
                  if (!classic) const SizedBox(height: 16),
                ],
              ),
            ),
            for (final record in parsed.previewRecords.take(6))
              // Every preview row carries its data id. The section header
              // above scrolls out of the list's build window while the rows
              // are still on screen, so a header-only anchor cannot restore
              // the viewport position.
              KeyedSubtree(
                key: _anchor.keyFor('preview-book-${_recordKey(record)}'),
                child: _recordRow(
                  record,
                  inShelf: parsed.shelfIds.contains(record['id']),
                  classic: classic,
                  muted: subtle,
                ),
              ),
            if (parsed.records.length > 6)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text(
                  parsed.shelfCount > 0
                      ? 'Chỉ hiển thị 6 cuốn đầu (ưu tiên giá sách), nhập gồm ${parsed.shelfCount} cuốn giá sách và ${parsed.records.length} cuốn lịch sử'
                      : 'Chỉ hiển thị 6 cuốn đầu, nhập gồm toàn bộ ${parsed.records.length} cuốn vào lịch sử xem',
                  style: subtle,
                ),
              ),
            // Classic keeps the merge action in the fixed bottom bar.
            if (!classic)
              SettingsCardRow(
                classicPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: SettingsAction(
                  key: const ValueKey('fanqie-merge'),
                  label: _mergeButtonLabel(parsed),
                  onPressed: enabled && parsed.records.isNotEmpty
                      ? _mergeLibrary
                      : null,
                ),
              ),
          ],
        ),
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
        key: _anchor.keyFor('footer'),
        child: Text(
          isLinuxDesktop
              ? 'Linux chỉ hỗ trợ nhập từ tệp lịch sử JSON, không đọc tài khoản hay thu gần đây. Chọn tệp, xem trước, xác nhận mới gộp vào máy.'
              : 'Chỉ đọc dữ liệu Fanqie, không ghi ngược vào tài khoản. Trạng thái đăng nhập web lưu trong ứng dụng này, có thể thoát ở góc trên bên phải;'
                    'tệp xuất không chứa thông tin đăng nhập.',
          style: subtle,
        ),
      ),
    ];
    return PopScope(
      canPop: !_busy,
      child: SettingsArchivePage(
        title: 'Nhập giá sách Fanqie',
        code: 'MIGRATION / FANQIE',
        actions: [if (!isLinuxDesktop) _loginActions(enabled)],
        // The pre-#291 page owns a fixed bottom action bar (busy progress or
        // the primary merge action); the archive keeps them inside the page.
        classicBottomBar:
            classic && (_busy || parsed != null || capture != null)
            ? _classicBottomBar(context, parsed: parsed, enabled: enabled)
            : null,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: classic ? 640 : 760),
            child: ListView(
              key: const ValueKey('fanqie-import-scroll'),
              controller: _scroll,
              padding: featurePadding(context),
              children: content,
            ),
          ),
        ),
      ),
    );
  }

  /// Classic fixed action bar: busy progress with cancel, or the primary
  /// action (parse the saved capture / merge the preview).
  Widget _classicBottomBar(
    BuildContext context, {
    required FanqieImportPreview? parsed,
    required bool enabled,
  }) {
    final palette = HomePalette.of(context);
    return SafeArea(
      top: false,
      child: Container(
        color: palette.canvas,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_busy) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 10),
              Semantics(
                liveRegion: true,
                child: Text(
                  _captureProgress ?? 'Đang xử lý, vui lòng chờ…',
                  style: TextStyle(color: palette.ink, fontSize: 13),
                ),
              ),
              if (_request != null)
                TextButton(onPressed: _cancelRead, child: const Text('Hủy đọc')),
            ] else
              DataTransferAction(
                label: parsed == null
                    ? 'Phân tích và xem trước dữ liệu đã lưu'
                    : _mergeButtonLabel(parsed),
                onPressed:
                    enabled && (parsed == null || parsed.records.isNotEmpty)
                    ? parsed == null
                          ? _prepareLibrary
                          : _mergeLibrary
                    : null,
              ),
          ],
        ),
      ),
    );
  }

  /// 采集详情：来源统计与补齐/导出操作，两种展示共用同一批回调。
  Widget _captureDetails(
    FanqieLibraryCapture capture, {
    required bool classic,
    required TextStyle muted,
  }) {
    final palette = HomePalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    return SettingsDisclosure(
      key: const ValueKey('fanqie-capture-details'),
      title: 'Thu chi tiết và tệp',
      expanded: _captureExpanded,
      onExpandedChanged: (value) => setState(() => _captureExpanded = value),
      children: [
        if (capture.stopReason.isNotEmpty)
          SettingsMessage(message: capture.stopReason, error: true),
        Text(
          'Đã lưu ${capture.parts.length} phân đoạn, ${capture.failed} phản hồi lỗi.'
          'Số phản hồi không phải số sách.',
          style: muted.copyWith(fontSize: 12),
        ),
        for (final group in _captureSummary(capture).entries)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    group.key,
                    style: TextStyle(
                      color: classic ? palette.ink : scheme.onSurface,
                      fontSize: 12,
                    ),
                  ),
                ),
                Flexible(
                  child: Text(
                    group.value,
                    style: TextStyle(
                      color: classic ? palette.muted : scheme.onSurfaceVariant,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            SettingsAction(
              label: 'Bổ sung tư liệu sách',
              icon: LucideIcons.refresh_cw,
              compact: true,
              onPressed: _busy ? null : _resumeMetadata,
            ),
            SettingsAction(
              label: 'Xuất dữ liệu thô',
              icon: LucideIcons.download,
              compact: true,
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                      final saved = await _collector.export(capture);
                      if (mounted) {
                        setState(
                          () => _message = saved ? '原始数据文件已导出' : '已取消导出',
                        );
                      }
                    }),
            ),
          ],
        ),
      ],
    );
  }

  /// Stable identity of one preview record: the imported book id, so a
  /// rebuilt row keeps its [SettingsScrollAnchor] key. The identity hash only
  /// covers a record shape without an id; it is stable for the lifetime of the
  /// parsed list and never collides, so two rows cannot share a [GlobalKey].
  static String _recordKey(Map<String, dynamic> record) =>
      '${record['id'] ?? record['bookId'] ?? identityHashCode(record)}';

  /// 预览里的一本：经典用 ListTile，档案保持自绘行。
  Widget _recordRow(
    Map<String, dynamic> record, {
    required bool inShelf,
    required bool classic,
    required TextStyle muted,
  }) {
    final palette = HomePalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    final title = (record['title'] as String).isEmpty
        ? 'Không ghi tên sách'
        : record['title'] as String;
    final chapter =
        record['ep'] as String? ??
        (record['chapterId'] == null ? '未取得阅读章节' : 'Khớp lại chương khi mở');
    final subtitle = '${inShelf ? '书架 + 历史 · ' : 'Chỉ lịch sử ·'}$chapter';
    if (classic) {
      return ListTile(
        key: ValueKey('fanqie-record-${_recordKey(record)}'),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        leading: _cover(record, soft: palette.soft, icon: palette.muted),
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: palette.ink, fontSize: 14),
        ),
        subtitle: Text(subtitle, style: muted),
      );
    }
    return Padding(
      key: ValueKey('fanqie-record-${_recordKey(record)}'),
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          _cover(
            record,
            soft: scheme.surfaceContainerHighest,
            icon: scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: scheme.onSurface, fontSize: 14),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _loginActions(bool enabled) => PopupMenuButton<String>(
    enabled: enabled,
    tooltip: 'Quản lý đăng nhập',
    onSelected: (_) => _logout(),
    itemBuilder: (_) => [
      const PopupMenuItem(value: 'logout', child: Text('Thoát đăng nhập web')),
    ],
  );

  Widget _cover(
    Map<String, dynamic> record, {
    required Color soft,
    required Color icon,
  }) => ClipRRect(
    borderRadius: BorderRadius.circular(5),
    child: SizedBox(
      width: 34,
      height: 46,
      child: (record['cover'] as String? ?? '').isEmpty
          ? ColoredBox(
              color: soft,
              child: Icon(LucideIcons.book_open, color: icon, size: 18),
            )
          : Image.network(
              record['cover'] as String,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => ColoredBox(
                color: soft,
                child: Icon(LucideIcons.book_open, color: icon, size: 18),
              ),
            ),
    ),
  );

  Map<String, String> _captureSummary(FanqieLibraryCapture capture) {
    const labels = {
      'shelf_list': 'Danh sách giá sách',
      'shelf_info': 'Thông tin đầy đủ giá sách',
      'history': 'Lịch sử đọc',
      'progress_list': 'Danh sách tiến độ',
      'progress_batch': 'Tra tiến độ theo tác phẩm',
      'folder_list': 'Danh sách thư mục',
      'folder_detail': 'Nội dung thư mục',
      'topping': 'Thông tin ghim',
      'tabs': 'Nhãn giá sách',
      'book_detail': 'Chi tiết sách',
    };
    return {
      for (final entry in labels.entries)
        entry.value: [
          for (final status in ['received', 'failed', 'incomplete'])
            '${{'received': 'Đã hiểu', 'failed': 'Thất bại', 'incomplete': 'Phân trang chưa hoàn tất'}[status]} '
                '${capture.sources.where((s) => s['resource'] == entry.key && s['status'] == status).length}',
        ].join(' / '),
    };
  }
}
