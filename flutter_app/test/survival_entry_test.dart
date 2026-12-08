import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/testing.dart';
import 'package:gestureplay/account/api_gateway.dart';
import 'package:gestureplay/account/app.dart';
import 'package:gestureplay/dead_signal/settings.dart';
import 'package:gestureplay/exploration/model.dart';
import 'package:gestureplay/exploration/world.dart';
import 'package:gestureplay/services/hand_bridge.dart';
import 'package:gestureplay/survival/app.dart';
import 'package:gestureplay/survival/art.dart';
import 'package:gestureplay/survival/hand_input.dart';
import 'package:gestureplay/survival/practice.dart';
import 'package:gestureplay/survival/round_result.dart';
import 'native_hand_test.dart' show FakePhone;
import 'town_widget_test.dart' show model, capture;
import 'account_api_test.dart' show FakeApi, MemorySessionStore;
import 'portal_widget_test.dart' show keyed, click;

class EntryRig {
  EntryRig(this.twoHands) {
    bridge = HandBridge(phoneCamera: phone, clock: () => now);
  }
  final bool twoHands;
  final phone = FakePhone();
  late final HandBridge bridge;
  int now = 0, sequence = 0;
  void send({bool fist = false, bool present = true}) {
    now += 100;
    Map<String, dynamic> hand(double x, bool closed) => {
      'valid': present,
      'ready': present,
      'released': !closed,
      'pinched': closed,
      'fist': closed,
      'palm_x': x,
      'palm_y': .5,
    };
    bridge.acceptPacket({
      'type': 'hand',
      'protocol': 1,
      'epoch': 'entry-phone',
      'seq': ++sequence,
      'jump_id': 0,
      'source': 'android',
      'age_ms': 100,
      ...hand(.5, fist),
      'hands': {
        if (twoHands) 'left': hand(.25, false),
        'right': hand(.75, fist),
      },
    });
  }

  Future<void> tick(
    WidgetTester t, {
    bool fist = false,
    bool present = true,
  }) async {
    send(fist: fist, present: present);
    await t.pump(const Duration(milliseconds: 100));
  }

