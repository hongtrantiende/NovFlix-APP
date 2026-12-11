import 'log_codec.dart';
import 'log_models.dart';

/// An immutable payload captured before the user chooses a platform action.
class LogExportSnapshot {
  LogExportSnapshot({
    required this.source,
    required Iterable<LogEntry> entries,
    required this.time,
  }) : entries = List<LogEntry>.unmodifiable(entries);

  final LogSource source;
  final List<LogEntry> entries;
  final DateTime time;

  String get fileName =>
      'fqapp-${source.name}-logs-${time.microsecondsSinceEpoch}.txt';

  String text({required bool all}) =>
      'Nhật ký fqapp ${source.label}\n'
      'Thời gian xuất: ${time.toIso8601String()}\n'
      '范围：${all ? '当前来源全部可用日志' : 'Kết quả lọc hiện tại'}\n'
      'Tổng ${entries.length} dòng\n\n${formatLogLines(entries)}';
}

/// Combined export keeps sources distinct and reports an unavailable core file.
/// Null is not an empty file: it must never be presented as a successful read.
class CombinedLogExportSnapshot {
  CombinedLogExportSnapshot({
    required Iterable<LogEntry> appEntries,
    required Iterable<LogEntry>? rustEntries,
    required this.time,
  }) : appEntries = List<LogEntry>.unmodifiable(appEntries),
       rustEntries = rustEntries == null
           ? null
           : List<LogEntry>.unmodifiable(rustEntries);

  final List<LogEntry> appEntries;
  final List<LogEntry>? rustEntries;
  final DateTime time;

  bool get isEmpty => appEntries.isEmpty && (rustEntries?.isEmpty ?? true);
  String get coreSummary =>
      rustEntries == null ? '未获取（文件不存在或读取失败）' : '${rustEntries!.length} dòng';
  String get fileName => 'fqapp-all-logs-${time.microsecondsSinceEpoch}.txt';

  String get text =>
      'Nhật ký fqapp ứng dụng + nhân lõi\n'
      'Thời gian xuất: ${time.toIso8601String()}\n'
      'Phạm vi: toàn bộ nhật ký ứng dụng và nhân lõi khả dụng, không phụ thuộc bộ lọc\n'
      'Nhật ký ứng dụng: ${appEntries.length} dòng\n'
      'Nhật ký nhân lõi: $coreSummary\n\n'
      '===== Nhật ký ứng dụng =====\n'
      '${formatLogLines(appEntries)}\n\n'
      '===== Nhật ký nhân lõi =====\n'
      '${rustEntries == null ? coreSummary : formatLogLines(rustEntries!)}\n';
}
