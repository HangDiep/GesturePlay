import 'dart:convert';
import 'dart:js_interop';
import '../../flutter_app/lib/services/native_hand_processor.dart';

@JS('acceptVisionLandmarks')
external set acceptVisionLandmarks(JSFunction callback);
@JS('dartVisionPacket')
external set dartVisionPacket(JSString value);

void main() {
  final processor = NativeHandProcessor();
  final watch = Stopwatch()..start();
  acceptVisionLandmarks = ((JSString raw) {
    final event = Map<String, dynamic>.from(jsonDecode(raw.toDart) as Map);
    final result = processor.accept(event, now: watch.elapsedMilliseconds,
        wallNow: DateTime.now().millisecondsSinceEpoch);
    if (result != null) dartVisionPacket = jsonEncode(result).toJS;
  }).toJS;
}
