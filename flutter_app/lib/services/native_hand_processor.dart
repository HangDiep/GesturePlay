import 'dart:math' as math;

/// Turns mirrored Android Hand Landmarker frames into the same protocol as
/// Python. Gesture timing, calibration and loss recovery stay off the UI layer.
class NativeHandProcessor {
  final _primary = _GestureFilter();
  final _filters = {'left': _GestureFilter(), 'right': _GestureFilter()};
  final _previous = <String, _Observation>{};
  int _roleAt = -1000, _sequence = 0, _jump = 0, _lastFrame = -1;
  String _epoch = '', _camera = 'stopped', _tracker = 'stopped';
  String _message = '';
  final _diagnostics = <String, dynamic>{};
  double _width = 4, _height = 3;

  void resetSignal() {
    _primary.reset();
    for (final filter in _filters.values) {
      filter.reset();
    }
    _previous.clear();
    _roleAt = -1000;
    _lastFrame = -1;
  }

  void resetCalibration() {
    _primary.resetCalibration();
    for (final filter in _filters.values) {
      filter.resetCalibration();
    }
    resetSignal();
  }

  void calibrate(bool opened, int now, {String target = 'primary'}) {
    final filters = target == 'both'
        ? _filters.values
        : [_filters[target] ?? _primary];
    for (final filter in filters) {
      if (opened) {
        filter.calibrateOpen(now);
      } else {
        filter.calibrateClosed(now);
      }
    }
  }

  Map<String, dynamic>? accept(
    Map<String, dynamic> event, {
    required int now,
    required int wallNow,
  }) {
    final type = event['type'];
    if (type != 'state' && type != 'landmarks') return null;
    final epoch = event['epoch'];
    if (epoch is! String || epoch.isEmpty) return null;
    if (_epoch != epoch) {
      resetSignal();
      _epoch = epoch;
      _sequence = _jump = 0;
      _diagnostics.clear();
    }
    final captured = _finite(event['captured_at_ms']) ?? wallNow.toDouble();
    final age = math.max(0, wallNow - captured).toDouble();
    if (type == 'landmarks') {
      final timestamp = _finite(event['timestamp_ms'])?.toInt();
      if (timestamp == null || timestamp <= _lastFrame) return null;
      _lastFrame = timestamp;
    }
    _camera = event['camera_phase'] as String? ?? _camera;
    _tracker = event['tracker_phase'] as String? ?? _tracker;
    _message = event['message'] as String? ?? '';
    for (final key in [
      'error_code',
      'device',
      'android_sdk',
      'native_revision',
      'camera_index',
      'accelerator',
      'acceleration_note',
      'gpu_renderer',
      'delegate',
      'model_revision',
      'pipeline_ms',
      'processing_p95_ms',
      'latency_p95_ms',
      'sharpness_score',
      'sharpness_region',
      'brightness',
      'camera_width',
      'camera_height',
      'camera_nominal_fps',
    ]) {
      if (event.containsKey(key)) _diagnostics[key] = event[key];
    }
    _width = _finite(event['width']) ?? _width;
    _height = _finite(event['height']) ?? _height;
    final available =
        type == 'landmarks' &&
        _camera == 'running' &&
        _tracker == 'running' &&
        age <= 250;
    final observations = <_Observation>[];
    if (available && event['hands'] is List && _width > 0 && _height > 0) {
      for (final value in (event['hands'] as List).take(2)) {
        final observation = _Observation.read(value, _width / _height);
        if (observation != null) observations.add(observation);
      }
    }
    final assigned = _assign(observations, now);
    final main = assigned['right'] ?? assigned.values.firstOrNull;
    final primary = _primary.update(main, now);
    if (_primary.jumped) _jump++;
    final hands = <String, dynamic>{};
    for (final side in _filters.keys) {
      hands[side] = _filters[side]!.update(assigned[side], now);
    }
    return {
      'type': 'hand',
      'protocol': 1,
      'source': 'android',
      ..._diagnostics,
      'epoch': _epoch,
      'seq': ++_sequence,
      'jump_id': _jump,
      'sent_at_ms': wallNow,
      'age_ms': age,
      'jump_age_ms': _primary.lastJump == null
          ? null
          : now - _primary.lastJump!,
      'active': _camera == 'running',
      'closing': false,
      'idle': _camera == 'stopped' || _camera == 'paused' || _camera == 'error',
      ...primary,
      'hands': hands,
      'hand_count': hands.values.where((h) => h['valid'] == true).length,
      'camera_phase': _camera,
      'tracker_phase': _tracker,
      'camera_message': _message,
      'tracker_message': _message,
      'camera_fps': _finite(event['camera_fps']) ?? 0,
      'result_fps': _finite(event['result_fps']) ?? 0,
      'processing_ms': _finite(event['processing_ms']),
      'preview_width': _width,
      'preview_height': _height,
    };
  }

