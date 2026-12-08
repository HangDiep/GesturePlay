import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gestureplay/dead_signal/settings.dart';
import 'package:gestureplay/survival/app.dart';
import 'package:gestureplay/survival/art.dart';
import 'survival_entry_test.dart' show EntryRig;
import 'town_widget_test.dart' show model;

void main() {
  testWidgets(
    'holding a fist starts practice and never switches it to survival',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      await t.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final art = (await t.runAsync(TownArt.load))!;
      final rig = EntryRig(true);
      addTearDown(() async {
        art.dispose();
        await rig.close();
      });
      await t.pumpWidget(
        SurvivalApp(
          art: art,
          bridge: rig.bridge,
          practice: true,
          audioEnabled: false,
          settings: SignalSettings()..controlMode = 'twoHands',
        ),
      );
      await rig.tick(t);
      expect(model(t).enemies, isEmpty); // Entry preview is peaceful too.
      for (var i = 0; i < 35; i++) {
        await rig.tick(t, fist: true);
      }
      await rig.tick(t);
      final m = model(t);
      expect(m.practice, true);
      expect(m.active, true);
      for (var i = 0; i < 45; i++) {
        await rig.tick(t, fist: true);
      }
      await rig.tick(t);
      expect(model(t), same(m));
      expect(m.practice, true);
      expect(m.enemies, isEmpty);
      expect(m.score, 0);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
}
