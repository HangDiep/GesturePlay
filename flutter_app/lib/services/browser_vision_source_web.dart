import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'package:web/web.dart' as web;
import 'native_hand_source.dart';

@JS('gestureplayVision.command')
external JSPromise<JSAny?> _visionCommand(
  JSString id,
  JSString kind,
  JSString action,
  JSString values,
);

class BrowserVisionSource implements NativeHandSource {
  BrowserVisionSource({this.kind = 'hand'}) : _id = 'vision-${++_serial}' {
    _listener = ((web.Event event) {
      if (_disposed) return;
      final data = (event as web.CustomEvent).detail.dartify();
      if (data is String) {
        _events.add(jsonDecode(data));
      } else {
        _events.add({'type': 'preview', 'bytes': data});
      }
    }).toJS;
    web.window.addEventListener('gestureplay-vision-$_id', _listener);
  }
  static const available = true;
  static int _serial = 0;
  final String kind, _id;
  final _events = StreamController<dynamic>.broadcast();
  late final JSFunction _listener;
  bool _disposed = false;
  @override
  Stream<dynamic> get events => _events.stream;
  @override
  Future<void> command(
    String action, [
    Map<String, dynamic> values = const {},
  ]) async {
    if (_disposed) return;
    await _visionCommand(
      _id.toJS,
      kind.toJS,
      action.toJS,
      jsonEncode(values).toJS,
    ).toDart;
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    web.window.removeEventListener('gestureplay-vision-$_id', _listener);
    try {
      await _visionCommand(_id.toJS, kind.toJS, 'close'.toJS, '{}'.toJS).toDart;
    } catch (_) {}
    await _events.close();
  }
}
