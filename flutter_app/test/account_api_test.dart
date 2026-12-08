import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gestureplay/account/api_gateway.dart';
import 'package:gestureplay/account/auth_screen.dart';
import 'package:gestureplay/account/app.dart';
import 'package:gestureplay/account/data_sync.dart';
import 'package:gestureplay/account/result_journal.dart';
import 'package:gestureplay/account/server_page.dart';
import 'package:gestureplay/account/ui.dart';
import 'package:gestureplay/dead_signal/settings.dart';
import 'package:gestureplay/survival/art.dart';
import 'package:gestureplay/survival/painter.dart';
import 'portal_widget_test.dart' show PreviewBridge, keyed;
import 'result_journal_test.dart' show sampleRound;

class MemorySessionStore implements SessionStore {
  String? value;
  bool broken = false;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String text) async {
    if (broken) throw StateError('no storage');
    value = text;
  }

  @override
  Future<void> clear() async {
    value = null;
  }
}

class FakeApi {
  bool offline = false, expired = false;
  final users = <String, Map<String, dynamic>>{};
  final results = <String, Map<String, dynamic>>{};
  final attempts = <String, Map<String, dynamic>>{};
  Map<String, dynamic> settings = SignalSettings().toAccountJson();
  int uploads = 0, pageCalls = 0, logouts = 0;
  Completer<void>? uploadBarrier;
  String name = 'Người thử';
  http.Response json(Object? data, [int code = 200]) => http.Response(
    jsonEncode(data),
    code,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
  Future<http.Response> handle(http.Request r) async {
    if (offline) throw http.ClientException('offline');
    final path = r.url.path;
    if (path == '/api/health') {
      return json({'status': 'ok', 'service': 'gestureplay', 'schema': 2});
    }
    final body = r.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(r.body) as Map<String, dynamic>;
    if (path == '/api/auth/register' || path == '/api/auth/login') {
      final email = body['email'] as String;
      final player = users.putIfAbsent(
        email,
        () => {
          'id': email,
          'display_name': body['display_name'] ?? name,
          'email': email,
        },
      );
      return json({
        'token': 'token-$email',
        'expires_at': DateTime.now()
            .add(const Duration(days: 30))
            .toUtc()
            .toIso8601String(),
        'player': player,
      });
    }
    if (path == '/api/auth/logout') {
      logouts++;
      return http.Response('', 204);
    }
    if (expired) return json({'detail': 'Phiên hết hạn'}, 401);
    final token = r.headers['Authorization'];
    final email = token?.replaceFirst('Bearer token-', '');
    final player = users[email];
    if (player == null) return json({'detail': 'Bạn cần đăng nhập'}, 401);
    if (path == '/api/me') {
      if (r.method == 'PATCH') player['display_name'] = body['display_name'];
      return json(player);
    }
    if (path == '/api/settings') {
      if (r.method == 'PUT') settings = Map.of(body);
      return json(settings);
    }
    if (path == '/api/practice') {
      return json([
        {
          'id': 'move',
          'title': 'Di chuyển',
          'attempts': attempts.length,
          'completed': attempts.values.any((a) => a['completed_at'] != null),
        },
      ]);
    }
    if (path.startsWith('/api/practice/')) {
      attempts[body['id'] as String] = Map.of(body);
      return json({'saved': true});
    }
    if (path == '/api/results') {
      pageCalls++;
      final offset = int.parse(r.url.queryParameters['offset']!);
      final own = results.entries
          .where((e) => e.key.startsWith('$email/'))
          .map((e) => e.value)
          .toList();
      final page = own.skip(offset).take(2).toList();
      return json({
        'items': page,
        'next_offset': offset + 2 < own.length ? offset + 2 : null,
      });
    }
    if (path.startsWith('/api/results/')) {
      uploads++;
      final id = body['id'] as String;
      results.putIfAbsent('$email/$id', () => Map.of(body));
      await uploadBarrier?.future;
      return json({'saved': true, 'id': id});
    }
    if (path == '/api/admin/stats') {
      return json({
        'total_users': users.length,
        'active_users': users.values.where((u) => u['is_active'] != false).length,
        'locked_users': users.values.where((u) => u['is_active'] == false).length,
        'admin_users': users.values.where((u) => u['role'] == 'admin').length,
        'total_games': results.length,
        'total_won': results.values.where((r) => r['won'] == true).length,
        'total_lost': results.values.where((r) => r['won'] != true).length,
        'win_rate': 60.0,
        'total_seconds': 1200.0,
        'total_kills': 42,
        'best_score_easy': 500,
        'best_score_normal': 1000,
      });
    }
    if (path == '/api/admin/users') {
      final items = users.values.map((u) => {
        'id': u['id'],
        'display_name': u['display_name'],
        'email': u['email'],
        'role': u['role'] ?? 'user',
        'is_active': u['is_active'] ?? true,
        'created_at': DateTime.now().toUtc().toIso8601String(),
        'total_games': 3,
        'won_games': 2,
        'practice_completed': 5,
      }).toList();
      return json({'items': items, 'total': items.length});
    }
    if (path.startsWith('/api/admin/users/') && path.endsWith('/status')) {
      final targetId = path.split('/')[4];
      final target = users.values.firstWhere((u) => u['id'] == targetId);
      target['is_active'] = body['is_active'];
      return json(target);
    }
    if (path.startsWith('/api/admin/users/') && path.endsWith('/role')) {
      final targetId = path.split('/')[4];
      final target = users.values.firstWhere((u) => u['id'] == targetId);
      target['role'] = body['role'];
      return json(target);
    }
    if (path == '/api/admin/results') {
      final items = results.values.map((r) => {
        ...r,
        'user_id': email ?? 'user-1',
        'display_name': player['display_name'] ?? 'Người chơi',
        'email': player['email'] ?? 'player@example.com',
      }).toList();
      return json({'items': items, 'total': items.length});
    }
    if (path == '/api/admin/practice') {
      return json({
        'lessons': [
          {'id': 'move', 'title': 'Di chuyển', 'sort_order': 1, 'completed_users': 1, 'total_attempts': 2},
        ],
        'users': [
          {'id': email, 'display_name': player['display_name'], 'email': player['email'], 'completed_lessons': 1, 'total_attempts': 2},
        ],
      });
    }
    return json({'detail': 'missing'}, 404);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('account URLs allow private Wi-Fi HTTP and require HTTPS remotely', () {
    expect(
      ApiAccountGateway.normalizeUrl(' http://192.168.1.7:8000/ '),
      'http://192.168.1.7:8000',
    );
    expect(
      ApiAccountGateway.normalizeUrl('https://game.example.com'),
      'https://game.example.com',
    );
    for (final url in [
      'http://game.example.com',
      'http://10.0.0.1.evil.test',
      'https://a:b@host',
      'file:///data',
      'https://host?token=secret',
    ]) {
      expect(
        () => ApiAccountGateway.normalizeUrl(url),
        throwsA(isA<AccountFailure>()),
      );
    }
  });

  test(
    'real gateway restores a persisted login, profile and paginated history',
    () async {
      final api = FakeApi(), store = MemorySessionStore();
      final first = ApiAccountGateway(
        client: MockClient(api.handle),
        store: store,
      );
      addTearDown(first.dispose);
      final p = await first.signUp('Lan', 'lan@example.com', 'Game1234!');
      await first.rename('Lan mới');
      for (var i = 0; i < 5; i++) {
        await first.saveResult(sampleRound('round-$i'), playerId: p.id);
      }
      final second = ApiAccountGateway(
        client: MockClient(api.handle),
        store: store,
      );
      addTearDown(second.dispose);
      await second.initialize();
      final restored = await second.restoreSession();
      expect(restored!.displayName, 'Lan mới');
      expect(await second.history(), hasLength(5));
      expect(api.pageCalls, 3);
      expect(store.value, isNot(contains('Game1234!')));
      expect(await first.history(), hasLength(5));
    },
  );

  test(
    'offline reopen keeps the signed-in player and cached pending rounds, then retries once',
    () async {
      final api = FakeApi(), store = MemorySessionStore();
      final g = ApiAccountGateway(client: MockClient(api.handle), store: store);
      addTearDown(g.dispose);
      final player = await g.signIn('lan@example.com', 'Game1234!');
      final journal = ResultJournal(
        playerId: player.id,
        preview: false,
        gateway: g,
      );
      await journal.load();
      api.offline = true;
      await journal.add(sampleRound('offline-round'));
      expect(journal.entry('offline-round')!.state, ResultSaveState.failed);
      journal.dispose();
      final reopened = ApiAccountGateway(
        client: MockClient(api.handle),
        store: store,
      );
      addTearDown(reopened.dispose);
      expect((await reopened.restoreSession())!.id, player.id);
      expect(reopened.offline, true);
      final next = ResultJournal(
        playerId: player.id,
        preview: false,
        gateway: reopened,
      );
      addTearDown(next.dispose);
      await next.load();
      expect(next.records, hasLength(1));
      api.offline = false;
      await next.sync();
      await next.sync();
      expect(next.entry('offline-round')!.state, ResultSaveState.saved);
      expect(api.results, hasLength(1));
      expect(api.uploads, 1);
      await reopened.signOut();
      expect(store.value, isNull);
      expect(api.logouts, 1);
    },
  );

  test(
    'a revoked session returns to sign-in and offline logout still clears local credentials',
    () async {
      final api = FakeApi(), store = MemorySessionStore();
      final g = ApiAccountGateway(client: MockClient(api.handle), store: store);
      addTearDown(g.dispose);
      await g.signIn('lan@example.com', 'Game1234!');
      api.expired = true;
      await expectLater(g.history(), throwsA(isA<AccountFailure>()));
      expect(g.needsSignIn, true);
      expect(store.value, isNull);
      api.expired = false;
      await g.signIn('lan@example.com', 'Game1234!');
      api.offline = true;
      await g.signOut();
      expect(store.value, isNull);
      expect(g.player, isNull);
      expect(g.notice, contains('Đã đăng xuất trên thiết bị'));
    },
  );

  test(
    'late responses and queued results cannot be uploaded as a different account',
    () async {
      final api = FakeApi(), store = MemorySessionStore();
      final g = ApiAccountGateway(client: MockClient(api.handle), store: store);
      addTearDown(g.dispose);
      final a = await g.signIn('a@example.com', 'Game1234!');
      api.uploadBarrier = Completer<void>();
      final pending = g.saveResult(sampleRound('late'), playerId: a.id);
      final rejected = expectLater(pending, throwsA(isA<AccountFailure>()));
      await Future<void>.delayed(Duration.zero);
      await g.signOut();
      await g.signIn('b@example.com', 'Game1234!');
      api.uploadBarrier!.complete();
      await rejected;
      await expectLater(
        g.saveResult(sampleRound('a-queue'), playerId: a.id),
        throwsA(isA<AccountFailure>()),
      );
      expect(await g.history(), isEmpty);
    },
  );

  test(
    'cannot silently claim login success when secure session storage fails',
    () async {
      final api = FakeApi(), store = MemorySessionStore()..broken = true;
      final g = ApiAccountGateway(client: MockClient(api.handle), store: store);
      addTearDown(g.dispose);
      await expectLater(
        g.signIn('a@example.com', 'Game1234!'),
        throwsA(isA<AccountFailure>()),
      );
      expect(g.player, isNull);
      expect(api.logouts, 1);
    },
  );

  test(
    'settings and practice survive offline/reopen and retries use stable attempt IDs',
    () async {
      final api = FakeApi();
      final g = ApiAccountGateway(
        client: MockClient(api.handle),
        store: MemorySessionStore(),
      );
      addTearDown(g.dispose);
      await g.signIn('lan@example.com', 'Game1234!');
      var settings = SignalSettings(storageKey: 'lan');
      var sync = AccountDataSync(
        gateway: g,
        settings: settings,
        storageKey: 'lan.outbox',
      );
      await sync.load();
      await sync.sync(pull: true);
      api.offline = true;
      settings.music = .4;
      await settings.save();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await sync.recordPractice('move', false);
      await sync.recordPractice('move', true);
      expect(sync.pendingCount, 2);
      sync.dispose();
      settings = SignalSettings(storageKey: 'lan');
      await settings.load();
      sync = AccountDataSync(
        gateway: g,
        settings: settings,
        storageKey: 'lan.outbox',
      );
      addTearDown(sync.dispose);
      await sync.load();
      expect(settings.music, .4);
      expect(sync.pendingCount, 2);
      api.offline = false;
      await sync.sync(pull: true);
      await sync.sync();
      expect(sync.pendingCount, 0);
      expect(api.settings['music'], .4);
      expect(api.attempts, hasLength(1));
      expect(api.attempts.values.single['completed_at'], isNotNull);
      expect(sync.progress.single['completed'], true);
    },
  );

  for (final size in [
    const Size(1280, 800),
    const Size(844, 390),
    const Size(390, 844),
  ]) {
    testWidgets('live login and server connection pages fit $size', (t) async {
      await t.binding.setSurfaceSize(size);
      addTearDown(() => t.binding.setSurfaceSize(null));
      final api = FakeApi();
      final g = ApiAccountGateway(
        client: MockClient(api.handle),
        store: MemorySessionStore(),
      );
      addTearDown(g.dispose);
      await t.pumpWidget(
        MaterialApp(
          theme: portalTheme(),
          home: AuthScreen(
            gateway: g,
            onAuthenticated: (_) async {},
            onPreview: () async {},
          ),
        ),
      );
      await keyed(t, 'auth-server');
      expect(find.byType(AccountServerPage), findsOneWidget);
      await keyed(t, 'account-server-check');
      expect(
        find.textContaining('Đã kết nối máy chủ và PostgreSQL'),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets(
    'a signed-in real gateway records a game, restores after reopen and isolates logout',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final api = FakeApi(), store = MemorySessionStore();
      final g = ApiAccountGateway(client: MockClient(api.handle), store: store);
      addTearDown(g.dispose);
      final art = (await t.runAsync(TownArt.load))!, hand = PreviewBridge();
      addTearDown(() {
        hand.dispose();
        art.dispose();
      });
      await t.pumpWidget(
        GesturePlayApp(gateway: g, art: art, bridge: hand, audioEnabled: false),
      );
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('auth-email')),
        'lan@example.com',
      );
      await t.enterText(
        find.byKey(const ValueKey('auth-password')),
        'Game1234!',
      );
      await keyed(t, 'auth-submit');
      await t.pump();
      await keyed(t, 'town-start');
      final game = t
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((p) => p.painter)
          .whereType<TownPainter>()
          .first
          .model;
      game.hurt(1000, isHazard: true);
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(api.results, hasLength(1));
      expect(find.byKey(const ValueKey('result-save-saved')), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      final next = ApiAccountGateway(
        client: MockClient(api.handle),
        store: store,
      );
      addTearDown(next.dispose);
      await t.pumpWidget(
        GesturePlayApp(
          gateway: next,
          art: art,
          bridge: hand,
          audioEnabled: false,
        ),
      );
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await keyed(t, 'menu-history');
      expect(find.text('Lịch sử sinh tồn'), findsOneWidget);
      expect(
        find.byKey(ValueKey('history-card-${api.results.values.single['id']}')),
        findsOneWidget,
      );
      await t.pumpWidget(const SizedBox.shrink());
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'admin user sees admin dashboard button and accesses admin tabs',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final api = FakeApi(), store = MemorySessionStore();
      final gateway = ApiAccountGateway(
        client: MockClient(api.handle),
        store: store,
      );
      addTearDown(gateway.dispose);
      final art = (await t.runAsync(TownArt.load))!, hand = PreviewBridge();
      addTearDown(() {
        hand.dispose();
        art.dispose();
      });

      // Register user then set role to admin
      await gateway.signUp('Quản trị viên', 'admin@example.com', 'Admin1234!');
      api.users['admin@example.com']!['role'] = 'admin';

      // Restore session to refresh profile with role=admin
      await gateway.restoreSession();
      expect(gateway.player?.isAdmin, true);

      await t.pumpWidget(
        GesturePlayApp(
          gateway: gateway,
          art: art,
          bridge: hand,
          audioEnabled: false,
        ),
      );
      await t.pump();
      await t.pump(const Duration(seconds: 1));

      // Admin button should be visible
      expect(find.byKey(const ValueKey('menu-admin')), findsOneWidget);

      // Tap admin button
      await keyed(t, 'menu-admin');
      await t.pump();
      await t.pump(const Duration(seconds: 1));

      // Check admin dashboard title and tabs
      expect(find.text('Quản Trị Hệ Thống (Admin)'), findsOneWidget);
      expect(find.text('Thống kê'), findsOneWidget);
      expect(find.text('Người chơi'), findsOneWidget);
      expect(find.text('Lượt chơi'), findsOneWidget);
      expect(find.text('Thực hành'), findsOneWidget);

      // Verify stats rendered
      expect(find.text('Tổng tài khoản'), findsOneWidget);

      await t.pumpWidget(const SizedBox.shrink());
      expect(t.takeException(), isNull);
    },
  );
}
