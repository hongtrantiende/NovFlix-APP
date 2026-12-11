// 系统朗读设置页。
//
// Two presentations, one preference model. Classic restores the pre-#291
// `SettingsScaffold` layout from fqapp-backup@f329399 (Material dropdown, plain
// slider, outlined system-settings button); archive keeps the ported Wenku8
// rev ebcd7f1 surfaces (`ArchiveFeaturePage`, `SettingsPanel`,
// `GlassSettingMenu`, `GlassControls.slider`, `ContentNotice`). Both go through
// `SettingsArchivePage`, whose classic shell hides the back affordance in the
// Windows right pane.
//
// `SystemTts` / `SystemTtsPreferences` and the generation-guarded load are
// unchanged.

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_lucide/flutter_lucide.dart';

import '../services/audio_floating_routes.dart';
import '../services/linux_platform.dart';
import '../services/system_tts.dart';
import '../services/platform_capabilities.dart';
import '../widgets/app_ui/app_ui_scope.dart';
import '../widgets/home/home_design.dart';
import '../widgets/settings/settings_adaptive.dart';
import '../widgets/settings/settings_archive_page.dart';
import '../widgets/settings/settings_archive_rows.dart';
import '../widgets/wenku/wenku_ui.dart';

class SystemTtsSettingsPage extends StatefulWidget {
  const SystemTtsSettingsPage({super.key});

  @override
  State<SystemTtsSettingsPage> createState() => _SystemTtsSettingsPageState();
}

