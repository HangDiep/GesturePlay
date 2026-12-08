import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/hand_platform.dart';
import '../services/browser_vision_source.dart';
import '../services/native_hand_source.dart';
import '../exploration/model.dart';
import '../survival/view.dart';

class BodyFrame {
  BodyFrame(this.points, this.sequence, this.timestamp);
  final List<(Offset, double)> points;
  final int sequence;
  final int timestamp;
  static BodyFrame? read(dynamic raw) {
    if (raw is! Map || raw['pose'] is! List) return null;
    final pose = raw['pose'] as List;
    if (pose.length != 33) return null;
    final points = <(Offset, double)>[];
    for (final p in pose) {
      if (p is! List ||
          p.length < 3 ||
          p.take(3).any((v) => v is! num || !v.isFinite)) {
        return null;
      }
      points.add((
        Offset((p[0] as num).toDouble(), (p[1] as num).toDouble()),
        (p[2] as num).toDouble(),
      ));
    }
    // Nửa thân trên: chỉ cần 2 vai (11, 12) nằm trong khung hình
    for (final i in [11, 12]) {
      if (points[i].$2 < .40 ||
          points[i].$1.dx < 0 ||
          points[i].$1.dx > 1 ||
          points[i].$1.dy < 0 ||
          points[i].$1.dy > 1) {
        return null;
      }
    }
    return BodyFrame(
      points,
      (raw['seq'] as num?)?.toInt() ?? 0,
      (raw['captured_at_ms'] as num?)?.toInt() ?? 0,
    );
  }

  Offset point(int i) => points[i].$1;
  double confidence(int i) => points[i].$2;
  bool visible(int i, [double minConf = .32]) =>
      confidence(i) >= minConf &&
      point(i).dx >= 0 &&
      point(i).dx <= 1 &&
      point(i).dy >= 0 &&
      point(i).dy <= 1;

  Offset get shoulder => (point(11) + point(12)) / 2;
  double get scale => (point(11) - point(12)).distance;

  bool get hasHips => visible(23, .28) && visible(24, .28);
  Offset get hip => hasHips
      ? (point(23) + point(24)) / 2
      : shoulder + Offset(0, scale * 1.35);

  /// Điểm neo thân người: trung điểm vai và hông, hoặc trung điểm 2 vai nếu ngồi bàn
  Offset get torso => hasHips ? (shoulder + hip) / 2 : shoulder;

  bool get joined =>
      scale > .06 &&
      visible(15, .28) &&
      visible(16, .28) &&
      (point(15) - point(16)).distance < scale * .58 &&
      ((point(15).dy + point(16).dy) / 2 - shoulder.dy).abs() < .22;
}

/// Independent recognition source. Hand and body models never share a camera.
class MotionBridge extends ChangeNotifier {
  MotionBridge({
    required this.android,
    DateTime Function()? now,
    NativeHandSource? browserCamera,
    bool? useBrowserCamera,
  }) : _now = now ?? DateTime.now,
       usesBrowserCamera =
           useBrowserCamera ??
           (browserCamera != null ||
               kIsWeb &&
                   const bool.fromEnvironment(
                     'USE_BROWSER_VISION',
                     defaultValue: true,
                   )) {
    _browser = usesBrowserCamera
        ? browserCamera ?? BrowserVisionSource(kind: 'pose')
        : null;
  }
  final bool android;
  final bool usesBrowserCamera;
  late final NativeHandSource? _browser;
  String accelerator = 'auto';
  Map<String, dynamic> telemetry = {};
  double get frameAgeMs => _received == null
      ? 100000
      : _now().difference(_received!).inMilliseconds.toDouble();
  final DateTime Function() _now;
  static const _methods = MethodChannel('gestureplay/native_pose');
  static const _events = EventChannel('gestureplay/native_pose/events');
  HandSocket? _socket;
  StreamSubscription<dynamic>? _subscription;
  Timer? _watchdog;
  int _generation = 0;
  bool _disposed = false;
  bool _previewEnabled = true;
  BodyFrame? frame;
  DateTime? _received;
  Uint8List? preview;
  double aspect = 3 / 4;
  String status = 'Chưa kết nối nhận diện cơ thể';
  bool get fresh =>
      frame != null &&
      _received != null &&
      _now().difference(_received!).inMilliseconds <= 400;
  bool get hasFreshResult =>
      _received != null && frameAgeMs <= 400 && telemetry['type'] == 'pose';
  void accept(dynamic raw) {
    if (_disposed) return;
    if (raw is String) {
      try {
        raw = jsonDecode(raw);
      } catch (_) {
        return;
      }
    }
    if (raw is Uint8List) {
      preview = raw;
      notifyListeners();
      return;
    }
    if (raw is! Map) return;
    if (raw['type'] != 'preview') telemetry = Map<String, dynamic>.from(raw);
    if (raw['type'] == 'preview') {
      if (raw['bytes'] is Uint8List) preview = raw['bytes'] as Uint8List;
    } else if (raw['type'] == 'pose') {
      final age =
          _now().millisecondsSinceEpoch -
          ((raw['captured_at_ms'] as num?)?.toInt() ?? 0);
      frame = age >= -1000 && age <= 400 ? BodyFrame.read(raw) : null;
      _received = _now();
      final w = raw['width'], h = raw['height'];
      if (w is num && h is num && w > 0 && h > 0) aspect = w / h;
      status = frame == null
          ? 'Camera chỉ cần thấy từ hông trở lên (đầu, 2 vai, tay).'
          : 'Đã nhận diện nửa thân trên · Ngồi/đứng thẳng';
    } else if (raw['message'] is String) {
      status = raw['message'] as String;
      if (raw['phase'] == 'error' || raw['phase'] == 'stopped') frame = null;
    }
    notifyListeners();
  }

