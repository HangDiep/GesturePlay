import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../survival/round_result.dart';

class ExpeditionBadge {
  const ExpeditionBadge(this.id, this.name, this.description, this.goal);
  final String id, name, description;
  final int goal;
}

const expeditionBadges = [
  ExpeditionBadge('escape', 'Người trở về', 'Sơ tán thành công 1 nhiệm vụ', 1),
  ExpeditionBadge(
    'courier',
    'Người đưa tin',
    'Sơ tán thành công 3 nhiệm vụ',
    3,
  ),
  ExpeditionBadge('boss', 'Kẻ săn bóng tối', 'Hạ 1 boss trong Hành trình', 1),
  ExpeditionBadge(
    'steady',
    'Bình tĩnh trong đêm',
    'Sơ tán mà không dùng túi máu',
    1,
  ),
  ExpeditionBadge(
    'explorer',
    'Dấu chân phố cổ',
    'Thu hồi tổng cộng 12 vật phẩm nhiệm vụ',
    12,
  ),
  ExpeditionBadge(
    'dodge',
    'Nhanh như bóng',
    'Thực hiện 10 lần lướt né trong Hành trình',
    10,
  ),
];
const expeditionLooks = <String, (String, Color, String?)>{
  'original': ('Lữ khách', Color(0xffffffff), null),
  'jade': ('Áo ngọc đêm', Color(0xff74c4b7), 'escape'),
  'amber': ('Người đưa tin', Color(0xffdfb877), 'courier'),
  'violet': ('Thợ săn bóng tối', Color(0xffbca5d6), 'boss'),
};

/// Account-scoped local collection, merged with server-backed round history.
/// UUID keys make replaying/retrying a result incapable of awarding it twice.
class ExpeditionProgress {
  ExpeditionProgress(this.storageKey);
  final String storageKey;
  final Map<String, RoundResult> runs = {};
  String outfit = 'original', weaponSkin = 'original';
  String posture = 'seated';
  bool assist = true, enabled = false;
  double comfort = 1.5;
  bool saveFailed = false, unreadable = false;
  Future<void> _writes = Future.value();
  Future<void> load(Iterable<RoundResult> history) async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(storageKey);
      if (raw != null) {
        final data = jsonDecode(raw) as Map;
        for (final item in data['runs'] as List) {
          final r = RoundResult.fromJson(
            Map<String, dynamic>.from(item as Map),
          );
          if (r.expedition != null) runs[r.id] = r;
        }
        outfit = data['outfit'] as String? ?? 'original';
        weaponSkin = data['weapon_skin'] as String? ?? 'original';
        posture = data['posture'] == 'active' ? 'active' : 'seated';
        assist = data['assist'] != false;
        enabled = data['enabled'] == true;
        comfort = ((data['comfort'] as num?)?.toDouble() ?? 1.5).clamp(1, 2);
      }
    } catch (_) {
      unreadable = true;
    }
    merge(history);
  }

  void merge(Iterable<RoundResult> history) {
    for (final r in history) {
      if (r.expedition != null) runs[r.id] = r;
    }
    if (!lookAvailable(outfit)) outfit = 'original';
    if (!lookAvailable(weaponSkin)) weaponSkin = 'original';
  }

  int value(String id) => switch (id) {
    'escape' || 'courier' =>
      runs.values
          .where((r) => r.won && r.expedition?['extracted'] == true)
          .length,
    'boss' => _sum('boss_kills'),
    'steady' =>
      runs.values
          .where(
            (r) =>
                r.won &&
                r.expedition?['extracted'] == true &&
                r.expedition?['medkits_used'] == 0,
          )
          .length,
    'explorer' => _sum('collected'),
    'dodge' => _sum('dodges'),
    _ => 0,
  };
  String get nextGoal {
    for (final entry in expeditionLooks.entries) {
      final badgeId = entry.value.$3;
      if (badgeId == null || lookAvailable(entry.key)) continue;
      final badge = expeditionBadges.firstWhere((b) => b.id == badgeId);
      final remaining = badge.goal - value(badge.id);
      return badgeId == 'boss'
          ? 'Mục tiêu tiếp: hạ $remaining boss để mở ${entry.value.$1}.'
          : 'Còn $remaining lần sơ tán để mở ${entry.value.$1}.';
    }
    for (final badge in expeditionBadges) {
      if (!earned(badge)) {
        return 'Mục tiêu tiếp: ${badge.description} · ${value(badge.id)}/${badge.goal}.';
      }
    }
    return 'Đã đủ bộ sưu tập! Thử phá kỷ lục ở độ khó cao hơn.';
  }

  int _sum(String key) => runs.values.fold(
    0,
    (total, r) => total + ((r.expedition?[key] as num?)?.toInt() ?? 0),
  );
  bool earned(ExpeditionBadge b) => value(b.id) >= b.goal;
  bool lookAvailable(String key) {
    final look = expeditionLooks[key];
    return look != null &&
        (look.$3 == null ||
            earned(expeditionBadges.firstWhere((b) => b.id == look.$3)));
  }

  Color get outfitColor =>
      expeditionLooks[lookAvailable(outfit) ? outfit : 'original']!.$2;
  Color get weaponColor =>
      expeditionLooks[lookAvailable(weaponSkin) ? weaponSkin : 'original']!.$2;
  Map<String, int> bestByMission() {
    final result = <String, int>{};
    for (final r in runs.values) {
      final key =
          '${r.expedition!['mission']}.${r.difficultyKey}.${r.expedition!['posture']}';
      if (r.score > (result[key] ?? -1)) result[key] = r.score;
    }
    return result;
  }

  Future<List<String>> record(RoundResult result) async {
    final old = expeditionBadges.where(earned).map((b) => b.id).toSet();
    if (result.expedition != null) runs[result.id] = result;
    await save();
    return expeditionBadges
        .where((b) => earned(b) && !old.contains(b.id))
        .map((b) => b.name)
        .toList();
  }

  Future<void> save() {
    if (unreadable) {
      saveFailed = true;
      return Future.value();
    }
    final payload = jsonEncode({
      'runs': runs.values.map((r) => r.toJson()).toList(),
      'outfit': outfit,
      'weapon_skin': weaponSkin,
      'posture': posture,
      'assist': assist,
      'enabled': enabled,
      'comfort': comfort,
    });
    _writes = _writes.then((_) async {
      try {
        if (!await (await SharedPreferences.getInstance()).setString(
          storageKey,
          payload,
        )) {
          throw StateError('write');
        }
        saveFailed = false;
      } catch (_) {
        saveFailed = true;
      }
    });
    return _writes;
  }
}
