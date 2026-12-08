import 'package:flutter_test/flutter_test.dart';
import 'package:gestureplay/expedition/motion.dart';
import 'package:gestureplay/exploration/model.dart';
import 'package:gestureplay/exploration/world.dart';

Map<String, dynamic> body(
  int time, {
  int seq = 1,
  double shift = 0,
  bool joined = false,
  double confidence = .99,
}) {
  final points = List.generate(33, (_) => [.5 + shift, .5, confidence]);
  points[11] = [.4 + shift, .3, confidence];
  points[12] = [.6 + shift, .3, confidence];
  points[23] = [.44 + shift, .6, confidence];
  points[24] = [.56 + shift, .6, confidence];
  points[15] = [joined ? .49 : .3, .4, confidence];
  points[16] = [joined ? .51 : .7, .4, confidence];
  points[27] = [.4, .9, confidence];
  points[28] = [.6, .9, confidence];
  return {
    'type': 'pose',
    'seq': seq,
    'captured_at_ms': time,
    'pose': points,
    'width': 480,
    'height': 640,
  };
}

void main() {
  test(
    'stale, missing and low-confidence body frames stop movement immediately',
    () {
      var now = DateTime.fromMillisecondsSinceEpoch(10000);
      final source = MotionBridge(android: false, now: () => now);
      addTearDown(source.dispose);
      source.accept(body(10000));
      final control = MotionControl()..calibrate(source.frame!);
      final m = ExplorationModel(FieldMap.town, survival: true)..start();
      source.accept(body(10000, seq: 2, shift: .07));
      control.apply(m, source, .1);
      expect(m.movement.distance, greaterThan(0));
      now = now.add(const Duration(milliseconds: 401));
      control.apply(m, source, .1);
      expect(m.phase, FieldPhase.paused);
      expect(m.movement, Offset.zero);
      source.accept(body(now.millisecondsSinceEpoch, confidence: .3));
      expect(source.fresh, false);
      source.accept(body(10000));
      expect(source.fresh, false);
    },
  );
  test(
    'body confirmation requires open then joined, and rearms after each use',
    () {
      final source = MotionBridge(
        android: false,
        now: () => DateTime.fromMillisecondsSinceEpoch(10000),
      );
      addTearDown(source.dispose);
      source.accept(body(10000));
      final control = MotionControl()..calibrate(source.frame!);
      source.accept(body(10000, joined: true));
      expect(control.confirm(source, 1), false);
      source.accept(body(10000));
      expect(control.confirm(source, .1), false);
      source.accept(body(10000, joined: true));
      expect(control.confirm(source, .4), false);
      expect(control.confirm(source, .4), true);
      expect(control.confirm(source, 1), false);
    },
  );
}
