import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gestureplay/account/api_gateway.dart';
import 'package:gestureplay/account/data_sync.dart';
import 'package:gestureplay/account/result_journal.dart';
import 'package:gestureplay/dead_signal/settings.dart';
import 'package:gestureplay/survival/round_result.dart';
import 'account_api_test.dart' show MemorySessionStore;
import 'result_journal_test.dart' show sampleRound;

/// Run through backend/verify_flutter.py: it supplies an isolated PostgreSQL DB.
void main() {
  final url = Platform.environment['GESTUREPLAY_TEST_API_URL'];
  test(
    'Flutter -> real API -> PostgreSQL: accounts, persistent rounds, settings and practice',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = MemorySessionStore();
      final g = ApiAccountGateway(serverUrl: url!, store: store);
      addTearDown(g.dispose);
      await g.checkConnection();
      final email =
          'flutter-${DateTime.now().microsecondsSinceEpoch}@example.com';
      final player = await g.signUp('Người thử Flutter', email, 'Demo1234!');
      await g.rename('Tên được lưu thật');
      final journal = ResultJournal(
        playerId: player.id,
        preview: false,
        gateway: g,
      );
      await journal.load();
      final r = RoundResult.fromJson({
        ...sampleRound('a6b6e72c-a9de-4c1f-a26c-8893d1263952').toJson(),
        'expedition': {
          'mission': 'documents',
          'collected': 3,
          'extracted': true,
          'posture': 'seated',
          'boss_kills': 0,
          'medkits_used': 0,
          'dodges': 2,
        },
      });
      await journal.add(r);
      expect(journal.entry(r.id)!.state, ResultSaveState.saved);
      await g.saveResult(r, playerId: player.id);
      expect(await g.history(), hasLength(1));
      journal.dispose();

      final settings = SignalSettings(storageKey: 'integration.player');
      final sync = AccountDataSync(
        gateway: g,
        settings: settings,
        storageKey: 'integration.sync',
      );
      await sync.load();
      await sync.sync(pull: true);
      settings.music = .37;
      settings.inGameCamera = false;
      await settings.save();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await sync.sync();
      await sync.recordPractice('move', false);
      await sync.recordPractice('move', true);
      await sync.sync(pull: true);
      expect((await g.fetchSettings())['music'], .37);
      expect((await g.fetchSettings())['in_game_camera'], false);
      expect(sync.unavailable, false);
      final progress = (await g.practiceProgress()).first;
      expect(progress['completed'], true);
      expect(progress['attempts'], 1);
      sync.dispose();

      final reopened = ApiAccountGateway(serverUrl: url, store: store);
      addTearDown(reopened.dispose);
      expect(
        (await reopened.restoreSession())!.displayName,
        'Tên được lưu thật',
      );
      final restored = ResultJournal(
        playerId: player.id,
        preview: false,
        gateway: reopened,
      );
      await restored.load();
      expect(restored.records, hasLength(1));
      expect(restored.records.single.score, r.score);
      expect(restored.records.single.expedition, r.expedition);
      expect(restored.entry(r.id)!.state, ResultSaveState.saved);
      restored.dispose();
      await reopened.signOut();
      expect(store.value, isNull);
      await expectLater(
        g.history(),
        throwsA(isA<AccountFailure>()),
      ); // Revoked on the server.
      await reopened.signIn(email, 'Demo1234!');
      expect(await reopened.history(), hasLength(1));
      await reopened.signOut();
      await reopened.signUp('Tài khoản khác', 'second-$email', 'Other1234!');
      expect(await reopened.history(), isEmpty);
    },
    skip: url == null
        ? 'Run backend/verify_flutter.py for a real isolated database.'
        : false,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