  Future<void> start({int cameraIndex = 0}) async {
    await stop();
    if (_disposed) return;
    final generation = ++_generation;
    _previewEnabled = true;
    status = 'Đang mở nhận diện cơ thể…';
    notifyListeners();
    try {
      if (usesBrowserCamera) {
        _subscription = _browser!.events.listen(
          accept,
          onError: (Object _) => accept({
            'phase': 'error',
            'message': 'Nhận diện cơ thể trong trình duyệt bị gián đoạn.',
          }),
        );
        await _browser.command('start', {
          'camera_index': cameraIndex,
          'accelerator': accelerator,
        });
      } else if (android) {
        _subscription = _events.receiveBroadcastStream().listen(
          accept,
          onError: (Object _) => accept({
            'phase': 'error',
            'message': 'Chưa mở được camera cơ thể. Bấm kết nối lại.',
          }),
        );
        await _methods.invokeMethod<void>('start', {
          'camera_index': cameraIndex.clamp(0, 1),
        });
      } else {
        final socket = await HandSocket.connect(
          Uri.parse(
            const String.fromEnvironment(
              'MOTION_SERVICE_URL',
              defaultValue: 'ws://127.0.0.1:8767',
            ),
          ),
        ).timeout(const Duration(seconds: 5));
        if (_disposed || generation != _generation) {
          await socket.close();
          return;
        }
        _socket = socket;
        _subscription = socket.stream.listen(
          accept,
          onDone: () => accept({
            'phase': 'error',
            'message': 'Nhận diện cơ thể đã ngắt. Hãy kết nối lại.',
          }),
          onError: (Object _) => accept({
            'phase': 'error',
            'message': 'Nhận diện cơ thể bị gián đoạn.',
          }),
        );
        socket.add(
          jsonEncode({'action': 'start', 'camera_index': cameraIndex}),
        );
      }
      _watchdog = Timer.periodic(const Duration(milliseconds: 200), (_) {
        if (!fresh && !_disposed) notifyListeners();
      });
    } catch (_) {
      if (!_disposed) {
        accept({
          'phase': 'error',
          'message': android
              ? 'Không mở được nhận diện cơ thể. Cho phép camera rồi kết nối lại.'
              : 'Chưa có dịch vụ vận động. Mở game bằng npm run web.',
        });
      }
    }
  }

  Future<void> setPreview(bool enabled) async {
    if (_previewEnabled == enabled) return;
    _previewEnabled = enabled;
    if (usesBrowserCamera) {
      try {
        await _browser!.command('preview', {'enabled': enabled});
      } catch (_) {}
    } else if (android) {
      try {
        await _methods.invokeMethod<void>('preview', {'enabled': enabled});
      } catch (_) {}
    } else if (_socket?.isOpen == true) {
      _socket!.add(jsonEncode({'action': 'preview', 'enabled': enabled}));
    }
    if (!enabled) preview = null;
  }

