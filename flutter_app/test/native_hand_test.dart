import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestureplay/services/hand_bridge.dart';
import 'package:gestureplay/services/native_hand_processor.dart';
import 'package:gestureplay/services/native_hand_source.dart';
import 'package:gestureplay/survival/hand_input.dart';
import 'package:gestureplay/dead_signal/settings.dart';
import 'package:gestureplay/survival/app.dart';
import 'package:gestureplay/survival/art.dart';
import 'package:gestureplay/survival/painter.dart';
import 'package:gestureplay/exploration/model.dart';
import 'package:gestureplay/exploration/world.dart';

Map<String, dynamic> observation(
  String side, {
  double? x,
  double ratio = 1,
  bool fist = false,
}) {
  final cx = x ?? (side == 'left' ? .25 : .75), cy = .5;
  final marks = List.generate(21, (_) => [cx, cy]);
  marks[0] = [cx, cy + .15];
  marks[5] = [cx - .06, cy];
  marks[9] = [cx, cy - .02];
  marks[13] = [cx + .04, cy];
  marks[17] = [cx + .08, cy];
  for (final tip in [8, 12, 16, 20]) {
    marks[tip - 2] = [cx, cy - .07];
    marks[tip] = [cx, cy + (fist ? .08 : -.22)];
  }
  marks[4] = [cx + .14 * ratio, marks[8][1]];
  return {
    'side': side == 'left' ? 'right' : 'left',
    'score': .99,
    'landmarks': marks,
  };
}

Map<String, dynamic> frame(
  int time, {
  List<Map<String, dynamic>>? hands,
  int? wall,
  String epoch = 'camera-1',
}) => {
  'type': 'landmarks',
  'epoch': epoch,
  'timestamp_ms': time,
  'captured_at_ms': wall ?? 1000000 + time,
  'camera_phase': 'running',
  'tracker_phase': 'running',
  'width': 640,
  'height': 480,
  'hands': hands ?? [observation('left'), observation('right')],
};

class FakePhone implements NativeHandSource {
  final controller = StreamController<dynamic>.broadcast(sync: true);
  final commands = <String>[];
  Map<String, dynamic> lastStart = {};
  bool denyPermission = false;
  @override
  Stream<dynamic> get events => controller.stream;
  @override
  Future<void> command(
    String action, [
    Map<String, dynamic> values = const {},
  ]) async {
    commands.add(action);
    if (action == 'start' || action == 'restart') {
      lastStart = values;
      if (denyPermission) {
        throw PlatformException(
          code: 'camera_permission',
          message: 'Cần cho phép Camera để điều khiển bằng bàn tay.',
        );
      }
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = File('C:/Windows/Fonts/segoeui.ttf');
    if (font.existsSync()) {
      await (FontLoader('Segoe UI')..addFont(
            Future.value(ByteData.sublistView(font.readAsBytesSync())),
          ))
          .load();
    }
  });

