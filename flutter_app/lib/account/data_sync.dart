import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../dead_signal/settings.dart';
import '../survival/round_result.dart';
import 'models.dart';

/// Durable account outbox. It runs only on changes/retries, never every frame.
class AccountDataSync extends ChangeNotifier {
  AccountDataSync({
    required this.gateway,
    required this.settings,
    required this.storageKey,
  });
  final AccountDataGateway gateway;
  final SignalSettings settings;
  final String storageKey;
  Map<String, dynamic>? _pendingSettings;
  final _attempts = <String, Map<String, dynamic>>{};
  final _active = <String, String>{};
  List<Map<String, dynamic>> progress = [];
  Future<void> _writes = Future.value();
  Future<void>? _syncing;
  bool _disposed = false,
      unavailable = false,
      cacheFailed = false,
      cacheUnreadable = false;
  bool get syncing => _syncing != null;
  int get pendingCount => _attempts.length + (_pendingSettings == null ? 0 : 1);
  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    try {
      final text = p.getString(storageKey);
      if (text != null) {
        final data = jsonDecode(text) as Map;
        _pendingSettings = data['settings'] == null
            ? null
            : Map<String, dynamic>.from(data['settings'] as Map);
        for (final raw in data['attempts'] as List) {
          final a = Map<String, dynamic>.from(raw as Map);
          _attempts[a['id'] as String] = a;
        }
        progress = (data['progress'] as List)
            .map((r) => Map<String, dynamic>.from(r as Map))
            .toList();
      }
    } catch (_) {
      cacheUnreadable = true;
    }
    settings.onAccountChange = (values) {
      if (_disposed) return;
      _pendingSettings = Map.of(values);
      unawaited(_persistThenSync());
    };
  }

  Future<void> recordPractice(String lesson, bool completed) async {
    if (_disposed) return;
    if (!completed) {
      final id = RoundResult.newId();
      _active[lesson] = id;
      _attempts[id] = {
        'id': id,
        'lesson_id': lesson,
        'started_at': DateTime.now().toUtc().toIso8601String(),
        'completed_at': null,
      };
    } else {
      final id = _active.remove(lesson);
      if (id == null) return;
      // A start can already have been acknowledged. Keep its original identity.
      final original = _activePayloads.remove(id);
      final prior = _attempts[id] ?? original;
      if (prior == null) return;
      _attempts[id] = {
        ...prior,
        'completed_at': DateTime.now().toUtc().toIso8601String(),
      };
    }
    await _persistThenSync();
  }

  final _activePayloads = <String, Map<String, dynamic>>{};
  Future<void> _persistThenSync() async {
    await _persist();
    _changed();
    if (!_disposed) await sync();
  }

  Future<void> _persist() {
    if (cacheUnreadable) return Future.value();
    final text = jsonEncode({
      'settings': _pendingSettings,
      'attempts': _attempts.values.toList(),
      'progress': progress,
    });
    _writes = _writes.then((_) async {
      try {
        if (!await (await SharedPreferences.getInstance()).setString(
          storageKey,
          text,
        )) {
          throw StateError('cache write failed');
        }
        cacheFailed = false;
      } catch (_) {
        cacheFailed = true;
      }
    });
    return _writes;
  }

  Future<void> sync({bool pull = false}) {
    if (_disposed) return Future.value();
    if (_syncing != null) return _syncing!;
    final task = _perform(pull);
    _syncing = task;
    _changed();
    task.whenComplete(() {
      _syncing = null;
      _changed();
    });
    return task;
  }

  Future<void> _perform(bool pull) async {
    try {
      final hadAttempts = _attempts.isNotEmpty;
      final pending = _pendingSettings;
      if (pending != null) {
        await gateway.saveSettings(pending);
        if (_disposed) return;
        if (identical(pending, _pendingSettings)) _pendingSettings = null;
        await _persist();
      } else if (pull) {
        final values = await gateway.fetchSettings();
        if (_disposed) return;
        // A local edit made while downloading always wins over this download.
        if (_pendingSettings == null) await settings.applyAccountJson(values);
      }
      for (final pair in _attempts.entries.toList()) {
        final payload = pair.value;
        await gateway.savePractice(payload);
        if (_disposed) return;
        if (_active.containsValue(pair.key)) {
          _activePayloads[pair.key] = payload;
        }
        if (identical(_attempts[pair.key], payload)) _attempts.remove(pair.key);
        await _persist();
      }
      if (pull || hadAttempts || progress.isEmpty) {
        final remote = await gateway.practiceProgress();
        if (_disposed) return;
        progress = remote;
        await _persist();
      }
      unavailable = false;
    } catch (_) {
      unavailable = true;
    }
    _changed();
  }

  @override
  void dispose() {
    _disposed = true;
    settings.onAccountChange = null;
    super.dispose();
  }
}