  Future<void> stop() async {
    ++_generation;
    _watchdog?.cancel();
    _watchdog = null;
    if (usesBrowserCamera && _subscription != null) {
      try {
        await _browser!.command('stop');
      } catch (_) {}
    } else if (android && _subscription != null) {
      try {
        await _methods.invokeMethod<void>('stop');
      } catch (_) {}
    }
    if (_socket?.isOpen == true) _socket!.add(jsonEncode({'action': 'stop'}));
    await _subscription?.cancel();
    _subscription = null;
    await _socket?.close();
    _socket = null;
    frame = null;
    preview = null;
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(stop());
    if (_browser is BrowserVisionSource) {
      unawaited(_browser.dispose());
    }
    super.dispose();
  }
}

class MotionControl {
  Offset? neutral;
  double scale = .2, shoulderY = .4, hipY = .6;
  double confirmFor = 0, _cooldown = 0;
  double _actionFor = 0;
  double _joinedFor = 0;
  String _action = '';
  bool _actionDone = false;
  bool _armed = false, _stepArmed = true;
  int _sequence = -1;
  int _previousAt = 0;
  Offset? _previousTorso;
  bool pauseOnLost = true;
  double movementSensitivity = 1;
  double _contextHold = 0;
  bool _contextReady = false;
  String _contextKey = '', _contextLabel = '';
  bool get contextGestureActive => _contextKey.isNotEmpty;
  double get contextGestureProgress => (_contextHold / .8).clamp(0, 1);
  String get contextGestureHint => _contextReady
      ? (_contextKey == 'weapon'
            ? 'Hạ tay phải: ĐỔI SÚNG'
            : 'Hạ tay phải: $_contextLabel · Giữ 2s: đổi súng')
      : 'Giơ tay phải: $_contextLabel';
  void _resetContext() {
    _contextHold = 0;
    _contextReady = false;
    _contextKey = _contextLabel = '';
  }

  String _targetKey(ExplorationModel m) => m.nearbyStash != null
      ? 'stash:${m.nearbyStash!.id}'
      : m.nearbyDoor != null
      ? 'door:${m.nearbyDoor!.id}'
      : 'reload';
  String rightHandStatus = 'Đưa tay phải rõ vào camera';
  double _rightMissingFor = 0;
  bool aiming = false;
  bool _leftPinched = false;
  bool get weaponGestureActive => _contextKey == 'weapon';
  String get weaponGestureHint => contextGestureHint;
  bool get calibrated => neutral != null;
  void calibrate(BodyFrame frame) {
    neutral = frame.torso;
    shoulderY = frame.shoulder.dy;
    hipY = frame.hip.dy;
    scale = frame.scale.clamp(.08, .5);
    _sequence = -1;
    _previousTorso = null;
    _previousAt = 0;
    _joinedFor = _actionFor = 0;
    _actionDone = false;
    _action = '';
    resetConfirm();
  }

  void resetConfirm() {
    _resetContext();
    _rightMissingFor = 0;
    _leftPinched = false;
    confirmFor = 0;
    _armed = false;
  }

  bool confirm(MotionBridge source, double dt) {
    if (!source.fresh || !calibrated) {
      resetConfirm();
      return false;
    }
    if (!source.frame!.joined) {
      _armed = true;
      confirmFor = 0;
      return false;
    }
    if (!_armed) return false;
    confirmFor += dt;
    if (confirmFor < .8) return false;
    resetConfirm();
    return true;
  }

