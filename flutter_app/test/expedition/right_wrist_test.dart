import 'package:flutter_test/flutter_test.dart';
import 'package:gestureplay/expedition/motion.dart';
import 'package:gestureplay/exploration/model.dart';
import 'package:gestureplay/exploration/world.dart';
import 'motion_test.dart' show body;

void main() {
  test(
    'web hand wrist raises even if pose wrist is hidden or on wrong side',
    () {
      final source = MotionBridge(
        android: false,
        now: () => DateTime.fromMillisecondsSinceEpoch(10000),
      );
      addTearDown(source.dispose);
      final m = ExplorationModel(FieldMap.town, survival: true)..start();
      m.ammo = 0;
      final control = MotionControl();
      void frame(List<double>? wrist) {
        final packet = body(10000);
        (packet['pose'] as List)[16] = [.4, .7, .1];
        source.accept({
          ...packet,
          'hand_landmarks_available': true,
          'right_hand_wrist': wrist,
        });
        control.apply(m, source, .1);
      }

      frame(null);
      expect(control.rightHandStatus, contains('Chưa thấy'));
      expect(control.contextGestureActive, false);
      for (var i = 0; i < 4; i++) {
        frame([.7, .2, .95]);
      }
      final progress = control.contextGestureProgress;
      frame(null); // Brief hand dropout does not lose the whole hold.
      frame([.7, .2, .95]);
      expect(control.contextGestureProgress, greaterThan(progress));
      for (var i = 0; i < 5; i++) {
        frame([.7, .2, .95]);
      }
      expect(control.contextGestureProgress, 1);
      frame([.7, .5, .95]);
      expect(m.reloadFor, greaterThan(0));
      for (var i = 0; i < 10; i++) {
        frame([.7, .2, .95]);
      }
      for (var i = 0; i < 4; i++) {
        frame(null);
      }
      expect(control.contextGestureActive, false);
      expect(control.rightHandStatus, contains('Chưa thấy'));
    },
  );
}
