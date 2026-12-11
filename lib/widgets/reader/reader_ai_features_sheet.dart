import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../pages/ai_reading/settings/ai_settings_page.dart';
import '../../services/ai_reading/ai_client.dart';
import '../../services/ai_reading/ai_request_foreground.dart';
import '../../services/ai_reading/ai_settings.dart';
import '../../services/reader_ai_features.dart';
import '../../services/reader_ai_narration.dart';
import '../../services/reader_characters.dart';
import '../ai_reading/ai_ui.dart';

Future<void> showReaderAiFeaturesSheet(
  BuildContext context, {
  required String bookId,
  required String bookName,
  required String bookAuthor,
  required String chapterId,
  required String chapterTitle,
  required String chapterText,
  required VoidCallback onPurify,
  required VoidCallback onChanged,
  int paragraphIndex = 0,
  ReaderAiFeature? initialFeature,
  ValueChanged<ReaderAiSceneImage>? onSceneSelected,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (context) => _ReaderAiFeaturesSheet(
    bookId: bookId,
    bookName: bookName,
    bookAuthor: bookAuthor,
    chapterId: chapterId,
    chapterTitle: chapterTitle,
    chapterText: chapterText,
    paragraphIndex: paragraphIndex,
    initialFeature: initialFeature,
    onSceneSelected: onSceneSelected,
    onPurify: onPurify,
    onChanged: onChanged,
  ),
);

enum _Page { home, characters, scene, gallery, route }

class _ReaderAiFeaturesSheet extends StatefulWidget {
  const _ReaderAiFeaturesSheet({
    required this.bookId,
    required this.bookName,
    required this.bookAuthor,
    required this.chapterId,
    required this.chapterTitle,
    required this.chapterText,
    required this.paragraphIndex,
    this.initialFeature,
    this.onSceneSelected,
    required this.onPurify,
    required this.onChanged,
  });
  final String bookId;
  final String bookName;
  final String bookAuthor;
  final String chapterId;
  final String chapterTitle;
  final String chapterText;
  final int paragraphIndex;
  final ReaderAiFeature? initialFeature;
  final ValueChanged<ReaderAiSceneImage>? onSceneSelected;
  final VoidCallback onPurify;
  final VoidCallback onChanged;
  @override
  State<_ReaderAiFeaturesSheet> createState() => _ReaderAiFeaturesSheetState();
}

class _ReaderAiFeaturesSheetState extends State<_ReaderAiFeaturesSheet> {
  final _store = ReaderAiFeaturesStore.instance;
  final _settings = AiSettingsStore.instance;
  final _narration = ReaderAiNarration.instance;
  _Page _page = _Page.home;
  ReaderAiFeature _feature = ReaderAiFeature.purify;
  bool _loaded = false;
  bool _busy = false;
  String? _error;
  String? _message;
  String _source = '';
  String? _audioPath;
  ReaderAiRequestCancellation? _cancellation;
  List<ReaderCharacter> _candidates = [];
  double? _audioSeek;

  @override
  void initState() {
    super.initState();
    _source = widget.chapterText;
    _narration.addListener(_narrationChanged);
    if (widget.initialFeature != null) {
      _feature = widget.initialFeature!;
      _page = _feature == ReaderAiFeature.scene ? _Page.scene : _Page.home;
    }
    _load();
  }

  Future<void> _load() async {
    try {
      await _store.load();
      await _narration.load();
      _audioPath = _store.savedSpeechPath(
        bookId: widget.bookId,
        chapterId: widget.chapterId,
        text: _source,
      );
      if (mounted) {
        setState(() {
          _loaded = true;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'Tải cấu hình AI thất bại: $error');
    }
  }

  @override
  void dispose() {
    _cancellation?.cancel();
    _narration.removeListener(_narrationChanged);
    super.dispose();
  }

  void _narrationChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _openSettings() async {
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => const AiSettingsPage()));
    if (mounted) setState(() {});
  }

  Future<void> _saveRoute(ReaderAiFeatureRoute value) async {
    try {
      await _store.saveRoute(_feature, value);
      if (mounted) setState(() => _error = null);
    } catch (error) {
      if (mounted) setState(() => _error = 'Lưu thiết lập tính năng thất bại: $error');
    }
  }

  Future<void> _saveScene(ReaderAiScenePreferences value) async {
    try {
      await _store.saveScenePreferences(widget.bookId, value);
      widget.onChanged();
      if (mounted) setState(() => _error = null);
    } catch (error) {
      if (mounted) setState(() => _error = 'Lưu thiết lập ảnh minh họa của sách này thất bại: $error');
    }
  }

  Future<bool> _consent(ReaderAiFeature feature) async {
    if (_settings.device.deviceDisabled) {
      setState(() => _error = 'Máy này đang tắt yêu cầu AI, hãy bật lại trong thiết lập AI rồi thử');
      return false;
    }
    final selected = _store.route(feature);
    final provider = _settings.provider(selected.providerId);
    if (provider == null || selected.modelId.trim().isEmpty) {
      setState(() {
        _page = _Page.route;
        _feature = feature;
        _error = 'Hãy chọn nhà cung cấp và mô hình hỗ trợ ${feature.label}';
      });
      return false;
    }
    if (_settings.device.cloudConsent) return true;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cho phép gửi nội dung cho AI?'),
        content: Text(
          'Lần ${feature.label} này sẽ gửi nội dung đã chọn cùng ảnh đại diện nhân vật đang bật tới ${provider.host}, dùng mô hình ${selected.modelId}. Nội dung sẽ rời khỏi máy; nhà cung cấp có thể tính phí. Mỗi lần tạo đều do bạn chủ động, có thể rút ủy quyền và đặt ngân sách trong thiết lập AI.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Đồng ý và tiếp tục'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return false;
    await _settings.saveDevice(_settings.device.copyWith(cloudConsent: true));
    return true;
  }

  Future<void> _run(ReaderAiFeature feature) async {
    if (_busy) return;
    final cancellation = ReaderAiRequestCancellation();
    setState(() {
      _busy = true;
      _cancellation = cancellation;
      _error = null;
      _message = null;
    });
    var confirmed = false;
    try {
      if (!await _consent(feature) || !mounted || cancellation.isCancelled) {
        return;
      }
      await AiRequestForeground.ensureNotificationPermission();
      if (!mounted || cancellation.isCancelled) return;
      while (true) {
        try {
          switch (feature) {
            case ReaderAiFeature.purify:
              await _store.preparePurify(widget.bookId);
              if (!mounted) return;
              Navigator.of(context).pop();
              widget.onPurify();
              return;
            case ReaderAiFeature.characters:
              final candidates = await _store.generateCharacterCandidates(
                bookId: widget.bookId,
                bookName: widget.bookName,
                bookAuthor: widget.bookAuthor,
                chapterId: widget.chapterId,
                chapterTitle: widget.chapterTitle,
                text: _source,
                confirmedOverBudget: confirmed,
                cancellation: cancellation,
              );
              if (mounted) {
                setState(() {
                  _candidates = candidates.toList();
                  _page = _Page.characters;
                  _message = 'Đã tạo ${candidates.length} nhân vật ứng viên, hãy xem từng cái rồi lưu';
                });
              }
            case ReaderAiFeature.scene:
              await _store.generateScene(
                bookId: widget.bookId,
                bookName: widget.bookName,
                bookAuthor: widget.bookAuthor,
                chapterId: widget.chapterId,
                chapterTitle: widget.chapterTitle,
                paragraphIndex: widget.paragraphIndex,
                text: _source,
                confirmedOverBudget: confirmed,
                cancellation: cancellation,
              );
              widget.onChanged();
              if (mounted) {
                setState(() {
                  _page = _Page.gallery;
                  _message = 'Đã lưu ảnh minh họa vào thư viện ảnh của sách';
                });
              }
            case ReaderAiFeature.readAloud:
              if (_narration.bookId == widget.bookId &&
                  _narration.chapterId == widget.chapterId) {
                await _narration.stop();
              }
              final path = await _store.synthesizeSpeech(
                bookId: widget.bookId,
                chapterId: widget.chapterId,
                text: _source,
                confirmedOverBudget: confirmed,
                cancellation: cancellation,
              );
              _audioPath = path;
              if (mounted) await _playSavedAudio();
              if (mounted) setState(() => _message = 'Đã lưu giọng đọc, có thể phát lại trong bảng này mà không cần tạo lại');
          }
          break;
        } on AiNetworkException catch (error) {
          if (error.code == 'BUDGET_CONFIRM' && !confirmed && mounted) {
            if (!await showAiBudgetDialog(context, error.message) || !mounted) {
              return;
            }
            confirmed = true;
            continue;
          }
          rethrow;
        }
      }
    } on AiNetworkException catch (error) {
      if (mounted) {
        setState(() {
          if (error.code == 'REQUEST_ABORTED') {
            _message = 'Đã dừng yêu cầu; các request đã gửi có thể vẫn tính lượng, xem ở trang lượng dùng';
          } else {
            _error = '${error.message}（${error.code}）';
          }
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'Thao tác chưa hoàn tất: $error');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _cancellation = null;
        });
      }
    }
  }

  Future<void> _playSavedAudio() async {
    final path = _audioPath;
    if (path == null) return;
    await _narration.playRecording(
      path: path,
      title: '${widget.bookName} · ${widget.chapterTitle}',
      bookId: widget.bookId,
      chapterId: widget.chapterId,
    );
  }

  Future<void> _changeSource(String value) async {
    if (value == _source) return;
    if (_narration.bookId == widget.bookId &&
        _narration.chapterId == widget.chapterId) {
      await _narration.stop();
    }
    if (!mounted) return;
    setState(() {
      _source = value;
      _audioPath = _store.savedSpeechPath(
        bookId: widget.bookId,
        chapterId: widget.chapterId,
        text: value,
      );
    });
  }

  Future<void> _editSource() async {
    final value = await showAiTextInputDialog(
      context,
      title: 'Nội dung dùng lần này',
      hint: 'Trích nhân vật, ảnh minh họa ngữ cảnh và AI đọc sẽ dùng văn bản này',
      initial: _source,
      maxLines: 10,
    );
    if (value != null && mounted) await _changeSource(value);
  }

  Future<void> _generateScene() async {
    if (_busy) return;
    if (!_store.scenePreferences(widget.bookId).simple) {
      setState(() => _busy = true);
      final value = await showAiTextInputDialog(
        context,
        title: 'Chuẩn bị ảnh minh họa ngữ cảnh',
        hint: 'Xác nhận đoạn nội dung cần vẽ; sau khi tạo sẽ chèn phía dưới đoạn đó',
        initial: _source,
        maxLines: 8,
      );
      if (mounted) setState(() => _busy = false);
      if (value == null || !mounted) return;
      await _changeSource(value);
    }
    await _run(ReaderAiFeature.scene);
  }

  Widget _heading(String title) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Text(title, style: Theme.of(context).textTheme.titleSmall),
  );

  Widget _link(
    String title,
    String subtitle,
    VoidCallback onTap, {
    IconData icon = Icons.chevron_right,
  }) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(title),
    subtitle: subtitle.isEmpty ? null : Text(subtitle),
    trailing: Icon(icon),
    onTap: _busy ? null : onTap,
  );

  List<Widget> _home() => [
    _heading('Sách hiện tại'),
    _link(
      'Thiết lập ảnh minh họa ngữ cảnh của sách này',
      widget.bookName,
      () => setState(() => _page = _Page.scene),
    ),
    _link(
      'Kho minh họa sách này',
      'Đã lưu ${_store.scenesFor(widget.bookId).length} ảnh',
      () => setState(() => _page = _Page.gallery),
    ),
    _heading('Thao tác lần này'),
    _link(
      'Nội dung đã dùng',
      '${widget.chapterTitle} · ${_source.length} chữ, nhấn để kiểm tra hoặc sửa',
      _editSource,
      icon: Icons.edit_outlined,
    ),
    Text(
      'Chỉ khi nhấn các thao tác bên dưới mới gửi yêu cầu tới nhà cung cấp. Ảnh ứng viên nhân vật sẽ vào thư viện sau khi bạn xem và lưu; hình và âm thanh lưu trên máy.',
      style: Theme.of(context).textTheme.bodySmall,
    ),
    const SizedBox(height: 10),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _run(ReaderAiFeature.purify),
          icon: const Icon(Icons.auto_fix_high),
          label: const Text('Làm sạch chương này'),
        ),
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _run(ReaderAiFeature.characters),
          icon: const Icon(Icons.people_outline),
          label: const Text('Trích thẻ nhân vật'),
        ),
        OutlinedButton.icon(
          onPressed: _busy ? null : _generateScene,
          icon: const Icon(Icons.image_outlined),
          label: const Text('Tạo ảnh minh họa ngữ cảnh'),
        ),
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _run(ReaderAiFeature.readAloud),
          icon: const Icon(Icons.record_voice_over_outlined),
          label: const Text('Tạo AI đọc'),
        ),
      ],
    ),
    if (_candidates.isNotEmpty)
      _link(
        'Duyệt ứng viên nhân vật',
        '${_candidates.length} nhân vật chưa lưu',
        () => setState(() => _page = _Page.characters),
      ),
    if (_audioPath != null && _narration.path != _audioPath)
      OutlinedButton.icon(
        onPressed: _busy || _narration.busy
            ? null
            : () => _audioAction(_playSavedAudio),
        icon: const Icon(Icons.play_arrow),
        label: const Text('Phát giọng đã lưu cho nội dung lần này'),
      ),
    if (_narration.path != null) _audioControls(),
    _heading('Thiết lập tính năng chung'),
    for (final feature in ReaderAiFeature.values)
      _link(
        feature.label,
        _routeDescription(feature),
        () => setState(() {
          _feature = feature;
          _page = _Page.route;
        }),
      ),
    _link(
      'Nhà cung cấp, ủy quyền và ngân sách',
      'Dùng lại nhà cung cấp AI và thông tin đăng nhập an toàn hiện có',
      _openSettings,
      icon: Icons.settings_outlined,
    ),
  ];

  String _routeDescription(ReaderAiFeature feature) {
    final selected = _store.route(feature);
    final provider = _settings.provider(selected.providerId);
    return provider == null || selected.modelId.isEmpty
        ? 'Chưa cấu hình'
        : '${provider.label} · ${selected.modelId}';
  }

  Future<void> _audioAction(Future<void> Function() operation) async {
    try {
      await operation();
    } catch (error) {
      if (mounted) setState(() => _error = 'Phát âm thanh thất bại: $error');
    }
  }

  String _audioTime(Duration value) {
    final seconds = value.inSeconds;
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  Widget _audioControls() {
    final duration = _narration.duration.inMilliseconds;
    final position = (_audioSeek?.round() ?? _narration.position.inMilliseconds)
        .clamp(0, duration > 0 ? duration : 0);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('AI đọc · ${_narration.title}'),
            Text('Vẫn phát sau khi đóng bảng', style: Theme.of(context).textTheme.bodySmall),
            Slider(
              value: position.toDouble(),
              max: duration > 0 ? duration.toDouble() : 1,
              onChanged: duration > 0 && !_narration.busy
                  ? (value) => setState(() => _audioSeek = value)
                  : null,
              onChangeEnd: duration > 0 && !_narration.busy
                  ? (value) async {
                      await _audioAction(
                        () => _narration.seek(
                          Duration(milliseconds: value.round()),
                        ),
                      );
                      if (mounted) setState(() => _audioSeek = null);
                    }
                  : null,
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${_audioTime(Duration(milliseconds: position))} / ${duration > 0 ? _audioTime(_narration.duration) : 'Đang đọc thời lượng'}',
                  ),
                ),
                TextButton.icon(
                  onPressed: _narration.busy
                      ? null
                      : () => _audioAction(_narration.toggle),
                  icon: Icon(
                    _narration.playing ? Icons.pause : Icons.play_arrow,
                  ),
                  label: Text(_narration.playing ? '暂停' : 'Phát'),
                ),
                IconButton(
                  tooltip: 'Dừng AI đọc',
                  onPressed: _narration.busy
                      ? null
                      : () => _audioAction(_narration.stop),
                  icon: const Icon(Icons.stop),
                ),
              ],
            ),
            if (_narration.error != null)
              Text(
                _narration.error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _reviewCandidate(ReaderCharacter candidate) async {
    final value = await showModalBottomSheet<ReaderCharacter>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _CharacterCandidateEditor(candidate: candidate),
    );
    if (value == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await ReaderCharacterStore.instance.putCharacter(value);
      widget.onChanged();
      if (mounted) {
        setState(() {
          _candidates.remove(candidate);
          _message = 'Đã lưu nhân vật "${value.name}"';
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          final index = _candidates.indexOf(candidate);
          if (index >= 0) _candidates[index] = value;
          _error = 'Nhân vật chưa được lưu: $error';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<Widget> _characterCandidates() => [
    const Text('Chỉ ghi vào thư viện nhân vật sau khi bạn xem từng cái. Thông tin không trống của thẻ cũ đã được giữ, bạn có thể sửa rõ ràng ở trang soạn.'),
    if (_candidates.isEmpty)
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Text('Không có ứng viên nhân vật nào chờ lưu'),
      ),
    for (final candidate in _candidates)
      Card(
        child: Column(
          children: [
            ListTile(
              title: Text(candidate.name),
              subtitle: Text(
                '${candidate.id > 0 ? '更新已有卡片' : 'Tạo thẻ nhân vật mới'}\n${candidate.displayIntro}',
              ),
              isThreeLine: true,
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => setState(() => _candidates.remove(candidate)),
                  child: const Text('Bỏ ứng viên'),
                ),
                TextButton.icon(
                  onPressed: _busy ? null : () => _reviewCandidate(candidate),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Xem và sửa'),
                ),
              ],
            ),
          ],
        ),
      ),
  ];

  List<Widget> _sceneSettings() {
    final value = _store.scenePreferences(widget.bookId);
    return [
      _heading('《${widget.bookName}》'),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Dùng ảnh đại diện nhân vật làm tham khảo'),
        subtitle: const Text('Khớp ảnh đại diện nhân vật trong đoạn; nhà cung cấp cần hỗ trợ API sửa ảnh'),
        value: value.avatarReference,
        onChanged: _busy
            ? null
            : (enabled) => _saveScene(value.copyWith(avatarReference: enabled)),
      ),
      DropdownButtonFormField<String>(
        initialValue: sceneStyles.containsKey(value.styleId)
            ? value.styleId
            : '',
        decoration: const InputDecoration(labelText: 'Phong vẽ mặc định'),
        items: [
          const DropdownMenuItem(value: '', child: Text('Không chỉ định')),
          for (final entry in sceneStyles.entries)
            DropdownMenuItem(value: entry.key, child: Text(entry.value.label)),
        ],
        onChanged: _busy
            ? null
            : (style) => _saveScene(
                value.copyWith(styleId: style ?? '', lastStandardStyleId: ''),
              ),
      ),
      const SizedBox(height: 12),
      _link(
        'Kích thước / tỉ lệ ảnh mặc định',
        value.imageSizeKey?.isNotEmpty == true
            ? value.imageSizeKey!
            : 'Theo mặc định của nhà cung cấp',
        () async {
          final size = await showAiTextInputDialog(
            context,
            title: 'Kích thước ảnh',
            hint: 'Ví dụ 1024x1024, 1536x1024, 1024x1536; để trống sẽ theo nhà cung cấp',
            initial: value.imageSizeKey ?? '',
            maxLines: 1,
          );
          if (size != null) {
            await _saveScene(value.copyWith(imageSizeKey: size));
          }
        },
        icon: Icons.aspect_ratio,
      ),
      Text(
        'Kích thước phải được mô hình đã chọn hỗ trợ. Ngang 1536x1024, vuông 1024x1024, dọc 1024x1536 có thể nhập trực tiếp.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Rút gọn quy trình tạo'),
        subtitle: const Text('Khi tạo thủ công sẽ dùng thẳng nội dung đã chọn, bỏ qua bước sửa đoạn'),
        value: value.simple,
        onChanged: _busy
            ? null
            : (enabled) => _saveScene(value.copyWith(simple: enabled)),
      ),
      _heading('Gi hạn chiều cao ảnh trong nội dung · ${value.heightLimitPercent}%'),
      Slider(
        value: value.heightLimitPercent.toDouble(),
        min: 30,
        max: 85,
        divisions: 11,
        label: '${value.heightLimitPercent}%',
        onChanged: _busy
            ? null
            : (height) =>
                  _saveScene(value.copyWith(heightPercent: height.round())),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Hiển thị minh họa đã lưu trong nội dung'),
        value: !value.hideSavedInText,
        onChanged: _busy
            ? null
            : (enabled) =>
                  _saveScene(value.copyWith(hideSavedInText: !enabled)),
      ),
      _link('本书插图库', '预览与删除已保存插图', () => setState(() => _page = _Page.gallery)),
      FilledButton.icon(
        onPressed: _busy ? null : _generateScene,
        icon: const Icon(Icons.image_outlined),
        label: const Text('Tạo ảnh minh họa ngữ cảnh thủ công'),
      ),
    ];
  }

  List<Widget> _gallery() {
    final images = _store.scenesFor(widget.bookId);
    final preferences = _store.scenePreferences(widget.bookId);
    return [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Hiển thị minh họa đã lưu trong nội dung'),
        value: !preferences.hideSavedInText,
        onChanged: _busy
            ? null
            : (enabled) =>
                  _saveScene(preferences.copyWith(hideSavedInText: !enabled)),
      ),
      if (images.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 30),
          child: Text('Sách này chưa lưu ảnh minh họa ngữ cảnh nào'),
        ),
      for (final image in images)
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                onTap: _busy ? null : () => _preview(image),
                child: Image.file(
                  File(image.path),
                  height: 180,
                  fit: BoxFit.contain,
                  errorBuilder: (_, error, stack) => const SizedBox(
                    height: 100,
                    child: Center(child: Text('Tệp ảnh không khả dụng')),
                  ),
                ),
              ),
              ListTile(
                title: Text(image.chapterTitle),
                subtitle: Text(
                  'Sau đoạn ${image.paragraphIndex + 1} · ${image.createdAt.toLocal().toString().substring(0, 16)}',
                ),
                onTap: _busy ? null : () => _selectScene(image),
                onLongPress: _busy ? null : () => _preview(image),
                trailing: IconButton(
                  tooltip: 'Xóa ảnh minh họa',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: _busy ? null : () => _removeScene(image),
                ),
              ),
            ],
          ),
        ),
    ];
  }

  void _selectScene(ReaderAiSceneImage image) {
    final onSelected = widget.onSceneSelected;
    if (!_store.scenePreferences(widget.bookId).hideSavedInText &&
        onSelected != null) {
      Navigator.of(context).pop();
      onSelected(image);
    } else {
      unawaited(_preview(image));
    }
  }

  Future<void> _preview(ReaderAiSceneImage image) => showDialog<void>(
    context: context,
    builder: (context) => Dialog.fullscreen(
      child: SafeArea(
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(image.chapterTitle),
                  ),
                ),
                IconButton(
                  tooltip: 'Đóng xem trước',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Expanded(
              child: InteractiveViewer(
                minScale: .5,
                maxScale: 5,
                child: Center(
                  child: Image.file(
                    File(image.path),
                    errorBuilder: (_, error, stack) => const Text('Tệp ảnh không khả dụng'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> _removeScene(ReaderAiSceneImage image) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xóa ảnh minh họa ngữ cảnh này?'),
        content: Text('Sẽ gỡ ảnh minh họa này của «${image.chapterTitle}» khỏi thư viện ảnh và nội dung.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _store.removeScene(image);
      widget.onChanged();
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) setState(() => _error = 'Xóa thất bại: $error');
    }
  }

  List<Widget> _routeSettings() {
    final selected = _store.route(_feature);
    final providers = _settings.providers;
    final provider = _settings.provider(selected.providerId);
    return [
      _heading('Chung · ${_feature.label}'),
      Text(switch (_feature) {
        ReaderAiFeature.purify => '使用现有正文校对链路；可为净化单独选择聊天模型。',
        ReaderAiFeature.characters =>
          'Dùng chat/completions để trích ứng viên nhân vật, xem từng cái rồi lưu vào thư viện nhân vật của sách.',
        ReaderAiFeature.scene =>
          'Dùng images/generations; nếu bật tham khảo ảnh đại diện và có ảnh khớp thì dùng images/edits. Cần mô hình hình ảnh.',
        ReaderAiFeature.readAloud => '使用 audio/speech 生成 MP3。需要支持语音合成的模型。',
      }),
      const SizedBox(height: 14),
      DropdownButtonFormField<String>(
        key: ValueKey('${_feature.name}:${selected.providerId}'),
        initialValue: providers.any((item) => item.id == selected.providerId)
            ? selected.providerId
            : null,
        decoration: const InputDecoration(labelText: 'Nhà cung cấp'),
        items: [
          for (final item in providers)
            DropdownMenuItem(value: item.id, child: Text(item.label)),
        ],
        onChanged: _busy
            ? null
            : (id) {
                if (id != null) {
                  _saveRoute(selected.copyWith(providerId: id, modelId: ''));
                }
              },
      ),
      if (providers.isEmpty)
        const Padding(
          padding: EdgeInsets.only(top: 10),
          child: Text('Hãy thêm nhà cung cấp và API Key trong thiết lập AI trước'),
        ),
      _link(
        'Mô hình',
        selected.modelId.isEmpty ? '点击填写模型 ID' : selected.modelId,
        () async {
          final model = await showAiTextInputDialog(
            context,
            title: 'Mô hình ${_feature.label}',
            hint: 'Nhập ID mô hình do nhà cung cấp đưa',
            initial: selected.modelId,
            maxLines: 1,
          );
          if (model != null) {
            await _saveRoute(selected.copyWith(modelId: model));
          }
        },
        icon: Icons.edit_outlined,
      ),
      if (provider?.models.isNotEmpty == true)
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final model in provider!.models)
              ActionChip(
                label: Text(model),
                onPressed: () => _saveRoute(selected.copyWith(modelId: model)),
              ),
          ],
        ),
      if (_feature == ReaderAiFeature.readAloud) ...[
        _link('Giọng đọc', selected.voice, () async {
          final voice = await showAiTextInputDialog(
            context,
            title: 'Sắc giọng',
            hint: 'Ví dụ alloy, nova; mô hình cần hỗ trợ',
            initial: selected.voice,
            maxLines: 1,
          );
          if (voice != null && voice.isNotEmpty) {
            await _saveRoute(selected.copyWith(voice: voice));
          }
        }, icon: Icons.record_voice_over_outlined),
        _heading('Tốc độ tạo · ${selected.speed.toStringAsFixed(2)}×'),
        Slider(
          value: selected.speed,
          min: .25,
          max: 4,
          divisions: 15,
          label: '${selected.speed.toStringAsFixed(2)}×',
          onChanged: _busy
              ? null
              : (speed) => _saveRoute(selected.copyWith(speed: speed)),
        ),
      ],
      _link(
        'Nhà cung cấp, API Key, ủy quyền và ngân sách',
        'Mở thiết lập AI hiện có',
        _openSettings,
        icon: Icons.settings_outlined,
      ),
      Text(
        'Khi API ảnh và âm thanh không báo đủ lượng dùng hoặc chưa có mức giá tương ứng, sổ ghi sẽ hiển thị lượng dùng hoặc chi phí không rõ; số lượt yêu cầu vẫn tính vào ngân sách hiện có.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final title = switch (_page) {
      _Page.home => 'AI 功能设置',
      _Page.characters => '审阅人物候选',
      _Page.scene => '本书场景插图',
      _Page.gallery => '本书插图库',
      _Page.route => _feature.label,
    };
    return PopScope(
      canPop: !_busy && _page == _Page.home,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_busy) {
          setState(
            () => _page = _page == _Page.gallery ? _Page.scene : _Page.home,
          );
        }
      },
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .9,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 8, 6),
              child: Row(
                children: [
                  if (_page != _Page.home)
                    IconButton(
                      tooltip: 'Quay lại',
                      onPressed: _busy
                          ? null
                          : () => setState(
                              () => _page = _page == _Page.gallery
                                  ? _Page.scene
                                  : _Page.home,
                            ),
                      icon: const Icon(Icons.arrow_back),
                    ),
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đóng bảng AI',
                    onPressed: _busy ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            if (_busy) const LinearProgressIndicator(),
            if (_busy && _cancellation != null)
              TextButton.icon(
                onPressed: _cancellation!.isCancelled
                    ? null
                    : () {
                        _cancellation!.cancel();
                        setState(() => _message = 'Đang dừng yêu cầu lần này…');
                      },
                icon: const Icon(Icons.stop_circle_outlined),
                label: const Text('Dừng yêu cầu lần này'),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (_message != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                child: Text(_message!),
              ),
            Expanded(
              child: !_loaded
                  ? Center(
                      child: _error == null
                          ? const CircularProgressIndicator()
                          : TextButton(
                              onPressed: _load,
                              child: const Text('Tải lại'),
                            ),
                    )
                  : ListView(
                      padding: EdgeInsets.fromLTRB(
                        20,
                        0,
                        20,
                        MediaQuery.viewInsetsOf(context).bottom + 24,
                      ),
                      children: switch (_page) {
                        _Page.home => _home(),
                        _Page.characters => _characterCandidates(),
                        _Page.scene => _sceneSettings(),
                        _Page.gallery => _gallery(),
                        _Page.route => _routeSettings(),
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CharacterCandidateEditor extends StatefulWidget {
  const _CharacterCandidateEditor({required this.candidate});
  final ReaderCharacter candidate;

  @override
  State<_CharacterCandidateEditor> createState() =>
      _CharacterCandidateEditorState();
}

class _CharacterCandidateEditorState extends State<_CharacterCandidateEditor> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.candidate.name);
  late final _aliases = TextEditingController(
    text: widget.candidate.aliases.join('、'),
  );
  late final _identity = TextEditingController(
    text: widget.candidate.config.text('identity'),
  );
  late final _intro = TextEditingController(
    text: widget.candidate.config.text('intro'),
  );
  late final _shortIntro = TextEditingController(
    text: widget.candidate.config.text('shortIntro'),
  );
  late String _gender = widget.candidate.config.text('gender', 'unknown');
  late String _role = widget.candidate.config.text('roleTag', 'unknown');

  @override
  void dispose() {
    for (final controller in [
      _name,
      _aliases,
      _identity,
      _intro,
      _shortIntro,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _confirm() {
    if (!_form.currentState!.validate()) return;
    final aliases = _aliases.text
        .split(RegExp('[，,、\n]+'))
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toSet()
        .toList();
    Navigator.of(context).pop(
      widget.candidate.copyWith({
        'name': _name.text.trim(),
        'aliasesJson': jsonEncode(aliases),
        'gender': _gender,
        'roleTag': _role,
        'identity': _identity.text.trim(),
        'intro': _intro.text.trim(),
        'shortIntro': _shortIntro.text.trim(),
      }),
    );
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.sizeOf(context).height * .88,
    child: Form(
      key: _form,
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        children: [
          Text(
            widget.candidate.id > 0 ? '审阅已有卡片更新' : 'Xem thẻ nhân vật mới',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Tên'),
            validator: (value) =>
                value?.trim().isNotEmpty == true ? null : 'Hãy nhập tên nhân vật',
          ),
          TextFormField(
            controller: _aliases,
            decoration: const InputDecoration(labelText: 'Bí danh, cách nhau bằng dấu chấm phẩy hoặc dấu phẩy'),
          ),
          DropdownButtonFormField<String>(
            initialValue: _gender,
            decoration: const InputDecoration(labelText: 'Giới tính'),
            items: const [
              DropdownMenuItem(value: 'unknown', child: Text('Không rõ')),
              DropdownMenuItem(value: 'male', child: Text('Nam')),
              DropdownMenuItem(value: 'female', child: Text('Nữ')),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _gender = value);
            },
          ),
          DropdownButtonFormField<String>(
            initialValue: _role,
            decoration: const InputDecoration(labelText: 'Vai trò'),
            items: const [
              DropdownMenuItem(value: 'unknown', child: Text('Không rõ')),
              DropdownMenuItem(value: 'male_lead', child: Text('Nam chính')),
              DropdownMenuItem(value: 'female_lead', child: Text('Nữ chính')),
              DropdownMenuItem(value: 'important_support', child: Text('Nhân vật phụ quan trọng')),
              DropdownMenuItem(value: 'general_support', child: Text('Nhân vật phụ')),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _role = value);
            },
          ),
          TextFormField(
            controller: _identity,
            decoration: const InputDecoration(labelText: 'Thân phận'),
          ),
          TextFormField(
            controller: _shortIntro,
            decoration: const InputDecoration(labelText: 'Giới thiệu một câu'),
            maxLines: 2,
          ),
          TextFormField(
            controller: _intro,
            decoration: const InputDecoration(labelText: 'Giới thiệu nhân vật'),
            minLines: 3,
            maxLines: 8,
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _confirm,
            icon: const Icon(Icons.save_outlined),
            label: const Text('Xác nhận và lưu thẻ nhân vật'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Quay lại, chưa lưu'),
          ),
        ],
      ),
    ),
  );
}