  void apply(ExplorationModel model, MotionBridge source, double dt) {
    if (!model.active) return;
    aiming = false;
    if (!source.fresh) {
      rightHandStatus = 'Camera chưa thấy rõ cơ thể';
      if (pauseOnLost) model.pause();
      model.firing = false;
      model.movement = Offset.zero;
      _previousTorso = null;
      _joinedFor = _actionFor = 0;
      resetConfirm();
      return;
    }
    final body = source.frame!;
    Offset? trackedRight;
    final fine = source.telemetry['right_hand_wrist'];
    if (fine is List &&
        fine.length >= 3 &&
        fine.take(3).every((v) => v is num && v.isFinite) &&
        (fine[2] as num) >= .7 &&
        (fine[0] as num) >= 0 &&
        (fine[0] as num) <= 1 &&
        (fine[1] as num) >= 0 &&
        (fine[1] as num) <= 1) {
      trackedRight = Offset(
        (fine[0] as num).toDouble(),
        (fine[1] as num).toDouble(),
      );
    } else if (source.telemetry['hand_landmarks_available'] != true &&
        body.visible(16, .32)) {
      trackedRight = body.point(16);
    }

    if (!calibrated) {
      calibrate(body);
    }
    _cooldown = (_cooldown - dt).clamp(0, 2);
    if (body.joined &&
        !(trackedRight != null &&
            trackedRight.dy < body.point(12).dy - scale * .2)) {
      rightHandStatus = 'Hai cổ tay đang gần nhau · tạm dừng';
      _resetContext();
      _joinedFor += dt;
      model.movement = Offset.zero;
      model.firing = false;
      if (_joinedFor >= .8) {
        model.pause();
        _joinedFor = 0;
        resetConfirm();
      }
      return;
    }
    _joinedFor = 0;
    final offset = (body.torso - neutral!) / scale;
    double dead(double v) =>
        v.abs() < .10 ? 0 : v.sign * ((v.abs() - .10) / .55).clamp(0, 1);

    // 1. CƠ THỂ DI CHUYỂN: Dịch thân sang trái/phải, tiến/lùi theo độ gần/xa (scale)
    final sensitivity = movementSensitivity.clamp(.5, 3.0);
    final horizontal = dead(offset.dx * sensitivity);
    final scaleDelta = (body.scale - scale) / scale;
    double vertical = 0.0;
    if (scaleDelta.abs() >= .06) {
      vertical =
          -scaleDelta.sign *
          ((scaleDelta.abs() - .06) * sensitivity / .22).clamp(0.0, 1.0);
    } else {
      final shoulderDy = (body.shoulder.dy - shoulderY) / scale;
      if (shoulderDy.abs() > .14 && shoulderDy < .36) {
        vertical = (shoulderDy - .14 * shoulderDy.sign).clamp(-.75, .75);
      }
    }
    model.movement = TownView.movement(Offset(horizontal, vertical));
    model.sprinting = false;

    // 2. NGỒI NẤP: Thụt người / hạ vai thấp xuống
    final crouchDelta = (body.shoulder.dy - shoulderY) / scale;
    final targetStance = crouchDelta > .36
        ? PlayerStance.crouching
        : PlayerStance.standing;
    if (model.stance != targetStance && model.stanceFor <= 0) {
      model.setStance(targetStance);
    }

    // 3. TAY PHẢI NGẮM BẮN
    var activelyAiming = false;
    model.firing = false;
    if (trackedRight != null) {
      final rightShoulder = body.point(12);
      final rightWrist = trackedRight;
      final aimDelta = rightWrist - rightShoulder;
      activelyAiming = aimDelta.distance > scale * .18;
      if (activelyAiming) {
        model.aim =
            model.player +
            TownView.movement(aimDelta / aimDelta.distance) * 500;
      }
    }
    final ratio = source.telemetry['left_pinch_ratio'];
    if (ratio is! num || !ratio.isFinite) {
      _leftPinched = false;
    } else if (ratio < .28) {
      _leftPinched = true;
    } else if (ratio > .42) {
      _leftPinched = false;
    }
    aiming = activelyAiming;
    model.firing = activelyAiming && _leftPinched;
    // A shooting pinch has priority over the old left-arm utility gestures.
    if (_leftPinched) {
      _resetContext();
      _actionFor = 0;
      _actionDone = false;
      _action = '';
    }

    // Raise the right wrist above the shoulder: 0.8s utility, 2s weapon.
    if (_leftPinched) {
      rightHandStatus = 'Tay trái đang chụm để bắn · mở tay trái để thao tác';
      _resetContext();
    } else if (trackedRight == null) {
      rightHandStatus = 'Chưa thấy bàn tay phải · đưa cả bàn tay vào khung';
      _rightMissingFor += dt;
      if (_rightMissingFor > .25) _resetContext();
    } else {
      _rightMissingFor = 0;
      final wrist = trackedRight, shoulder = body.point(12);
      final raised = scale > .06 && wrist.dy < shoulder.dy - scale * .2;
      rightHandStatus = raised
          ? 'Đã thấy tay phải giơ lên'
          : 'Đã thấy tay phải · giơ cổ tay cao hơn vai';
      final lowered = wrist.dy > shoulder.dy + scale * .15;
      final target = _targetKey(model);
      if (contextGestureActive &&
          _contextKey != 'weapon' &&
          target != _contextKey) {
        _resetContext();
      }
      if (raised) {
        if (!contextGestureActive) {
          _contextKey = target;
          _contextLabel =
              model.interactionLabel?.replaceFirst('E · ', '') ?? 'NẠP ĐẠN';
        }
        _contextHold += dt.clamp(0, .1);
        if (_contextHold + 1e-9 >= .8) _contextReady = true;
        if (_contextHold + 1e-9 >= 2) {
          _contextKey = 'weapon';
          _contextLabel = 'ĐỔI SÚNG';
        }
      } else if (contextGestureActive) {
        if (_contextReady && lowered) {
          if (_contextKey == 'weapon') {
            model.cycleWeapon();
          } else if (_contextKey == 'reload') {
            if (model.ammo >= model.gun.magazine) {
              model.notice('Đã nhận cử chỉ: băng đạn đã đầy.');
            } else if (model.reserve <= 0) {
              model.notice('Đã nhận cử chỉ: hết đạn dự trữ, hãy tìm tiếp tế.');
            } else {
              model.reload();
            }
          } else {
            model.interact();
          }
          _resetContext();
          // Lowering is a confirmation frame, never a shooting frame.
          aiming = false;
          model.firing = false;
        } else if (!_contextReady || lowered) {
          _resetContext();
        }
      }
    }
    if (contextGestureActive) {
      rightHandStatus = contextGestureHint;
      model.movement = Offset.zero;
      aiming = false;
      model.firing = false;
    }
    // Left raised arm still heals; it no longer reloads or interacts.
    if (!_leftPinched && !contextGestureActive && body.visible(15, .4)) {
      final action = body.point(15).dy < body.shoulder.dy - scale * .45
          ? 'heal'
          : '';
      if (action != _action) {
        _actionFor = 0;
        _actionDone = false;
        _action = action;
      }
      if (action.isNotEmpty && !_actionDone) {
        _actionFor += dt;
        if (_actionFor >= .6) {
          _actionDone = true;
          model.useMedkit();
        }
      }
    } else {
      _actionFor = 0;
      _actionDone = false;
      _action = '';
    }

    // 6. NÉ ĐÒN BẰNG CƠ THỂ
    if (body.sequence != _sequence) {
      if (_previousTorso != null &&
          _stepArmed &&
          _cooldown <= 0 &&
          body.timestamp > _previousAt &&
          body.timestamp - _previousAt <= 400 &&
          (body.torso.dx - _previousTorso!.dx).abs() /
                  ((body.timestamp - _previousAt) / 1000) >
              scale * 1.3) {
        model.movement = TownView.movement(
          Offset((body.torso.dx - _previousTorso!.dx).sign, 0),
        );
        if (model.roll()) {
          _cooldown = 1;
          _stepArmed = false;
        }
      }
      if (offset.dx.abs() < .15) _stepArmed = true;
      _sequence = body.sequence;
      _previousTorso = body.torso;
      _previousAt = body.timestamp;
    }
  }
}

