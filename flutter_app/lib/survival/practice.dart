import 'dart:math' as math;
import 'package:flutter/painting.dart';
import '../exploration/model.dart';
import '../exploration/world.dart';

enum PracticeLesson {
  move,
  shoot,
  crouch,
  prone,
  stand,
  reload,
  weapon,
  door,
  hide,
  heal,
  roll,
}

class PracticeCoach {
  PracticeCoach(ExplorationModel model, {this.onProgress}) {
    _prepare(model);
  }
  final void Function(String lesson, bool completed)? onProgress;
  int index = 0;
  bool completed = false;
  double _delay = 0;
  int _hits = 0, _doorVersion = 0;
  GunKind _weapon = GunKind.rifle;
  bool _reloadSeen = false;
  PracticeLesson get lesson =>
      PracticeLesson.values[index.clamp(0, PracticeLesson.values.length - 1)];
  String get title => const [
    'Di chuyển',
    'Ngắm và bắn',
    'Ngồi xổm',
    'Nằm sấp',
    'Đứng dậy',
    'Nạp đạn',
    'Đổi súng',
    'Tương tác cửa',
    'Ẩn nấp',
    'Băng bó',
    'Lướt né',
  ][lesson.index];
  String get hint => const [
    'Mở và dịch tay đi, hoặc dùng WASD/cần trái. Đi đến vòng sáng.',
    'Dịch tay ngắm, chụm giữ để bắn trúng bia tròn. Chuột/F hoặc cần phải cũng dùng được.',
    'Nắm ngắn tay đi rồi mở để ngồi; hoặc chọn Ngồi trong bảng. Phím X/nút Ngồi.',
    'Nắm ngắn tay đi lần nữa để nằm; hoặc chọn Nằm trong bảng. Phím Z/nút Nằm.',
    'Đổi tư thế về Đứng bằng tay hoặc nút Đứng.',
    'Nắm ngắn tay ngắm rồi mở; hoặc R/nút nạp. Chờ nạp xong.',
    'Nắm tay ngắm ≥0,8s rồi mở, hoặc V/ô súng. Cả ba súng đã có để thử.',
    'Đứng gần cửa, chụm ngắn tay đi rồi thả; hoặc E/nút Tương tác.',
    'Chụm ngắn tay đi rồi thả tại vòng xanh; hoặc G/nút Ẩn.',
    'Chụm tay đi ≥0,8s rồi thả; hoặc H. Giữ yên 2,8s để hồi máu.',
    'Hất nhanh tay đi đang mở lên; hoặc Space/nút né. Từ nằm phải đứng dậy trước.',
  ][lesson.index];
  String get caption => _delay > 0
      ? 'Đúng rồi! Chuẩn bị bài tiếp theo…'
      : 'Bài ${index + 1}/${PracticeLesson.values.length} · $title\n$hint';

  String captionFor({
    required bool singleHand,
    bool handMode = false,
    bool touch = false,
  }) {
    if (_delay > 0) return 'Đúng rồi! Chuẩn bị bài tiếp theo…';
    final action = switch (lesson) {
      PracticeLesson.crouch => 'Ngồi',
      PracticeLesson.prone => 'Nằm',
      PracticeLesson.stand => 'Đứng',
      PracticeLesson.weapon => 'Đổi súng',
      PracticeLesson.door => 'Tương tác',
      PracticeLesson.hide => 'Ẩn nấp',
      PracticeLesson.heal => 'Băng bó',
      _ => null,
    };
    if (singleHand) {
      final instruction = action == null
          ? switch (lesson) {
              PracticeLesson.move =>
                'Mở bàn tay, dịch theo hướng vòng sáng để đi tới đó.',
              PracticeLesson.shoot =>
                'Dịch tay hướng tới bia, chụm cái–trỏ và giữ để bắn.',
              PracticeLesson.reload => 'Nắm ngắn rồi mở để nạp đạn.',
              _ => 'Hất nhanh bàn tay đang mở lên để lướt né.',
            }
          : 'Nắm 0,8s mở bảng, chọn $action rồi chụm/thả. Mở tay để thực hiện.';
      return 'Bài ${index + 1}/11 · $title\n$instruction';
    }
    if (handMode) {
      final instruction = const [
        'Mở tay đi, dịch theo hướng vòng sáng.',
        'Dịch tay ngắm tới bia; chụm cái–trỏ và giữ để bắn.',
        'Nắm ngắn tay đi rồi mở để ngồi.',
        'Nắm ngắn tay đi lần nữa rồi mở để nằm.',
        'Nắm ngắn tay đi rồi mở để đứng.',
        'Nắm ngắn tay ngắm rồi mở; chờ nạp đạn xong.',
        'Nắm tay ngắm ít nhất 0,8s rồi mở để đổi súng.',
        'Đứng gần cửa, chụm ngắn tay đi rồi thả.',
        'Ở vòng xanh, chụm ngắn tay đi rồi thả để ẩn.',
        'Chụm tay đi 0,8s rồi thả; đứng yên 2,8s để hồi máu.',
        'Hất nhanh tay đi đang mở lên để né.',
      ][lesson.index];
      return 'Bài ${index + 1}/11 · $title\n$instruction';
    }
    if (touch) {
      final instruction = lesson == PracticeLesson.move
          ? 'Dùng cần di chuyển bên trái đi tới vòng sáng.'
          : 'Dùng nút $title hoặc bảng thao tác trên màn hình.';
      return 'Bài ${index + 1}/11 · $title\n$instruction';
    }
    return caption;
  }