  Map<String, _Observation> _assign(List<_Observation> candidates, int now) {
    final recent = now - _roleAt >= 0 && now - _roleAt <= 500;
    final result = <String, _Observation>{};
    if (recent && _previous.length == 2 && candidates.length == 2) {
      var a = candidates[0], b = candidates[1];
      final left = _previous['left']!, right = _previous['right']!;
      final straight = left.distance(a) + right.distance(b);
      final reverse = left.distance(b) + right.distance(a);
      if ((straight - reverse).abs() < .04) return result;
      if (reverse < straight) {
        final swap = a;
        a = b;
        b = swap;
      }
      if (left.distance(a) > .25 || right.distance(b) > .25) return result;
      result.addAll({'left': a, 'right': b});
    } else {
      for (final candidate in candidates) {
        if (candidate.side.isEmpty || result.containsKey(candidate.side)) {
          return {};
        }
        if (recent &&
            _previous.containsKey(candidate.side) &&
            _previous[candidate.side]!.distance(candidate) > .25) {
          continue;
        }
        result[candidate.side] = candidate;
      }
    }
    if (result.isNotEmpty) {
      _previous
        ..clear()
        ..addAll(result);
      _roleAt = now;
    }
    return result;
  }
}

double? _finite(dynamic value) =>
    value is num && value.isFinite ? value.toDouble() : null;

class _Observation {
  _Observation(this.side, this.x, this.y, this.ratio, this.points, this.fist);
  final String side;
  final double x, y, ratio;
  final List<List<double>> points;
  final bool fist;
  double distance(_Observation other) =>
      math.sqrt(math.pow(x - other.x, 2) + math.pow(y - other.y, 2));

  static _Observation? read(dynamic value, double aspect) {
    if (value is! Map || value['landmarks'] is! List) return null;
    final raw = value['landmarks'] as List;
    if (raw.length != 21) return null;
    final marks = <List<double>>[];
    for (final point in raw) {
      if (point is! List || point.length < 2) return null;
      final x = _finite(point[0]), y = _finite(point[1]);
      if (x == null || y == null || x < 0 || x > 1 || y < 0 || y > 1) {
        return null;
      }
      marks.add([x, y]);
    }
    double distance(int a, int b) => math.sqrt(
      math.pow((marks[a][0] - marks[b][0]) * aspect, 2) +
          math.pow(marks[a][1] - marks[b][1], 2),
    );
    final width = distance(5, 17);
    if (width < .000001) return null;
    final ratio = distance(4, 8) / width;
    if (!ratio.isFinite) return null;
    const indices = [0, 5, 9, 13, 17];
    final x = indices.fold(0.0, (sum, i) => sum + marks[i][0]) / 5;
    final y = indices.fold(0.0, (sum, i) => sum + marks[i][1]) / 5;
    final fist = [
      8,
      12,
      16,
      20,
    ].every((tip) => distance(tip, 0) < distance(tip - 2, 0) * 1.05);
    // Native frames are mirrored once, just like CameraWorker in Python.
    final score = _finite(value['score']) ?? 0;
    final side = score < .6
        ? ''
        : switch (value['side']) {
            'left' => 'right',
            'right' => 'left',
            _ => '',
          };
    return _Observation(side, x, y, ratio, [marks[4], marks[8]], fist);
  }
}