class BodyOverlay extends CustomPainter {
  BodyOverlay(this.body, this.aspect);
  final BodyFrame body;
  final double aspect;
  @override
  void paint(Canvas canvas, Size size) {
    final height = size.height < size.width / aspect
        ? size.height
        : size.width / aspect;
    final width = height * aspect;
    final origin = Offset((size.width - width) / 2, (size.height - height) / 2);
    Offset at(int i) =>
        origin + Offset(body.point(i).dx * width, body.point(i).dy * height);
    final paint = Paint()
      ..color = const Color(0xff72c7bc)
      ..strokeWidth = 2;
    for (final pair in const [
      (11, 12),
      (11, 13),
      (13, 15),
      (12, 14),
      (14, 16),
      (11, 23),
      (12, 24),
      (23, 24),
      (23, 25),
      (25, 27),
      (24, 26),
      (26, 28),
    ]) {
      if (body.visible(pair.$1, .28) && body.visible(pair.$2, .28)) {
        canvas.drawLine(at(pair.$1), at(pair.$2), paint);
      }
    }
    if (body.visible(0, .28)) {
      canvas.drawCircle(at(0), 5, paint);
    }
    canvas.drawCircle(
      origin + Offset(body.torso.dx * width, body.torso.dy * height),
      6,
      paint,
    );
  }

  @override
  bool shouldRepaint(BodyOverlay old) =>
      old.body != body || old.aspect != aspect;
}
