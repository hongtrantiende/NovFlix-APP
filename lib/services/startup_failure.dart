import 'dart:async';

enum StartupStage {
  hive('Hive', 'Không mở được thư mục dữ liệu cục bộ, thử lại sau.'),
  history('Lịch sử', 'Không đọc được lịch sử, hãy thử lại; nếu vẫn lỗi, vui lòng cung cấp nhật ký ứng dụng.'),
  readingStatistics('Thống kê đọc', 'Không đọc được thống kê đọc, thử lại; nếu vẫn lỗi hãy cung cấp nhật ký ứng dụng.'),
  watchedEpisodes('Bản ghi tập đã xem', 'Không đọc được bản ghi tập đã xem, thử lại; nếu vẫn lỗi hãy cung cấp nhật ký ứng dụng.'),
  shelf('Giá sách', 'Không đọc được giá sách, thử lại; nếu vẫn lỗi hãy cung cấp nhật ký ứng dụng.'),
  sharedPreferences('SharedPreferences', 'Không đọc được cài đặt ứng dụng, thử lại; nếu vẫn lỗi hãy cung cấp nhật ký ứng dụng.');

  const StartupStage(this.label, this.hint);

  final String label;
  final String hint;
}

/// Carries the failing step through the concurrent local-data startup gate.
class StartupFailure implements Exception {
  const StartupFailure(this.stage, this.cause);

  final StartupStage stage;
  final Object cause;

  static Future<T> run<T>(
    StartupStage stage,
    FutureOr<T> Function() initialize,
  ) async {
    try {
      return await initialize();
    } on StartupFailure {
      rethrow;
    } catch (error, stack) {
      Error.throwWithStackTrace(StartupFailure(stage, error), stack);
    }
  }

  @override
  String toString() => '${stage.label}: $cause';
}
