import 'dart:async';
import 'package:flutter/material.dart';
import '../dead_signal/settings.dart';
import '../services/hand_bridge.dart';
import '../survival/app.dart';
import '../survival/art.dart';
import '../survival/round_result.dart';
import 'auth_screen.dart';
import 'connection_page.dart';
import 'models.dart';
import 'player_pages.dart';
import 'result_journal.dart';
import 'result_widgets.dart';
import 'ui.dart';
import 'api_gateway.dart';
import 'data_sync.dart';
import 'admin_page.dart';

class GesturePlayApp extends StatelessWidget {
  const GesturePlayApp({
    super.key,
    this.gateway = const PendingAccountGateway(),
    this.bridge,
    this.art,
    this.audioEnabled = true,
  });
  final AccountGateway gateway;
  final HandBridge? bridge;
  final TownArt? art;
  final bool audioEnabled;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'GesturePlay — DEAD SIGNAL',
    debugShowCheckedModeBanner: false,
    theme: portalTheme(),
    home: _AccountGate(
      gateway: gateway,
      bridge: bridge,
      art: art,
      audioEnabled: audioEnabled,
    ),
  );
}

class _AccountGate extends StatefulWidget {
  const _AccountGate({
    required this.gateway,
    this.bridge,
    this.art,
    required this.audioEnabled,
  });
  final AccountGateway gateway;
  final HandBridge? bridge;
  final TownArt? art;
  final bool audioEnabled;
  @override
  State<_AccountGate> createState() => _AccountGateState();
}

