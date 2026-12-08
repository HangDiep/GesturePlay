import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestureplay/services/hand_bridge.dart';
import 'package:gestureplay/services/vision_metrics.dart';
import 'package:gestureplay/services/vision_performance_panel.dart';
import 'package:gestureplay/exploration/model.dart';
import 'package:gestureplay/exploration/world.dart';
import 'package:gestureplay/survival/hand_input.dart';
import 'package:gestureplay/expedition/motion.dart';
import 'native_hand_test.dart' show FakePhone, frame, observation;
import 'expedition/motion_test.dart' show body;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'browser GPU frames preserve one-hand shooting, calibration, and loss safety',
    () async {
      final camera = FakePhone();
      var now = 0;
      final bridge = HandBridge(
        browserCamera: camera,
        usePhoneCamera: false,
        clock: () => now,
      )..accelerator = 'gpu';
      await bridge.start();
      expect(bridge.usesBrowserCamera, true);
      expect(camera.lastStart['accelerator'], 'gpu');
      void deliver({double ratio = 1, bool missing = false}) {
        now += 100;
        camera.controller.add(
          frame(
            now,
            wall: DateTime.now().millisecondsSinceEpoch - 10,
            hands: missing ? [] : [observation('right', x: .5, ratio: ratio)],
          )..addAll({
            'accelerator': 'gpu',
            'gpu_renderer': 'NVIDIA RTX 3050',
            'processing_ms': 8.0,
            'pipeline_ms': 10.0,
            'result_fps': 30.0,
            'sharpness_score': 200.0,
          }),
        );
      }

      for (var i = 0; i < 8; i++) {
        deliver();
      }
      expect(bridge.ready, true);
      expect(bridge.latest!.text('source'), 'browser');
      final m = ExplorationModel(FieldMap.town, survival: true)..start();
      final input = TownHandInput();
      input.apply(m, bridge, .1);
      bridge.calibrateOpen();
      for (var i = 0; i < 5; i++) {
        deliver(ratio: .1);
      }
      bridge.calibrateClosed();
      deliver(ratio: .1);
      expect(bridge.latest!.text('calibration_stage'), 'ready');
      input.apply(m, bridge, .1);
      expect(m.firing, true);
      expect(m.movement, Offset.zero);
      expect(VisionMetrics(bridge.latest!.data).processor, 'GPU');
      deliver(missing: true);
      input.apply(m, bridge, .1);
      expect(m.phase, FieldPhase.paused);
      expect(m.firing, false);
      bridge.dispose();
      await camera.controller.close();
    },
  );
  test(
    'two-hand browser frames stay valid between measured GPU results and stop if stalled',
    () async {
      final camera = FakePhone();
      var now = 0;
      final bridge = HandBridge(
        browserCamera: camera,
        usePhoneCamera: false,
        clock: () => now,
      );
      await bridge.start();
      for (var i = 0; i < 8; i++) {
        now += 100;
        camera.controller.add(
          frame(now, wall: DateTime.now().millisecondsSinceEpoch - 20)
            ..addAll({'accelerator': 'gpu'}),
        );
      }
      expect(bridge.twoHandsReady, true);
      now += 200;
      expect(bridge.twoHandsReady, true);
      now += 51;
      expect(bridge.twoHandsReady, false);
      await bridge.releaseCamera();
      expect(camera.commands, contains('stop'));
      bridge.dispose();
      await camera.controller.close();
    },
  );
  test(
    'body browser source carries GPU metrics and releases camera independently',
    () async {
      final camera = FakePhone();
      final now = DateTime.now();
      final bridge = MotionBridge(
        android: false,
        browserCamera: camera,
        now: () => now,
      )..accelerator = 'gpu';
      await bridge.start();
      expect(camera.lastStart['accelerator'], 'gpu');
      camera.controller.add(
        body(now.millisecondsSinceEpoch)..addAll({
          'accelerator': 'gpu',
          'processing_ms': 9.0,
          'pipeline_ms': 12.0,
        }),
      );
      expect(bridge.fresh, true);
      expect(VisionMetrics(bridge.telemetry).pipeline, '12 ms');
      await bridge.stop();
      expect(bridge.fresh, false);
      bridge.dispose();
      await camera.controller.close();
    },
  );
  test(
    'telemetry does not invent confidence, GPU names, or unavailable measurements',
    () {
      const absent = VisionMetrics(null);
      expect(absent.pipeline, 'Chưa đo');
      expect(absent.sharpness, 'Chưa đo');
      expect(absent.processor, 'Chưa xác định');
      final m = VisionMetrics({
        'accelerator': 'gpu',
        'gpu_renderer': 'NVIDIA RTX 3050',
        'processing_ms': 8.5,
        'pipeline_ms': 12,
        'camera_width': 1280,
        'camera_height': 720,
        'width': 640,
        'height': 360,
        'sharpness_score': 150,
        'brightness': 120,
      });
      expect(m.cameraResolution, '1280 × 720');
      expect(m.inputResolution, '640 × 360');
      expect(m.report(pointerSensitivity: 1.5), contains('1.5x'));
      expect(
        VisionMetrics({'processing_ms': double.nan}).value('processing_ms'),
        'Chưa đo',
      );
    },
  );
  for (final width in [320.0, 480.0]) {
    testWidgets('performance panel fits narrow screens at $width', (t) async {
      await t.binding.setSurfaceSize(Size(width, 800));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: VisionPerformancePanel(
                data: const {
                  'accelerator': 'gpu',
                  'gpu_renderer':
                      'ANGLE (NVIDIA RTX 3050 Laptop GPU Direct3D11)',
                  'camera_fps': 30,
                  'result_fps': 27,
                  'pipeline_ms': 15,
                  'processing_ms': 10,
                  'preview_width': 640,
                  'preview_height': 480,
                },
                pointerSensitivity: 1.5,
                movementSensitivity: 1.2,
              ),
            ),
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey('vision-performance-panel')),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    });
  }
}
