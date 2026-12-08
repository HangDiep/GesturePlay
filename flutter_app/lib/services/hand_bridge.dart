import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'hand_platform.dart';
import 'native_hand_processor.dart';
import 'native_hand_source.dart';
import 'browser_vision_source.dart';
import 'vision_metrics.dart';

class HandPacket {
  HandPacket(this.data);
  final Map<String, dynamic> data;
  bool flag(String key) => data[key] == true;
  double? number(String key) => data[key] is num && (data[key] as num).isFinite
      ? (data[key] as num).toDouble()
      : null;
  String text(String key, [String fallback = '']) =>
      data[key] is String ? data[key] as String : fallback;
  int get sequence => (data['seq'] as num?)?.toInt() ?? 0;
  int get jumpId => (data['jump_id'] as num?)?.toInt() ?? 0;
  String get epoch => text('epoch');
  HandPacket? hand(String side) {
    final hands = data['hands'];
    final value = hands is Map ? hands[side] : null;
    return value is Map<String, dynamic> ? HandPacket(value) : null;
  }

  Offset? get palm {
    final x = number('palm_x'), y = number('palm_y');
    return x != null && y != null && x >= 0 && x <= 1 && y >= 0 && y <= 1
        ? Offset(x, y)
        : null;
  }

  bool get open =>
      flag('released') &&
      !flag('pinched') &&
      !flag('fist') &&
      !flag('fist_pending');
  List<Offset> get points {
    final value = data['pinch_points'];
    if (value is! List || value.length != 2) return [];
    final result = <Offset>[];
    for (final point in value) {
      if (point is! List ||
          point.length != 2 ||
          point.any((v) => v is! num || !v.isFinite)) {
        return [];
      }
      result.add(
        Offset((point[0] as num).toDouble(), (point[1] as num).toDouble()),
      );
    }
    return result;
  }
}

/// Only small local hand packets enter Dart; no Python game code is executed.
class HandBridge extends ChangeNotifier {
  HandBridge({
    this.autoLaunch = true,
    Uri? uri,
    int Function()? clock,
    NativeHandSource? phoneCamera,
    NativeHandSource? browserCamera,
    bool? useBrowserCamera,
    bool? usePhoneCamera,
  }) : usesBrowserCamera =
           useBrowserCamera ??
           (browserCamera != null ||
               kIsWeb &&
                   uri == null &&
                   phoneCamera == null &&
                   const bool.fromEnvironment(
                     'USE_BROWSER_VISION',
                     defaultValue: true,
                   )),
       usesPhoneCamera =
           usePhoneCamera ??
           (phoneCamera != null ||
               !kIsWeb &&
                   defaultTargetPlatform == TargetPlatform.android &&
                   uri == null &&
                   const String.fromEnvironment('HAND_SERVICE_URL').isEmpty),
       uri =
           uri ??
           Uri.parse(
             const String.fromEnvironment('HAND_SERVICE_URL').isNotEmpty
                 ? const String.fromEnvironment('HAND_SERVICE_URL')
                 : !kIsWeb && defaultTargetPlatform == TargetPlatform.android
                 ? 'ws://10.0.2.2:8765'
                 : 'ws://127.0.0.1:8765',
           ) {
    _watch.start();
    _clock = clock ?? () => _watch.elapsedMilliseconds;
    _phone = usesBrowserCamera
        ? browserCamera ?? BrowserVisionSource()
        : usesPhoneCamera
        ? phoneCamera ?? AndroidHandSource()
        : null;
  }
  final bool autoLaunch;
  final bool usesPhoneCamera;
  final bool usesBrowserCamera;
  bool get usesLocalCamera => usesPhoneCamera || usesBrowserCamera;
  late final NativeHandSource? _phone;
  final _phoneProcessor = NativeHandProcessor();
  double get previewAspectRatio {
    final width = latest?.number('preview_width');
    final height = latest?.number('preview_height');
    return width != null && height != null && width > 0 && height > 0
        ? (width / height).clamp(.2, 5)
        : 4 / 3;
  }

  String get cameraLabel => usesPhoneCamera ? 'camera điện thoại' : 'webcam';
  String get previewPlaceholder {
    if (error != null || latest?.text('camera_phase') == 'error') {
      return 'Không mở được $cameraLabel';
    }
    if (connecting || latest?.text('camera_phase') == 'starting') {
      return 'Đang chờ hình $cameraLabel…';
    }
    return 'Chưa có hình $cameraLabel';
  }

