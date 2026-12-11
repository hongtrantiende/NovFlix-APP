import 'package:flutter/services.dart' show Clipboard;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/platform_channel.dart';
import '../services/sync/multi_device_sync_service.dart';
import '../services/sync/sync_folder_name.dart';
import '../services/sync/sync_settings_store.dart';
import '../services/sync/sync_setup_session.dart';
import '../services/sync/sync_transport.dart';
import '../services/webdav_http_client.dart';
import '../widgets/settings/settings_widgets.dart';
import 'sync_folder_picker.dart';

typedef CloudSyncLogin = Future<String?> Function(String provider);
Future<String?> loginCloudSync(String provider) => const AppMethodChannel(
  'fqapp/cloud_login',
).invokeMethod<String>('login', {'provider': provider});

class SyncSetupPage extends StatefulWidget {
  const SyncSetupPage({
    super.key,
    required this.provider,
    required this.store,
    required this.openSession,
    required this.login,
  });
  final String provider;
  final SyncSettingsStore store;
  final SyncSetupFactory openSession;
  final CloudSyncLogin login;
  @override
  State<SyncSetupPage> createState() => _SyncSetupPageState();
}

class _SyncSetupPageState extends State<SyncSetupPage> {
  static const _weiyunAuthorizationUrl = 'https://www.weiyun.com/authorize';

  final address = TextEditingController(),
      username = TextEditingController(),
      password = TextEditingController(),
      domain = TextEditingController(),
      weiyunToken = TextEditingController(),
      folderName = TextEditingController(text: defaultSyncFolderName);
  SyncSetupSession? session;
  Map<String, String>? selection;
  WebDavSyncPreview? preview;
  bool busy = false, implicit = false, manual = false;
  bool allowInsecureTls = false;
  bool weiyunTokenEntry = false;
  String _tlsOrigin = '';
  int step = 0;
  String? error;
  String get provider => widget.provider;
  bool get cloud =>
      !isWebDavProvider(provider) && !{'ftp', 'ftps', 'smb'}.contains(provider);
  String get title => SyncProvider.byId(provider).title;
  WebDavSyncSettings? get webDavSettings => switch (widget.store) {
    final WebDavSyncSettings settings when provider == 'webdav' => settings,
    _ => null,
  };

  @override
  void initState() {
    super.initState();
    final saved = widget.store.configFor(provider);
    _loadFields(saved);
    address.addListener(_onAddressChanged);
  }

