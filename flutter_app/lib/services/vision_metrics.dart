/// Observed timings, never an estimate of model accuracy or physical reaction time.
class VisionMetrics {
  const VisionMetrics(this.data);
  final Map<String, dynamic>? data;
  double? number(String key) {
    final value = data?[key];
    return value is num && value.isFinite && value >= 0
        ? value.toDouble()
        : null;
  }

  String text(String key) => data?[key] is String ? data![key] as String : '';
  String value(String key, {int decimals = 1, String unit = ''}) {
    final n = number(key);
    return n == null ? 'Chưa đo' : '${n.toStringAsFixed(decimals)}$unit';
  }

  String get processor => switch (text('accelerator')) {
    'gpu' => 'GPU',
    'cpu' => 'CPU',
    _ => 'Chưa xác định',
  };
  String get renderer => text('gpu_renderer').isEmpty
      ? 'Trình duyệt/thiết bị chưa cung cấp tên'
      : text('gpu_renderer');
  String resolution(String x, String y) =>
      number(x) == null || number(y) == null
      ? 'Chưa đo'
      : '${number(x)!.toInt()} × ${number(y)!.toInt()}';
  String get inputResolution => number('width') != null
      ? resolution('width', 'height')
      : resolution('preview_width', 'preview_height');
  String get cameraResolution => number('camera_width') != null
      ? resolution('camera_width', 'camera_height')
      : inputResolution;
  String get pipeline => number('pipeline_ms') != null
      ? value('pipeline_ms', decimals: 0, unit: ' ms')
      : value('age_ms', decimals: 0, unit: ' ms');
  String get sharpness => number('sharpness_score') == null
      ? 'Chưa đo'
      : '${value('sharpness_score', decimals: 0)} · ${number('sharpness_score')! < 30
            ? 'Ít chi tiết cạnh'
            : number('sharpness_score')! < 100
            ? 'Có chi tiết cạnh'
            : 'Nhiều chi tiết cạnh'}';
  String report({double? pointerSensitivity, double? movementSensitivity}) => [
    'Bộ xử lý nhận diện: $processor',
    'GPU/renderer: $renderer',
    'FPS camera đo được: ${value('camera_fps')}',
    'FPS nhận diện: ${value('result_fps')}',
    'Thời gian chạy mô hình: ${value('processing_ms', decimals: 0, unit: ' ms')}',
    'Độ trễ ảnh -> kết quả (ước tính): $pipeline',
    'Độ trễ p95 / 90 khung gần nhất: ${value('latency_p95_ms', decimals: 0, unit: ' ms')}',
    'Ảnh camera: $cameraResolution',
    'Ảnh phân tích: $inputResolution',
    'Độ rõ ảnh (ước tính): $sharpness',
    if (text('sharpness_region').isNotEmpty)
      'Vùng đo độ rõ: ${text('sharpness_region')}',
    'Độ sáng trung bình: ${value('brightness', decimals: 0)} / 255',
    if (pointerSensitivity != null)
      'Độ nhạy ngắm: ${pointerSensitivity.toStringAsFixed(1)}x',
    if (movementSensitivity != null)
      'Độ nhạy di chuyển: ${movementSensitivity.toStringAsFixed(1)}x',
    if (text('acceleration_note').isNotEmpty)
      'Ghi chú tăng tốc: ${text('acceleration_note')}',
  ].join('\n');
}