class _AccountGateState extends State<_AccountGate>
    with WidgetsBindingObserver {
  late final hand = widget.bridge ?? HandBridge();
  PlayerProfile? _player;
  SignalSettings? _settings;
  TownArt? _art;
  ResultJournal? _journal;
  AccountDataSync? _dataSync;
  Timer? _syncTimer;
  bool _restoring = false;
  bool _loggingOut = false;
  String? _startupError;
  ApiAccountGateway? get _api => widget.gateway is ApiAccountGateway
      ? widget.gateway as ApiAccountGateway
      : null;
  @override
  void initState() {
    super.initState();
    _art = widget.art;
    WidgetsBinding.instance.addObserver(this);
    _api?.addListener(_sessionChanged);
    if (_api != null) {
      _restoring = true;
      unawaited(_restore());
    }
  }

  Future<void> _restore() async {
    try {
      await _api!.initialize();
      final player = await _api!.restoreSession();
      if (player != null && mounted) await _enter(player);
    } catch (_) {
      _startupError =
          'Chưa khôi phục được phiên đăng nhập. Bạn có thể đăng nhập lại hoặc chơi trải nghiệm.';
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  void _sessionChanged() {
    if (!mounted || _api?.needsSignIn != true || _player == null) return;
    hand.stop();
    _syncTimer?.cancel();
    _dataSync?.dispose();
    _journal?.dispose();
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() {
      _player = null;
      _settings = null;
      _journal = null;
      _dataSync = null;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_journal?.sync() ?? Future.value());
      unawaited(_dataSync?.sync() ?? Future.value());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _api?.removeListener(_sessionChanged);
    _syncTimer?.cancel();
    _dataSync?.dispose();
    hand.stop();
    _journal?.dispose();
    if (widget.bridge == null) hand.dispose();
    if (widget.art == null) _art?.dispose();
    super.dispose();
  }

  Future<void> _enter(PlayerProfile profile) async {
    // Keep existing preview camera/sensitivity settings when updating the APK.
    final prefix = _api == null || profile.preview
        ? 'player.${profile.id}'
        : 'player.${_api!.storageScope}.${profile.id}';
    final settings = SignalSettings(storageKey: '$prefix.signal');
    await settings.load();
    AccountDataSync? sync;
    if (!profile.preview && widget.gateway is AccountDataGateway) {
      sync = AccountDataSync(
        gateway: widget.gateway as AccountDataGateway,
        settings: settings,
        storageKey: '$prefix.account-data.v1',
      );
      await sync.load();
      if (_api?.offline != true) await sync.sync(pull: true);
    }
    if (!profile.preview && _api != null && _api!.player?.id != profile.id) {
      sync?.dispose();
      throw const AccountFailure(
        'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
      );
    }
    final art = _art ?? await TownArt.load();
    if (!mounted) {
      sync?.dispose();
      if (_art == null && widget.art == null) art.dispose();
      return;
    }
    _art = art;
    final journal = ResultJournal(
      playerId: profile.id,
      preview: profile.preview,
      gateway: widget.gateway,
      storage: PreferenceResultStorage(prefix),
    );
    await journal.load(refreshRemote: false);
    if (!mounted) {
      journal.dispose();
      sync?.dispose();
      return;
    }
    _journal?.dispose();
    _dataSync?.dispose();
    _syncTimer?.cancel();
    setState(() {
      _art = art;
      _player = profile;
      _settings = settings;
      _journal = journal;
      _dataSync = sync;
      _startupError = null;
    });
    journal.startAutoSync();
    if (sync != null) {
      _syncTimer = Timer.periodic(const Duration(seconds: 20), (_) {
        if (sync!.pendingCount > 0) unawaited(sync.sync());
      });
    }
  }

  Future<void> _page(Widget page) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) setState(() {});
  }

  Future<void> _logout() async {
    if (_loggingOut) return;
    _loggingOut = true;
    hand.stop();
    try {
      if (_player?.preview != true) await widget.gateway.signOut();
    } catch (_) {
      _loggingOut = false;
      rethrow;
    }
    if (!mounted) return;
    _syncTimer?.cancel();
    _dataSync?.dispose();
    _journal?.dispose();
    setState(() {
      _player = null;
      _settings = null;
      _journal = null;
      _dataSync = null;
      _loggingOut = false;
    });
  }

  Future<PlayerProfile> _rename(String name) async {
    final player = _player!;
    final updated = player.preview
        ? player.renamed(name)
        : await widget.gateway.rename(name);
    if (mounted && _player?.id == player.id) setState(() => _player = updated);
    return updated;
  }

  void _result(RoundResult result) {
    final journal = _journal;
    if (journal != null) unawaited(journal.add(result));
  }

  @override
  Widget build(BuildContext context) {
    if (_restoring) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('Đang mở hồ sơ người chơi…'),
            ],
          ),
        ),
      );
    }
    final player = _player;
    if (player == null) {
      if (_startupError != null && _api != null) _api!.notice = _startupError;
      return AuthScreen(
        gateway: widget.gateway,
        onAuthenticated: _enter,
        onPreview: () => _enter(
          const PlayerProfile(
            id: 'preview',
            displayName: 'Người giữ tín hiệu',
            preview: true,
          ),
        ),
      );
    }
    return SurvivalApp(
      audioEnabled: widget.audioEnabled,
      bridge: hand,
      settings: _settings,
      art: _art,
      stopBridgeOnDispose: false,
      playerName: player.displayName,
      previewAccount: player.preview,
      results: _journal,
      onResultDetails: (result) =>
          _page(RoundDetailPage(result: result, journal: _journal)),
      onProfile: () => _page(
        ProfilePage(
          profile: player,
          records: _journal!.records,
          journal: _journal,
          dataSync: _dataSync,
          serverUrl: _api?.serverUrl,
          onRename: _rename,
        ),
      ),
      onHistory: () => _page(
        HistoryPage(
          records: _journal!.records,
          preview: player.preview,
          journal: _journal,
        ),
      ),
      onConnection: () =>
          _page(ConnectionPage(hand: hand, settings: _settings!)),
      onPractice: () => _page(
        SurvivalApp(
          audioEnabled: widget.audioEnabled,
          bridge: hand,
          settings: _settings,
          art: _art,
          practice: true,
          previewAccount: player.preview,
          results: _journal,
          onResult: _result,
          onResultDetails: (result) =>
              _page(RoundDetailPage(result: result, journal: _journal)),
          onPracticeProgress: (lesson, completed) => unawaited(
            _dataSync?.recordPractice(lesson, completed) ?? Future.value(),
          ),
          stopBridgeOnDispose: false,
        ),
      ),
      onLogout: _logout,
      onResult: _result,
      isAdmin: player.isAdmin,
      onAdmin: player.isAdmin && widget.gateway is AdminGateway
          ? () => _page(
              AdminDashboardPage(
                gateway: widget.gateway,
                currentAdminId: player.id,
              ),
            )
          : null,
    );
  }
}
