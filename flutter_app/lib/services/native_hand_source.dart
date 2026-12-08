import 'package:flutter/services.dart';

abstract interface class NativeHandSource {
  Stream<dynamic> get events;
  Future<void> command(String action, [Map<String, dynamic> values = const {}]);
}

class AndroidHandSource implements NativeHandSource {
  static const _methods = MethodChannel('gestureplay/native_hands');
  static const _events = EventChannel('gestureplay/native_hands/events');
  late final Stream<dynamic> _stream = _events.receiveBroadcastStream();
  @override
  Stream<dynamic> get events => _stream;
  @override
  Future<void> command(
    String action, [
    Map<String, dynamic> values = const {},
  ]) async {
    await _methods.invokeMethod<void>(action, values);
  }
}
