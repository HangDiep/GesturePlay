import 'package:flutter_test/flutter_test.dart';
import 'package:gestureplay/expedition/tracking_guard.dart';
import 'package:gestureplay/expedition/progress.dart';
import 'package:gestureplay/exploration/model.dart';
import 'package:gestureplay/exploration/world.dart';
import 'progress_test.dart' show missionRound;
import 'motion_test.dart' show body;
import 'package:gestureplay/expedition/motion.dart';

void main() {
  test('resting aiming wrist stops assisted firing at an existing target', () {
    final source = MotionBridge(
      android: false,
      now: () => DateTime.fromMillisecondsSinceEpoch(10000),
    );
    addTearDown(source.dispose);
    final packet = body(10000);
    final points = packet['pose'] as List;
    points[16] = [.6, .3, .99]; // Wrist relaxed at the shoulder.
    source.accept(packet);
    final control = MotionControl()..calibrate(source.frame!);
    final m = ExplorationModel(FieldMap.town, survival: true)..start();
    m.aim = m.player + const Offset(100, 0);
    m.enemies.add(Creature(999, CreatureKind.runner, m.aim));
    m.firing = true;
    control.apply(m, source, .1);
    expect(control.aiming, false);
    expect(m.firing, false);
  });
  test('brief tracking gaps recover; prolonged loss requests a pause', () {
    final guard = TrackingGuard();
    expect(guard.update(active: true, tracked: false, dt: .6), false);
    expect(guard.update(active: true, tracked: true, dt: .1), false);
    expect(guard.update(active: true, tracked: false, dt: .7), false);
    expect(guard.update(active: true, tracked: false, dt: .6), true);
    expect(guard.update(active: false, tracked: false, dt: 10), false);
    expect(guard.missingFor, 0);
  });

  test('next unlock advances from first escape to courier to boss', () {
    final p = ExpeditionProgress('test');
    expect(p.nextGoal, contains('Còn 1 lần sơ tán'));
    p.merge([missionRound('a')]);
    expect(p.nextGoal, contains('Còn 2 lần sơ tán'));
    p.merge([missionRound('b'), missionRound('c')]);
    expect(p.nextGoal, contains('hạ 1 boss'));
    expect(p.lookAvailable('amber'), true);
  });

  test('armory first opening attracts enemies; repeats and refuge do not', () {
    final m = ExplorationModel(FieldMap.town, survival: true)..start();
    final stash = m.world.stashes.firstWhere((s) => s.id == 'armory');
    final door = m.world.doors.firstWhere((d) => d.id == 'armory');
    door.locked = false;
    m.player = stash.position;
    final enemy = Creature(
      999,
      CreatureKind.runner,
      m.player + const Offset(60, 0),
    );
    m.enemies.add(enemy);
    m.medkits = 0;
    expect(m.interact(), true);
    expect(enemy.investigate, m.player);
    expect(enemy.noiseFor, 5);
    enemy.investigate = null;
    enemy.noiseFor = 0;
    m.medkits = 0;
    stash.medStock = 1;
    expect(m.interact(), true);
    expect(enemy.noiseFor, 0);
    m.player = m.world.stashes.firstWhere((s) => s.id == 'refuge').position;
    m.medkits = 0;
    expect(m.interact(), true);
    expect(enemy.noiseFor, 0);
  });
}
