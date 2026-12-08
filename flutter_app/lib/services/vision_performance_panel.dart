import 'package:flutter/material.dart';
import 'vision_metrics.dart';

class VisionPerformancePanel extends StatelessWidget {
  const VisionPerformancePanel({
    super.key,
    required this.data,
    this.pointerSensitivity,
    this.movementSensitivity,
    this.fresh = true,
  });
  final Map<String, dynamic>? data;
  final double? pointerSensitivity, movementSensitivity;
  final bool fresh;
  @override
  Widget build(BuildContext context) {
    final m = VisionMetrics(data);
    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, color: Color(0xffa3b1af)),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
    return Container(
      key: const ValueKey('vision-performance-panel'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xff102128),
        border: Border.all(color: const Color(0xff29454e)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'THÔNG SỐ NHẬN DIỆN · ${m.processor}',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: Color(0xffdeb779),
            ),
          ),
          if (!fresh)
            const Text(
              'Kết quả cũ / nhận diện đang dừng',
              style: TextStyle(color: Colors.orange, fontSize: 11),
            ),
          row(
            'FPS camera / nhận diện',
            '${m.value('camera_fps')} / ${m.value('result_fps')}',
          ),
          row(
            'Chạy mô hình',
            m.value('processing_ms', decimals: 0, unit: ' ms'),
          ),
          row('Độ trễ ảnh → kết quả', m.pipeline),
          row(
            'Độ trễ p95 · 90 khung gần nhất',
            m.value('latency_p95_ms', decimals: 0, unit: ' ms'),
          ),
          row(
            'Ảnh camera / phân tích',
            '${m.cameraResolution} / ${m.inputResolution}',
          ),
          if (pointerSensitivity != null)
            row('Độ nhạy ngắm', '${pointerSensitivity!.toStringAsFixed(1)}×'),
          if (movementSensitivity != null)
            row(
              'Độ nhạy di chuyển',
              '${movementSensitivity!.toStringAsFixed(1)}×',
            ),
          row('Độ rõ ảnh ước tính', m.sharpness),
          row('Độ sáng · thang 0–255', m.value('brightness', decimals: 0)),
          const SizedBox(height: 6),
          Text('Bộ xử lý: ${m.renderer}', style: const TextStyle(fontSize: 11)),
          if (m.text('acceleration_note').isNotEmpty)
            Text(
              m.text('acceleration_note'),
              style: const TextStyle(color: Colors.orange, fontSize: 11),
            ),
          const SizedBox(height: 8),
          const Text(
            'Độ trễ tính từ lúc ứng dụng lấy ảnh đến khi có kết quả, chưa gồm trễ cảm biến và màn hình. Độ rõ là ước tính chi tiết cạnh; ánh sáng và nền cũng ảnh hưởng, không phải độ chính xác nhận diện.',
            style: TextStyle(
              color: Color(0xffa3b1af),
              fontSize: 10,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}