class _SystemTtsSettingsPageState extends State<SystemTtsSettingsPage>
    with WidgetsBindingObserver {
  List<SystemTtsEngine> _engines = const [];
  String? _defaultEngine;
  SystemTtsPreferences _prefs = const SystemTtsPreferences();
  bool _loading = true;
  bool _saving = false;
  String? _error;
  int _generation = 0;

  // Official AudioPlaySettingActivity hides the capsule.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    AudioFloatingRouteScope.configure(context, hidden: true);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_saving) _load();
  }

  Future<void> _load() async {
    if (!supportsSystemTts) return;
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final prefs = await SystemTtsPreferences.load();
      final data = await SystemTts.engines();
      if (!mounted || generation != _generation) return;
      setState(() {
        _prefs = prefs;
        _engines = data.engines;
        _defaultEngine = data.defaultEngine;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _error = SystemTts.errorMessage(e);
      });
    }
  }

  /// Persists [prefs]. Returns whether the write landed: a failed write must
  /// leave `_prefs` (and the controlled dropdown) on the committed value.
  Future<bool> _save(SystemTtsPreferences prefs) async {
    if (_saving) return false;
    setState(() => _saving = true);
    try {
      await prefs.save();
      if (mounted) setState(() => _prefs = prefs);
      return true;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Lưu cài đặt thất bại, thử lại')));
      }
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openSettings() async {
    try {
      await SystemTts.openSettings();
    } catch (e) {
      if (mounted) {
        if (isLinuxDesktop && e is PlatformException && e.code == 'TTS_ERROR') {
          await showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Hướng dẫn cấu hình giọng nói'),
              content: Text(SystemTts.errorMessage(e)),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Đã hiểu'),
                ),
              ],
            ),
          );
          return;
        }
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(SystemTts.errorMessage(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedMissing =
        _prefs.engine != null &&
        !_engines.any((e) => e.package == _prefs.engine);
    final defaultLabel = _engines
        .where((e) => e.package == _defaultEngine)
        .firstOrNull
        ?.label;
    return SettingsArchivePage(
      title: 'Đọc bằng hệ thống',
      code: 'AUDIO / SYSTEM ENGINES',
      child: !supportsSystemTts
          ? const Center(child: Text(windowsSystemTtsUnavailableMessage))
          : _loading
          ? const Center(child: CircularProgressIndicator())
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView(
                  padding: featurePadding(context),
                  children: [
                    const SettingsHint(
                      'Từ trang đọc tiểu thuyết hoặc sách local, nhấn "Nghe sách" là dùng được. Hỗ trợ TTS hệ thống'
                      'đã cài, ví dụ MultiTTS; giọng đọc và nhu cầu mạng do engine quản lý.',
                    ),
                    const SizedBox(height: 16),
                    if (_error case final error?)
                      SettingsNotice(
                        icon: CupertinoIcons.wifi_exclamationmark,
                        classicIcon: LucideIcons.circle_alert,
                        title: 'Không đọc được engine đọc',
                        message: error,
                        actionLabel: 'Thử lại',
                        onAction: _load,
                      )
                    else if (_engines.isEmpty)
                      const SettingsNotice(
                        icon: CupertinoIcons.volume_off,
                        classicIcon: LucideIcons.volume_x,
                        title: 'Không tìm thấy engine đọc',
                        message: 'Hãy cài và cấu hình giọng tiếng Trung trong ứng dụng engine trước.',
                      )
                    else ...[
                      SettingsCard(
                        children: [
                          if (selectedMissing)
                            SettingsCardRow(
                              classicPadding: const EdgeInsets.fromLTRB(
                                16,
                                14,
                                16,
                                0,
                              ),
                              child: SettingsHint(
                                'Engine đã chọn trước đó không còn khả dụng, hãy chọn lại.',
                                emphasis: true,
                              ),
                            ),
                          _enginePicker(selectedMissing, defaultLabel),
                          _ratePicker(),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const SettingsHint(
                        'Đổi engine và tốc độ sẽ có hiệu lực sau khi tắt giọng đọc hệ thống hiện tại và bắt đầu lại.'
                        'Một số engine sẽ đọc lại từ câu ngắn hiện tại sau khi tạm dừng.',
                      ),
                    ],
                    const SizedBox(height: 20),
                    Center(
                      child: SettingsAction(
                        label: isLinuxDesktop ? '查看语音配置指引' : 'Mở thiết lập giọng nói hệ thống',
                        icon: LucideIcons.settings_2,
                        style: SettingsActionStyle.outlined,
                        expand: true,
                        onPressed: _openSettings,
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _enginePicker(bool selectedMissing, String? defaultLabel) {
    final missingEngine = selectedMissing ? _prefs.engine : null;
    final options = <String, String>{
      '': '系统默认${defaultLabel == null ? '' : ' · $defaultLabel'}',
      for (final engine in _engines) engine.package: engine.label,
      ?missingEngine: 'Không khả dụng · $missingEngine',
    };
    if (AppUiScope.isClassic(context)) {
      // The pre-#291 page used a Material dropdown inside the settings card.
      // It is controlled by `_prefs.engine`, so a failed write shows the
      // committed engine again instead of the unsubmitted choice (the old
      // `DropdownButtonFormField` kept the failed value in its own state).
      final selected = options.containsKey(_prefs.engine ?? '')
          ? _prefs.engine ?? ''
          : '';
      return SettingsCardRow(
        classicPadding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: InputDecorator(
          decoration: const InputDecoration(labelText: 'Engine đọc'),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              key: const ValueKey('tts-engine-classic'),
              value: selected,
              isExpanded: true,
              items: [
                for (final option in options.entries)
                  DropdownMenuItem(
                    value: option.key,
                    child: Text(option.value, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: _saving
                  ? null
                  : (value) {
                      if (value == null || value == selected) return;
                      unawaited(
                        _save(
                          SystemTtsPreferences(
                            engine: value.isEmpty ? null : value,
                            rate: _prefs.rate,
                          ),
                        ),
                      );
                    },
            ),
          ),
        ),
      );
    }
    return GlassSettingMenu<String>(
      icon: CupertinoIcons.waveform,
      label: 'Engine đọc',
      value: _prefs.engine ?? '',
      options: options,
      reduceMotion: MediaQuery.disableAnimationsOf(context),
      onChanged: _saving
          ? (_) {}
          : (value) => _save(
              SystemTtsPreferences(
                engine: value.isEmpty ? null : value,
                rate: _prefs.rate,
              ),
            ),
    );
  }

  Widget _ratePicker() {
    final rate = _prefs.rate;
    if (AppUiScope.isClassic(context)) {
      final palette = HomePalette.of(context);
      return SettingsCardRow(
        classicPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tốc độ đọc ${rate.toStringAsFixed(1)}×',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: palette.ink,
              ),
            ),
            Slider(
              value: rate,
              min: 0.5,
              max: 3,
              divisions: 25,
              label: '${rate.toStringAsFixed(1)}×',
              onChanged: _saving
                  ? null
                  : (value) => setState(() {
                      _prefs = SystemTtsPreferences(
                        engine: _prefs.engine,
                        rate: value,
                      );
                    }),
              onChangeEnd: _saving
                  ? null
                  : (value) => _save(
                      SystemTtsPreferences(engine: _prefs.engine, rate: value),
                    ),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: AppText(
                'Tốc độ đọc',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            AppText(
              '${rate.toStringAsFixed(1)}×',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        GlassControls.slider(
          context,
          value: rate,
          min: .5,
          max: 3,
          divisions: 25,
          onChanged: _saving
              ? null
              : (value) => setState(() {
                  _prefs = SystemTtsPreferences(
                    engine: _prefs.engine,
                    rate: value,
                  );
                }),
          onChangeEnd: _saving
              ? null
              : (value) => _save(
                  SystemTtsPreferences(engine: _prefs.engine, rate: value),
                ),
        ),
      ],
    );
  }
}
