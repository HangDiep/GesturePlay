import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gestureplay/expedition/page.dart';
import 'package:gestureplay/expedition/progress.dart';
import 'package:gestureplay/expedition/motion.dart';
import 'package:gestureplay/survival/app.dart';
import 'package:gestureplay/survival/art.dart';
import 'package:gestureplay/survival/round_result.dart';
import 'package:gestureplay/dead_signal/settings.dart';
import 'package:gestureplay/exploration/model.dart';
import '../town_widget_test.dart' show model, LocalHandBridge;
import 'progress_test.dart' show missionRound;
import 'motion_test.dart' show body;
import '../survival_entry_test.dart' show EntryRig;

class FakeBodySource extends MotionBridge {
  FakeBodySource()
    : super(
        android: false,
        now: () => DateTime.fromMillisecondsSinceEpoch(10000),
      );
  @override
  Future<void> start({int cameraIndex = 0}) async {}
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUpAll(() async {
    for (final f in {
      'Segoe UI': 'C:/Windows/Fonts/segoeui.ttf',
      'MaterialIcons':
          'D:/android/flutter_windows_3.44.9-stable/flutter/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
    }.entries) {
      if (File(f.value).existsSync()) {
        await (FontLoader(f.key)..addFont(
              Future.value(
                ByteData.sublistView(File(f.value).readAsBytesSync()),
              ),
            ))
            .load();
      }
    }
  });
  for (final size in [
    const Size(390, 844),
    const Size(844, 390),
    const Size(1280, 800),
  ]) {
    testWidgets(
      'collection works without overflow and persists choices at $size',
      (t) async {
        await t.binding.setSurfaceSize(size);
        addTearDown(() => t.binding.setSurfaceSize(null));
        final p = ExpeditionProgress('page');
        await p.load([missionRound('one')]);
        await t.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              brightness: Brightness.dark,
              fontFamily: 'Segoe UI',
              useMaterial3: true,
            ),
            home: RepaintBoundary(
              key: const ValueKey('collection-capture'),
              child: ExpeditionPage(progress: p),
            ),
          ),
        );
        await t.tap(find.byKey(const ValueKey('expedition-enabled')));
        await t.pumpAndSettle();
        expect(p.enabled, true);
        await t.scrollUntilVisible(
          find.text('Áo ngọc đêm'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await t.pumpAndSettle();
        final jade = find.ancestor(
          of: find.text('Áo ngọc đêm'),
          matching: find.byType(Card),
        );
        await t.tap(find.descendant(of: jade, matching: find.text('Mặc')));
        await t.pumpAndSettle();
        expect(p.outfit, 'jade');
        expect(t.takeException(), isNull);
        if (Platform.environment['WRITE_EXPEDITION_PREVIEW'] == '1') {
          await t.runAsync(() async {
            final boundary = t.renderObject<RenderRepaintBoundary>(
              find.byKey(const ValueKey('collection-capture')),
            );
            final image = await boundary.toImage();
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            File(
              '../GesturePlay_MoRong/preview/collection-${size.width.toInt()}.png',
            ).writeAsBytesSync(data!.buffer.asUint8List());
            image.dispose();
          });
        }
        final reopened = ExpeditionProgress('page');
        await reopened.load([]);
        expect(reopened.outfit, 'jade');
        expect(reopened.enabled, true);
      },
    );
  }
  testWidgets(
    'main game launches an expedition and records extraction metadata',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final p = ExpeditionProgress('exp-test.expedition.v1');
      await p.load([]);
      p.enabled = true;
      await p.save();
      final art = (await t.runAsync(TownArt.load))!;
      final bridge = LocalHandBridge();
      addTearDown(() {
        art.dispose();
        bridge.dispose();
      });
      final results = <RoundResult>[];
      await t.pumpWidget(
        SurvivalApp(
          art: art,
          bridge: bridge,
          settings: SignalSettings(storageKey: 'exp-test'),
          audioEnabled: false,
          onResult: results.add,
        ),
      );
      await t.pump(const Duration(milliseconds: 200));
      await t.ensureVisible(find.byKey(const ValueKey('town-start')));
      await t.tap(find.byKey(const ValueKey('town-start')));
      await t.pump();
      final m = model(t)..wave = 5;
      expect(m.expedition, isNotNull);
      for (final point in m.expedition!.targets) {
        m.player = point;
        await t.pump(const Duration(milliseconds: 50));
      }
      m.player = m.expedition!.exit;
      for (var i = 0; i < 35; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(results, hasLength(1));
      expect(results.single.expedition!['extracted'], true);
      await t.pump(const Duration(milliseconds: 50));
      expect(results, hasLength(1));
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'body mode pauses then resumes with one fist and safely handles tracking loss',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final p = ExpeditionProgress('body-test.expedition.v1');
      await p.load([]);
      p.enabled = true;
      p.posture = 'active';
      await p.save();
      final art = (await t.runAsync(TownArt.load))!;
      final rig = EntryRig(false);
      final hand = rig.bridge;
      final source = FakeBodySource()..accept(body(10000));
      addTearDown(() {
        art.dispose();
        rig.bridge.dispose();
        source.dispose();
      });
      await t.pumpWidget(
        SurvivalApp(
          art: art,
          bridge: hand,
          motionBridge: source,
          settings: SignalSettings(storageKey: 'body-test'),
          audioEnabled: false,
        ),
      );
      await t.pump(const Duration(milliseconds: 100));
      await t.tap(find.byKey(const ValueKey('town-start')));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('motion-calibrate')),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(find.byKey(const ValueKey('motion-calibrate')));
      await t.pump();
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('motion-start')),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(find.byKey(const ValueKey('motion-start')));
      await t.pump(const Duration(milliseconds: 400));
      final m = model(t)..wave = 5;
      expect(m.active, true);
      source.accept(body(10000, joined: true));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(m.phase, FieldPhase.paused);
      await rig.tick(t);
      for (var i = 0; i < 35; i++) {
        await rig.tick(t, fist: true);
      }
      source.accept(body(10000));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(m.active, true);
      // Short gaps stop input but do not interrupt the round.
      source.frame = null;
      await t.pump(const Duration(milliseconds: 100));
      expect(m.active, true);
      expect(m.movement, Offset.zero);
      expect(m.firing, false);
      source.accept(body(10000));
      await t.pump(const Duration(milliseconds: 100));
      expect(m.active, true);
      // Sustained loss pauses; recovery alone must not resume combat.
      source.frame = null;
      for (var i = 0; i < 14; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(m.phase, FieldPhase.paused);
      final elapsed = m.elapsed;
      final health = m.health;
      source.accept(body(10000));
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(m.phase, FieldPhase.paused);
      expect(m.elapsed, elapsed);
      expect(m.health, health);
      expect(t.takeException(), isNull);
    },
  );
}