  testWidgets(
    'phone gameplay hides only preview and restores it on hand loss',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final art = (await tester.runAsync(TownArt.load))!;
      final phone = FakePhone();
      var sequence = 0;
      final bridge = HandBridge(phoneCamera: phone, clock: () => 0);
      final settings = SignalSettings()
        ..controlMode = 'twoHands'
        ..inGameCamera = false;
      void sample({bool present = true, double leftX = .25}) {
        Map<String, dynamic> hand(double x) => {
          'valid': present,
          'ready': present,
          'released': true,
          'palm_x': x,
          'palm_y': .5,
        };
        bridge.acceptPacket({
          'type': 'hand',
          'protocol': 1,
          'epoch': 'phone-game',
          'seq': ++sequence,
          'jump_id': 0,
          'age_ms': 0,
          'valid': present,
          'ready': present,
          'released': true,
          'hands': {'left': hand(leftX), 'right': hand(.75)},
        });
      }

      await tester.pumpWidget(
        MaterialApp(
          home: SurvivalApp(
            bridge: bridge,
            settings: settings,
            art: art,
            audioEnabled: false,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 80));
      sample();
      await tester.pump(const Duration(milliseconds: 80));
      expect(bridge.previewEnabled, true);
      expect(
        find.byKey(const ValueKey('hand-preview-performance')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('hand-preview-diagnostics')),
        findsOneWidget,
      );
      final start = find.byKey(const ValueKey('town-start'));
      await tester.ensureVisible(start);
      await tester.tap(start);
      await tester.pump(const Duration(milliseconds: 80));
      final game = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((w) => w.painter)
          .whereType<TownPainter>()
          .first
          .model;
      expect(game.active, true);
      expect(bridge.previewEnabled, false);
      expect(phone.commands, isNot(contains('stop')));
      sample(leftX: .42);
      await tester.pump(const Duration(milliseconds: 80));
      expect(game.movement.distance, greaterThan(0));
      final elapsed = game.elapsed;
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(game.elapsed - elapsed, closeTo(.32, .04));
      sample(present: false);
      await tester.pump(const Duration(milliseconds: 80));
      expect(game.active, false);
      expect(bridge.previewEnabled, true);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      bridge.dispose();
      await phone.controller.close();
      art.dispose();
    },
  );

  testWidgets(
    'phone inGameCamera setting keeps camera preview enabled during active gameplay',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final art = (await tester.runAsync(TownArt.load))!;
      final phone = FakePhone();
      var sequence = 0;
      final bridge = HandBridge(phoneCamera: phone, clock: () => 0);
      final settings = SignalSettings()
        ..controlMode = 'twoHands'
        ..inGameCamera = true;
      void sample({bool present = true, double leftX = .25}) {
        Map<String, dynamic> hand(double x) => {
          'valid': present,
          'ready': present,
          'released': true,
          'palm_x': x,
          'palm_y': .5,
        };
        bridge.acceptPacket({
          'type': 'hand',
          'protocol': 1,
          'epoch': 'phone-game-preview',
          'seq': ++sequence,
          'jump_id': 0,
          'age_ms': 0,
          'valid': present,
          'ready': present,
          'released': true,
          'hands': {'left': hand(leftX), 'right': hand(.75)},
        });
      }

      await tester.pumpWidget(
        MaterialApp(
          home: SurvivalApp(
            bridge: bridge,
            settings: settings,
            art: art,
            audioEnabled: false,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 80));
      sample();
      await tester.pump(const Duration(milliseconds: 80));
      expect(bridge.previewEnabled, true);

      final start = find.byKey(const ValueKey('town-start'));
      await tester.ensureVisible(start);
      await tester.tap(start);
      await tester.pump(const Duration(milliseconds: 80));

      final game = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((w) => w.painter)
          .whereType<TownPainter>()
          .first
          .model;
      expect(game.active, true);
      expect(bridge.previewEnabled, true);

      await tester.pumpWidget(const SizedBox.shrink());
      bridge.dispose();
      await phone.controller.close();
      art.dispose();
    },
  );

  testWidgets(
    'practice keeps stationary native hands at 7 FPS and stops a stalled stream',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(844, 390));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final art = (await tester.runAsync(TownArt.load))!;
      final phone = FakePhone();
      var now = 0;
      final bridge = HandBridge(phoneCamera: phone, clock: () => now);
      await bridge.start();
      void deliver(int at) {
        now = at;
        phone.controller.add(
          frame(at, wall: DateTime.now().millisecondsSinceEpoch - 115)..addAll({
            'processing_ms': 115,
            'result_fps': 7,
            'accelerator': 'gpu',
          }),
        );
      }

