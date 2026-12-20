/// 服务器任务状态
class Task {
  final String id;
  final String kind; // video | file
  final String url;
  final String status; // queued/downloading/processing/done/error/deleted
  final int progress; // 0-100
  final String message;
  final String filename;
  final int size;
  final String? error;
  final double? finishedAt;

  Task({
    required this.id,
    required this.kind,
    required this.url,
    required this.status,
    required this.progress,
    required this.message,
    required this.filename,
    required this.size,
    this.error,
    this.finishedAt,
  });

  bool get isDone => status == 'done';
  bool get isError => status == 'error';
  bool get isActive => !isDone && !isError && status != 'deleted';

  factory Task.fromJson(Map<String, dynamic> j) => Task(
        id: (j['id'] ?? '') as String,
        kind: (j['kind'] ?? 'file') as String,
        url: (j['url'] ?? '') as String,
        status: (j['status'] ?? 'queued') as String,
        progress: (j['progress'] ?? 0) as int,
        message: (j['message'] ?? '') as String,
        filename: (j['filename'] ?? '') as String,
        size: (j['size'] ?? 0) as int,
        error: j['error'] as String?,
        finishedAt: (j['finished_at'] as num?)?.toDouble(),
      );
}

String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  double v = bytes.toDouble();
  int i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(1)} ${units[i]}';
}
