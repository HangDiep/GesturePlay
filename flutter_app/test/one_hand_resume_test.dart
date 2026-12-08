import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gestureplay/dead_signal/settings.dart';
import 'package:gestureplay/exploration/model.dart';
import 'package:gestureplay/services/hand_bridge.dart';
import 'package:gestureplay/survival/app.dart';
import 'package:gestureplay/survival/art.dart';
import 'package:gestureplay/survival/hand_input.dart';
import 'survival_entry_test.dart' show EntryRig;
import 'town_widget_test.dart' show model, capture;
import 'native_hand_test.dart' show FakePhone, frame, observation;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUpAll(() async {
    for (final font in {
      'Segoe UI': 'C:/Windows/Fonts/segoeui.ttf',
      'MaterialIcons':
          'D:/android/flutter_windows_3.44.9-stable/flutter/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
    }.entries) {
      final file = File(font.value);
      if (file.existsSync()) {
        await (FontLoader(font.key)..addFont(
              Future.value(ByteData.sublistView(file.readAsBytesSync())),
            ))
            .load();
      }
    }
  });

  for (final size in [
    const Size(844, 390),
    const Size(390, 844),
    const Size(1280, 800),
  ]) {
    testWidgets(
      'one hand starts and resumes after 3s without touching buttons at $size',
      (t) async {
        await t.binding.setSurfaceSize(size);
        addTearDown(() => t.binding.setSurfaceSize(null));
        final art = (await t.runAsync(TownArt.load))!;
        final rig = EntryRig(false);
        addTearDown(() async {
          art.dispose();
          await rig.close();
        });
        await t.pumpWidget(
          SurvivalApp(
            art: art,
            bridge: rig.bridge,
            settings: SignalSettings()..controlMode = 'oneHand',
            audioEnabled: false,
          ),
        );
        await rig.tick(t);
        for (var i = 0; i < 29; i++) {
          await rig.tick(t, fist: true);
        }
        expect(find.byKey(const ValueKey('town-game')), findsNothing);
        await rig.tick(t, fist: true);
        final game = model(t)..wave = 5;
        expect(game.phase, FieldPhase.paused);
        await rig.tick(t);
        expect(game.active, true);
        game
          ..health = 61
          ..ammo = 7;
        await rig.tick(t, present: false);
        expect(game.phase, FieldPhase.paused);
        final pausedAt = game.elapsed;
        for (var i = 0; i < 8; i++) {
          await rig.tick(t);
        }
        expect(game.phase, FieldPhase.paused);
        expect(find.textContaining('Nắm bàn tay giữ 3 giây'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('resume-fist-progress')),
          findsOneWidget,
        );
        for (var i = 0; i < 15; i++) {
          await rig.tick(t, fist: true);
        }
        final bar = t.widget<LinearProgressIndicator>(
          find.byKey(const ValueKey('resume-fist-progress')),
        );
        expect(bar.value, closeTo(.5, .04));
        expect(game.elapsed, pausedAt);
        await capture(t, 'one-hand-resume-${size.width.toInt()}');
        for (var i = 0; i < 14; i++) {
          await rig.tick(t, fist: true);
        }
        expect(game.phase, FieldPhase.paused);
        expect(find.text('ĐÃ NHẬN TIẾP TỤC'), findsNothing);
        await rig.tick(t, fist: true);
        expect(find.text('ĐÃ NHẬN TIẾP TỤC'), findsOneWidget);
        for (var i = 0; i < 8; i++) {
          await rig.tick(t, fist: true);
        }
        expect(game.phase, FieldPhase.paused);
        expect(game.elapsed, pausedAt);
        await rig.tick(t);
        expect(model(t), same(game));
        expect(game.active, true);
        expect(game.elapsed - pausedAt, closeTo(.1, .02));
        expect(game.health, 61);
        expect(game.ammo, 7);
        expect(game.reloadFor, 0);
        expect(game.shots, 0);
        expect(game.movement, Offset.zero);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'paused one-hand practice resumes the same lesson rather than creating a survival round',
    (t) async {
      await t.binding.setSurfaceSize(const Size(844, 390));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final art = (await t.runAsync(TownArt.load))!;
      final rig = EntryRig(false);
      addTearDown(() async {
        art.dispose();
        await rig.close();
      });
      await t.pumpWidget(
        SurvivalApp(
          art: art,
          bridge: rig.bridge,
          practice: true,
          settings: SignalSettings()..controlMode = 'oneHand',
          audioEnabled: false,
        ),
      );
      await rig.tick(t);
      final start = find.byKey(const ValueKey('town-start'));
      await t.ensureVisible(start);
      await t.tap(start);
      await rig.tick(t);
      final lesson = model(t);
      expect(lesson.practice, true);
      await rig.tick(t, present: false);
      await rig.tick(t);
      for (var i = 0; i < 29; i++) {
        await rig.tick(t, fist: true);
      }
      expect(model(t), same(lesson));
      expect(lesson.active, false);
      await rig.tick(t, fist: true);
      await rig.tick(t);
      expect(model(t), same(lesson));
      expect(lesson.active, true);
      expect(lesson.practice, true);
      expect(find.textContaining('Bài 1/11'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'native one-hand fist waits for a genuinely open hand on start and resume',
    (t) async {
      await t.binding.setSurfaceSize(const Size(844, 390));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final art = (await t.runAsync(TownArt.load))!;
      final phone = FakePhone();
      var now = 0;
      final bridge = HandBridge(phoneCamera: phone, clock: () => now);
      addTearDown(() async {
        art.dispose();
        bridge.dispose();
        await phone.controller.close();
      });
      await t.pumpWidget(
        SurvivalApp(
          art: art,
          bridge: bridge,
          settings: SignalSettings()..controlMode = 'oneHand',
          audioEnabled: false,
        ),
      );
      await t.pump(const Duration(milliseconds: 100));
      Future<void> tick({bool fist = false, bool present = true}) async {
        now += 100;
        phone.controller.add(
          frame(
            now,
            wall: DateTime.now().millisecondsSinceEpoch,
            hands: present ? [observation('right', fist: fist)] : [],
          ),
        );
        await t.pump(const Duration(milliseconds: 100));
      }

      for (var i = 0; i < 9; i++) {
        await tick();
      }
      expect(bridge.ready, true);
      for (var i = 0; i < 37; i++) {
        await tick(fist: true);
      }
      expect(bridge.latest!.flag('fist'), true);
      // The pinch latch can stay released while the four fingers are folded.
      expect(bridge.latest!.flag('released'), true);
      final game = model(t)..wave = 5;
      expect(game.phase, FieldPhase.paused);
      expect(find.text('ĐÃ NHẬN BẮT ĐẦU'), findsOneWidget);
      expect(game.elapsed, 0);
      for (var i = 0; i < 3; i++) {
        await tick();
      }
      expect(game.active, true);
      game
        ..health = 66
        ..ammo = 5;
      await tick(present: false);
      final pausedAt = game.elapsed;
      expect(game.active, false);
      for (var i = 0; i < 9; i++) {
        await tick();
      }
      expect(game.active, false);
      for (var i = 0; i < 37; i++) {
        await tick(fist: true);
      }
      expect(model(t), same(game));
      expect(find.text('ĐÃ NHẬN TIẾP TỤC'), findsOneWidget);
      expect(game.active, false);
      expect(game.elapsed, pausedAt);
      expect(game.ammo, 5);
      expect(game.health, 66);
      for (var i = 0; i < 3; i++) {
        await tick();
      }
      expect(game.active, true);
      expect(game.reloadFor, 0);
      expect(game.shots, 0);
      expect(game.ammo, 5);
      expect(game.health, 66);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'a fist already held on pause must open before a new 3s confirmation',
    () async {
      final rig = EntryRig(false), input = TownHandInput();
      addTearDown(rig.close);
      rig.send(fist: true);
      input.blockHeldFist(rig.bridge);
      for (var i = 0; i < 40; i++) {
        rig.send(fist: true);
        expect(input.startConfirm(rig.bridge, .1, holdSeconds: 3), false);
      }
      rig.send();
      expect(input.startConfirm(rig.bridge, .1, holdSeconds: 3), false);
      for (var i = 0; i < 29; i++) {
        rig.send(fist: true);
        expect(input.startConfirm(rig.bridge, .1, holdSeconds: 3), false);
      }
      rig.send(fist: true);
      expect(input.startConfirm(rig.bridge, .1, holdSeconds: 3), true);
    },
  );
}