  /// Contains status and device information only, never frames or credentials.
  String get cameraDiagnostics => [
    'GesturePlay 1.2.0+12',
    'Nguồn: ${usesBrowserCamera
        ? 'Trình duyệt trực tiếp'
        : usesPhoneCamera
        ? 'Android trực tiếp'
        : 'Python / WebSocket'}',
    'Camera: ${latest?.text('camera_phase') ?? 'stopped'}',
    'Nhận diện: ${latest?.text('tracker_phase') ?? 'stopped'}',
    'Mã lỗi: ${latest?.text('error_code', '—') ?? '—'}',
    if (usesPhoneCamera) ...[
      'Thiết bị: ${latest?.text('device', '—') ?? '—'}',
      'Android SDK: ${latest?.number('android_sdk')?.toInt() ?? '—'}',
      'Bộ camera: ${latest?.text('native_revision', '—') ?? '—'}',
    ],
    'Camera chọn: ${usesPhoneCamera ? (cameraIndex == 0 ? 'trước' : 'sau') : 'số $cameraIndex'}',
    'Có hình: ${preview.value != null ? 'có' : 'chưa'}',
    'Nhận diện FPS: ${latest?.number('result_fps')?.toStringAsFixed(1) ?? '—'}',
    'Xử lý ảnh: ${latest?.number('processing_ms')?.toStringAsFixed(0) ?? '—'} ms',
    'Chờ gói mới: ${receivedAgeMs.toStringAsFixed(0)} ms',
    'Bộ xử lý: ${latest?.text('accelerator', 'đang chờ') ?? 'đang chờ'}',
    if (latest?.text('acceleration_note').isNotEmpty == true)
      'Tăng tốc: ${latest!.text('acceleration_note')}',
    'Trạng thái: $statusMessage',
    VisionMetrics(latest?.data).report(),
  ].join('\n');
  final Uri uri;
  final _watch = Stopwatch();
  late final int Function() _clock;
  final preview = ValueNotifier<Uint8List?>(null);
  bool get previewEnabled => _previewWanted;
  HandPacket? latest;
  HandSocket? _socket;
  final _host = HandHost();
  StreamSubscription<dynamic>? _subscription;
  bool connected = false,
      connecting = false,
      _disposed = false,
      _wanted = false,
      _previewWanted = false;
  String? error;
  int _receivedAt = -100000, _seenJump = 0, _generation = 0;
  double _transportAge = 0;
  String _seenEpoch = '';
  int cameraIndex = 0;
  String backend = 'dshow';
  String accelerator = 'auto';
  double get ageMs =>
      (_clock() - _receivedAt) +
      _transportAge +
      (latest?.number('age_ms') ?? 100000);
  double get receivedAgeMs =>
      (_clock() - _receivedAt).clamp(0, 100000).toDouble() + _transportAge;
  bool get _signalFresh {
    if (!usesLocalCamera) return ageMs <= 250;
    // Android has already checked image age when processing each new result.
    // Give that accepted result a separate 250ms inter-packet window. Adding
    // inference time again cuts a 7 FPS / 115ms stream between every result.
    return (latest?.number('age_ms') ?? 100000) <= 250 && receivedAgeMs <= 250;
  }

  bool get valid => connected && latest?.flag('valid') == true && _signalFresh;
  bool get hasFreshResult =>
      connected && _signalFresh && latest?.text('tracker_phase') == 'running';
  bool get ready => valid && latest?.flag('ready') == true;
  bool get released => valid && latest?.flag('released') == true;
  bool get pinched => valid && latest?.flag('pinched') == true;
  HandPacket? get left => latest?.hand('left');
  HandPacket? get right => latest?.hand('right');
  bool handReady(String side) {
    final h = latest?.hand(side);
    return connected &&
        _signalFresh &&
        h != null &&
        h.flag('valid') &&
        h.flag('ready') &&
        h.palm != null;
  }

  bool get twoHandsReady => handReady('left') && handReady('right');
  bool get twoHandsOpen => twoHandsReady && left!.open && right!.open;
  String get statusMessage {
    if (error != null) return error!;
    if (!connected) {
      return connecting ? 'Đang kết nối nhận diện…' : 'Chưa kết nối nhận diện.';
    }
    final packet = latest;
    if (packet == null) return 'Đang chờ dữ liệu bàn tay…';
    final camera = packet.text('camera_phase'),
        tracker = packet.text('tracker_phase');
    if (camera == 'error') {
      return packet.text('camera_message', 'Không mở được $cameraLabel.');
    }
    if (tracker == 'error') {
      return packet.text(
        'tracker_message',
        'Bộ nhận diện gặp lỗi. Hãy thử lại.',
      );
    }
    if (camera == 'starting') return 'Đang mở $cameraLabel…';
    if (tracker == 'starting') {
      return 'Đang nạp nhận diện tay. Giữ $cameraLabel mở và chờ một chút…';
    }
    if (usesPhoneCamera &&
        camera == 'running' &&
        tracker == 'running' &&
        !_signalFresh) {
      final imageAge = packet.number('age_ms') ?? 100000;
      return imageAge > 250
          ? 'Ảnh nhận diện về quá trễ (${imageAge.toStringAsFixed(0)} ms). Mở Kết nối tay để kiểm tra tốc độ.'
          : 'Đang chờ kết quả nhận diện mới (${receivedAgeMs.toStringAsFixed(0)} ms).';
    }
    if (!valid) {
      if (packet.flag('valid') && ageMs > 250) {
        return 'Tín hiệu tay bị trễ. Giữ tay rõ trong khung hình.';
      }
      return packet.text('reason', 'Đưa một bàn tay rõ vào $cameraLabel.');
    }
    if (packet.flag('fist_pending')) return 'Giữ nắm tay ổn định để khóa cửa.';
    if (packet.flag('fist')) return 'Đã nhận nắm tay. Mở tay để thao tác tiếp.';
    if (!ready) return 'Đã thấy tay. Giữ ổn định một chút…';
    return pinched
        ? 'Đang chụm · thả để chọn, di chuyển bàn tay để kéo.'
        : 'Tay sẵn sàng · di chuyển ngón trỏ, chụm rồi thả để chọn.';
  }

  void acceptPacket(Map<String, dynamic> json) {
    if (json['type'] == 'error') {
      error = json['message'] as String?;
      _notify();
      return;
    }
    if (json['type'] != 'hand' ||
        json['protocol'] != 1 ||
        json['epoch'] is! String ||
        json['seq'] is! int ||
        json['jump_id'] is! int) {
      return;
    }
    final packet = HandPacket(json);
    if (latest?.epoch == packet.epoch && packet.sequence <= latest!.sequence) {
      return;
    }
    latest = packet;
    _receivedAt = _clock();
    final sentAt = packet.number('sent_at_ms');
    _transportAge = sentAt == null
        ? 0
        : (DateTime.now().millisecondsSinceEpoch - sentAt)
              .clamp(0, 100000)
              .toDouble();
    connected = true;
    error = null;
    _notify();
  }

  bool consumeJump() {
    final packet = latest;
    if (packet == null) return false;
    if (_seenEpoch != packet.epoch) {
      discardJumps();
      return false;
    }
    final eventAge =
        (packet.number('jump_age_ms') ?? 0) +
        _transportAge +
        _clock() -
        _receivedAt;
    final pressed = valid && packet.jumpId > _seenJump && eventAge <= 250;
    _seenJump = packet.jumpId;
    return pressed;
  }

  void discardJumps() {
    _seenEpoch = latest?.epoch ?? '';
    _seenJump = latest?.jumpId ?? 0;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> start() async {
    _wanted = true;
    await connect();
    if (usesLocalCamera) {
      if (_wanted && connected && !_disposed) {
        if (usesPhoneCamera) cameraIndex = cameraIndex.clamp(0, 1);
        backend = 'auto';
        try {
          await _phone!.command('start', {
            'camera_index': cameraIndex,
            'accelerator': accelerator,
          });
          if (_wanted && !_disposed) setPreview(_previewWanted);
        } on Object catch (e) {
          _phoneFailure(e);
        }
      }
      return;
    }
    if (_wanted && connected) {
      send('start', {'camera_index': cameraIndex, 'backend': backend});
      setPreview(_previewWanted);
    }
  }

  Future<void> connect() async {
    if (connected || connecting || _disposed) return;
    if (usesLocalCamera) {
      await _connectPhone();
      return;
    }
    connecting = true;
    error = null;
    _notify();
    final generation = ++_generation;
    var launched = false;
    try {
      for (
        var attempt = 0;
        attempt < 40 && !_disposed && generation == _generation;
        attempt++
      ) {
        try {
          final pending = HandSocket.connect(uri);
          final socket = await pending.timeout(
            const Duration(seconds: 2),
            onTimeout: () {
              // A timeout doesn't cancel the underlying handshake. Close a
              // late connection so it cannot keep Python's single owner slot.
              unawaited(
                pending.then<void>(
                  (lateSocket) => unawaited(lateSocket.close()),
                  onError: (Object _) {},
                ),
              );
              throw TimeoutException('Hand service handshake timed out');
            },
          );
          if (_disposed || generation != _generation) {
            await socket.close();
            return;
          }
          _socket = socket;
          connected = true;
          _subscription = socket.stream.listen(
            (message) {
              if (_disposed || generation != _generation) return;
              if (message is String) {
                try {
                  final json = jsonDecode(message);
                  if (json is Map<String, dynamic>) acceptPacket(json);
                } on FormatException {
                  error = 'Dữ liệu nhận diện chưa hợp lệ.';
                  _notify();
                }
              } else if (message is List<int>) {
                final old = preview.value;
                if (old != null) unawaited(MemoryImage(old).evict());
                preview.value = Uint8List.fromList(message);
              }
            },
            onDone: () => _disconnected(generation),
            onError: (_) => _disconnected(generation),
          );
          return;
        } on Object catch (connectionError) {
          if (kDebugMode && attempt == 0) {
            debugPrint('Hand service connection: $connectionError');
          }
          if (autoLaunch &&
              _host.canLaunch &&
              !launched &&
              !_host.ownsProcess) {
            launched = true;
            await _host.launch(uri.port);
          }
          if (!autoLaunch || !_host.canLaunch || attempt == 39) rethrow;
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
      }
    } on Object {
      error =
          'Chưa kết nối được phần nhận diện. Kiểm tra Python hoặc bấm Thử lại.';
    } finally {
      connecting = false;
      _notify();
    }
  }

  Future<void> _connectPhone() async {
    connecting = true;
    error = null;
    _notify();
    final generation = ++_generation;
    try {
      await _subscription?.cancel();
      _subscription = _phone!.events.listen(
        (event) {
          if (_disposed || generation != _generation || event is! Map) return;
          if (event['type'] == 'preview') {
            final bytes = event['bytes'];
            if (_previewWanted && bytes is Uint8List) {
              final old = preview.value;
              if (old != null) unawaited(MemoryImage(old).evict());
              preview.value = bytes;
            }
            return;
          }
          final packet = _phoneProcessor.accept(
            Map<String, dynamic>.from(event),
            now: _clock(),
            wallNow: DateTime.now().millisecondsSinceEpoch,
          );
          if (packet != null) {
            acceptPacket({
              ...packet,
              if (usesBrowserCamera) 'source': 'browser',
            });
            if (packet['camera_phase'] != 'running') _clearPreview();
          }
        },
        onError: (Object e) {
          if (!_disposed && generation == _generation) {
            connected = false;
            latest = null;
            _phoneFailure(e);
          }
        },
        onDone: () {
          if (!_disposed && generation == _generation) {
            _disconnected(generation);
          }
        },
      );
      await _phone.command('connect');
      if (!_disposed && generation == _generation) connected = true;
    } on Object catch (e) {
      if (!_disposed && generation == _generation) _phoneFailure(e);
    } finally {
      if (!_disposed && generation == _generation) {
        connecting = false;
        _notify();
      }
    }
  }

  void _phoneFailure(Object exception) {
    if (_disposed || !_wanted) return;
    // Preserve structured native error state so the user can copy its code.
    if (latest?.text('camera_phase') != 'error') latest = null;
    _phoneProcessor.resetSignal();
    // PlatformException.message contains the camera permission/model guidance.
    error = exception is PlatformException
        ? exception.message ?? 'Chưa mở được camera điện thoại.'
        : usesBrowserCamera &&
              latest?.text('tracker_message').isNotEmpty == true
        ? latest!.text('tracker_message')
        : 'Chưa mở được $cameraLabel. Hãy thử kết nối lại.';
    _notify();
  }

  void _disconnected(int generation) {
    if (_disposed || generation != _generation) return;
    connected = false;
    _socket = null;
    error = 'Mất kết nối nhận diện. Ván chơi sẽ tạm dừng.';
    _notify();
  }

  void send(String action, [Map<String, dynamic> values = const {}]) {
    if (usesLocalCamera) {
      if (action == 'calibrate_reset') {
        _phoneProcessor.resetCalibration();
      } else if (action == 'calibrate_open' || action == 'calibrate_closed') {
        _phoneProcessor.calibrate(
          action == 'calibrate_open',
          _clock(),
          target: values['target'] as String? ?? 'primary',
        );
      } else {
        unawaited(
          _phone!.command(action, values).catchError((Object e) {
            _phoneFailure(e);
          }),
        );
      }
      return;
    }
    if (_socket?.isOpen == true) {
      _socket!.add(
        jsonEncode({'type': 'command', 'action': action, ...values}),
      );
    }
  }

  void setPreview(bool enabled) {
    _previewWanted = enabled;
    send('preview', {'enabled': enabled});
    if (!enabled) _clearPreview();
  }

  void stop() {
    _wanted = false;
    if (usesLocalCamera) {
      latest = null;
      _phoneProcessor.resetSignal();
    }
    send('stop');
    setPreview(false);
    discardJumps();
  }

  /// Acknowledge release before another recognizer acquires this camera.
  Future<bool> releaseCamera() async {
    final wasConnected = connected;
    stop();
    if (usesLocalCamera) {
      try {
        await _phone!.command('stop');
        return true;
      } catch (_) {
        return false;
      }
    }
    if (!wasConnected) return true;
    for (var i = 0; i < 80; i++) {
      if (!connected || latest?.flag('idle') == true) return true;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return false;
  }

  Future<void> retry() async {
    if (usesLocalCamera) {
      _wanted = true;
      _phoneProcessor.resetSignal();
      if (!connected) await connect();
      if (connected) {
        try {
          await _phone!.command('restart', {
            'camera_index': usesPhoneCamera
                ? cameraIndex.clamp(0, 1)
                : cameraIndex,
            'accelerator': accelerator,
          });
          if (_wanted && !_disposed) setPreview(_previewWanted);
        } on Object catch (e) {
          _phoneFailure(e);
        }
      }
      return;
    }
    if (connected) {
      send('restart');
    } else {
      await start();
    }
  }

  Future<void> configure(int index, String cameraBackend) async {
    if (_disposed ||
        index < 0 ||
        index > 20 ||
        !['dshow', 'msmf', 'auto'].contains(cameraBackend)) {
      return;
    }
    if (usesLocalCamera) {
      if (usesPhoneCamera && index > 1) return;
      try {
        await _phone!.command('stop');
        _phoneProcessor.resetCalibration();
        latest = null;
        cameraIndex = index;
        backend = 'auto';
        await start();
      } on Object catch (e) {
        _phoneFailure(e);
      }
      return;
    }
    if (connected) {
      send('stop');
      var idle = false;
      for (var i = 0; i < 150 && !_disposed; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (latest?.flag('idle') == true) {
          idle = true;
          break;
        }
      }
      if (!idle) {
        error = 'Camera cũ chưa đóng. Hãy chờ rồi thử lại.';
        _notify();
        return;
      }
    }
    cameraIndex = index;
    backend = cameraBackend;
    await start();
  }

  void calibrateOpen({bool both = false}) =>
      send('calibrate_open', both ? {'target': 'both'} : const {});
  void calibrateClosed({bool both = false}) =>
      send('calibrate_closed', both ? {'target': 'both'} : const {});
  void resetCalibration() => send('calibrate_reset');
  void _clearPreview() {
    final old = preview.value;
    if (old != null) unawaited(MemoryImage(old).evict());
    preview.value = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    if (_host.ownsProcess) {
      send('shutdown');
    } else {
      send('stop');
    }
    unawaited(_subscription?.cancel());
    unawaited(_socket?.close());
    _clearPreview();
    if (_phone is BrowserVisionSource) {
      unawaited(_phone.dispose());
    }
    preview.dispose();
    // On OS window close the socket disappears; Python also exits after its idle timeout.
    super.dispose();
  }
}
