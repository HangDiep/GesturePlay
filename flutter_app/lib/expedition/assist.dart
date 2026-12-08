import 'dart:math' as math;
import 'dart:ui';
import '../exploration/model.dart';
import '../survival/view.dart';

/// Soft targeting, never a shot through a wall or a 360-degree auto-attack.
void applyExpeditionAssist(ExplorationModel m, {required bool allowed}) {
  if (!allowed ||
      !m.active ||
      m.healing ||
      m.hidden ||
      m.rollFor > 0 ||
      m.reloadFor > 0) {
    return;
  }
  final aim = m.aim - m.player;
  if (aim.distance < 1) return;
  Creature? target;
  var bestAngle = .32;
  for (final e in m.enemies) {
    final delta = e.position - m.player;
    if (!e.alive ||
        e.spawnFor > 0 ||
        delta.distance > m.gun.range ||
        delta.distance < 1) {
      continue;
    }
    if (!m.world.clearSight(
      m.player,
      e.position,
      lowProfile: m.stance != PlayerStance.standing,
    )) {
      continue;
    }
    final cosine =
        (delta.dx * aim.dx + delta.dy * aim.dy) /
        (delta.distance * aim.distance);
    final angle = math.acos(cosine.clamp(-1, 1));
    if (angle < bestAngle) {
      bestAngle = angle;
      target = e;
    }
  }
  m.firing = target != null;
  if (target != null) m.aim = target.position;
}

void aimWithPalm(ExplorationModel m, Offset delta) {
  if (delta.distance > .035) {
    m.aim = m.player + TownView.movement(delta / delta.distance) * 500;
  }
}
