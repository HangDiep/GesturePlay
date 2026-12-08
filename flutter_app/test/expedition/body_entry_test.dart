import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gestureplay/dead_signal/settings.dart';
import 'package:gestureplay/expedition/motion.dart';
import 'package:gestureplay/survival/app.dart';
import 'package:gestureplay/survival/art.dart';
import '../survival_entry_test.dart' show EntryRig;
import '../town_widget_test.dart' show model, capture;
import 'motion_test.dart' show body;

class EntryBodySource extends MotionBridge {
  EntryBodySource()
    : super(
        android: false,
        now: () => DateTime.fromMillisecondsSinceEpoch(10000),
      );
  int starts = 0;
  @override
  Future<void> start({int cameraIndex = 0}) async {
    starts++;
  }
}

void main() {
  setUpAll(() async {
    for (final entry in {
      'Segoe UI': 'C:/Windows/Fonts/segoeui.ttf',
      'MaterialIcons':
          'D:/android/flutter_windows_3.44.9-stable/flutter/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
    }.entries) {
      await (FontLoader(entry.key)..addFont(
            Future.value(
              ByteData.sublistView(File(entry.value).readAsBytesSync()),
            ),
          ))
          .load();
    }
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
    'hybrid entry uses a single fist then waits for body before combat',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final art = (await t.runAsync(TownArt.load))!;
      final rig = EntryRig(false);
      final source = EntryBodySource();
      addTearDown(() async {
        art.dispose();
        source.dispose();
        await rig.close();
      });
      await t.pumpWidget(
        SurvivalApp(
          art: art,
          bridge: rig.bridge,
          motionBridge: source,
          audioEnabled: false,
          settings: SignalSettings()..controlMode = 'oneHand',
        ),
      );
      await rig.tick(t);
      expect(source.starts, 0); // Detailed hand model owns the entry camera.
      for (var i = 0; i < 20; i++) {
        await rig.tick(t, fist: true);
      }
      expect(source.starts, 0);
      await rig.tick(
        t,
        present: false,
      ); // A lost fist cannot keep its hold timer.
      for (var i = 0; i < 20; i++) {
        await rig.tick(t, fist: true);
      }
      expect(source.starts, 0);
      for (var i = 0; i < 15; i++) {
        await rig.tick(t, fist: true);
      }
      expect(source.starts, 1);
      expect(find.byKey(const ValueKey('town-game')), findsNothing);
      source.accept(body(10000));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const ValueKey('town-game')), findsOneWidget);
      final m = model(t);
      expect(m.active, true);
      expect(m.elapsed, lessThan(1));
      expect(source.starts, 1);
      final sideways = body(10000);
      (sideways['pose'] as List)[16] = [.65, .15, .99];
      source.accept(sideways);
      await t.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('body-context-hint')), findsOneWidget);
      final bar = t.widget<LinearProgressIndicator>(
        find.byKey(const ValueKey('body-context-progress')),
      );
      expect(bar.value, greaterThan(0));
      expect(bar.value, lessThan(1));
      expect(t.takeException(), isNull);
      source.accept(body(10000));
      await t.pump(const Duration(milliseconds: 100));
      expect(
        t
            .widget<LinearProgressIndicator>(
              find.byKey(const ValueKey('body-context-progress')),
            )
            .value,
        0,
      );
      for (final size in [
        const Size(1280, 800),
        const Size(844, 390),
        const Size(390, 844),
      ]) {
        await t.binding.setSurfaceSize(size);
        await t.pump(const Duration(milliseconds: 100));
        final hintRect = t.getRect(
          find.byKey(const ValueKey('body-context-hint')),
        );
        final gunRect = t.getRect(find.byKey(const ValueKey('gun-slot-rifle')));
        final stanceRect = t.getRect(
          find.byKey(const ValueKey('stance-standing')),
        );
        expect(hintRect.bottom, lessThan(gunRect.top));
        expect(gunRect.bottom, lessThan(stanceRect.top));
        final hud = t.getRect(find.byKey(const ValueKey('left-controls-hud')));
        expect(hud.top, greaterThanOrEqualTo(0));
        expect(hud.bottom, lessThanOrEqualTo(size.height));
        expect(t.takeException(), isNull);
        await capture(t, 'hud-${size.width.toInt()}');
      }
      await t.binding.setSurfaceSize(const Size(1280, 800));
      await t.pump(const Duration(milliseconds: 100));
      m.pause();
      await t.pump(const Duration(milliseconds: 100));
      final before = m.elapsed;
      final hp = m.health;
      final ammo = m.ammo;
      await rig.tick(t);
      for (var i = 0; i < 35; i++) {
        await rig.tick(t, fist: true);
      }
      expect(source.starts, 2);
      expect(m.active, false); // Body camera must be ready first.
      expect(m.elapsed, before);
      expect(m.health, hp);
      expect(m.ammo, ammo);
      source.accept(body(10000));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(model(t), same(m)); // Continue, never create a new round.
      expect(m.active, true);
      expect(m.health, hp);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
}
