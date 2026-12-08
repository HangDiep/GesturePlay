import 'native_hand_source.dart';

class BrowserVisionSource implements NativeHandSource {
  BrowserVisionSource({this.kind = 'hand'});
  final String kind;
  static const available = false;
  @override
  Stream<dynamic> get events => const Stream.empty();
  @override
  Future<void> command(
    String action, [
    Map<String, dynamic> values = const {},
  ]) async {
    throw UnsupportedError('Nhận diện trình duyệt chỉ dùng trên web.');
  }

  Future<void> dispose() async {}
}
