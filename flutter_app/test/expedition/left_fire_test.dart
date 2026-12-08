import 'package:flutter_test/flutter_test.dart';
import 'package:gestureplay/expedition/motion.dart';
import 'package:gestureplay/exploration/model.dart';
import 'package:gestureplay/exploration/world.dart';
import 'motion_test.dart' show body;

void main() {
  test(
    'body aiming never auto-fires; left pinch fires and missing hand stops',
    () {
      final source = MotionBridge(
        android: false,
        now: () => DateTime.fromMillisecondsSinceEpoch(10000),
      );
      addTearDown(source.dispose);
      final m = ExplorationModel(FieldMap.town, survival: true)..start();
      final control = MotionControl();
      void frame(double? ratio) {
        source.accept({...body(10000), 'left_pinch_ratio': ratio});
        control.apply(m, source, .1);
      }

      frame(null);
      expect(m.firing, false);
      frame(.2);
      expect(m.firing, true);
      frame(.35); // Hysteresis prevents flickering near the threshold.
      expect(m.firing, true);
      frame(.5);
      expect(m.firing, false);
      frame(.2);
      expect(m.firing, true);
      frame(null);
      expect(m.firing, false);
    },
  );
}