class _GestureFilter {
  double press = .28, release = .45;
  double? _openRatio;
  String stage = 'none', message = 'Chụm chưa nhận? Ghi lại hai tư thế.';
  bool _pinched = false, _armed = false, _fist = false, jumped = false;
  int? _stableAt, _fistAt, _fistReleaseAt, lastJump;
  final _samples = <({int at, double value})>[];

  void reset() {
    _pinched = _armed = _fist = jumped = false;
    _stableAt = _fistAt = _fistReleaseAt = lastJump = null;
    _samples.clear();
  }

  void resetCalibration() {
    press = .28;
    release = .45;
    _openRatio = null;
    stage = 'none';
    message = 'Đã về mặc định. Bạn có thể ghi lại hai tư thế.';
    reset();
  }

  double? _sample(int now) {
    final values =
        _samples
            .where((s) => now - s.at >= 0 && now - s.at <= 450)
            .map((s) => s.value)
            .toList()
          ..sort();
    if (values.length < 3 || _samples.isEmpty || now - _samples.last.at > 250) {
      message = 'Giữ một tư thế khoảng nửa giây rồi bấm lại.';
      return null;
    }
    final middle = values.length ~/ 2;
    final value = values.length.isOdd
        ? values[middle]
        : (values[middle - 1] + values[middle]) / 2;
    if (values.last - values.first > math.max(.12, value * .30)) {
      message = 'Cử chỉ còn dao động. Giữ yên rồi bấm lại.';
      return null;
    }
    return value;
  }

  void calibrateOpen(int now) {
    final value = _sample(now);
    if (value == null) return;
    if (value < .20) {
      message = 'Tách ngón cái và trỏ rộng hơn rồi ghi tay mở.';
      return;
    }
    _openRatio = value;
    stage = 'opened';
    message = 'Đã ghi tay mở. Chụm lại, giữ yên rồi ghi tay chụm.';
    _armed = true;
    _pinched = false;
  }

  void calibrateClosed(int now) {
    if (_openRatio == null) {
      message = 'Ghi tay mở trước, sau đó mới ghi tay chụm.';
      return;
    }
    final value = _sample(now);
    if (value == null) return;
    final difference = _openRatio! - value;
    if (difference < math.max(.12, _openRatio! * .18)) {
      message = 'Hai tư thế quá giống nhau. Mở rộng và ghi lại.';
      return;
    }
    press = value + difference * .35;
    release = value + difference * .65;
    stage = 'ready';
    message = 'Đã hiệu chỉnh. Thả hai ngón rồi chụm để thử.';
    _armed = false;
    _pinched = true;
  }

  Map<String, dynamic> update(_Observation? observation, int now) {
    jumped = false;
    if (observation == null) {
      reset();
    } else {
      if (observation.fist) {
        _fistReleaseAt = null;
        _fistAt ??= now;
        if (now - _fistAt! >= 120) _fist = true;
      } else {
        _fistAt = null;
        _fistReleaseAt ??= now;
        if (now - _fistReleaseAt! >= 80) _fist = false;
      }
      _samples.add((at: now, value: observation.ratio));
      if (_samples.length > 12) _samples.removeAt(0);
      _stableAt ??= now;
      if (observation.ratio >= release) {
        _pinched = false;
        _armed = true;
      } else if (observation.ratio <= press) {
        jumped = _armed && !_pinched && !observation.fist;
        _pinched = true;
        _armed = false;
        if (jumped) lastJump = now;
      }
    }
    final valid = observation != null;
    final ready = valid && _stableAt != null && now - _stableAt! >= 600;
    return {
      'valid': valid,
      'ready': ready,
      'released': _armed,
      'pinched': _pinched,
      'fist': _fist,
      'fist_pending': valid && observation.fist && !_fist,
      'palm_x': observation?.x,
      'palm_y': observation?.y,
      'pinch_points': observation?.points,
      'ratio': observation?.ratio,
      'reason': !valid
          ? 'Đưa tay rõ vào camera điện thoại.'
          : ready
          ? 'Tay ổn định'
          : 'Giữ tay ổn định một chút',
      'press_threshold': press,
      'release_threshold': release,
      'calibration_stage': stage,
      'calibration_message': message,
    };
  }
}
