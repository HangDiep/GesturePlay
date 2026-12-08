import 'package:flutter_test/flutter_test.dart';
import 'package:gestureplay/exploration/model.dart';
import 'package:gestureplay/exploration/world.dart';
import 'package:gestureplay/expedition/mission.dart';
import 'package:gestureplay/expedition/assist.dart';

ExplorationModel game() =>
    ExplorationModel(FieldMap.town, survival: true)..start();
void main() {
  test(
    'mission routes are reachable, separated, seeded and vary between rounds',
    () {
      final m = game();
      final layouts = <String>{};
      for (var seed = 0; seed < 12; seed++) {
        final a = ExpeditionMission.create(m, seed);
        final b = ExpeditionMission.create(m, seed);
        expect(a.targets, b.targets);
        expect(a.exit, b.exit);
        layouts.add('${a.id}:${a.targets}:${a.exit}');
        for (final p in [...a.targets, a.exit]) {
          expect(m.world.walkable(p, 30), true);
          expect(m.world.route(m.player, p), isNotEmpty);
        }
        expect(a.targets.any((p) => (p - a.exit).distance < 300), false);
      }
      expect(layouts.length, greaterThan(8));
    },
  );
  test(
    'visiting exit early cannot win; collect each item once then extract',
    () {
      final m = game();
      final mission = ExpeditionMission.create(m, 10);
      m.expedition = mission;
      m.player = mission.exit;
      mission.update(m);
      expect(m.active, true);
      for (final p in mission.targets) {
        m.player = p;
        mission.update(m);
        mission.update(m);
      }
      expect(mission.found.length, 3);
      expect(m.active, true);
      m.player = mission.exit;
      for (var i = 0; i < 32; i++) {
        mission.update(m, .1);
      }
      expect(m.phase, FieldPhase.won);
      expect(mission.extracted, true);
      expect(m.movement, Offset.zero);
    },
  );
  test(
    'survival timeout keeps normal win but fails an unfinished expedition',
    () {
      for (final campaign in [false, true]) {
        final m = game()..wave = 5;
        if (campaign) m.expedition = ExpeditionMission.create(m, 2);
        m.elapsed = 179.98;
        m.update(.05);
        expect(m.phase, campaign ? FieldPhase.lost : FieldPhase.won);
        if (campaign) expect(m.expedition!.extracted, false);
      }
    },
  );
  test(
    'mission types require distinct actions and supply cargo changes travel',
    () {
      final m = game()..wave = 5;
      final signal = ExpeditionMission(ExpeditionKind.signal, [
        m.player,
      ], m.player + const Offset(0, 120));
      signal.update(m);
      m.player = signal.exit;
      signal.update(m, 2);
      expect(m.active, true);
      m.movement = const Offset(1, 0);
      signal.update(m, .1);
      expect(signal.repairFor, 0);
      m.movement = Offset.zero;
      signal.update(m, 3);
      expect(signal.extracted, true);
      final other = game();
      final docs = ExpeditionMission(ExpeditionKind.documents, [
        other.player,
        other.player + const Offset(0, 150),
      ], other.player + const Offset(0, 300));
      other.player = docs.targets[1];
      docs.update(other);
      expect(docs.found, isEmpty);
      other.player = docs.targets[0];
      docs.update(other);
      expect(docs.found, {0});
      final supply = ExpeditionMission(ExpeditionKind.supplies, [
        other.player,
      ], docs.exit);
      expect(supply.movementScale, 1);
      supply.update(other);
      expect(supply.movementScale, .85);
      expect(supply.noiseScale, greaterThan(1));
    },
  );
  test('assist respects the aim cone, walls, and healing', () {
    final m = game()..player = const Offset(1100, 1500);
    final target = m.spawn(
      CreatureKind.runner,
      at: m.player + const Offset(0, 100),
    );
    m.aim = target.position;
    expect(
      m.world.clearSight(m.player, target.position, lowProfile: false),
      true,
    );
    applyExpeditionAssist(m, allowed: true);
    expect(m.firing, true);
    m.aim = m.player - const Offset(0, 100);
    applyExpeditionAssist(m, allowed: true);
    expect(m.firing, false);
    m.aim = target.position;
    m.useMedkit(); // Full health must not consume a medkit.
    expect(m.healing, false);
    m.health = 50;
    expect(m.useMedkit(), true);
    m.firing = false;
    applyExpeditionAssist(m, allowed: true);
    expect(m.firing, false);
  });
}