  static String _serverAuthority(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.host.isEmpty) return '';
    final host = normalizeWebDavTlsHost(uri.host);
    final port = uri.hasPort ? uri.port : (uri.scheme == 'http' ? 80 : 443);
    return '$host:$port';
  }

  void _loadFields(Map<String, String> saved) {
    address.text = saved['endpoint'] ?? '';
    username.text = saved['username'] ?? '';
    password.text = saved['password'] ?? '';
    domain.text = saved['domain'] ?? '';
    implicit = saved['implicit'] == 'true';
    allowInsecureTls =
        isWebDavProvider(provider) && saved['allowInsecureTls'] == 'true';
    _tlsOrigin = _serverAuthority(address.text);
  }

  void _onAddressChanged() {
    if (!isWebDavProvider(provider)) return;
    final current = _serverAuthority(address.text);
    // Reset TLS bypass whenever the target host/port changes so an intranet
    // self-signed exception cannot carry over to another server.
    if (allowInsecureTls && _tlsOrigin.isNotEmpty && current != _tlsOrigin) {
      setState(() {
        allowInsecureTls = false;
        _tlsOrigin = current;
      });
    } else if (!allowInsecureTls) {
      _tlsOrigin = current;
    }
  }

  Future<void> _toggleAllowInsecureTls(bool value) async {
    if (!value) {
      setState(() {
        allowInsecureTls = false;
        _tlsOrigin = _serverAuthority(address.text);
      });
      return;
    }
    final target = address.text.trim();
    final targetLine = target.isEmpty ? '' : 'Máy chủ hiện tại: $target\n\n';
    final confirmed = await showSettingsConfirmDialog(
      context: context,
      title: 'Bỏ qua xác thực chứng chỉ HTTPS?',
      message:
          '$targetLine'
          'Chỉ nên bật khi dùng chứng chỉ tự ký trong mạng nội bộ tin cậy.\n\n'
          'Bật xong sẽ không xác minh danh tính server WebDAV này; trên mạng công cộng hoặc không tin cậy,'
          'tài khoản WebDAV và dữ liệu đồng bộ có thể bị chặn hoặc sửa đổi kiểu middleman.\n\n'
          'Tùy chọn chỉ áp dụng cho server WebDAV hiện tại, mặc định tắt, không ảnh hưởng yêu cầu mạng khác trong ứng dụng.',
      confirmLabel: 'Tôi hiểu rủi ro, vẫn bật',
      destructive: true,
    );
    if (!mounted || !confirmed) return;
    setState(() {
      allowInsecureTls = true;
      _tlsOrigin = _serverAuthority(address.text);
      error = null;
    });
  }

  @override
  void dispose() {
    address.removeListener(_onAddressChanged);
    for (final controller in [
      address,
      username,
      password,
      domain,
      weiyunToken,
      folderName,
    ]) {
      controller.dispose();
    }
    session?.close();
    super.dispose();
  }

  Map<String, String> form({String? token}) => {
    'provider': provider,
    'endpoint': address.text.trim(),
    'username': username.text.trim(),
    'password': token ?? password.text,
    'domain': domain.text.trim(),
    'implicit': '$implicit',
    if (isWebDavProvider(provider)) 'allowInsecureTls': '$allowInsecureTls',
    'enabled': 'false',
    if ((token ?? password.text) == _savedForFormat['password'] &&
        _savedForFormat['profile'] != null)
      'profile': _savedForFormat['profile']!,
  };

  Map<String, String> get _savedForFormat => widget.store.configFor(provider);

  Future<void> run(Future<void> Function() action) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (failure) {
      if (mounted) {
        setState(
          () => error = failure is SyncFailure
              ? failure.message
              : 'Thao tác chưa hoàn tất, hãy kiểm tra kết nối hoặc đăng nhập lại',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> login() => run(() async {
    final token = await widget.login(provider);
    if (!mounted || token == null || token.isEmpty) return;
    password.text = token;
    await connect();
  });

  Future<void> openWeiyunAuthorization() async {
    final confirmed = await showSettingsConfirmDialog(
      context: context,
      title: 'Xin API Key trên trang chính thức Weiyun',
      message:
          'Sau khi mở trang chính thức, hãy bấm "Đăng nhập" ở góc trên bên phải.\n\n'
          'Do hạn chế đăng nhập bằng quét mã WeChat, nên mở địa chỉ dưới bằng máy tính hoặc điện thoại khác rồi quét mã.\n\n'
          '$_weiyunAuthorizationUrl',
      confirmLabel: 'Tiếp tục mở trang chính thức',
    );
    if (!mounted || !confirmed) return;
    await run(() async {
      final opened = await launchUrl(
        Uri.parse(_weiyunAuthorizationUrl),
        mode: LaunchMode.externalApplication,
      );
      if (!opened) {
        throw const SyncFailure('Không mở được trang Weiyun, hãy truy cập $_weiyunAuthorizationUrl bằng trình duyệt');
      }
    });
  }

  Future<void> pasteWeiyunAuthorization() => run(() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
    if (!mounted) return;
    if (text == null || text.isEmpty) {
      throw const SyncFailure('Hãy sao chép API Key từ trang chính thức Weiyun trước');
    }
    weiyunToken.text = text;
  });

  Future<void> connectWeiyunToken() => run(() async {
    final token = weiyunToken.text.trim();
    if (token.isEmpty) throw const SyncFailure('Hãy dán API Key Weiyun trước');
    await connect(token: token);
  });

  Future<void> connect({String? token}) async {
    if (isWebDavProvider(provider)) {
      _tlsOrigin = _serverAuthority(address.text);
    }
    final opened = await widget.openSession(form(token: token));
    if (!mounted) {
      opened.close();
      return;
    }
    session?.close();
    session = opened;
    await opened.folders(opened.root);
    if (!mounted) return;
    setState(() => step = 1);
    await chooseFolder();
  }

  Future<void> chooseFolder() async {
    final saved = widget.store.configFor(provider);
    final previousFolderName = (saved['endpoint'] ?? '')
        .split('/')
        .where((part) => part.isNotEmpty)
        .lastOrNull;
    final selected = await Navigator.of(context).push<SyncFolder>(
      MaterialPageRoute(
        builder: (_) => SyncFolderPicker(
          session: session!,
          previousFolderId: saved['folderId'],
          previousFolderName: previousFolderName,
        ),
      ),
    );
    if (!mounted || selected == null) return;
    setState(() {
      selection = session!.select(selected);
      preview = null;
      step = manual ? 3 : 2;
    });
  }

  Future<void> finishToken() => run(() async {
    if (password.text.trim().isEmpty) throw const SyncFailure('Hãy nhập Token');
    final opened = await widget.openSession(form());
    if (!mounted) {
      opened.close();
      return;
    }
    session?.close();
    session = opened;
    final folders = await opened.folders(opened.root);
    final matches = folders
        .where((folder) => folder.name == folderName.text.trim())
        .toList();
    SyncFolder selected;
    if (matches.length > 1) throw const SyncFailure('Có thư mục trùng tên, quay lại đổi tên thư mục');
    if (matches.isNotEmpty) {
      selected = matches.single;
    } else {
      if (!mounted) return;
      final confirmed = await showSettingsConfirmDialog(
        context: context,
        title: 'Tạo thư mục đồng bộ',
        message: 'Không thấy "${folderName.text.trim()}", có muốn tạo thư mục này?',
        confirmLabel: 'Tạo mới',
      );
      if (!confirmed) return;
      selected = await opened.createFolder(opened.root, folderName.text.trim());
    }
    if (mounted) {
      setState(() {
        selection = opened.select(selected);
        step = 3;
      });
    }
  });

  Future<void> save() => run(() async {
    await widget.store.configure({
      ...selection!,
      'enabled': 'true',
      if (preview != null) 'webdavPreview': preview!.revision,
    });
    if (mounted) Navigator.pop(context, true);
  });

  Future<void> previewTarget() => run(() async {
    setState(() => preview = null);
    final result = await webDavSettings!.previewWebDav(selection!);
    if (mounted) setState(() => preview = result);
  });

  Widget field(
    TextEditingController controller,
    String label, {
    bool secret = false,
    String? hint,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: TextField(
      key: ValueKey('sync-field-$label'),
      controller: controller,
      enabled: !busy,
      obscureText: secret,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        border: const OutlineInputBorder(),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final review = step == (manual ? 3 : 2);
    final heading = review
        ? 'Xác nhận cài đặt đồng bộ'
        : step == 0
        ? (weiyunTokenEntry ? '填写微云 API Key' : 'Đăng nhập $title')
        : step == 1
        ? 'Chọn thư mục đồng bộ'
        : 'Nhập Token';
    return SettingsScaffold(
      title: heading,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (step != 0 || provider != 'weiyun') ...[
                  Text(
                    manual ? '登录 → 目录 → Token → 保存' : 'Đăng nhập → chọn thư mục → lưu',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                ],
                if (step == 0) ...[
                  if (!cloud) ...[
                    field(
                      address,
                      'Địa chỉ máy chủ',
                      hint: isWebDavProvider(provider)
                          ? 'https://example.com/dav/'
                          : provider == 'smb'
                          ? 'smb://NAS/ten_chia_se/'
                          : '$provider://host/',
                    ),
                    field(username, 'Tài khoản'),
                    field(password, 'Mật khẩu', secret: true),
                    if (isWebDavProvider(provider))
                      SettingsGroupCard(
                        children: [
                          SettingsRow(
                            title: 'Bỏ qua xác thực chứng chỉ HTTPS',
                            subtitle:
                                'Chỉ dùng cho chứng chỉ tự ký trong mạng nội bộ (tên miền cục bộ / IP nội bộ), chỉ ảnh hưởng lần đồng bộ WebDAV này.'
                                'Bật xong không xác minh danh tính server; trên mạng không tin cậy, tài khoản và dữ liệu đồng bộ có thể bị chặn.',
                            trailing: SettingsSwitch(
                              key: const ValueKey(
                                'sync-webdav-allow-insecure-tls',
                              ),
                              value: allowInsecureTls,
                              semanticLabel: 'Bỏ qua xác thực chứng chỉ HTTPS',
                              onChanged: busy ? null : _toggleAllowInsecureTls,
                            ),
                          ),
                        ],
                      ),
                    if (provider == 'smb') field(domain, 'Miền (có thể để trống)'),
                    if (provider == 'ftps')
                      SettingsGroupCard(
                        children: [
                          SettingsRow(
                            title: 'FTPS ngầm định',
                            trailing: SettingsSwitch(
                              value: implicit,
                              onChanged: busy
                                  ? null
                                  : (value) => setState(() => implicit = value),
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: busy ? null : () => run(connect),
                      child: const Text('Đăng nhập và tiếp tục'),
                    ),
                  ] else if (provider == 'weiyun') ...[
                    if (weiyunTokenEntry) ...[
                      const Text('Xin API Key trên trang chính thức Weiyun, sao chép rồi quay lại Thập Cẩm Phố dán.'),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: busy ? null : openWeiyunAuthorization,
                        child: const Text('Mở trang chính thức để xin API Key'),
                      ),
                      const SizedBox(height: 16),
                      field(weiyunToken, 'API Key', secret: true),
                      OutlinedButton(
                        onPressed: busy ? null : pasteWeiyunAuthorization,
                        child: const Text('Dán từ bộ nhớ tạm'),
                      ),
                      FilledButton(
                        onPressed: busy ? null : connectWeiyunToken,
                        child: const Text('Xác thực và tiếp tục'),
                      ),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => setState(() {
                                weiyunToken.clear();
                                weiyunTokenEntry = false;
                                error = null;
                              }),
                        child: const Text('Về cách đăng nhập'),
                      ),
                    ] else ...[
                      SettingsGroupCard(
                        children: [
                          SettingsRow(
                            title: 'Xin và dán API Key',
                            subtitle: 'Lấy API Key từ trang chính thức của Weiyun',
                            onTap: busy
                                ? null
                                : () => setState(() {
                                    weiyunTokenEntry = true;
                                    error = null;
                                  }),
                          ),
                          SettingsRow(
                            title: 'Đăng nhập bằng mật khẩu hoặc mã QR',
                            subtitle: 'Mở trang đăng nhập Weiyun chính thức trong trình duyệt tích hợp',
                            onTap: busy ? null : login,
                          ),
                        ],
                      ),
                      if (password.text.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        OutlinedButton(
                          onPressed: busy ? null : () => run(connect),
                          child: const Text('Tiếp tục bằng phiên đăng nhập có sẵn'),
                        ),
                      ],
                    ],
                  ] else ...[
                    SettingsGroupCard(
                      children: [
                        SettingsRow(
                          title: title,
                          subtitle: password.text.isEmpty
                              ? 'Hãy đăng nhập tài khoản đĩa mây của bạn trước'
                              : 'Đã có thông tin đăng nhập, có thể chọn thư mục tiếp',
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: busy ? null : login,
                      child: Text(
                        password.text.isEmpty ? '登录$title' : 'Đăng nhập lại $title',
                      ),
                    ),
                    if (password.text.isNotEmpty)
                      OutlinedButton(
                        onPressed: busy ? null : () => run(connect),
                        child: const Text('Tiếp tục bằng phiên đăng nhập có sẵn'),
                      ),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => setState(() {
                              manual = true;
                              step = 1;
                              error = null;
                            }),
                      child: const Text('Dùng Token đã có'),
                    ),
                  ],
                ] else if (step == 1) ...[
                  if (manual && session == null) ...[
                    field(folderName, 'Tên thư mục đồng bộ'),
                    FilledButton(
                      onPressed: busy
                          ? null
                          : () {
                              try {
                                validateSyncFolderName(folderName.text.trim());
                                setState(() {
                                  step = 2;
                                  error = null;
                                });
                              } on SyncFailure catch (failure) {
                                setState(() => error = failure.message);
                              }
                            },
                      child: const Text('Tiếp theo'),
                    ),
                  ] else ...[
                    SettingsGroupCard(
                      children: [
                        SettingsRow(
                          title: 'Thư mục đồng bộ',
                          subtitle: 'Chọn thư mục có sẵn hoặc tạo thư mục mới',
                          onTap: chooseFolder,
                        ),
                      ],
                    ),
                  ],
                ] else if (!review) ...[
                  field(password, 'Token', secret: true),
                  FilledButton(
                    onPressed: busy ? null : finishToken,
                    child: const Text('Xác thực và tiếp tục'),
                  ),
                ] else ...[
                  SettingsGroupCard(
                    children: [
                      SettingsRow(title: 'Dịch vụ lưu trữ', value: title),
                      SettingsRow(
                        title: 'Thư mục đồng bộ',
                        subtitle: selection!['endpoint'],
                        onTap: busy ? null : () => run(chooseFolder),
                      ),
                      const SettingsRow(title: 'Trạng thái đăng nhập', value: 'Đã đăng nhập'),
                      if (isWebDavProvider(provider) &&
                          selection!['allowInsecureTls'] == 'true')
                        const SettingsRow(
                          title: 'Xác thực chứng chỉ HTTPS',
                          subtitle: 'Máy chủ hiện tại đang bỏ qua xác thực chứng chỉ, chỉ nên dùng trong mạng nội bộ tin cậy',
                          value: 'Đã bỏ qua',
                        ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  if (provider == 'webdav-compat')
                    const Text('Mọi thiết bị hãy chọn chế độ tương thích và cùng một thư mục. Bản sao lưu WebDAV cũ cần khôi phục về máy qua Sao lưu và nhập trước.'),
                  const Text('Đồng bộ đa thiết bị chỉ gồm mục yêu thích Fanqie, lịch sử đọc/phát và tập đã xem; không tải nội dung, video hay thông tin đăng nhập.'),
                  const SizedBox(height: 20),
                  if (preview case final summary?) ...[
                    Text(
                      'Máy này: ${summary.localShelf} mục yêu thích Fanqie, ${summary.localHistory} lịch sử đọc/phát, ${summary.localEpisodes} tập đã xem\n'
                      'Đám mây: ${summary.cloudShelf} mục yêu thích Fanqie, ${summary.cloudHistory} lịch sử đọc/phát, ${summary.cloudEpisodes} tập đã xem\n'
                      'Dự kiến hợp nhất: ${summary.mergedShelf} mục yêu thích Fanqie, ${summary.mergedHistory} lịch sử đọc/phát, ${summary.mergedEpisodes} tập đã xem\n'
                      'Dự kiến xóa khỏi máy này ${summary.localRemovals} bản ghi',
                    ),
                    if (provider == 'webdav')
                      const Text(
                        'Số lượng hợp nhất chỉ thống kê mục yêu thích Fanqie, lịch sử đọc/phát và tập đã xem; dữ liệu Shuqi, nhóm và AI sẵn có trên WebDAV vẫn giữ và không tham gia đồng bộ đa thiết bị.',
                      ),
                    const SizedBox(height: 12),
                  ],
                  if (webDavSettings != null)
                    OutlinedButton(
                      onPressed: busy ? null : previewTarget,
                      child: Text(preview == null ? '预览同步结果' : 'Xem lại'),
                    ),
                  FilledButton(
                    onPressed:
                        busy || (webDavSettings != null && preview == null)
                        ? null
                        : save,
                    child: const Text('Lưu và bật'),
                  ),
                ],
                if (busy)
                  const Padding(
                    padding: EdgeInsets.all(20),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
