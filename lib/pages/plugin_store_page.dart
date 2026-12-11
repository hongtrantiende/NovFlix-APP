import 'package:material_ui/material_ui.dart';

import '../services/plugin_manager.dart';
import '../services/plugin_store_client.dart';

class PluginStorePage extends StatefulWidget {
  const PluginStorePage({super.key, required this.onInstallZip, this.client});

  final Future<void> Function(String zipPath) onInstallZip;
  final PluginStoreClient? client;

  @override
  State<PluginStorePage> createState() => _PluginStorePageState();
}

class _PluginStorePageState extends State<PluginStorePage> {
  late final PluginStoreClient _client = widget.client ?? PluginStoreClient();
  final _manager = PluginManager.instance;

  PluginStoreSnapshot? _snapshot;
  String? _error;
  bool _loading = true;
  String? _downloadingId;

  @override
  void initState() {
    super.initState();
    _manager.addListener(_onChanged);
    _load();
  }

  @override
  void dispose() {
    _manager.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final snap = await _client.fetchSnapshot();
      await _manager.applyRevocations(snap.revoked);
      if (!mounted) return;
      setState(() {
        _snapshot = snap;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _downloadAndInstall(StorePluginEntry entry) async {
    setState(() => _downloadingId = entry.id);
    try {
      final zipPath = await _client.downloadAndVerifyZip(entry);
      if (!mounted) return;
      setState(() => _downloadingId = null);
      await widget.onInstallZip(zipPath);
    } catch (e) {
      if (!mounted) return;
      setState(() => _downloadingId = null);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final installedById = {for (final p in _manager.plugins) p.id: p};
    final revokedIds = {
      for (final r in _snapshot?.revoked ?? const <RevokedPluginEntry>[])
        r.id: r.reason,
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('Cửa hàng plugin'),
        actions: [
          IconButton(
            tooltip: 'Làm mới chỉ mục',
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off, size: 40),
                    const SizedBox(height: 12),
                    Text('Không tải được chỉ mục cửa hàng plugin\n$_error', textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Thử lại'),
                    ),
                  ],
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: _snapshot?.plugins.length ?? 0,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (ctx, i) {
                final item = _snapshot!.plugins[i];
                final installed = installedById[item.id];
                final hasUpdate =
                    installed != null &&
                    PluginStoreClient.isNewerVersion(
                      item.version,
                      installed.version,
                    );
                final revokedReason = revokedIds[item.id];
                final busy = _downloadingId == item.id;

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
                                style: Theme.of(ctx).textTheme.titleMedium,
                              ),
                            ),
                            Chip(
                              label: Text(item.isOfficial ? '官方' : 'Cộng đồng'),
                              visualDensity: VisualDensity.compact,
                            ),
                          ],
                        ),
                        Text(
                          '${item.id} · Tác giả: ${item.author}',
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                        if (item.description.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(item.description),
                        ],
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
                        if (revokedReason != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              'Đã thu hồi: $revokedReason',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.red,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (revokedReason != null)
                              const OutlinedButton(
                                onPressed: null,
                                child: Text('Đã thu hồi'),
                              )
                            else if (busy)
                              const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            else if (hasUpdate)
                              FilledButton(
                                onPressed: () => _downloadAndInstall(item),
                                child: Text('Cập nhật lên v${item.version}'),
                              )
                            else if (installed != null)
                              const OutlinedButton(
                                onPressed: null,
                                child: Text('Đã cài'),
                              )
                            else
                              FilledButton.tonal(
                                onPressed: () => _downloadAndInstall(item),
                                child: const Text('Tải và cài đặt'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
