import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../services/plugin_manager.dart';
import 'plugin_discover_page.dart';
import 'plugin_store_page.dart';

class PluginManagerPage extends StatefulWidget {
  const PluginManagerPage({super.key});

  @override
  State<PluginManagerPage> createState() => _PluginManagerPageState();
}

class _PluginManagerPageState extends State<PluginManagerPage> {
  static const _bundledSampleAsset = 'assets/plugins/short_drama_discover.zip';

  final _manager = PluginManager.instance;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _manager.addListener(_onChanged);
    _manager.init();
  }

  @override
  void dispose() {
    _manager.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _pickAndImportZip() async {
    const group = XTypeGroup(label: 'Gói plugin ZIP', extensions: ['zip']);
    final file = await openFile(acceptedTypeGroups: [group]);
    if (file == null || !mounted) return;
    await _inspectAndConfirmInstall(file.path);
  }

  Future<void> _importBundledSample() async {
    try {
      final bytes = await rootBundle.load(_bundledSampleAsset);
      final tempDir = await getTemporaryDirectory();
      final tempFile = File(p.join(tempDir.path, 'short_drama_discover.zip'));
      await tempFile.writeAsBytes(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        flush: true,
      );
      if (!mounted) return;
      await _inspectAndConfirmInstall(tempFile.path);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Đọc plugin mẫu tích hợp thất bại: $e')));
    }
  }

  Future<void> _inspectAndConfirmInstall(String zipPath) async {
    PluginInspection inspection;
    try {
      inspection = _manager.inspectZip(zipPath);
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().contains('Permission denied')
          ? 'Không đọc được đường dẫn này (quyền lưu trữ hệ thống bị hạn chế), hãy dùng trình chọn tệp của hệ thống ở mục "Nhập ZIP".'
          : 'Kiểm tra ZIP thất bại: $e';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      return;
    }

    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(inspection.isOfficial ? '安装官方书源插件' : 'Cảnh báo khi cài plugin nguồn truyện bên thứ ba'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${inspection.name}  v${inspection.version}'),
              const SizedBox(height: 4),
              Text(
                'ID：${inspection.id}\n作者：${inspection.author}\n出品标识：${inspection.isOfficial ? "官方出品" : "Plugin bên thứ ba (không ký chính thức)"}',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              if (!inspection.isOfficial)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'Plugin này từ bên thứ ba, không có chữ ký chính thức. Hãy xác nhận nguồn đáng tin trước khi cài.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              if (inspection.usesSignedRequests) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.deepOrange.withValues(alpha: 0.15),
                    border: Border.all(color: Colors.deepOrange),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '【核心代签请求能力声明】\n该插件申请通过核心代签访问以下域名：\n${inspection.signedRequestHosts.join("、")}\n核心仅代为注入签名并执行独立限频，不向插件暴露算法或设备标识。',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Text(
                '声明能力：${inspection.capabilities.join(", ")}\n普通网络域名：${inspection.httpHosts.isEmpty ? "无" : inspection.httpHosts.join(", ")}\n私有存储：${inspection.storage ? "是" : "Không"}',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Tôi đã hiểu rủi ro, xác nhận cài'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    try {
      final installed = await _manager.installZip(zipPath);
      if (!mounted) return;
      setState(
        () => _statusMessage = '已安装并启用：${installed.name} v${installed.version}',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Cài thất bại: $e')));
    }
  }

  void _showLogs(InstalledPlugin plugin) {
    final logs = _manager.getLogs(plugin.id);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Nhật ký chạy ${plugin.name}'),
        content: SizedBox(
          width: double.maxFinite,
          child: logs.isEmpty
              ? const Text('Chưa có nhật ký (sẽ ghi sau khi mở trang khám phá một lần)')
              : SingleChildScrollView(
                  child: Text(
                    logs.join('\n'),
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                    ),
                  ),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final plugins = _manager.plugins;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Plugin nguồn truyện'),
        actions: [
          TextButton.icon(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      PluginStorePage(onInstallZip: _inspectAndConfirmInstall),
                ),
              );
            },
            icon: const Icon(Icons.storefront),
            label: const Text('Cửa hàng plugin'),
          ),
          TextButton.icon(
            onPressed: _pickAndImportZip,
            icon: const Icon(Icons.add),
            label: const Text('Nhập ZIP'),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_statusMessage != null)
            MaterialBanner(
              content: Text(_statusMessage!),
              actions: [
                TextButton(
                  onPressed: () => setState(() => _statusMessage = null),
                  child: const Text('Đã hiểu'),
                ),
              ],
            ),
          Expanded(
            child: plugins.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'Chưa cài plugin nguồn truyện\nNhấn "Nhập ZIP" ở góc trên bên phải để chọn gói plugin trên máy, hoặc dùng thử plugin mẫu tích hợp',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 16),
                          FilledButton.tonalIcon(
                            onPressed: _importBundledSample,
                            icon: const Icon(Icons.extension),
                            label: const Text('Cài plugin mẫu tích hợp'),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: plugins.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (ctx, i) {
                      final item = plugins[i];
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${item.name}  v${item.version}',
                                      style: Theme.of(
                                        ctx,
                                      ).textTheme.titleMedium,
                                    ),
                                  ),
                                  Chip(
                                    label: Text(item.isOfficial ? '官方' : 'Bên thứ ba'),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  Switch(
                                    value: item.enabled,
                                    onChanged: (v) =>
                                        _manager.setEnabled(item.id, v),
                                  ),
                                ],
                              ),
                              Text(
                                '${item.id} · ${item.author}',
                                style: Theme.of(ctx).textTheme.bodySmall,
                              ),
                              if (item.signedRequestHosts.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    '核心代签域名：${item.signedRequestHosts.join(", ")}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Colors.deepOrange,
                                    ),
                                  ),
                                ),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  if (item.enabled && item.supportsDiscover)
                                    FilledButton.tonal(
                                      onPressed: () {
                                        Navigator.of(ctx).push(
                                          MaterialPageRoute<void>(
                                            builder: (_) => PluginDiscoverPage(
                                              plugin: item,
                                            ),
                                          ),
                                        );
                                      },
                                      child: const Text('Mở khám phá chủ đề'),
                                    ),
                                  const SizedBox(width: 4),
                                  PopupMenuButton<String>(
                                    tooltip: 'Thao tác khác',
                                    onSelected: (action) {
                                      if (action == 'logs') {
                                        _showLogs(item);
                                      } else if (action == 'sandbox_check') {
                                        _manager.runSandboxSelfCheck(item);
                                        _showLogs(item);
                                      } else if (action == 'uninstall') {
                                        _manager.uninstall(item.id);
                                      }
                                    },
                                    itemBuilder: (_) => const [
                                      PopupMenuItem(
                                        value: 'logs',
                                        child: Text('Xem nhật ký chạy'),
                                      ),
                                      PopupMenuItem(
                                        value: 'sandbox_check',
                                        child: Text('Gỡ lỗi: tự kiểm tra chặn sandbox'),
                                      ),
                                      PopupMenuItem(
                                        value: 'uninstall',
                                        child: Text('Gỡ cài đặt plugin'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
