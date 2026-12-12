import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Máy dịch STV (Sáng Tác Việt) — cổng dịch máy thuần tiếng Việt, port từ
/// `StvTranslateClient.kt` + `ContentChunker.kt` của Novela-MD3.
///
/// Đặc điểm của endpoint (đo trực tiếp ngày 12-12-2026):
/// * POST form `sajax=trans&content=<text>`, **không có** cặp ngôn ngữ
///   nguồn/đích — dịch vụ chỉ ra tiếng Việt;
/// * thân trả về là **văn bản thuần**, tức bản dịch, không có envelope JSON;
/// * một lượt gửi ~20.000 ký tự vẫn dịch đủ (25.000 thì bắt đầu cụt đuôi), nên
///   trần cắt khối lấy đúng mốc Novela-MD3 đã đo;
/// * **dòng trống bị nuốt**: `A\n\nB` về `A'\n\tB'`. Số dòng nội dung được bảo
///   toàn, khoảng cách giữa các đoạn thì không — muốn giữ đoạn văn phải tự canh
///   theo dòng, đừng tin cấu trúc trả về.
///
/// Chuỗi ngắn (nhãn thể loại, tên truyện) đi một request; thân chương cắt theo
/// đoạn văn rồi ghép lại đúng số đoạn ([translateChapter]).
class StvTranslator {
  StvTranslator({http.Client? client, this.maxChunkChars = 20000})
    : _injected = client;

  /// Bản dùng chung trong app; test thay bằng instance có `client` giả.
  static StvTranslator instance = StvTranslator();

  static const _endpoint = 'https://comic.sangtacvietcdn.xyz/tsm.php?cdn=/';
  static const _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

  /// Trần ký tự cho một lượt gửi đã đo được.
  final int maxChunkChars;

  /// Số request đồng thời tối đa — một màn danh sách có thể xin vài chục chuỗi
  /// cùng lúc, đổ hết xuống dịch vụ miễn phí thì chỉ tổ hỏng cả hai.
  int maxInFlight = 3;

  /// Cache in-memory. Tên truyện lặp lại ở nhiều màn (trang chủ, tìm kiếm, chi
  /// tiết, giá sách) nên trùng khoá là chuyện thường xuyên.
  static const _cacheLimit = 4000;

  http.Client? _injected;
  http.Client get _client => _injected ??= http.Client();

  final Map<String, String> _cache = {};
  final Map<String, Future<String?>> _pending = {};
  final List<Completer<void>> _slots = [];
  int _inFlight = 0;

  /// Chuỗi này có còn chữ Hán không — không thì khỏi tốn request. Chỉ đếm ký
  /// tự ideograph, dấu câu Hán đứng một mình không đáng một lượt gọi.
  static bool hasHan(String text) => _han.hasMatch(text);
  static final _han = RegExp('[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]');

  /// Bản dịch đang nằm trong cache, không gọi mạng.
  String? cached(String text) => _cache[text.trim()];

  /// Dịch một chuỗi ngắn. Trả `null` khi lỗi hoặc khi không có gì để dịch —
  /// người gọi giữ bản gốc, tuyệt đối không để chỗ trống trên màn hình.
  Future<String?> translate(String text) async {
    final source = text.trim();
    if (source.isEmpty || !hasHan(source)) return null;
    final hit = _cache[source];
    if (hit != null) return hit;
    return _pending.putIfAbsent(source, () async {
      try {
        final out = await _withSlot(source);
        if (out == null || out == source) return null;
        _remember(source, out);
        return out;
      } finally {
        _pending.remove(source);
      }
    });
  }

  /// Dịch thân chương, giữ nguyên số đoạn văn. Khối nào trả về lệch số dòng
  /// (dịch vụ gộp hoặc nứt đoạn) thì để nguyên khối đó bằng bản gốc — đọc lẫn
  /// Hán còn hơn mất chữ.
  Future<String> translateChapter(
    String text, {
    void Function(double done, int total)? onProgress,
  }) async {
    final paragraphs = splitParagraphs(text);
    if (paragraphs.isEmpty) return text;
    final groups = groupByCap(paragraphs, maxChunkChars);
    final out = paragraphs.toList();
    for (var g = 0; g < groups.length; g++) {
      final indexes = groups[g];
      final translated = await _translateBlock(
        [for (final i in indexes) paragraphs[i]].join('\n'),
        indexes.length,
      );
      if (translated != null) {
        for (var i = 0; i < indexes.length; i++) {
          out[indexes[i]] = translated[i];
        }
      }
      onProgress?.call((g + 1) / groups.length, groups.length);
    }
    return out.join('\n\n');
  }

  /// Một khối đoạn văn → danh sách dòng dịch, hoặc `null` khi lệch số dòng.
  Future<List<String>?> _translateBlock(String block, int expected) async {
    final raw = await _withSlot(block);
    if (raw == null) return null;
    final lines = raw
        .split(RegExp(r'[\n\r]+'))
        .map((line) => line.replaceAll('\t', '').trim())
        .where((line) => line.isNotEmpty)
        .toList();
    return lines.length == expected ? lines : null;
  }

  /// Gọi thật, kẹp số request đồng thời. Lỗi mạng/co thời gian thành `null` để
  /// chỗ hiển thị giữ bản gốc thay vì nổ.
  Future<String?> _withSlot(String content) async {
    if (_inFlight >= maxInFlight) {
      final gate = Completer<void>();
      _slots.add(gate);
      await gate.future;
    }
    _inFlight++;
    try {
      final response = await _client
          .post(
            Uri.parse(_endpoint),
            headers: const {
              'User-Agent': _userAgent,
              'Content-Type': 'application/x-www-form-urlencoded',
            },
            body: {'sajax': 'trans', 'content': content},
          )
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) return null;
      final text = utf8
          .decode(response.bodyBytes, allowMalformed: true)
          .replaceAll('\r\n', '\n')
          .trim();
      return text.isEmpty ? null : text;
    } catch (_) {
      return null;
    } finally {
      _inFlight--;
      if (_slots.isNotEmpty) _slots.removeAt(0).complete();
    }
  }

  void _remember(String source, String translated) {
    _cache
      ..remove(source)
      ..[source] = translated;
    while (_cache.length > _cacheLimit) {
      _cache.remove(_cache.keys.first);
    }
  }

  /// Tách thân chương thành các đoạn. Dòng trống chỉ là ngăn cách nên bỏ qua.
  static List<String> splitParagraphs(String text) => [
    for (final line in text.replaceAll('\r\n', '\n').split('\n'))
      if (line.trim().isNotEmpty) line.trim(),
  ];

  /// Gom đoạn thành các khối <= [cap], không cắt giữa một đoạn.
  static List<List<int>> groupByCap(List<String> paragraphs, int cap) {
    final groups = <List<int>>[];
    var current = <int>[];
    var length = 0;
    for (var i = 0; i < paragraphs.length; i++) {
      final piece = paragraphs[i];
      // Một đoạn dài hơn trần vẫn phải đi nguyên khối: thà gửi cả đoạn còn hơn
      // bỏ trắng cả đoạn đó.
      if (current.isNotEmpty && length + piece.length + 1 > cap) {
        groups.add(current);
        current = <int>[];
        length = 0;
      }
      current.add(i);
      length += piece.length + 1;
    }
    if (current.isNotEmpty) groups.add(current);
    return groups;
  }

  /// Dọn cache — cho test và cho tuỳ chọn "quay lại bản gốc".
  void clearCache() {
    _cache.clear();
    _pending.clear();
  }

  /// Số bản dịch đang giữ.
  int get cacheLength => _cache.length;
}
