import 'package:flutter_test/flutter_test.dart';
import 'package:gestureplay/expedition/motion.dart';
import 'package:gestureplay/exploration/model.dart';
import 'package:gestureplay/exploration/world.dart';
import 'motion_test.dart' show body;

void main() {
  for (final door in [false, true]) {
    test(
      'right raised hold then lower ${door ? 'interacts once' : 'reloads'}',
      () {
        final source = MotionBridge(
          android: false,
          now: () => DateTime.fromMillisecondsSinceEpoch(10000),
        );
        addTearDown(source.dispose);
        final m = ExplorationModel(FieldMap.town, survival: true)..start();
        final control = MotionControl();
        final entrance = m.world.doors.first;
        if (door) m.player = entrance.outside;
        m.ammo = 0;
        final wasOpen = entrance.open;
        void sample(bool horizontal, {double? pinch, bool visible = true}) {
          final packet = body(10000);
          (packet['pose'] as List)[16] = [
            .65,
            horizontal ? .15 : .5,
            visible ? .99 : .1,
          ];
          source.accept({...packet, 'left_pinch_ratio': pinch});
          control.apply(m, source, .1);
        }

        for (var i = 0; i < 12; i++) {
          sample(true, pinch: .2);
        }
        expect(control.contextGestureActive, false); // Shooting wins.
        for (var i = 0; i < 4; i++) {
          sample(true);
        }
        sample(false); // Too short: cancel.
        expect(m.reloadFor, 0);
        expect(entrance.open, wasOpen);
        for (var i = 0; i < 12; i++) {
          sample(true);
        }
        expect(control.contextGestureProgress, 1);
        expect(control.contextGestureHint, contains('Hạ tay phải'));
        expect(m.reloadFor, 0); // No action before lowering.
        sample(false);
        if (door) {
          expect(entrance.open, !wasOpen);
          expect(m.reloadFor, 0);
          for (var i = 0; i < 12; i++) {
            sample(false);
          }
          expect(entrance.open, !wasOpen);
        } else {
          expect(m.reloadFor, greaterThan(0));
        }
        expect(control.contextGestureActive, false);
      },
    );
  }
  test('changing target or losing wrist cancels a queued interaction', () {
    final source = MotionBridge(
      android: false,
      now: () => DateTime.fromMillisecondsSinceEpoch(10000),
    );
    addTearDown(source.dispose);
    final m = ExplorationModel(FieldMap.town, survival: true)..start();
    final control = MotionControl();
    final d = m.world.doors.first;
    m.player = d.outside;
    final original = d.open;
    void frame(bool raised, double confidence) {
      final packet = body(10000);
      (packet['pose'] as List)[16] = [.65, raised ? .15 : .5, confidence];
      source.accept(packet);
      control.apply(m, source, .1);
    }

    for (var i = 0; i < 10; i++) {
      frame(true, .99);
    }
    for (var i = 0; i < 4; i++) {
      frame(true, .1);
    }
    frame(false, .99);
    expect(d.open, original);
    for (var i = 0; i < 10; i++) {
      frame(true, .99);
    }
    m.player = FieldWorld.spawn;
    frame(false, .99);
    expect(d.open, original);
    expect(m.reloadFor, 0);
  });
}