      try {
        for (var at = 0; at <= 1001; at += 143) {
          deliver(at);
        }
        await tester.pumpWidget(
          SurvivalApp(
            bridge: bridge,
            settings: SignalSettings()..controlMode = 'twoHands',
            art: art,
            practice: true,
            audioEnabled: false,
          ),
        );
        await tester.pump();
        final start = find.byKey(const ValueKey('town-start'));
        await tester.ensureVisible(start);
        await tester.tap(start);
        await tester.pump();
        final game = tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .map((w) => w.painter)
            .whereType<TownPainter>()
            .first
            .model;
        var nextPacket = 1144;
        for (var tick = 1035; tick < 7001; tick += 34) {
          while (nextPacket <= tick) {
            deliver(nextPacket);
            nextPacket += 143;
          }
          now = tick;
          await tester.pump(const Duration(milliseconds: 34));
          expect(
            game.active,
            true,
            reason: 'Practice paused at $tick despite steady 7 FPS input',
          );
        }
        now = nextPacket - 143 + 251;
        await tester.pump(const Duration(milliseconds: 251));
        expect(game.active, false);
        expect(game.firing, false);
        expect(game.movement, Offset.zero);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        bridge.dispose();
        await phone.controller.close();
        art.dispose();
      }
    },
  );

  test(
    'native landmarks preserve physical roles and stable-open readiness',
    () {
      final processor = NativeHandProcessor();
      Map<String, dynamic>? packet;
      for (var time = 0; time <= 600; time += 100) {
        packet = processor.accept(
          frame(time),
          now: time,
          wallNow: 1000000 + time,
        );
        expect(packet!['hands']['left']['ready'], time >= 600);
      }
      expect(packet!['protocol'], 1);
      expect(packet['hands']['left']['palm_x'], lessThan(.5));
      expect(packet['hands']['right']['palm_x'], greaterThan(.5));
      expect(packet['hands']['right']['released'], true);
    },
  );

  test('left pinch and right fist remain independent with fist hysteresis', () {
    final processor = NativeHandProcessor();
    for (var t = 0; t <= 600; t += 100) {
      processor.accept(frame(t), now: t, wallNow: 1000000 + t);
    }
    Map<String, dynamic> sample(int t, {bool fist = true}) => processor.accept(
      frame(
        t,
        hands: [
          observation('left', ratio: .1),
          observation('right', fist: fist),
        ],
      ),
      now: t,
      wallNow: 1000000 + t,
    )!;
    final beginning = sample(650);
    expect(beginning['hands']['left']['pinched'], true);
    expect(beginning['hands']['right']['fist_pending'], true);
    expect(beginning['hands']['right']['fist'], false);
    expect(sample(800)['hands']['right']['fist'], true);
    expect(sample(900, fist: false)['hands']['right']['fist'], true);
    expect(sample(1000, fist: false)['hands']['right']['fist'], false);
    expect(sample(1100, fist: false)['jump_id'], 0);
  });

  test(
    'loss disarms pinch and a fresh release is needed for another click',
    () {
      final processor = NativeHandProcessor();
      Map<String, dynamic> sample(int t, List<Map<String, dynamic>> hands) =>
          processor.accept(
            frame(t, hands: hands),
            now: t,
            wallNow: 1000000 + t,
          )!;
      sample(0, [observation('right')]);
      expect(sample(100, [observation('right', ratio: .1)])['jump_id'], 1);
      expect(sample(200, [])['valid'], false);
      expect(sample(300, [observation('right', ratio: .1)])['jump_id'], 1);
      sample(400, [observation('right')]);
      expect(sample(500, [observation('right', ratio: .1)])['jump_id'], 2);
    },
  );

  test('stale, malformed and out-of-order frames do not produce controls', () {
    final processor = NativeHandProcessor();
    processor.accept(frame(0), now: 0, wallNow: 1000000);
    expect(
      processor.accept(
        frame(1, wall: 999000),
        now: 1,
        wallNow: 1000001,
      )!['valid'],
      false,
    );
    expect(processor.accept(frame(0), now: 2, wallNow: 1000002), isNull);
    final bad = observation('right');
    (bad['landmarks'] as List)[8] = [double.nan, .5];
    expect(
      processor.accept(
        frame(3, hands: [bad]),
        now: 3,
        wallNow: 1000003,
      )!['valid'],
      false,
    );
  });

  test('ambiguous crossings pause both hands rather than swapping roles', () {
    final processor = NativeHandProcessor();
    processor.accept(
      frame(
        0,
        hands: [observation('left', x: .4), observation('right', x: .6)],
      ),
      now: 0,
      wallNow: 1000000,
    );
    final ambiguous = processor.accept(
      frame(
        100,
        hands: [observation('left', x: .5), observation('right', x: .5)],
      ),
      now: 100,
      wallNow: 1000100,
    )!;
    expect(ambiguous['hand_count'], 0);
    expect(ambiguous['valid'], false);
  });

  test(
    'model result order and temporary label changes do not swap controls',
    () {
      final processor = NativeHandProcessor();
      processor.accept(frame(0), now: 0, wallNow: 1000000);
      final packet = processor.accept(
        frame(
          100,
          hands: [observation('left', x: .75), observation('right', x: .25)],
        ),
        now: 100,
        wallNow: 1000100,
      )!;
      expect(packet['hands']['left']['palm_x'], lessThan(.5));
      expect(packet['hands']['right']['palm_x'], greaterThan(.5));
    },
  );

  test('both-hand calibration uses stable per-hand samples and can reset', () {
    final processor = NativeHandProcessor();
    for (var t = 0; t <= 600; t += 100) {
      processor.accept(frame(t), now: t, wallNow: 1000000 + t);
    }
    processor.calibrate(true, 600, target: 'both');
    for (var t = 700; t <= 1300; t += 100) {
      processor.accept(
        frame(
          t,
          hands: [
            observation('left', ratio: .1),
            observation('right', ratio: .1),
          ],
        ),
        now: t,
        wallNow: 1000000 + t,
      );
    }
    processor.calibrate(false, 1300, target: 'both');
    final packet = processor.accept(frame(1400), now: 1400, wallNow: 1001400)!;
    expect(packet['hands']['left']['calibration_stage'], 'ready');
    expect(packet['hands']['left']['press_threshold'], closeTo(.415, .001));
    expect(packet['hands']['right']['release_threshold'], closeTo(.685, .001));
    processor.resetCalibration();
    final reset = processor.accept(frame(1500), now: 1500, wallNow: 1001500)!;
    expect(reset['hands']['right']['calibration_stage'], 'none');
    expect(reset['hands']['right']['ready'], false);
  });

  test('camera pause and new epoch require fresh readiness', () {
    final processor = NativeHandProcessor();
    for (var t = 0; t <= 600; t += 100) {
      processor.accept(frame(t), now: t, wallNow: 1000000 + t);
    }
    final pause = processor.accept(
      {
        'type': 'state',
        'epoch': 'camera-1',
        'camera_phase': 'paused',
        'tracker_phase': 'stopped',
      },
      now: 700,
      wallNow: 1000700,
    )!;
    expect(pause['valid'], false);
    final resumed = processor.accept(
      frame(800, epoch: 'camera-2'),
      now: 800,
      wallNow: 1000800,
    )!;
    expect(resumed['ready'], false);
    expect(resumed['jump_id'], 0);
  });

  test(
    'phone bridge starts local source, feeds right-fist start, and stops safely',
    () async {
      var now = 0;
      final phone = FakePhone();
      final bridge = HandBridge(phoneCamera: phone, clock: () => now);
      await bridge.start();
      expect(bridge.usesPhoneCamera, true);
      expect(
        phone.commands,
        containsAllInOrder(['connect', 'start', 'preview']),
      );
      final input = TownHandInput()..twoHands = true;
      var confirms = 0;
      for (now = 0; now <= 1500; now += 50) {
        phone.controller.add(
          frame(
            now,
            wall: DateTime.now().millisecondsSinceEpoch,
            hands: [
              observation('left'),
              observation('right', fist: now >= 700),
            ],
          ),
        );
        if (input.startConfirm(bridge, .05)) confirms++;
      }
      expect(bridge.twoHandsReady, true);
      expect(confirms, 1);
      now += 300;
      expect(bridge.valid, false);
      bridge.setPreview(true);
      phone.controller.add({
        'type': 'preview',
        'bytes': Uint8List.fromList([1, 2, 3]),
      });
      expect(bridge.preview.value, isNotNull);
      bridge.stop();
      expect(bridge.valid, false);
      expect(bridge.preview.value, isNull);
      phone.controller.add({
        'type': 'preview',
        'bytes': Uint8List.fromList([1, 2, 3]),
      });
      expect(bridge.preview.value, isNull);
      bridge.dispose();
      await phone.controller.close();
    },
  );

  test('permission denial surfaces actionable camera message', () async {
    final phone = FakePhone()..denyPermission = true;
    final bridge = HandBridge(phoneCamera: phone);
    await bridge.start();
    expect(bridge.ready, false);
    expect(bridge.error, contains('Cần cho phép Camera'));
    bridge.dispose();
    await phone.controller.close();
  });

  for (final twoHands in [false, true]) {
    test(
      'steady 7 FPS / 115ms native input stays active between frames (two=$twoHands)',
      () async {
        var now = 0;
        final phone = FakePhone();
        final bridge = HandBridge(phoneCamera: phone, clock: () => now);
        await bridge.start();
        addTearDown(() async {
          bridge.dispose();
          await phone.controller.close();
        });
        void deliver(int at) {
          now = at;
          phone.controller.add(
            frame(at, wall: DateTime.now().millisecondsSinceEpoch - 115)
              ..addAll({'processing_ms': 115, 'result_fps': 7}),
          );
        }

        for (var at = 0; at <= 1001; at += 143) {
          deliver(at);
        }
        expect(bridge.twoHandsReady, true);
        final input = TownHandInput()..twoHands = twoHands;
        final game = ExplorationModel(
          FieldMap.town,
          survival: true,
          practice: true,
        )..start();
        var nextPacket = 1144;
        for (var tick = 1001; tick < 7001; tick += 34) {
          while (nextPacket <= tick) {
            deliver(nextPacket);
            nextPacket += 143;
          }
          now = tick;
          input.apply(game, bridge, .034);
          game.update(.034);
          expect(
            game.active,
            true,
            reason:
                'Paused with stationary hands at $tick, total age=${bridge.ageMs}',
          );
        }
        // A genuinely stalled stream still stops controls promptly.
        now = nextPacket - 143 + 251;
        input.apply(game, bridge, .034);
        expect(game.active, false);
        expect(game.firing, false);
        expect(game.movement, Offset.zero);
      },
    );
  }

  test(
    'slow native results report latency instead of blaming hand position',
    () async {
      final phone = FakePhone();
      final bridge = HandBridge(phoneCamera: phone);
      bridge.accelerator = 'gpu';
      await bridge.start();
      expect(phone.lastStart['accelerator'], 'gpu');
      phone.controller.add(
        frame(0, wall: DateTime.now().millisecondsSinceEpoch - 450)
          ..addAll({'processing_ms': 450, 'accelerator': 'cpu'}),
      );
      expect(bridge.valid, false);
      expect(bridge.statusMessage, contains('quá trễ'));
      expect(bridge.cameraDiagnostics, contains('450 ms'));
      expect(bridge.cameraDiagnostics, contains('cpu'));
      await bridge.retry();
      expect(phone.lastStart['accelerator'], 'gpu');
      bridge.dispose();
      await phone.controller.close();
    },
  );

  test(
    'preview replacements stay visible and notify once per new frame',
    () async {
      final phone = FakePhone();
      final bridge = HandBridge(phoneCamera: phone);
      await bridge.start();
      bridge.setPreview(true);
      final updates = <Uint8List?>[];
      bridge.preview.addListener(() => updates.add(bridge.preview.value));
      for (var i = 0; i < 3; i++) {
        phone.controller.add({
          'type': 'preview',
          'bytes': Uint8List.fromList([i + 1, 2, 3]),
        });
      }
      expect(updates.length, 3);
      expect(updates.every((image) => image != null), true);
      bridge.setPreview(false);
      expect(bridge.previewEnabled, false);
      expect(updates.last, isNull);
      bridge.dispose();
      await phone.controller.close();
    },
  );

  test(
    'two-hand start and release work with an 80ms recognition interval',
    () async {
      var now = 0;
      final phone = FakePhone();
      final bridge = HandBridge(phoneCamera: phone, clock: () => now);
      final input = TownHandInput()..twoHands = true;
      await bridge.start();
      var confirms = 0;
      for (now = 0; now <= 2400; now += 80) {
        phone.controller.add(
          frame(
            now,
            wall: DateTime.now().millisecondsSinceEpoch,
            hands: [
              observation('left'),
              observation('right', fist: now >= 800 && now < 1600),
            ],
          )..['processing_ms'] = 35,
        );
        if (input.startConfirm(bridge, .08)) confirms++;
      }
      expect(confirms, 1);
      expect(bridge.twoHandsOpen, true);
      expect(bridge.cameraDiagnostics, contains('35 ms'));
      bridge.dispose();
      await phone.controller.close();
    },
  );

  test('model failure keeps camera preview and diagnostic details', () async {
    final phone = FakePhone();
    final bridge = HandBridge(phoneCamera: phone);
    await bridge.start();
    bridge.setPreview(true);
    phone.controller.add({
      'type': 'state',
      'epoch': 'phone-diagnostics',
      'camera_phase': 'running',
      'tracker_phase': 'error',
      'error_code': 'model_load',
      'device': 'realme test device',
      'android_sdk': 33,
      'native_revision': 'camera-fix-2',
      'message': 'Không nạp được nhận diện bàn tay. Camera vẫn mở.',
    });
    phone.controller.add({
      'type': 'preview',
      'bytes': Uint8List.fromList([1, 2, 3]),
    });
    expect(bridge.preview.value, isNotNull);
    expect(bridge.valid, false);
    expect(bridge.statusMessage, contains('Camera vẫn mở'));
    expect(bridge.cameraDiagnostics, contains('model_load'));
    expect(bridge.cameraDiagnostics, contains('realme test device'));
    bridge.dispose();
    await phone.controller.close();
  });

  test(
    'camera error clears old image and exposes a phone-specific status',
    () async {
      final phone = FakePhone();
      final bridge = HandBridge(phoneCamera: phone);
      await bridge.start();
      bridge.setPreview(true);
      phone.controller.add({
        'type': 'preview',
        'bytes': Uint8List.fromList([1, 2, 3]),
      });
      phone.controller.add({
        'type': 'state',
        'epoch': 'phone-error',
        'camera_phase': 'error',
        'tracker_phase': 'error',
        'error_code': 'camera_no_frames',
        'message': 'Không nhận được hình camera.',
      });
      expect(bridge.preview.value, isNull);
      expect(bridge.previewPlaceholder, 'Không mở được camera điện thoại');
      expect(bridge.statusMessage, 'Không nhận được hình camera.');
      expect(bridge.cameraDiagnostics, contains('camera_no_frames'));
      await bridge.retry();
      phone.controller.add({
        'type': 'state',
        'epoch': 'phone-restarted',
        'camera_phase': 'starting',
        'tracker_phase': 'starting',
        'error_code': '',
      });
      expect(bridge.previewPlaceholder, 'Đang chờ hình camera điện thoại…');
      expect(bridge.cameraDiagnostics, isNot(contains('camera_no_frames')));
      bridge.dispose();
      await phone.controller.close();
    },
  );
}
