import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gestureplay/expedition/progress.dart';
import 'package:gestureplay/survival/round_result.dart';
import '../result_journal_test.dart' show sampleRound;

RoundResult missionRound(String id, {bool won = true}) => RoundResult.fromJson({
  ...sampleRound(id, won: won).toJson(),
  'expedition': {
    'mission': 'signal',
    'collected': won ? 3 : 1,
    'extracted': won,
    'posture': 'seated',
    'boss_kills': 0,
    'medkits_used': 0,
    'dodges': 2,
  },
});
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test(
    'retries do not duplicate rewards; collection reopens and is owner scoped',
    () async {
      final p = ExpeditionProgress('a');
      await p.load([]);
      final r = missionRound('one');
      expect(await p.record(r), contains('Người trở về'));
      expect(await p.record(r), isEmpty);
      expect(p.value('escape'), 1);
      p.outfit = 'jade';
      p.enabled = true;
      await p.save();
      final reopened = ExpeditionProgress('a');
      await reopened.load([r, r]);
      expect(reopened.value('escape'), 1);
      expect(reopened.outfit, 'jade');
      expect(reopened.enabled, true);
      final other = ExpeditionProgress('b');
      await other.load([]);
      expect(other.value('escape'), 0);
      expect(other.lookAvailable('jade'), false);
    },
  );
  test(
    'failure retains collected progress but cannot award an extraction badge',
    () async {
      final p = ExpeditionProgress('a');
      await p.load([]);
      await p.record(missionRound('failed', won: false));
      expect(p.value('explorer'), 1);
      expect(p.value('escape'), 0);
      expect(p.lookAvailable('jade'), false);
    },
  );
  test('server history reconstructs rewards on a fresh device', () async {
    final p = ExpeditionProgress('new-device');
    await p.load([missionRound('a'), missionRound('b'), missionRound('c')]);
    expect(p.value('courier'), 3);
    expect(p.lookAvailable('amber'), true);
    expect(p.bestByMission()['signal.normal.seated'], 900);
  });
  test('corrupt cache is preserved instead of overwritten', () async {
    SharedPreferences.setMockInitialValues({'a': 'corrupt'});
    final p = ExpeditionProgress('a');
    await p.load([]);
    await p.save();
    expect(p.unreadable, true);
    expect((await SharedPreferences.getInstance()).getString('a'), 'corrupt');
  });
}
