import 'sync_transport.dart';

const defaultSyncFolderName = '什锦铺-云同步';

void validateSyncFolderName(String name) {
  if (name.trim().isEmpty ||
      name.length > 64 ||
      name == '.' ||
      name == '..' ||
      RegExp(r'[/\\\x00-\x1f]').hasMatch(name)) {
    throw const SyncFailure('Hãy nhập tên thư mục hợp lệ, không chứa dấu gạch chéo hay ký tự điều khiển');
  }
}
