import 'package:flutter/material.dart';
import 'motion.dart';
import '../services/vision_performance_panel.dart';

class MotionSetupPage extends StatefulWidget {
  const MotionSetupPage({
    super.key,
    required this.source,
    required this.control,
    required this.cameraIndex,
  });
  final MotionBridge source;
  final MotionControl control;
  final int cameraIndex;
  @override
  State<MotionSetupPage> createState() => _MotionSetupPageState();
}

class _MotionSetupPageState extends State<MotionSetupPage> {
  @override
  void initState() {
    super.initState();
    widget.source.start(cameraIndex: widget.cameraIndex);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Hiệu chỉnh · Đứng vận động')),
    body: AnimatedBuilder(
      animation: widget.source,
      builder: (context, _) {
        final source = widget.source;
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const Text(
                  'Đặt laptop/camera cố định, chỉ cần thấy rõ từ hông/ngực trở lên (đầu, vai, tay). Ngồi hoặc đứng thẳng tự nhiên.',
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 240,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      source.preview == null
                          ? const Center(
                              child: Icon(Icons.accessibility_new, size: 100),
                            )
                          : Image.memory(
                              source.preview!,
                              fit: BoxFit.contain,
                              gaplessPlayback: true,
                            ),
                      if (source.fresh)
                        CustomPaint(
                          painter: BodyOverlay(source.frame!, source.aspect),
                        ),
                    ],
                  ),
                ),
                Text(
                  source.fresh
                      ? source.status
                      : 'Chưa thấy rõ cơ thể hoặc kết quả bị gián đoạn. ${source.status}',
                ),
                const SizedBox(height: 12),
                VisionPerformancePanel(
                  data: source.telemetry,
                  fresh: source.hasFreshResult,
                ),
                FilledButton(
                  key: const ValueKey('motion-calibrate'),
                  onPressed: source.fresh
                      ? () {
                          setState(
                            () => widget.control.calibrate(source.frame!),
                          );
                        }
                      : null,
                  child: const Text('NGỒI/ĐỨNG THẲNG · HIỆU CHỈNH TẠI ĐÂY'),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Đổi súng: giơ tay phải lên, giữ 2 giây rồi hạ xuống. Chỉ đổi giữa các súng đã nhặt.',
                ),
                const Text(
                  'Nghiêng thân sang trái/phải để đi ngang; nghiêng tới/lui để tiến/lùi; thụt vai xuống để ngồi nấp; lắc nhanh người để né. Cổ tay phải đổi hướng ngắm; chụm ngón cái–trỏ tay trái để bắn, thả ra để ngừng. Giơ tay phải lên cao hơn vai 0,8s rồi hạ: gần cửa/hòm thì tương tác, ở chỗ khác nạp đạn; giơ tay trái cao qua vai 0,6s để băng bó. Chắp 2 cổ tay trước ngực để tạm dừng hoặc tiếp tục.',
                ),
                const SizedBox(height: 12),
                FilledButton(
                  key: const ValueKey('motion-start'),
                  onPressed: source.fresh && widget.control.calibrated
                      ? () => Navigator.pop(context, true)
                      : null,
                  child: const Text('BẮT ĐẦU HÀNH TRÌNH'),
                ),
                TextButton(
                  onPressed: () =>
                      source.start(cameraIndex: widget.cameraIndex),
                  child: const Text('Kết nối lại camera'),
                ),
                const Text(
                  'Trong trận: mất nhận diện sẽ tạm dừng. Để tiếp tục, mở tay sang hai bên rồi chắp hai cổ tay trước ngực 0,8 giây. Chỉ bắn khi chụm cái–trỏ tay trái.',
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
