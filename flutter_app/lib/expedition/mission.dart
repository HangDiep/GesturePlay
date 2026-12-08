import 'dart:math' as math;
import 'dart:ui';
import '../exploration/model.dart';
import '../exploration/world.dart';

enum ExpeditionKind { signal, documents, supplies }

/// Mission state belongs to one round; it never replaces the town's collision map.
class ExpeditionMission {
  ExpeditionMission(this.kind, this.targets, this.exit);
  factory ExpeditionMission.create(ExplorationModel model, int seed) {
    final random = math.Random(seed ^ 0x51a7);
    final candidates = <Offset>[];
    final world = model.world;
    final start =
        (model.player.dy / FieldWorld.grid).floor() * world.mapColumns +
        (model.player.dx / FieldWorld.grid).floor();
    final queue = <int>[start], seen = <int>{start};
    // One bounded flood fill, not hundreds of A* searches on the UI thread.
    for (var cursor = 0; cursor < queue.length; cursor++) {
      final cell = queue[cursor], p = world.center(cell);
      final distance = (p - model.player).distance;
      if (distance > 260 && distance < 1300) candidates.add(p);
      for (final delta in [1, -1, world.mapColumns, -world.mapColumns]) {
        final next = cell + delta;
        if (next < 0 ||
            next >= world.mapColumns * world.mapRows ||
            (delta.abs() == 1 &&
                next ~/ world.mapColumns != cell ~/ world.mapColumns) ||
            seen.contains(next)) {
          continue;
        }
        seen.add(next);
        if (world.walkable(world.center(next), 30)) {
          queue.add(next);
        }
      }
    }
    candidates.shuffle(random);
    final selected = <Offset>[];
    for (final p in candidates) {
      if (selected.every((q) => (p - q).distance > 380)) selected.add(p);
      if (selected.length == 4) break;
    }
    if (selected.length < 4) throw StateError('Không tìm được tuyến nhiệm vụ.');
    return ExpeditionMission(
      ExpeditionKind.values[random.nextInt(3)],
      selected.take(3).toList(),
      selected.last,
    );
  }
  final ExpeditionKind kind;
  final List<Offset> targets;
  final Offset exit;
  final found = <int>{};
  bool extracted = false;
  double repairFor = 0;
  int bossKills = 0, medkitsUsed = 0, dodges = 0;
  String get id => kind.name;
  String get title => switch (kind) {
    ExpeditionKind.signal => 'Khôi phục tín hiệu',
    ExpeditionKind.documents => 'Hồ sơ mất tích',
    ExpeditionKind.supplies => 'Tiếp tế trong đêm',
  };
  String get itemName => switch (kind) {
    ExpeditionKind.signal => 'linh kiện',
    ExpeditionKind.documents => 'hồ sơ',
    ExpeditionKind.supplies => 'kiện tiếp tế',
  };
  bool get complete => found.length == targets.length;
  double get movementScale =>
      kind == ExpeditionKind.supplies && found.isNotEmpty ? .85 : 1;
  double get noiseScale =>
      kind == ExpeditionKind.supplies && found.isNotEmpty ? 1.3 : 1;
  String get objective => complete
      ? kind == ExpeditionKind.signal && !extracted
            ? 'Đến điểm THOÁT · đứng yên, ngừng bắn sửa bộ đàm ${repairFor.toStringAsFixed(1)}/3s'
            : 'Đến điểm THOÁT trên bản đồ · ${extracted ? 'Đã sơ tán' : 'Còn ở trong thị trấn'}'
      : '$title · $itemName ${found.length}/${targets.length}${kind == ExpeditionKind.documents ? ' · lấy số ${found.length + 1} trước' : ''} · xem bản đồ';
  void update(ExplorationModel model, [double dt = 0]) {
    if (!model.active) return;
    for (var i = 0; i < targets.length; i++) {
      if (kind == ExpeditionKind.documents && i != found.length) continue;
      if (!found.contains(i) && (model.player - targets[i]).distance < 48) {
        found.add(i);
        model.notice('Thu hồi $itemName ${found.length}/${targets.length}.');
      }
    }
    final atExit = complete && (model.player - exit).distance < 60;
    if (kind == ExpeditionKind.signal) {
      if (atExit &&
          model.movement.distance < .1 &&
          !model.firing &&
          model.hurtFor == 0) {
        repairFor += dt;
      } else {
        repairFor = 0;
      }
    }
    if (atExit && (kind != ExpeditionKind.signal || repairFor >= 3)) {
      extracted = true;
      model.phase = FieldPhase.won;
      model.firing = false;
      model.movement = Offset.zero;
      model.notice('Sơ tán thành công. Đã mang $itemName về căn cứ!', 'win');
    }
  }

  Map<String, dynamic> summary(String posture) => {
    'mission': id,
    'collected': found.length,
    'extracted': extracted,
    'posture': posture,
    'boss_kills': bossKills,
    'medkits_used': medkitsUsed,
    'dodges': dodges,
  };
}