  void _prepare(ExplorationModel m) {
    onProgress?.call(lesson.name, false);
    m.enemies.clear();
    m.enemyBolts.clear();
    m.bossRifts.clear();
    m.bullets.clear();
    m.cancelHealing();
    m.leaveHiding();
    m.hideCooldown = 0;
    m.rollFor = m.rollCooldown = 0;
    m.practiceTarget = null;
    m.practiceShootingTarget = false;
    _hits = m.hits;
    _weapon = m.weapon;
    _reloadSeen = false;
    switch (lesson) {
      case PracticeLesson.move:
        m.practiceTarget = m.player - const Offset(0, 130);
      case PracticeLesson.shoot:
        m.player = FieldWorld.spawn;
        for (var i = 0; i < 16; i++) {
          final angle = -math.pi / 2 + i * math.pi / 8;
          final target =
              m.player + Offset(math.cos(angle), math.sin(angle)) * 180;
          if (m.world.walkable(target, 25) &&
              m.world.clearLine(m.player, target, 25)) {
            m.practiceShootingTarget = true;
            m.practiceTarget = target;
            break;
          }
        }
        m.ammo = m.gun.magazine;
        m.reserve = m.gun.reserveCap;
      case PracticeLesson.crouch:
        m.stance = PlayerStance.standing;
        m.stanceFor = 0;
      case PracticeLesson.prone:
        m.stance = PlayerStance.crouching;
        m.stanceFor = 0;
      case PracticeLesson.stand:
        m.stance = PlayerStance.prone;
        m.stanceFor = 0;
      case PracticeLesson.reload:
        m.ammo = 1;
        m.reserve = m.gun.reserveCap;
        m.reloadFor = 0;
      case PracticeLesson.weapon:
        m.pickupPracticeGuns();
      case PracticeLesson.door:
        final door = m.world.doors.first;
        m.world.setDoorOpen(door, true);
        door.health = 120;
        m.player = door.outside;
        m.practiceTarget = door.rect.center;
        _doorVersion = m.world.navigationVersion;
      case PracticeLesson.hide:
        m.player = m.world.hidingSpots.first.center;
        m.practiceTarget = m.player;
      case PracticeLesson.heal:
        m.health = 40;
        m.medkits = 3;
      case PracticeLesson.roll:
        m.stance = PlayerStance.standing;
        m.stanceFor = 0;
    }
  }

  /// Returns true when the lesson changes or succeeds, so inputs can recenter.
  bool update(ExplorationModel m, double dt) {
    if (completed || !m.active) return false;
    if (_delay > 0) {
      _delay = math.max(0, _delay - dt);
      if (_delay == 0) {
        index++;
        if (index == PracticeLesson.values.length) {
          completed = true;
          m.practiceTarget = null;
          m.practiceShootingTarget = false;
          m.phase = FieldPhase.won;
        } else {
          _prepare(m);
        }
        return true;
      }
      return false;
    }
    if (m.reloadFor > 0) _reloadSeen = true;
    final correct = switch (lesson) {
      PracticeLesson.move =>
        m.practiceTarget != null &&
            (m.player - m.practiceTarget!).distance <= 45,
      PracticeLesson.shoot => m.hits > _hits,
      PracticeLesson.crouch =>
        m.stance == PlayerStance.crouching && m.stanceFor == 0,
      PracticeLesson.prone =>
        m.stance == PlayerStance.prone && m.stanceFor == 0,
      PracticeLesson.stand =>
        m.stance == PlayerStance.standing && m.stanceFor == 0,
      PracticeLesson.reload =>
        _reloadSeen && m.reloadFor == 0 && m.ammo == m.gun.magazine,
      PracticeLesson.weapon => m.weapon != _weapon,
      PracticeLesson.door => m.world.navigationVersion > _doorVersion,
      PracticeLesson.hide => m.hidden,
      PracticeLesson.heal => m.health >= 80 && !m.healing,
      PracticeLesson.roll => m.rollFor > 0 || m.rollCooldown > 0,
    };
    if (correct) {
      onProgress?.call(lesson.name, true);
      _delay = 1.1;
      m.notice('Đúng rồi! $title hoàn thành.');
      return true;
    }
    return false;
  }
}
