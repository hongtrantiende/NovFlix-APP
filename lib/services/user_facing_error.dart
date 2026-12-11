import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'api_client.dart';
import 'backend_transport.dart';

// Bản án gốc chỉ nhận chữ Hán là "câu chữ người soạn". Sau khi Việt hoá, mọi
// thông điệp soạn sẵn đều là tiếng Việt có dấu — phải nhận cả ký tự Latin mở
// rộng (Latin-1, Latin Extended-A/B), nếu không chúng bị nuốt thành câu chung
// và người dùng mất đúng thông tin cần hiển thị.
final _hasCuratedText = RegExp(
  r'[\u4e00-\u9fff\u3000-\u303f\uff00-\uffef\u00c0-\u024f\u1e00-\u1eff]',
);

/// The message a content page (search, ranks, author, comic, home, detail)
/// shows when a load fails. Raw exceptions can carry signed URLs or backend
/// response bodies — the rule playback_issue.dart states for the player holds
/// everywhere: they must never become the on-screen text. A plain English
/// `TimeoutException after 0:00:20…` in a Chinese UI is the symptom.
// Note: 错误文案映射的取舍(CJK 才透传)与审查批次记录 — 见
// .agents/notes/implemented/bug-fix/2026-09-19-cross-review-batch-fixes.md
String userFacingError(Object error) {
  if (error is ApiException) {
    // The client's own exceptions carry curated Chinese messages ('正文为空',
    // '搜索失败'); a bare upstream code like `NO_THIS_TONE` is not user text.
    final message = error.message.trim();
    if (message.isNotEmpty && _hasCuratedText.hasMatch(message)) return message;
    // Only this registration stage uses log.snssdk.com; other pool failures
    // (storage, invalid replies, key registration) need different diagnostics.
    if (message.startsWith('get device:')) {
      if (message.contains('device_register:') &&
          message.contains('Network(')) {
        return 'Kết nối đăng ký thiết bị thất bại, hãy kiểm tra mạng và quy tắc chặn với log.snssdk.com:443 rồi thử lại, không cần tắt proxy';
      }
      return 'Khởi tạo thiết bị thất bại, thử lại sau';
    }
    return 'Tải thất bại, vui lòng thử lại sau';
  }
  if (error is TimeoutException) return 'Tải hết thời gian, hãy kiểm tra mạng rồi thử lại';
  // The core's own deadline arrives as an abort, not a TimeoutException.
  if (error is BackendRequestAborted && error.timedOut) {
    return 'Tải hết thời gian, hãy kiểm tra mạng rồi thử lại';
  }
  if (error is SocketException || error is http.ClientException) {
    // API calls go through the local backend, so a refused loopback
    // connection says nothing about the device's actual connectivity.
    return 'Mạng có lỗi, thử lại sau';
  }
  if (error is FormatException) return 'Phân tích nội dung thất bại, thử lại sau';
  return 'Tải thất bại, vui lòng thử lại sau';
}