  Future<void> close() async {
    bridge.dispose();
    await phone.controller.close();
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUpAll(() async {
    for (final pair in {
      'Segoe UI': 'C:/Windows/Fonts/segoeui.ttf',
      'MaterialIcons':
          'D:/android/flutter_windows_3.44.9-stable/flutter/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
    }.entries) {
      final file = File(pair.value);
      if (file.existsSync()) {
        await (FontLoader(pair.key)..addFont(
              Future.value(ByteData.sublistView(file.readAsBytesSync())),
            ))
            .load();
      }
    }
  });

  test(
    'practice captions follow the selected controls and do not show WASD to hand players',
    () {
      final m = ExplorationModel(FieldMap.town, survival: true, practice: true)
        ..start();
      final coach = PracticeCoach(m);
      expect(coach.captionFor(singleHand: true), isNot(contains('WASD')));
      expect(
        coach.captionFor(singleHand: false, handMode: true),
        contains('tay đi'),
      );
      expect(
        coach.captionFor(singleHand: false, touch: true),
        contains('cần di chuyển'),
      );
      expect(coach.captionFor(singleHand: false), contains('WASD'));
    },
  );

  test('three-second single-hand confirm resets when the hand is lost', () {
    final rig = EntryRig(false);
    addTearDown(rig.close);
    final input = TownHandInput();
    for (var i = 0; i < 29; i++) {
      rig.send(fist: true);
      expect(input.startConfirm(rig.bridge, .1, holdSeconds: 3), false);
    }
    rig.send(present: false);
    expect(input.startConfirm(rig.bridge, .1, holdSeconds: 3), false);
    expect(input.fistProgress(3), 0);
    for (var i = 0; i < 29; i++) {
      rig.send(fist: true);
      expect(input.startConfirm(rig.bridge, .1, holdSeconds: 3), false);
    }
    rig.send(fist: true);
    expect(input.startConfirm(rig.bridge, .1, holdSeconds: 3), true);
    expect(input.startConfirm(rig.bridge, .1, holdSeconds: 3), false);
  });

  for (final two in [false, true]) {
    for (final activePractice in [false, true]) {
      testWidgets(
        'phone ${two ? 'two' : 'one'} hand holds 3s from ${activePractice ? 'exercise' : 'practice menu'} into real monsters and records a result',
        (t) async {
          await t.binding.setSurfaceSize(const Size(844, 390));
          addTearDown(() => t.binding.setSurfaceSize(null));
          final art = (await t.runAsync(TownArt.load))!;
          final rig = EntryRig(two), records = <RoundResult>[];
          addTearDown(() async {
            art.dispose();
            await rig.close();
          });
          await t.pumpWidget(
            SurvivalApp(
              art: art,
              bridge: rig.bridge,
              audioEnabled: false,
              settings: SignalSettings()
                ..controlMode = two ? 'twoHands' : 'oneHand',
              practice: true,
              onResult: records.add,
            ),
          );
          await rig.tick(t);
          if (activePractice) {
            final button = find.byKey(const ValueKey('town-start'));
            await t.ensureVisible(button);
            await t.tap(button);
            await rig.tick(t);
            expect(model(t).practice, true);
            expect(model(t).enemies, isEmpty);
            final notice = t.getRect(
              find.byKey(const ValueKey('town-notification')),
            );
            expect(notice.width, lessThan(200));
            expect(notice.left, greaterThan(500));
            await capture(t, 'practice-right-notice');
          } else {
            final town = t.getRect(
              find.byKey(const ValueKey('town-preview-card')),
            );
            expect(town.width, lessThan(500));
            expect(town.height, lessThan(220));
            await capture(t, 'compact-entry');
          }
          for (var i = 0; i < 29; i++) {
            await rig.tick(t, fist: true);
          }
          if (activePractice) {
            expect(model(t).practice, true);
          } else {
            expect(find.byKey(const ValueKey('town-game')), findsNothing);
          }
          await rig.tick(t, fist: true);
          await rig.tick(t, fist: true);
          final game = model(t);
          expect(game.practice, false);
          expect(game.phase, FieldPhase.paused);
          for (var i = 0; i < 8; i++) {
            await rig.tick(t, fist: true);
          }
          expect(model(t), same(game));
          expect(game.elapsed, 0);
          expect(game.ammo, 24);
          await rig.tick(t);
          expect(game.active, true);
          expect(game.shots, 0);
          expect(game.reloadFor, 0);
          for (var i = 0; i < 85; i++) {
            await rig.tick(t);
          }
          expect(game.enemies.any((e) => e.alive), true);
          expect(find.textContaining('Bài 1/11'), findsNothing);
          expect(find.byKey(const ValueKey('town-mini-map')), findsOneWidget);
          await capture(t, 'survival-monsters');
          game.hurt(1000, isHazard: true);
          for (var i = 0; i < 8; i++) {
            await rig.tick(t);
          }
          expect(records, hasLength(1));
          expect(records.single.won, false);
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox.shrink());
        },
      );
    }
  }

  testWidgets(
    'survival launched from account practice saves into that account history',
    (t) async {
      await t.binding.setSurfaceSize(const Size(844, 390));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final art = (await t.runAsync(TownArt.load))!;
      final rig = EntryRig(false), api = FakeApi();
      final gateway = ApiAccountGateway(
        client: MockClient(api.handle),
        store: MemorySessionStore(),
      );
      await gateway.signIn('practice-player@example.com', 'Game1234!');
      addTearDown(() async {
        gateway.dispose();
        art.dispose();
        await rig.close();
      });
      await t.pumpWidget(
        GesturePlayApp(
          art: art,
          bridge: rig.bridge,
          gateway: gateway,
          audioEnabled: false,
        ),
      );
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await keyed(t, 'menu-practice');
      final handChoice = find.text('Bàn tay / Camera');
      await t.ensureVisible(handChoice);
      await t.tap(handChoice);
      await rig.tick(t);
      for (var i = 0; i < 31; i++) {
        await rig.tick(t, fist: true);
      }
      expect(model(t).practice, false);
      await rig.tick(t);
      model(t).hurt(1000, isHazard: true);
      for (var i = 0; i < 10; i++) {
        await rig.tick(t);
      }
      expect(api.results, hasLength(1));
      expect(api.results.values.single['controls'], 'Một tay');
      await click(t, find.text('Về trang chủ'));
      await keyed(t, 'menu-history');
      expect(
        find.byKey(ValueKey('history-card-${api.results.values.single['id']}')),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final size in [const Size(1280, 800), const Size(390, 844)]) {
    testWidgets(
      'compact entry has a bounded town preview without layout stripes at $size',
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
            audioEnabled: false,
            settings: SignalSettings()..controlMode = 'oneHand',
          ),
        );
        await rig.tick(t);
        expect(
          t.getSize(find.byKey(const ValueKey('town-preview-card'))).height,
          lessThan(230),
        );
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
