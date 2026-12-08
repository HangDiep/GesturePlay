import 'package:flutter_test/flutter_test.dart';
import 'package:gestureplay/expedition/motion.dart';
import 'package:gestureplay/exploration/model.dart';
import 'package:gestureplay/exploration/world.dart';
import 'motion_test.dart' show body;

void main() {
  test('raise hold lower cycles once and suppresses shooting while raised', () {
    final source = MotionBridge(
      android: false,
      now: () => DateTime.fromMillisecondsSinceEpoch(10000),
    );
    addTearDown(source.dispose);
    void sample(bool raised, {bool visible = true}) {
      final packet = body(10000);
      final points = packet['pose'] as List;
      points[0] = [.5, .15, .99];
      points[16] = [.65, raised ? .03 : .4, visible ? .99 : .1];
      source.accept(packet);
    }

    sample(false);
    final control = MotionControl()..calibrate(source.frame!);
    final m = ExplorationModel(FieldMap.town, survival: true)..start();
    m.pickupGun(GunKind.pistol);
    m.pickupGun(GunKind.shotgun);
    final original = m.weapon;
    sample(true);
    for (var i = 0; i < 20; i++) {
      control.apply(m, source, .1);
      expect(m.firing, false);
      expect(control.aiming, false);
    }
    expect(m.weapon, original);
    sample(false);
    control.apply(m, source, .1);
    expect(m.weapon, isNot(original));
    final switched = m.weapon;
    for (var i = 0; i < 10; i++) {
      control.apply(m, source, .1);
    }
    expect(m.weapon, switched);
    // Short lifts and interrupted tracking cannot queue a weapon change.
    sample(true);
    for (var i = 0; i < 4; i++) {
      control.apply(m, source, .1);
    }
    sample(false);
    control.apply(m, source, .1);
    expect(m.weapon, switched);
    sample(true);
    for (var i = 0; i < 10; i++) {
      control.apply(m, source, .1);
    }
    sample(true, visible: false);
    control.apply(m, source, .1);
    sample(false);
    control.apply(m, source, .1);
    expect(m.weapon, switched);
  });
}
