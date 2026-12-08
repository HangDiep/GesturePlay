import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FontFeature, ViewFocusEvent, ViewFocusState;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../dead_signal/audio.dart';
import '../account/result_journal.dart';
import '../account/result_widgets.dart';
import '../dead_signal/hand_preview.dart';
import '../dead_signal/settings.dart';
import '../exploration/model.dart';
import '../exploration/world.dart';
import '../services/hand_bridge.dart';
import '../services/vision_performance_panel.dart';
import '../services/vision_metrics.dart';
import 'art.dart';
import 'hand_input.dart';
import 'hand_preview.dart';
import 'painter.dart';
import 'rules.dart';
import 'practice.dart';
import 'round_result.dart';
import '../expedition/mission.dart';
import '../expedition/tracking_guard.dart';
import '../expedition/progress.dart';
import '../expedition/page.dart';
import '../expedition/assist.dart';
import '../expedition/motion.dart';
import '../expedition/motion_setup.dart';

const _ink = Color(0xff0b171d),
    _cream = Color(0xffeee7d6),
    _muted = Color(0xffa3b1af),
    _gold = Color(0xffdeb779),
    _teal = Color(0xff72c7bc);

class SurvivalApp extends StatefulWidget {
  const SurvivalApp({
    super.key,
    this.bridge,
    this.motionBridge,
    this.settings,
    this.art,
    this.audioEnabled = true,
    this.playerName,
    this.previewAccount = false,
    this.onProfile,
    this.onHistory,
    this.onConnection,
    this.onPractice,
    this.onLogout,
    this.onAdmin,
    this.isAdmin = false,
    this.onResult,
    this.onPracticeProgress,
    this.onResultDetails,
    this.results,
    this.practice = false,
    this.stopBridgeOnDispose = true,
  });
  final HandBridge? bridge;
  final MotionBridge? motionBridge;
  final SignalSettings? settings;
  final TownArt? art;
  final bool audioEnabled;
  final String? playerName;
  final bool previewAccount, practice, stopBridgeOnDispose;
  final Future<void> Function()? onProfile,
      onHistory,
      onConnection,
      onPractice,
      onLogout,
      onAdmin;
  final bool isAdmin;
  final ValueChanged<RoundResult>? onResult;
  final void Function(String lesson, bool completed)? onPracticeProgress;
  final Future<void> Function(RoundResult)? onResultDetails;
  final ResultJournal? results;
  @override
  State<SurvivalApp> createState() => _SurvivalAppState();
}

class _SurvivalAppState extends State<SurvivalApp>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _navigator = GlobalKey<NavigatorState>();
  final _scene = GlobalKey();
  final _keys = <LogicalKeyboardKey>{};
  final _handInput = TownHandInput();
  late final HandBridge hand;
  late final SignalSettings settings;
  late final ExpeditionProgress _expedition;
  late final MotionBridge _motion;
  final _motionControl = MotionControl();
  final _trackingGuard = TrackingGuard();
  bool _bodyEntry = false, _startingBody = false;
  int _bodyStartGeneration = 0;
  bool get _showBodyCamera => _bodyMode && !_bodyEntry;
  bool _bodyMode = false, _preparingBody = false, _bodyAwaitingRelease = false;
  List<String> _newBadges = [];
  late final SignalAudio audio;
  late final Ticker _ticker;
  late final ExplorationModel _preview;
  TownArt? _art;
  ExplorationModel? _model;
  PracticeCoach? _coach;
  bool _survivalFromPractice = false;
  bool get _practiceMode => widget.practice && !_survivalFromPractice;
  double get _entryHoldSeconds => _practiceMode || !_twoHandMode
      ? TownHandInput.practiceFistSeconds
      : TownHandInput.startFistSeconds;
  double get _resumeHoldSeconds => _twoHandMode
      ? TownHandInput.startFistSeconds
      : TownHandInput.practiceFistSeconds;
  bool get _handsOpen => _twoHandMode
      ? hand.twoHandsOpen
      : hand.valid && hand.ready && hand.latest?.open == true;
  bool _reportedResult = false;
  String? _roundId;
  DateTime? _roundStarted;
  RoundResult? _completedResult;
  TownDifficulty get _difficulty => settings.townDifficulty == 'easy'
      ? TownDifficulty.easy
      : TownDifficulty.normal;
  Duration _last = Duration.zero;
  bool _handMode = false,
      _twoHandMode = false,
      _mouseFire = false,
      _touchFire = false,
      _music = false,
      _reducedEffects = false,
      _mapOpen = false,
      _bagOpen = false,
      _awaitingTwoHands = false,
      _awaitingResume = false,
      _mapWasPlaying = false;
  Offset _touchMove = Offset.zero;
  Offset? _mouseAt;
  String _error = '', _hint = '';
  int _soundSerial = 0, _howlSerial = 0, _magicSerial = 0, _seed = 42;
  double _clock = 0;

  @override
  void initState() {
    super.initState();
    hand = widget.bridge ?? HandBridge();
    settings = widget.settings ?? SignalSettings();
    _expedition = ExpeditionProgress('${settings.storageKey}.expedition.v1');
    _motion =
        widget.motionBridge ?? MotionBridge(android: hand.usesPhoneCamera);
    unawaited(_loadExpedition());
    hand.cameraIndex = settings.cameraIndex;
    hand.backend = settings.backend;
    hand.accelerator = settings.handAccelerator;
    audio = SignalAudio(settings, enabled: widget.audioEnabled);
    _reducedEffects = settings.reducedEffects;
    _handInput.swapHands = settings.swapHands;
    _handInput.pauseOnLostHand = false;
    if (widget.settings != null && settings.controlMode != 'keyboard') {
      _handMode = true;
      _twoHandMode = settings.controlMode == 'twoHands';
      _handInput.twoHands = _twoHandMode;
      if (!_twoHandMode) {
        _bodyMode = true;
        _bodyEntry = true;
        unawaited(hand.start());
        hand.setPreview(true);
        _motionControl.pauseOnLost = false;
      } else {
        unawaited(hand.start());
        hand.setPreview(true);
      }
    }
    _preview = ExplorationModel(FieldMap.town, survival: true)
      ..player = const Offset(1100, 1260)
      ..aim = const Offset(1300, 1150)
      ..facing = -.3;
    _preview.spawn(CreatureKind.runner, at: const Offset(1250, 1110));
    _preview.spawn(CreatureKind.jammer, at: const Offset(1090, 960));
    _preview.spawn(CreatureKind.boss, at: const Offset(1190, 820));
    if (widget.practice) _preview.enemies.clear();
    _art = widget.art;
    if (_art == null) unawaited(_loadArt());
    if (widget.settings == null) unawaited(_loadSettings());
    // The game ticker already reads the latest packet each display frame.
    // Avoid an extra full UI rebuild for every Android recognition result.
    if (!hand.usesLocalCamera) hand.addListener(_handChanged);
    HardwareKeyboard.instance.addHandler(_key);
    WidgetsBinding.instance.addObserver(this);
    _ticker = createTicker(_tick)..start();
  }

  Future<void> _loadArt() async {
    setState(() => _error = '');
    try {
      final art = await TownArt.load();
      if (!mounted) {
        art.dispose();
        return;
      }
      setState(() => _art = art);
    } on Object {
      if (mounted) {
        setState(
          () => _error = 'Không tải được hình ảnh thị trấn. Hãy thử tải lại.',
        );
      }
    }
  }

  Future<void> _loadSettings() async {
    try {
      await settings.load();
    } on Object {
      /* Use session defaults. */
    }
    if (!mounted) return;
    hand.cameraIndex = settings.cameraIndex;
    hand.backend = settings.backend;
    hand.accelerator = settings.handAccelerator;
    _handInput.swapHands = settings.swapHands;
    _reducedEffects = settings.reducedEffects;
    _syncHandPreview();
    setState(() {});
  }

  Future<void> _saveSettings() async {
    try {
      await settings.save();
    } on Object {
      /* Keep settings for this session. */
    }
  }

  Future<void> _loadExpedition() async {
    await _expedition.load(widget.results?.records ?? []);
    if (mounted) setState(() {});
  }

  Future<void> _openExpedition() async {
    _expedition.merge(widget.results?.records ?? []);
    await _navigator.currentState!.push<void>(
      MaterialPageRoute(builder: (_) => ExpeditionPage(progress: _expedition)),
    );
    if (mounted) setState(() {});
  }

  Future<void> _showVisionPerformance() async {
    final wasPlaying = _model?.active == true;
    if (wasPlaying) _pause();
    await showDialog<void>(
      context: _navigator.currentContext!,
      builder: (context) => AlertDialog(
        title: const Text('Thông số nhận diện'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: AnimatedBuilder(
              animation: _showBodyCamera ? _motion : hand,
              builder: (_, _) => VisionPerformancePanel(
                data: _showBodyCamera ? _motion.telemetry : hand.latest?.data,
                pointerSensitivity: _showBodyCamera
                    ? null
                    : settings.sensitivity,
                movementSensitivity: _showBodyCamera
                    ? null
                    : settings.movementSensitivity *
                          (_expedition.enabled ? _expedition.comfort : 1),
                fresh: _showBodyCamera
                    ? _motion.hasFreshResult
                    : hand.hasFreshResult,
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  Future<void> _awardExpedition(RoundResult result) async {
    final badges = await _expedition.record(result);
    if (mounted) setState(() => _newBadges = badges);
  }

  Future<void> _prepareMotion({required bool retry}) async {
    if (_preparingBody) return;
    _preparingBody = true;
    _model?.pause();
    try {
      if (!await hand.releaseCamera()) {
        if (mounted) {
          setState(
            () => _hint = 'Camera tay chưa dừng. Đợi vài giây rồi thử lại.',
          );
        }
        return;
      }
      if (!mounted) return;
      setState(() => _handMode = false);
      _motion.accelerator = settings.handAccelerator;
      final accepted = await _navigator.currentState!.push<bool>(
        MaterialPageRoute(
          builder: (_) => MotionSetupPage(
            source: _motion,
            control: _motionControl,
            cameraIndex: settings.cameraIndex,
          ),
        ),
      );
      if (!mounted) return;
      if (accepted == true && _motion.fresh && _motionControl.calibrated) {
        _bodyMode = true;
        _motionControl.pauseOnLost = false;
        unawaited(_motion.setPreview(false));
        _start(retry: retry);
      } else {
        await _motion.stop();
      }
    } finally {
      _preparingBody = false;
    }
  }

  Future<void> _openPortal(Future<void> Function() action) async {
    _clearInput();
    _handInput.reset();
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _hint = 'Chưa mở được mục này. Hãy thử lại.');
    }
    if (!mounted) return;
    _reducedEffects = settings.reducedEffects;
    final current = !_handMode
        ? 'keyboard'
        : _twoHandMode
        ? 'twoHands'
        : 'oneHand';
    if (_model == null && current != settings.controlMode) {
      _setHand(
        settings.controlMode != 'keyboard',
        twoHands: settings.controlMode == 'twoHands',
      );
    } else {
      setState(() {});
    }
    _handInput.reset();
    if (_handMode) _handInput.blockHeldFist(hand);
  }

  Widget _portalButton(
    String label,
    IconData icon,
    Future<void> Function()? action,
    String key,
  ) => OutlinedButton.icon(
    key: ValueKey(key),
    style: OutlinedButton.styleFrom(
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    ),
    onPressed: action == null ? null : () => _openPortal(action),
    icon: Icon(icon, size: 17),
    label: Text(label),
  );

  void _handChanged() {
    if (mounted && _handMode) setState(() {});
  }

  void _syncHandPreview() {
    if (_showBodyCamera) unawaited(_motion.setPreview(_model?.active != true));
    final visible =
        _handMode &&
        (!hand.usesPhoneCamera ||
            _model?.active != true ||
            settings.inGameCamera);
    if (hand.previewEnabled != visible) hand.setPreview(visible);
  }

  void _tick(Duration time) {
    // Leave CPU/GPU time for the recognizer on a phone. Simulation uses the
    // accumulated elapsed time, so a 30 Hz draw budget does not slow the game.
    if ((_handMode || _bodyMode) &&
        hand.usesPhoneCamera &&
        time > _last &&
        (time - _last).inMicroseconds < 30000) {
      return;
    }
    _handInput.swapHands = settings.swapHands;
    _handInput.movementSensitivity =
        settings.movementSensitivity *
        (_expedition.enabled && _expedition.posture == 'seated'
            ? _expedition.comfort
            : 1);
    _handInput.pointerSensitivity = settings.sensitivity;
    _motionControl.movementSensitivity =
        settings.movementSensitivity *
        (_expedition.posture == 'seated' ? _expedition.comfort : 1);
    final dt = ((time - _last).inMicroseconds / 1000000).clamp(0.0, .1);
    _last = time;
    _clock += dt;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    var m = _model;
    if (_bodyMode &&
        m?.phase == FieldPhase.paused &&
        !_bodyEntry &&
        !_startingBody &&
        _navigator.currentState?.canPop() != true) {
      _bodyEntry = true;
      _handMode = true;
      _bodyAwaitingRelease = false;
      _handInput.reset();
      unawaited(_openBodyEntry());
    }
    if (_bodyMode &&
        _bodyAwaitingRelease &&
        _motion.fresh &&
        !_motion.frame!.joined) {
      _bodyAwaitingRelease = false;
      _model?.resume();
      _hint = '';
    }
    if (_bodyMode &&
        !_bodyEntry &&
        !_startingBody &&
        m?.phase == FieldPhase.paused &&
        !_bodyAwaitingRelease &&
        _navigator.currentState?.canPop() != true &&
        _motionControl.confirm(_motion, dt)) {
      if (_mapOpen) {
        _closeMap();
      } else if (_bagOpen) {
        _closeBag();
      } else {
        _resume();
      }
    }
    if (_awaitingTwoHands && _handsOpen) {
      _resume();
      m = _model;
    }
    final wheel = _handInput.wheelOpen || _handInput.waitingRelease;
    // A fist starts or resumes the selected mode. Practice only exits through
    // an explicit survival button, never through a gesture while training.
    if (_handMode &&
        (!_bodyMode || _bodyEntry) &&
        !_startingBody &&
        !_awaitingTwoHands &&
        (!wheel && (m == null || !m.active)) &&
        _navigator.currentState?.canPop() != true) {
      final useRightFist =
          m == null || m.phase == FieldPhase.paused && !_bagOpen && !_mapOpen;
      if (useRightFist
          ? _handInput.startConfirm(
              hand,
              dt,
              holdSeconds: m == null ? _entryHoldSeconds : _resumeHoldSeconds,
            )
          : _twoHandMode && _handInput.menuConfirm(hand, dt)) {
        if (m == null || m.finished) {
          _start(retry: m != null, byGesture: true);
        } else if (_bagOpen) {
          _closeBag();
        } else if (_mapOpen) {
          _closeMap();
        } else {
          _resume();
        }
        m = _model;
      }
    }
    if (m != null) {
      final tracked = _bodyMode
          ? _motion.fresh
          : (_twoHandMode ? hand.twoHandsReady : hand.ready);
      if (_trackingGuard.update(
        active: m.active && (_handMode || _bodyMode),
        tracked: tracked,
        dt: dt,
      )) {
        _pause();
        _hint =
            'Đã tạm nghỉ vì mất nhận diện. Hạ tay thư giãn; đưa lại vào camera rồi xác nhận để chơi tiếp.';
      }
      final wasActive = m.active;
      if (_bodyMode && m.active) {
        _motionControl.apply(m, _motion, dt);
      } else if (_handMode &&
          (m.active || _handInput.wheelOpen || _handInput.waitingRelease)) {
        _handInput.apply(m, hand, dt);
        switch (_handInput.takeUiAction()) {
          case 9:
            _openBag();
          case 10:
            _openMap();
          case 11:
            _pause();
        }
      } else if (m.active && !_handMode) {
        bool down(LogicalKeyboardKey key) => _keys.contains(key);
        m.movement =
            Offset(
              (down(LogicalKeyboardKey.keyD) ||
                          down(LogicalKeyboardKey.arrowRight)
                      ? 1.0
                      : 0) -
                  (down(LogicalKeyboardKey.keyA) ||
                          down(LogicalKeyboardKey.arrowLeft)
                      ? 1.0
                      : 0),
              (down(LogicalKeyboardKey.keyS) ||
                          down(LogicalKeyboardKey.arrowDown)
                      ? 1.0
                      : 0) -
                  (down(LogicalKeyboardKey.keyW) ||
                          down(LogicalKeyboardKey.arrowUp)
                      ? 1.0
                      : 0),
            ) +
            _touchMove;
        m.movement = TownView.movement(m.movement);
        m.sprinting =
            down(LogicalKeyboardKey.shiftLeft) ||
            down(LogicalKeyboardKey.shiftRight);
        m.firing = _mouseFire || _touchFire || down(LogicalKeyboardKey.keyF);
        _updateMouseAim(m);
      }
      if (!_bodyMode &&
          m.expedition != null &&
          m.active &&
          (_bodyMode || _expedition.assist) &&
          (_bodyMode &&
                  _motion.fresh &&
                  _motionControl.aiming &&
                  !_motion.frame!.joined ||
              _handMode &&
                  !_handInput.wheelOpen &&
                  !_handInput.waitingRelease &&
                  hand.valid &&
                  hand.ready &&
                  !hand.latest!.flag('fist') &&
                  !hand.latest!.flag('fist_pending'))) {
        if (!_twoHandMode &&
            !_bodyMode &&
            _handInput.center != null &&
            hand.latest?.palm != null) {
          aimWithPalm(
            m,
            (hand.latest!.palm! - _handInput.center!) * _expedition.comfort,
          );
        }
        applyExpeditionAssist(m, allowed: true);
      }
      if ((_handMode || _bodyMode) && !tracked) {
        m.movement = Offset.zero;
        m.firing = false;
      }
      m.update(dt);
      if (_practiceMode && m.active && _coach != null) {
        if (_coach!.update(m, dt)) {
          _clearInput();
          _handInput.reset();
        }
        m.message = _coach!.captionFor(
          singleHand: _handMode && !_twoHandMode,
          handMode: _handMode,
          touch: hand.usesPhoneCamera,
        );
        m.messageFor = 1;
      }
      if (m.finished && !_practiceMode && !_reportedResult) {
        _reportedResult = true;
        _completedResult = RoundResult(
          id: _roundId!,
          playedAt: _roundStarted!,
          endedAt: DateTime.now(),
          won: m.phase == FieldPhase.won,
          seconds: m.elapsed,
          score: m.score,
          kills: m.kills,
          cores: m.cores,
          shots: m.shots,
          hits: m.hits,
          health: m.health,
          weapon: m.gun.name,
          ammo: m.ammo,
          reserve: m.reserve,
          medkits: m.medkits,
          difficulty: m.difficulty.label,
          controls: _bodyMode
              ? 'Cơ thể + 1 Tay'
              : _twoHandMode
              ? 'Hai tay'
              : 'Bàn phím / cảm ứng',
          reason: m.deathReason,
          expedition: m.expedition?.summary(_bodyMode ? 'active' : 'seated'),
        );
        if (m.expedition != null) {
          unawaited(_awardExpedition(_completedResult!));
        }
        widget.onResult?.call(_completedResult!);
        if (_bodyMode) {
          _bodyEntry = true;
          unawaited(_openBodyEntry());
        }
      }
      if (wasActive && !m.active) {
        _clearInput();
        if (_handMode &&
            m.phase == FieldPhase.paused &&
            !_awaitingTwoHands &&
            !_handInput.wheelOpen &&
            !_handInput.waitingRelease) {
          _handInput.blockHeldFist(hand);
        }
      }
      if (m.soundSerial != _soundSerial) {
        _soundSerial = m.soundSerial;
        audio.play(m.sound);
      }
      if (m.howlSerial != _howlSerial) {
        _howlSerial = m.howlSerial;
        if (m.active) audio.howl(m.howlGain);
      }
      if (m.magicSerial != _magicSerial) {
        _magicSerial = m.magicSerial;
        if (m.active) audio.magic(m.magicSound);
      }
    } else {
      for (final e in _preview.enemies) {
        e.animation += dt;
      }
    }
    final playing = m?.active == true;
    if (_music != playing) {
      _music = playing;
      unawaited(audio.sync(playing: playing));
    }
    unawaited(audio.tension(playing: playing, critical: m?.lowHealth == true));
    // On a phone the live image is needed for setup/recovery, while the
    // recognizer keeps running throughout gameplay without JPEG traffic.
    _syncHandPreview();
    if (mounted) setState(() {});
  }

  void _updateMouseAim(ExplorationModel m) {
    final box = _scene.currentContext?.findRenderObject() as RenderBox?;
    if (_mouseAt != null && box != null && box.hasSize) {
      m.aim = TownView(
        m.player,
        box.size,
        world: m.world,
      ).unprojectShot(_mouseAt!, TownView.muzzleHeight(m.stance.index));
    }
  }

  bool _key(KeyEvent event) {
    if (ModalRoute.of(context)?.isCurrent == false) return false;
    final key = event.logicalKey;
    if (event is KeyUpEvent) {
      _keys.remove(key);
      return false;
    }
    if (_navigator.currentState?.canPop() == true) return false;
    if (event is! KeyDownEvent) return false;
    if (_handMode && key == LogicalKeyboardKey.f1) {
      hand.calibrateOpen(both: _twoHandMode);
      return true;
    }
    if (_handMode && key == LogicalKeyboardKey.f2) {
      hand.calibrateClosed(both: _twoHandMode);
      return true;
    }
    if (_handMode && key == LogicalKeyboardKey.keyC) {
      _handInput.reset();
      return true;
    }
    final m = _model;
    if (m == null) return false;
    if (_bagOpen) {
      if (key == LogicalKeyboardKey.keyI ||
          key == LogicalKeyboardKey.escape ||
          key == LogicalKeyboardKey.keyP) {
        _closeBag();
      }
      return true;
    }
    if (key == LogicalKeyboardKey.keyI && m.active && !_mapOpen) {
      _openBag();
      return true;
    }
    if (key == LogicalKeyboardKey.keyM ||
        _mapOpen &&
            (key == LogicalKeyboardKey.escape ||
                key == LogicalKeyboardKey.keyP)) {
      if (_mapOpen) {
        _closeMap();
      } else {
        _openMap();
      }
      return true;
    }
    if (key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.keyP) {
      if (_handInput.wheelOpen) {
        _handInput.select(null);
      } else if (m.active) {
        _pause();
      } else if (m.phase == FieldPhase.paused) {
        _resume();
      }
      return true;
    }
    if (!m.active) return false;
    _keys.add(key);
    if (key == LogicalKeyboardKey.keyR) m.reload();
    if (key == LogicalKeyboardKey.keyH) m.useMedkit();
    if (key == LogicalKeyboardKey.keyE) m.interact();
    if (key == LogicalKeyboardKey.keyV) m.cycleWeapon();
    for (var i = 0; i < 3; i++) {
      if (key ==
          [
            LogicalKeyboardKey.digit1,
            LogicalKeyboardKey.digit2,
            LogicalKeyboardKey.digit3,
          ][i]) {
        m.switchWeapon(GunKind.values[i]);
      }
    }
    if (key == LogicalKeyboardKey.space) m.roll();
    if (key == LogicalKeyboardKey.keyG) _toggleHide();
    if (key == LogicalKeyboardKey.keyX) {
      m.setStance(
        m.stance == PlayerStance.crouching
            ? PlayerStance.standing
            : PlayerStance.crouching,
      );
    }
    if (key == LogicalKeyboardKey.keyZ) {
      m.setStance(
        m.stance == PlayerStance.prone
            ? PlayerStance.standing
            : PlayerStance.prone,
      );
    }
    return _keys.contains(key);
  }

  void _clearInput() {
    _keys.clear();
    _mouseFire = _touchFire = false;
    _touchMove = Offset.zero;
    _mouseAt = null;
    _model?.firing = false;
    _model?.movement = Offset.zero;
  }

  void _setHand(bool value, {bool twoHands = false}) {
    _bodyStartGeneration++;
    _startingBody = false;
    _clearInput();
    _handInput.reset();
    setState(() {
      _handMode = value;
      _twoHandMode = value && twoHands;
      _bodyMode = value && !twoHands;
      _bodyEntry = _bodyMode && (_model == null || _model!.finished);
      _handInput.twoHands = _twoHandMode;
      _handInput.swapHands = settings.swapHands;
      settings.controlMode = !value
          ? 'keyboard'
          : twoHands
          ? 'twoHands'
          : 'oneHand';
      _awaitingTwoHands = _awaitingResume = false;
      _hint = '';
    });
    unawaited(_saveSettings());
    if (value) {
      if (!twoHands) {
        // Chế độ Hybrid: Cơ thể + 1 Tay (sử dụng nhận diện tư thế Pose)
        if (_bodyEntry) {
          unawaited(_openBodyEntry());
        } else {
          unawaited(_openBodyRecognition());
        }
        _motionControl.pauseOnLost = false;
      } else {
        // Chế độ 2 tay (sử dụng nhận diện bàn tay Hands)
        unawaited(_motion.stop());
        unawaited(hand.start());
        hand.setPreview(true);
      }
    } else {
      hand.stop();
      unawaited(_motion.stop());
    }
  }

  Future<void> _openBodyEntry() async {
    final generation = _bodyStartGeneration;
    await _motion.stop();
    if (!mounted || generation != _bodyStartGeneration || !_bodyEntry) return;
    await hand.start();
    if (mounted && generation == _bodyStartGeneration) hand.setPreview(true);
  }

  Future<bool> _openBodyRecognition() async {
    final generation = _bodyStartGeneration;
    if (!await hand.releaseCamera()) return false;
    if (!mounted || generation != _bodyStartGeneration || !_bodyMode) {
      return false;
    }
    _motion.accelerator = settings.handAccelerator;
    _motionControl.pauseOnLost = false;
    await _motion.start(cameraIndex: settings.cameraIndex);
    if (!mounted || generation != _bodyStartGeneration || !_bodyMode) {
      return false;
    }
    await _motion.setPreview(true);
    return true;
  }

  Future<void> _startBodyFromEntry({
    required bool retry,
    required bool survival,
    bool resume = false,
  }) async {
    if (_startingBody) return;
    final generation = ++_bodyStartGeneration;
    setState(() {
      _startingBody = true;
      _bodyEntry = false;
      _hint =
          'Đã nhận nắm tay. Đang chuyển camera; giữ thân người thoải mái, để rõ hai vai.';
    });
    var success = false;
    try {
      if (!await _openBodyRecognition()) return;
      // Never start a combat timer until the new source has a valid body frame.
      var stableFor = 0;
      for (var i = 0; i < 200; i++) {
        if (!mounted || generation != _bodyStartGeneration || !_bodyMode) {
          return;
        }
        stableFor = _motion.fresh ? stableFor + 1 : 0;
        if (stableFor >= 5) {
          _motionControl.calibrate(_motion.frame!);
          success = true;
          _startingBody = false;
          if (resume) {
            _bodyAwaitingRelease = false;
            _clearInput();
            _handInput.reset();
            _trackingGuard.reset();
            _model?.resume();
            setState(() => _hint = '');
          } else {
            _start(retry: retry, byGesture: true, survival: survival);
          }
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    } finally {
      if (mounted && generation == _bodyStartGeneration) {
        setState(() {
          _startingBody = false;
          if (!success) {
            _bodyEntry = true;
            _hint =
                'Chưa thấy rõ hai vai hoặc camera chưa sẵn sàng. Mở tay rồi nắm giữ 3 giây để thử lại.';
          }
        });
        if (!success) unawaited(_openBodyEntry());
      }
    }
  }

  void _start({
    bool retry = false,
    bool byGesture = false,
    bool survival = false,
  }) {
    if (_startingBody) return;
    if (_bodyMode && _bodyEntry) {
      unawaited(_startBodyFromEntry(retry: retry, survival: survival));
      return;
    }
    if (!_practiceMode &&
        _expedition.enabled &&
        _expedition.posture == 'active' &&
        !_bodyMode) {
      unawaited(_prepareMotion(retry: retry));
      return;
    }
    if (_handMode &&
        !_bodyMode &&
        (_twoHandMode
            ? !hand.handReady('right')
            : !hand.valid || !hand.ready || !byGesture && !_handsOpen)) {
      setState(
        () => _hint = _twoHandMode
            ? 'Đưa tay phải rõ vào ${hand.cameraLabel}, nắm khoảng nửa giây để bắt đầu.'
            : 'Đưa bàn tay mở rõ vào ${hand.cameraLabel} trước khi bắt đầu.',
      );
      return;
    }
    if (_bodyMode && !_motion.fresh) {
      setState(
        () => _hint =
            'Đứng hoặc ngồi thẳng trước camera để nhận diện cơ thể rồi bắt đầu.',
      );
      return;
    }
    if (_bodyMode && !_motionControl.calibrated && _motion.frame != null) {
      _motionControl.calibrate(_motion.frame!);
    }
    if (!retry) _seed = DateTime.now().millisecondsSinceEpoch;
    _clearInput();
    _handInput.reset();
    hand.discardJumps();
    setState(() {
      if (survival) _survivalFromPractice = true;
      _model = ExplorationModel(
        FieldMap.town,
        seed: _seed,
        survival: true,
        difficulty: _difficulty,
        practice: _practiceMode,
      )..start();
      if (!_practiceMode && _expedition.enabled) {
        _model!.expedition = ExpeditionMission.create(_model!, _seed);
      }
      _model!.outfitTint = _expedition.outfit == 'original'
          ? null
          : _expedition.outfitColor;
      _model!.weaponTint = _expedition.weaponSkin == 'original'
          ? null
          : _expedition.weaponColor;
      _trackingGuard.reset();
      _newBadges = [];
      _reportedResult = false;
      _roundId = _practiceMode ? null : RoundResult.newId();
      _roundStarted = DateTime.now();
      _completedResult = null;
      _coach = _practiceMode
          ? PracticeCoach(_model!, onProgress: widget.onPracticeProgress)
          : null;
      _awaitingTwoHands = _handMode && !_bodyMode && !_handsOpen;
      _awaitingResume = false;
      if (_awaitingTwoHands) _model!.pause();
      _soundSerial = 0;
      _howlSerial = 0;
      _magicSerial = 0;
      _mapOpen = false;
      _bagOpen = false;
      _hint = '';
    });
  }

  void _pause() {
    _bodyAwaitingRelease = false;
    if (_bodyMode) _motionControl.resetConfirm();
    _awaitingTwoHands = _awaitingResume = false;
    _model?.pause();
    _clearInput();
    _handInput.reset();
    if (_handMode) _handInput.blockHeldFist(hand);
    unawaited(audio.silenceTension());
    setState(() {});
  }

  void _resume() {
    if (_model?.phase != FieldPhase.paused) return;
    if (_startingBody) return;
    if (_bodyMode && _bodyEntry) {
      unawaited(
        _startBodyFromEntry(retry: false, survival: false, resume: true),
      );
      return;
    }
    if (_bodyMode && !_motion.fresh) {
      setState(
        () => _hint =
            'Camera chưa thấy rõ cơ thể. Đưa cả người vào khung rồi thử lại.',
      );
      return;
    }
    if (_bodyMode && _motion.frame!.joined) {
      _bodyAwaitingRelease = true;
      setState(() => _hint = 'Đã nhận xác nhận. Mở hai tay để tiếp tục.');
      return;
    }
    if (_handMode && !_bodyMode && !_handsOpen) {
      if (_twoHandMode ? hand.handReady('right') : hand.valid && hand.ready) {
        _clearInput();
        _handInput.reset();
        setState(() {
          _awaitingTwoHands = _awaitingResume = true;
          _hint = '';
        });
        return;
      }
      setState(
        () => _hint = _twoHandMode
            ? 'Đưa tay phải rõ vào ${hand.cameraLabel}, nắm khoảng 0,5 giây để tiếp tục.'
            : 'Đưa bàn tay mở rõ vào ${hand.cameraLabel}, sau đó nắm giữ 3 giây rồi mở tay để tiếp tục.',
      );
      return;
    }
    _clearInput();
    _handInput.reset();
    hand.discardJumps();
    _model?.resume();
    _awaitingTwoHands = _awaitingResume = false;
    setState(() => _hint = '');
  }

  void _toggleHide() {
    _clearInput();
    _handInput.reset();
    setState(() => _model?.toggleHide());
  }

  void _openMap() {
    if (_model == null || _model!.finished || _awaitingTwoHands) return;
    _mapWasPlaying = _model!.active;
    if (_mapWasPlaying) _pause();
    setState(() => _mapOpen = true);
  }

  void _closeMap() {
    setState(() => _mapOpen = false);
    if (_mapWasPlaying) _resume();
  }

  void _openBag() {
    if (_model?.active != true || _mapOpen) return;
    _pause();
    setState(() => _bagOpen = true);
  }

  void _closeBag() {
    setState(() => _bagOpen = false);
    _resume();
  }

  void _bagAction(VoidCallback action) {
    _closeBag();
    if (_model?.active == true) setState(action);
  }

  Future<void> _home() async {
    if (_bodyMode) {
      _bodyMode = false;
      await _motion.stop();
    }
    if (!mounted) return;
    if (widget.practice && Navigator.of(context).canPop()) {
      _model?.pause();
      Navigator.of(context).pop();
      return;
    }
    if (_model?.phase == FieldPhase.paused) {
      final leave = await showDialog<bool>(
        context: _navigator.currentContext!,
        builder: (context) => AlertDialog(
          title: const Text('Rời lượt sinh tồn?'),
          content: const Text('Tiến trình lượt này sẽ kết thúc.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Ở lại'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Về trang chủ'),
            ),
          ],
        ),
      );
      if (leave != true || !mounted) return;
    }
    _clearInput();
    _handInput.reset();
    setState(() {
      _model = null;
      _awaitingTwoHands = _awaitingResume = false;
      _hint = '';
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _model?.active == true) _pause();
  }

  @override
  void didChangeViewFocus(ViewFocusEvent event) {
    if (event.state == ViewFocusState.unfocused && _model?.active == true) {
      _pause();
    }
  }

  @override
  void dispose() {
    _bodyStartGeneration++;
    if (widget.motionBridge == null) _motion.dispose();
    _ticker.dispose();
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_key);
    hand.removeListener(_handChanged);
    if (widget.stopBridgeOnDispose) hand.stop();
    if (widget.bridge == null) hand.dispose();
    if (widget.art == null) _art?.dispose();
    audio.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    navigatorKey: _navigator,
    debugShowCheckedModeBanner: false,
    title: 'GesturePlay — DEAD SIGNAL',
    theme: ThemeData(
      brightness: Brightness.dark,
      fontFamily: 'Segoe UI',
      scaffoldBackgroundColor: _ink,
      colorScheme: const ColorScheme.dark(
        primary: _gold,
        surface: Color(0xff14242a),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: _gold,
          foregroundColor: _ink,
          padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 20),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
        ),
      ),
      dialogTheme: const DialogThemeData(backgroundColor: Color(0xff14242a)),
      useMaterial3: true,
    ),
    home: Scaffold(
      body: SafeArea(
        child: RepaintBoundary(
          key: const ValueKey('town-canvas'),
          child: _art == null
              ? _loading()
              : _model == null
              ? _menu()
              : _game(),
        ),
      ),
    ),
  );

  Widget _loading() => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'DEAD SIGNAL',
          style: TextStyle(color: _cream, fontSize: 32, letterSpacing: 6),
        ),
        const SizedBox(height: 24),
        if (_error.isEmpty) ...[
          const CircularProgressIndicator(color: _gold),
          const SizedBox(height: 18),
          const Text('Đang mở lối vào thị trấn…'),
        ] else ...[
          Text(_error),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _loadArt,
            child: const Text('Tải lại hình ảnh'),
          ),
        ],
      ],
    ),
  );

  // UI sections below share the same world renderer used by the actual game.
  Widget _menu() => _menuContent();
  Widget _game() => _gameContent();

  Widget _menuContent() => LayoutBuilder(
    builder: (context, size) {
      final sideBySide = size.maxWidth >= 680;
      final short = size.maxHeight < 500;
      final preview = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              key: const ValueKey('town-preview-card'),
              height: short ? 134 : 210,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CustomPaint(
                    painter: TownPainter(
                      _preview,
                      _art!,
                      showcase: true,
                      clock: _clock,
                      reducedEffects: _reducedEffects,
                      reticle: false,
                    ),
                  ),
                  const Positioned(
                    left: 12,
                    bottom: 10,
                    child: Text(
                      'PHỐ CỔ · ĐÊM MƯA',
                      style: TextStyle(
                        color: _cream,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        shadows: [Shadow(color: Colors.black, blurRadius: 8)],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_handMode) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: short ? 190 : 250,
                child: _handPreview(compact: true),
              ),
            ),
          ],
        ],
      );
      final information = _panel(
        Padding(
          padding: EdgeInsets.all(short ? 14 : 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _eyebrow(_practiceMode ? 'BÀI THỰC HÀNH' : 'SINH TỒN CÓ QUÁI'),
              if (!_practiceMode && _expedition.enabled) ...[
                Text(
                  _expedition.nextGoal,
                  style: const TextStyle(color: _teal, fontSize: 12),
                ),
                const Text(
                  'Chọn đường vòng lấy thuốc hoặc vào kho súng gây tiếng động. Có thể nghỉ tay bất cứ lúc nào.',
                  style: TextStyle(color: _muted, fontSize: 12),
                ),
              ],
              if (!_practiceMode) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const ValueKey('expedition-menu'),
                  onPressed: _openExpedition,
                  icon: const Icon(Icons.explore_outlined),
                  label: const Text('Hành trình · Bộ sưu tập'),
                ),
                if (_expedition.enabled)
                  Text(
                    'HÀNH TRÌNH · ${_expedition.posture == 'active' ? 'ĐỨNG VẬN ĐỘNG' : 'NGỒI THOẢI MÁI'}\nThu hồi vật phẩm → tìm điểm thoát trong 3 phút',
                    style: const TextStyle(color: _gold, fontSize: 12),
                  ),
              ],
              const SizedBox(height: 8),
              Text(
                'DEAD SIGNAL',
                style: TextStyle(
                  color: _cream,
                  fontSize: short ? 22 : 36,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _practiceMode
                    ? 'Thực hành an toàn, không có quái. Luyện bắn bằng bia tròn.'
                    : _expedition.enabled
                    ? 'Hành trình: thu hồi 3 vật phẩm rồi đến điểm sơ tán. Chọn đường vòng để tìm tiếp tế.'
                    : 'Sống sót 3 phút giữa phố cổ. Quái bắt đầu xuất hiện sau 3 giây.',
                style: const TextStyle(
                  color: _muted,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
              if (!_practiceMode) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final difficulty in TownDifficulty.values)
                      ChoiceChip(
                        key: ValueKey('difficulty-${difficulty.name}'),
                        label: Text(difficulty.label),
                        selected: _difficulty == difficulty,
                        selectedColor: const Color(0xff35433c),
                        checkmarkColor: _gold,
                        labelStyle: const TextStyle(color: _cream),
                        onSelected: (_) {
                          setState(
                            () => settings.townDifficulty = difficulty.name,
                          );
                          unawaited(_saveSettings());
                        },
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _controlChoice(false),
                  _controlChoice(true),
                  _controlChoice(true, twoHands: true),
                ],
              ),
              if (_handMode) ...[
                const SizedBox(height: 10),
                Text(
                  _bodyMode
                      ? (_bodyEntry
                            ? 'Mở một tay cho camera thấy, rồi nắm giữ 3 giây để bắt đầu. Ngồi hoặc đứng đều được.'
                            : 'Thân dịch chuyển để chạy · Tay phải ngắm; chụm cái–trỏ tay trái để bắn; giơ tay phải 0,8s rồi hạ để nạp đạn/tương tác, giữ 2s để đổi súng.')
                      : (_practiceMode || !_twoHandMode
                            ? 'Nắm ${_twoHandMode ? 'tay phải' : 'bàn tay'} giữ 3 giây để bắt đầu ${_practiceMode ? 'Thực hành' : 'Sinh tồn'}.'
                            : 'Nắm tay phải khoảng 0,5 giây để bắt đầu.'),
                  style: const TextStyle(
                    color: _gold,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
                if (!_bodyMode || _bodyEntry) ...[
                  const SizedBox(height: 7),
                  LinearProgressIndicator(
                    key: const ValueKey('start-fist-progress'),
                    value: _handInput.fistProgress(_entryHoldSeconds),
                    minHeight: 5,
                    color: _gold,
                    backgroundColor: const Color(0xff263b42),
                  ),
                ],
              ],
              if (_hint.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  _hint,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _gold, fontSize: 11),
                ),
              ],
              const SizedBox(height: 12),
              if (_practiceMode) ...[
                FilledButton.icon(
                  key: const ValueKey('practice-to-survival'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                  onPressed: () => _start(survival: true),
                  icon: const Icon(Icons.shield_outlined, size: 18),
                  label: const Text('SINH TỒN CÓ QUÁI'),
                ),
                const SizedBox(height: 8),
              ],
              _practiceMode
                  ? OutlinedButton(
                      key: const ValueKey('town-start'),
                      onPressed: _start,
                      child: const Text('BẮT ĐẦU THỰC HÀNH'),
                    )
                  : FilledButton(
                      key: const ValueKey('town-start'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                      ),
                      onPressed: _start,
                      child: const Text(
                        'BẮT ĐẦU SINH TỒN',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          letterSpacing: .6,
                        ),
                      ),
                    ),
              const SizedBox(height: 4),
              TextButton.icon(
                onPressed: _help,
                icon: const Icon(Icons.help_outline, size: 16),
                label: const Text('Xem cách điều khiển'),
              ),
            ],
          ),
        ),
      );
      return DecoratedBox(
        key: const ValueKey('town-menu'),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xff0a171e), Color(0xff16282e)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SingleChildScrollView(
          padding: EdgeInsets.all(sideBySide ? 18 : 16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1060),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      if (widget.practice)
                        IconButton(
                          tooltip: 'Về trang chính',
                          onPressed: _home,
                          icon: const Icon(Icons.arrow_back, color: _gold),
                        ),
                      const Icon(Icons.radar, color: _gold, size: 19),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'GESTUREPLAY',
                          style: TextStyle(
                            color: _cream,
                            letterSpacing: 2,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Hướng dẫn',
                        onPressed: _help,
                        icon: const Icon(Icons.help_outline, color: _muted),
                      ),
                      IconButton(
                        tooltip: 'Cài đặt',
                        onPressed: _settings,
                        icon: const Icon(Icons.tune, color: _muted),
                      ),
                    ],
                  ),
                  if (widget.playerName != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Xin chào, ${widget.playerName}',
                      style: const TextStyle(color: _cream, fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 7,
                      runSpacing: 6,
                      children: [
                        _portalButton(
                          'Hồ sơ',
                          Icons.person_outline,
                          widget.onProfile,
                          'menu-profile',
                        ),
                        _portalButton(
                          'Lịch sử',
                          Icons.history,
                          widget.onHistory,
                          'menu-history',
                        ),
                        _portalButton(
                          'Kết nối tay',
                          Icons.videocam_outlined,
                          widget.onConnection,
                          'menu-connection',
                        ),
                        _portalButton(
                          'Thực hành',
                          Icons.sports_esports_outlined,
                          widget.onPractice,
                          'menu-practice',
                        ),
                        if (widget.onAdmin != null || widget.isAdmin)
                          _portalButton(
                            'Quản trị',
                            Icons.admin_panel_settings_outlined,
                            widget.onAdmin,
                            'menu-admin',
                          ),
                        _portalButton(
                          widget.previewAccount
                              ? 'Thoát trải nghiệm'
                              : 'Đăng xuất',
                          Icons.logout,
                          widget.onLogout,
                          'menu-logout',
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  if (sideBySide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: preview),
                        const SizedBox(width: 16),
                        Expanded(child: information),
                      ],
                    )
                  else ...[
                    preview,
                    const SizedBox(height: 14),
                    information,
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _controlChoice(bool useHand, {bool twoHands = false}) => ChoiceChip(
    labelStyle: const TextStyle(color: _cream),
    selected: _handMode == useHand && (!useHand || twoHands == _twoHandMode),
    avatar: Icon(
      !useHand
          ? Icons.keyboard_alt_outlined
          : twoHands
          ? Icons.back_hand_outlined
          : Icons.accessibility_new,
      size: 17,
      color: _gold,
    ),
    label: Text(
      useHand
          ? (twoHands
                ? (hand.usesPhoneCamera
                      ? 'Hai tay / Camera'
                      : 'Hai tay / Webcam')
                : (hand.usesPhoneCamera
                      ? 'Cơ thể + 1 Tay / Camera'
                      : 'Cơ thể + 1 Tay / Webcam'))
          : 'Bàn phím / Cảm ứng',
    ),
    onSelected: (_) => _setHand(useHand, twoHands: twoHands),
    selectedColor: const Color(0xff35433c),
    backgroundColor: const Color(0xb3101d23),
    side: BorderSide(
      color: _handMode == useHand && (!useHand || _twoHandMode == twoHands)
          ? _gold.withValues(alpha: .6)
          : const Color(0xff34454b),
    ),
  );
  Widget _menuFact(String value, String label) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        value,
        style: const TextStyle(color: _cream, fontSize: 22, letterSpacing: 2),
      ),
      const SizedBox(height: 4),
      Text(
        label,
        style: const TextStyle(color: _muted, fontSize: 9, letterSpacing: 1.8),
      ),
    ],
  );

  Widget _gameContent() => LayoutBuilder(
    builder: (context, size) {
      final m = _model!;
      final compact = size.maxWidth < 900;
      final tiny = size.maxHeight < 460;
      return Stack(
        key: const ValueKey('town-game'),
        children: [
          Positioned.fill(
            child: MouseRegion(
              cursor: SystemMouseCursors.precise,
              onHover: (e) => _mouseAt = e.localPosition,
              child: Listener(
                onPointerDown: (e) {
                  if (e.kind == PointerDeviceKind.mouse &&
                      e.buttons & kPrimaryMouseButton != 0 &&
                      m.active &&
                      !_handMode) {
                    _mouseAt = e.localPosition;
                    _mouseFire = true;
                  }
                },
                onPointerMove: (e) {
                  if (e.kind == PointerDeviceKind.mouse) {
                    _mouseAt = e.localPosition;
                  }
                },
                onPointerUp: (_) => _mouseFire = false,
                onPointerCancel: (_) => _mouseFire = false,
                child: CustomPaint(
                  key: _scene,
                  painter: TownPainter(
                    m,
                    _art!,
                    reducedEffects: _reducedEffects,
                    reticle: _handMode ? m.active : !compact,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: compact ? 14 : 26,
            top: compact ? 12 : 24,
            child: SizedBox(
              width: compact ? 144 : 226,
              child: _panel(
                Padding(
                  padding: EdgeInsets.all(compact ? 10 : 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!compact) ...[
                        _eyebrow('NGƯỜI GIỮ TÍN HIỆU'),
                        const SizedBox(height: 10),
                      ],
                      Row(
                        children: [
                          Icon(
                            Icons.favorite_outline,
                            size: 15,
                            color: m.lowHealth
                                ? const Color(0xffff6c64)
                                : const Color(0xffd48672),
                          ),
                          const SizedBox(width: 7),
                          Text(
                            '${m.health.ceil()} / 100',
                            style: TextStyle(
                              color: m.lowHealth
                                  ? const Color(0xffff7770)
                                  : _cream,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Spacer(),
                          const Text(
                            'HP',
                            style: TextStyle(color: _muted, fontSize: 9),
                          ),
                        ],
                      ),
                      const SizedBox(height: 7),
                      _bar(
                        m.health / 100,
                        m.lowHealth
                            ? const Color(0xfff35353)
                            : const Color(0xffc77d65),
                        5,
                      ),
                      const SizedBox(height: 7),
                      _bar(m.stamina / 100, _teal, 2),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: compact ? 12 : 22,
            left: compact ? 174 : size.maxWidth / 2 - 110,
            child: SizedBox(
              width: compact ? 106 : 220,
              child: Column(
                children: [
                  _eyebrow(
                    _practiceMode
                        ? 'THỰC HÀNH'
                        : compact
                        ? 'SINH TỒN'
                        : 'GIỮ TÍN HIỆU CỨU HỘ',
                  ),
                  const SizedBox(height: 3),
                  Text(
                    _practiceMode
                        ? '${(_coach?.index ?? 0) + 1}/11'
                        : _time(m.rescueIn.ceil()),
                    style: TextStyle(
                      color: m.rescueIn <= 20 ? _gold : _cream,
                      fontSize: compact ? 28 : 34,
                      fontWeight: FontWeight.w300,
                      letterSpacing: 4,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 4),
                  _bar(
                    _practiceMode
                        ? (_coach?.index ?? 0) / 11
                        : m.elapsed / TownRules.duration,
                    _gold,
                    2,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _practiceMode
                        ? 'KHÔNG TÍNH ĐIỂM'
                        : '${m.difficulty.label.toUpperCase()} · ĐỢT ${m.wave}/5',
                    style: TextStyle(
                      color: _muted,
                      fontSize: 9,
                      letterSpacing: _practiceMode ? .5 : 2,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            right: compact ? 10 : 24,
            top: compact ? 12 : 22,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!compact)
                  IconButton(
                    tooltip: 'Bản đồ toàn khu vực (M)',
                    onPressed: m.finished ? null : _openMap,
                    icon: const Icon(
                      Icons.map_outlined,
                      color: _muted,
                      size: 20,
                    ),
                  ),
                if (!compact)
                  IconButton(
                    tooltip: settings.muted ? 'Bật âm thanh' : 'Tắt âm thanh',
                    onPressed: _mute,
                    icon: Icon(
                      settings.muted
                          ? Icons.volume_off_outlined
                          : Icons.volume_up_outlined,
                      color: _muted,
                      size: 20,
                    ),
                  ),
                _panel(
                  IconButton(
                    tooltip: 'Tạm dừng',
                    onPressed: m.active ? _pause : null,
                    icon: const Icon(Icons.pause, color: _cream, size: 20),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            right: compact ? 12 : 24,
            top: compact ? 70 : 85,
            child: _panel(
              Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  children: [
                    SizedBox(
                      key: const ValueKey('town-mini-map'),
                      width: compact ? (tiny ? 82 : 108) : 142,
                      height: compact ? (tiny ? 60 : 82) : 110,
                      child: CustomPaint(painter: TownRadar(m)),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      m.jammed
                          ? 'BỊ NHIỄU'
                          : compact
                          ? 'PHỐ CỔ'
                          : 'THỊ TRẤN / M XEM RỘNG',
                      style: TextStyle(
                        color: m.jammed ? _gold : _muted,
                        fontSize: 9,
                        letterSpacing: 1.1,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (m.expedition != null && !m.finished)
            Positioned(
              left: compact ? 14 : 26,
              top: compact ? 100 : 146,
              child: SizedBox(
                width: compact ? math.min(210, size.maxWidth * .45) : 260,
                child: _panel(
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: Text(
                      m.expedition!.objective,
                      key: const ValueKey('expedition-objective'),
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _gold,
                        fontSize: 10,
                        height: 1.4,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (_handMode &&
              (!hand.usesPhoneCamera || !m.active || settings.inGameCamera) &&
              (!tiny || settings.inGameCamera))
            Positioned(
              right: compact ? 12 : 24,
              top: compact ? (tiny ? 152 : 178) : 236,
              child: SizedBox(
                width: compact ? (tiny ? 104 : 124) : 160,
                child: _handPreview(compact: compact, inGame: m.active),
              ),
            ),
          if (m.active && m.messageFor > 0 ||
              _practiceMode && _handMode && _handInput.fistProgress(3) > 0)
            Positioned(
              top: compact
                  ? (_handMode && settings.inGameCamera
                        ? (tiny ? 12 : 18)
                        : (tiny ? 160 : 174))
                  : (_handMode && settings.inGameCamera ? 22 : 238),
              right: compact
                  ? (_handMode && settings.inGameCamera
                        ? (tiny ? 98 : 126)
                        : (tiny ? 12 : 24))
                  : (_handMode && settings.inGameCamera ? 190 : 24),
              child: SizedBox(
                key: const ValueKey('town-notification'),
                width: compact ? (tiny ? 150 : 170) : 230,
                child: _panel(
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          m.message,
                          maxLines: _practiceMode ? 4 : 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: _cream,
                            fontSize: 10,
                            height: 1.4,
                          ),
                        ),
                        if (_practiceMode) ...[
                          const SizedBox(height: 6),
                          if (_handMode) ...[
                            const Text(
                              'Thực hành an toàn · không có quái',
                              style: TextStyle(color: _gold, fontSize: 10),
                            ),
                            const SizedBox(height: 4),
                            LinearProgressIndicator(
                              key: const ValueKey('practice-fist-progress'),
                              value: _handInput.fistProgress(3),
                              minHeight: 3,
                              color: _gold,
                            ),
                          ],
                          TextButton(
                            key: const ValueKey('practice-to-survival'),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 28),
                              padding: const EdgeInsets.all(4),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: () => _start(survival: true),
                            child: const Text(
                              'Vào Sinh tồn',
                              style: TextStyle(fontSize: 10),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            left: compact ? 14 : 26,
            top: compact ? 94 : 154,
            child: SizedBox(
              width: compact ? 144 : 226,
              child: _tensionStatus(m, tiny),
            ),
          ),
          if (m.active && (m.nearbyHiding != null || m.hidden))
            Positioned(
              bottom: compact ? (tiny ? 136 : 358) : 100,
              left: size.maxWidth / 2 - 115,
              child: SizedBox(
                width: 230,
                child: _panel(
                  TextButton.icon(
                    key: const ValueKey('hide-button'),
                    onPressed: _toggleHide,
                    icon: Icon(
                      m.hidden
                          ? Icons.visibility
                          : Icons.visibility_off_outlined,
                      size: 17,
                    ),
                    label: Text(
                      m.hidden ? 'G · RỜI CHỖ ẨN' : 'G · ẨN NẤP',
                      style: const TextStyle(fontSize: 12, letterSpacing: 1.2),
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            right: compact ? 14 : 24,
            bottom: compact ? (_handMode ? 14 : 148) : 24,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _skill(
                  'R',
                  Icons.refresh,
                  null,
                  m.reloadFor,
                  m.reload,
                  compact,
                ),
                const SizedBox(width: 8),
                _skill(
                  'H',
                  Icons.medical_services_outlined,
                  m.medkits,
                  m.healFor,
                  () => m.useMedkit(),
                  compact,
                ),
                const SizedBox(width: 8),
                _skill(
                  'I',
                  Icons.backpack_outlined,
                  null,
                  0,
                  _openBag,
                  compact,
                ),
              ],
            ),
          ),
          if (!compact && !_handMode && m.active)
            Positioned(
              left: 280,
              right: 270,
              bottom: 30,
              child: Text(
                'WASD Đi · CHUỘT Bắn · 1/2/3 Đổi súng · X/Z Tư thế\nH Băng bó · E Tương tác · I Túi đồ · SPACE Né · M Bản đồ',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _muted.withValues(alpha: .8),
                  fontSize: 10,
                  height: 1.8,
                ),
              ),
            ),
          if (compact && !_handMode) ...[
            Positioned(left: 18, bottom: 18, child: _pad(false)),
            Positioned(right: 18, bottom: 18, child: _pad(true)),
            Positioned(
              left: size.maxWidth / 2 - 26,
              bottom: 32,
              child: _panel(
                IconButton(
                  tooltip: m.stance == PlayerStance.prone
                      ? 'Đứng dậy trước khi lướt'
                      : 'Lướt né',
                  onPressed: m.active ? () => m.roll() : null,
                  icon: const Icon(Icons.double_arrow, color: _gold),
                ),
              ),
            ),
          ],
          if (compact)
            Positioned(
              left: size.maxWidth / 2 - 26,
              bottom: 88,
              child: _panel(
                IconButton(
                  tooltip: 'Bản đồ toàn khu vực (M)',
                  onPressed: m.finished ? null : _openMap,
                  icon: const Icon(Icons.map_outlined, color: _gold),
                ),
              ),
            ),
          Positioned(
            left: compact ? 14 : 26,
            bottom: compact ? (_handMode || _bodyMode ? 14 : 148) : 24,
            child: SizedBox(
              key: const ValueKey('left-controls-hud'),
              width: math.min(280, (size.maxWidth - 40) / 2),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: math.max(
                    80,
                    size.maxHeight -
                        (compact && !_handMode && !_bodyMode ? 314 : 180),
                  ),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_bodyMode && m.active) ...[
                        SizedBox(
                          width: math.min(300, size.maxWidth - 28),
                          child: _panel(
                            Padding(
                              padding: const EdgeInsets.all(10),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _motionControl.contextGestureActive
                                        ? _motionControl.contextGestureHint
                                        : _motionControl.rightHandStatus,
                                    key: const ValueKey('body-context-hint'),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: _gold,
                                      fontSize: 12,
                                    ),
                                  ),
                                  const SizedBox(height: 7),
                                  LinearProgressIndicator(
                                    key: const ValueKey(
                                      'body-context-progress',
                                    ),
                                    value:
                                        _motionControl.contextGestureProgress,
                                    color: _gold,
                                    backgroundColor: const Color(0xff263b42),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      if ((_handMode || _bodyMode) && m.active) ...[
                        _panel(
                          Padding(
                            padding: const EdgeInsets.all(8),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Expanded(
                                  child: Text(
                                    _bodyMode &&
                                            _motionControl.weaponGestureActive
                                        ? _motionControl.weaponGestureHint
                                        : _trackingGuard.missingFor > 0
                                        ? 'Mất dấu · đang dừng điều khiển'
                                        : m.firing
                                        ? 'Đang bắn'
                                        : m.movement.distance > .1
                                        ? 'Đang di chuyển'
                                        : 'Đang ngắm · giữ tay thấp',
                                    style: const TextStyle(
                                      color: _cream,
                                      fontSize: 11,
                                    ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                TextButton(
                                  onPressed: _pause,
                                  child: const Text('Nghỉ tay'),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      _gunSlots(m),
                      const SizedBox(height: 8),
                      _stanceButtons(m),
                      const SizedBox(height: 8),
                      _panel(
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: compact ? 12 : 18,
                            vertical: compact ? 8 : 12,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                m.gun.name,
                                style: const TextStyle(
                                  color: _gold,
                                  fontSize: 9,
                                  letterSpacing: 1.2,
                                ),
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  const Icon(
                                    Icons.gps_fixed,
                                    color: _gold,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    '${m.ammo}'.padLeft(2, '0'),
                                    style: TextStyle(
                                      color: _cream,
                                      fontSize: compact ? (tiny ? 20 : 25) : 34,
                                      fontWeight: FontWeight.w300,
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      left: 7,
                                      bottom: 5,
                                    ),
                                    child: Text(
                                      '/ ${m.reserve}',
                                      style: const TextStyle(
                                        color: _muted,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              if (!tiny)
                                Text(
                                  'LÕI ${m.cores}/3  ·  HẠ ${m.kills}',
                                  style: const TextStyle(
                                    color: _muted,
                                    fontSize: 9,
                                    letterSpacing: 1.2,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (m.active && m.interactionLabel != null)
            Positioned(
              bottom: compact ? (tiny ? 136 : 358) : 100,
              left: size.maxWidth / 2 - 140,
              child: SizedBox(
                width: 280,
                child: _panel(
                  TextButton(
                    key: const ValueKey('interact-button'),
                    onPressed: () => setState(() => m.interact()),
                    child: Text(
                      m.interactionLabel!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: _gold, fontSize: 10),
                    ),
                  ),
                ),
              ),
            ),
          if (m.healing)
            Positioned(
              bottom: compact ? (tiny ? 92 : 408) : 222,
              left: size.maxWidth / 2 - 115,
              child: SizedBox(
                width: 230,
                child: _panel(
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      key: const ValueKey('healing-progress'),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'BĂNG BÓ · ${m.healFor.toStringAsFixed(1)}s',
                          style: const TextStyle(color: _teal, fontSize: 11),
                        ),
                        const SizedBox(height: 5),
                        _bar(
                          1 - m.healFor / ExplorationModel.healDuration,
                          _teal,
                          4,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (!_mapOpen &&
              !_bagOpen &&
              (m.phase == FieldPhase.paused || m.finished && m.dyingFor == 0))
            Positioned.fill(child: _overlay(m)),
          if (_mapOpen) Positioned.fill(child: _mapOverlay(m)),
          if (_bagOpen) Positioned.fill(child: _inventory(m)),
        ],
      );
    },
  );

  String _time(int seconds) =>
      '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

  Widget _gunSlots(ExplorationModel m) => _panel(
    Row(
      children: [
        for (final kind in GunKind.values)
          Expanded(
            child: InkWell(
              key: ValueKey('gun-slot-${kind.name}'),
              onTap: m.active && m.owns(kind)
                  ? () => setState(() => m.switchWeapon(kind))
                  : null,
              child: Container(
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: m.weapon == kind
                      ? const Color(0x445b7865)
                      : Colors.transparent,
                  border: Border(
                    bottom: BorderSide(
                      color: m.weapon == kind ? _gold : Colors.transparent,
                      width: 2,
                    ),
                  ),
                ),
                child: Text(
                  '${kind.index + 1} ${const ['LỤC', 'TRƯỜNG', 'SG'][kind.index]}',
                  style: TextStyle(
                    color: m.owns(kind) ? _cream : _muted.withValues(alpha: .4),
                    fontSize: 10,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _inventory(ExplorationModel m) => ColoredBox(
    color: const Color(0xf008141b),
    child: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 650),
          child: _panel(
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                key: const ValueKey('inventory-panel'),
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'TÚI ĐỒ',
                          style: TextStyle(
                            color: _gold,
                            fontSize: 22,
                            letterSpacing: 3,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Đóng túi đồ',
                        onPressed: _closeBag,
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const Text(
                    '3 ô súng · tối đa 3 túi máu · thời gian đang tạm dừng',
                    style: TextStyle(color: _muted, fontSize: 12),
                  ),
                  const SizedBox(height: 18),
                  for (final kind in GunKind.values)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xff172b32),
                          border: Border.all(
                            color: m.weapon == kind
                                ? _gold
                                : const Color(0xff34444b),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.gps_fixed, color: _gold),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    GunSpec.of(kind).name,
                                    style: const TextStyle(
                                      color: _cream,
                                      fontSize: 12,
                                    ),
                                  ),
                                  Text(
                                    m.owns(kind)
                                        ? '${m.magazineOf(kind)}/${GunSpec.of(kind).magazine} viên · dự trữ ${m.reserveOf(kind)}'
                                        : 'Chưa nhặt được',
                                    style: const TextStyle(
                                      color: _muted,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            TextButton(
                              key: ValueKey('inventory-gun-${kind.name}'),
                              onPressed: m.owns(kind) && m.weapon != kind
                                  ? () => _bagAction(() => m.switchWeapon(kind))
                                  : null,
                              child: Text(
                                m.weapon == kind ? 'ĐANG CẦM' : 'TRANG BỊ',
                                style: const TextStyle(fontSize: 10),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'TÚI MÁU  ${m.medkits}/${ExplorationModel.medkitCapacity}',
                          style: const TextStyle(color: _teal),
                        ),
                      ),
                      TextButton(
                        key: const ValueKey('inventory-heal'),
                        onPressed: m.medkits > 0 && m.health < 100
                            ? () => _bagAction(() => m.useMedkit())
                            : null,
                        child: const Text('BĂNG BÓ · 2,8s'),
                      ),
                    ],
                  ),
                  Text(
                    'Chìa kho tiếp tế: ${m.keys.contains('armory') ? 'ĐÃ CÓ' : 'CHƯA CÓ / ĐÃ DÙNG'}',
                    style: const TextStyle(color: _gold, fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Băng bó hồi 40 máu. Giữ yên và tìm vật chắn; di chuyển, bắn, đổi súng hoặc trúng đòn sẽ ngắt.\nE để đóng/mở cửa và lấy tiếp tế. Hòm giữ lại đồ chưa mang được.',
                    style: TextStyle(color: _muted, fontSize: 12, height: 1.6),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _closeBag,
                      child: const Text('TRỞ LẠI · I / ESC'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _actionWheel(ExplorationModel m) => LayoutBuilder(
    builder: (context, box) {
      final order = [
        0,
        2,
        1,
        3,
        4,
        5,
        6,
        7,
        8,
        if (_twoHandMode) ...[9, 10, 11],
      ];
      final rowHeight = ((box.maxHeight - 170) / (_twoHandMode ? 4 : 3)).clamp(
        38.0,
        86.0,
      );
      final labels = [
        'Nạp đạn',
        'Lướt né',
        m.hidden ? 'Rời chỗ ẩn' : 'Ẩn nấp',
        'Đứng',
        'Ngồi',
        'Nằm',
        'Máu ${m.medkits}/3',
        'Đổi súng',
        'Tương tác',
        'Túi đồ',
        'Bản đồ',
        'Tạm dừng',
      ];
      const icons = [
        Icons.refresh,
        Icons.directions_run,
        Icons.visibility_off_outlined,
        Icons.accessibility_new,
        Icons.airline_seat_legroom_normal,
        Icons.airline_seat_flat,
        Icons.medical_services_outlined,
        Icons.swap_horiz,
        Icons.door_front_door_outlined,
        Icons.backpack_outlined,
        Icons.map_outlined,
        Icons.pause_circle_outline,
      ];
      return ColoredBox(
        color: const Color(0xe508131b),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: _panel(
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'CHỌN THAO TÁC',
                      style: TextStyle(
                        color: _gold,
                        fontSize: 18,
                        letterSpacing: 2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _handInput.waitingRelease
                          ? (_twoHandMode
                                ? 'Mở cả hai tay để thực hiện.'
                                : 'Mở tay ổn định để tiếp tục.')
                          : _twoHandMode
                          ? 'Dịch tay ngắm để chọn ô, hạ xuống để đổi hàng.\nChụm/thả tay ngắm để chọn; chụm tay di chuyển để hủy.'
                          : 'Dịch tay trái/giữa/phải; hạ tay chọn hàng 2 hoặc 3.\nChụm rồi thả để chọn.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 11,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 10),
                    GridView(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        mainAxisSpacing: 6,
                        crossAxisSpacing: 6,
                        mainAxisExtent: rowHeight,
                      ),
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      children: [
                        for (final index in order)
                          OutlinedButton(
                            key: ValueKey('wheel-action-$index'),
                            onPressed: _handInput.waitingRelease
                                ? null
                                : () =>
                                      setState(() => _handInput.select(index)),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.all(4),
                              side: BorderSide(
                                color: _handInput.selection == index
                                    ? _gold
                                    : _muted.withValues(alpha: .4),
                              ),
                              backgroundColor: _handInput.selection == index
                                  ? const Color(0x405c705d)
                                  : Colors.transparent,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(icons[index], size: 18),
                                const SizedBox(height: 3),
                                Text(
                                  labels[index],
                                  style: const TextStyle(fontSize: 10),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    TextButton(
                      onPressed: () => setState(() => _handInput.select(null)),
                      child: const Text('Hủy chọn'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _stanceButtons(ExplorationModel m) => _panel(
    Row(
      children: [
        for (final stance in PlayerStance.values)
          Expanded(
            child: Tooltip(
              message: const [
                'Đứng: nhanh, dễ lộ',
                'Ngồi: chậm, nấp vật chắn thấp',
                'Nằm: bò chậm, kín hơn trong bụi',
              ][stance.index],
              child: InkWell(
                key: ValueKey('stance-${stance.name}'),
                onTap: m.active && m.stanceFor == 0
                    ? () => setState(() => m.setStance(stance))
                    : null,
                child: Container(
                  height: 42,
                  decoration: BoxDecoration(
                    color: m.stance == stance
                        ? const Color(0x3046a5a1)
                        : Colors.transparent,
                    border: Border(
                      bottom: BorderSide(
                        color: m.stance == stance ? _gold : Colors.transparent,
                        width: 2,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        const [
                          Icons.accessibility_new,
                          Icons.airline_seat_legroom_normal,
                          Icons.airline_seat_flat,
                        ][stance.index],
                        size: 16,
                        color: m.stance == stance ? _gold : _muted,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            const ['Đứng', 'X Ngồi', 'Z Nằm'][stance.index],
                            style: TextStyle(
                              color: m.stance == stance ? _cream : _muted,
                              fontSize: 10,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _wheelPostures(ExplorationModel m) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Row(
      children: [
        for (final stance in PlayerStance.values)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: OutlinedButton(
                onPressed: _handInput.waitingRelease
                    ? null
                    : () => setState(() => _handInput.select(stance.index + 3)),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(
                    color: _handInput.selection == stance.index + 3
                        ? _gold
                        : _muted,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(const ['Đứng', 'Ngồi', 'Nằm'][stance.index]),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _tensionStatus(ExplorationModel m, bool tiny) => _panel(
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            m.world.locationAt(m.player),
            style: const TextStyle(
              color: _muted,
              fontSize: 9,
              letterSpacing: 1.8,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(
              m.stanceFor > 0
                  ? 'ĐANG ĐỔI TƯ THẾ…'
                  : '${m.stanceName}${m.usingLowCover
                        ? ' · GẦN VẬT CHẮN'
                        : m.stance == PlayerStance.prone && m.inVegetation
                        ? ' · KÍN TRONG BỤI'
                        : ''}',
              key: const ValueKey('stance-status'),
              style: const TextStyle(color: _teal, fontSize: 10),
            ),
          ),
          if (m.lowHealth)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                'NGUY KỊCH · TÌM TÚI MÁU',
                key: const ValueKey('critical-health-warning'),
                style: const TextStyle(
                  color: Color(0xffff7770),
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          if (m.magicThreat)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                m.bossRifts.any((r) => !r.detonated)
                    ? 'VẾT NỨT · RỜI VÒNG ĐỎ NGAY'
                    : 'MA LỰC · NÉ NGANG / TÌM VẬT CHẮN',
                key: const ValueKey('magic-warning'),
                style: const TextStyle(
                  color: Color(0xffc6a5ef),
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          if (m.hidden) ...[
            const SizedBox(height: 5),
            Text(
              'ĐANG ẨN · ${m.hideFor.ceil()}s NÍN THỞ',
              style: const TextStyle(color: _teal, fontSize: 10),
            ),
            const SizedBox(height: 5),
            _bar(m.hideFor / TownRules.hideDuration, _teal, 3),
          ] else if (m.howlFor > 0)
            const Padding(
              padding: EdgeInsets.only(top: 5),
              child: Text(
                'TIẾNG HÚ · QUÁI ĐANG ĐẾN GẦN',
                key: ValueKey('threat-warning'),
                style: TextStyle(
                  color: _gold,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            )
          else if (m.threatDistance < 160)
            const Padding(
              padding: EdgeInsets.only(top: 5),
              child: Text(
                'NGUY HIỂM · QUÁI ÁP SÁT',
                style: TextStyle(color: Color(0xffed967e), fontSize: 10),
              ),
            ),
          if (m.blackoutFor > 0 && !tiny)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                'MẤT ĐIỆN · ${m.blackoutFor.ceil()}s',
                style: const TextStyle(color: _muted, fontSize: 10),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _mapOverlay(ExplorationModel m) => LayoutBuilder(
    builder: (context, size) => ColoredBox(
      color: const Color(0xec08131a),
      child: Center(
        child: SizedBox(
          width: math.min(size.maxWidth - 32, 790),
          height: math.min(size.maxHeight - 32, 720),
          child: _panel(
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _eyebrow('MỘT THỊ TRẤN LIỀN MẠCH'),
                            const SizedBox(height: 5),
                            const Text(
                              'BẢN ĐỒ TOÀN KHU VỰC',
                              style: TextStyle(
                                color: _cream,
                                fontSize: 16,
                                letterSpacing: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Đóng bản đồ',
                        onPressed: _closeMap,
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: m.world.mapWidth / m.world.mapHeight,
                        child: CustomPaint(
                          key: const ValueKey('full-town-map'),
                          painter: TownRadar(m, detailed: true),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (m.expedition != null)
                    Text(
                      'NHIỆM VỤ: ${m.expedition!.objective}\nVàng có số: vật phẩm nhiệm vụ · Vòng lục: điểm thoát',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: _gold, fontSize: 11),
                    ),
                  const Text(
                    '● Bạn · Lam: lõi · Lục: chỗ ẩn · Vàng: tiếp tế/súng/chìa · Đỏ: quái\nKhung phòng: phòng trú / kho · Cửa lam: mở · Cửa vàng: đóng',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: _muted, fontSize: 10, height: 1.5),
                  ),
                  Text(
                    'Đang ở ${m.world.locationAt(m.player)} · Thời gian tạm dừng khi xem bản đồ',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: _muted, fontSize: 10),
                  ),
                  TextButton(
                    onPressed: _closeMap,
                    child: const Text('M · TRỞ LẠI THỊ TRẤN'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  Widget _bar(double value, Color color, double height) => ClipRRect(
    borderRadius: BorderRadius.circular(2),
    child: LinearProgressIndicator(
      value: value.clamp(0, 1),
      minHeight: height,
      backgroundColor: const Color(0xff27373d),
      valueColor: AlwaysStoppedAnimation(color),
    ),
  );

  Widget _skill(
    String keyName,
    IconData icon,
    int? count,
    double cooldown,
    VoidCallback action,
    bool compact,
  ) => _panel(
    Tooltip(
      message: keyName == 'H'
          ? 'Dùng túi máu'
          : keyName == 'I'
          ? 'Túi đồ'
          : 'Thay đạn',
      child: InkWell(
        key: ValueKey('action-$keyName'),
        onTap:
            _model?.active == true &&
                cooldown == 0 &&
                (keyName != 'H' || _model!.health < 100) &&
                (count == null || count > 0)
            ? () => setState(action)
            : null,
        child: SizedBox(
          width: compact ? 46 : 64,
          height: compact ? 62 : 72,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                color:
                    cooldown > 0 ||
                        count == 0 ||
                        keyName == 'H' && _model!.health >= 100
                    ? _muted
                    : _gold,
                size: 20,
              ),
              const SizedBox(height: 5),
              Text(
                cooldown > 0
                    ? '${cooldown.ceil()}s'
                    : count == null
                    ? keyName
                    : '$keyName · $count',
                style: const TextStyle(color: _muted, fontSize: 10),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _pad(bool fire) {
    void update(PointerEvent e) {
      final delta = (e.localPosition - const Offset(52, 52)) / 38;
      final direction = delta.distance > 1 ? delta / delta.distance : delta;
      if (fire) {
        _touchFire = true;
        _mouseAt = null;
        final m = _model!;
        if (delta.distance > .25) {
          m.aim = m.player + TownView.movement(direction) * 400;
        } else {
          final enemies =
              m.enemies
                  .where(
                    (e) => e.alive && m.world.clearLine(m.player, e.position),
                  )
                  .toList()
                ..sort(
                  (a, b) => (a.position - m.player).distance.compareTo(
                    (b.position - m.player).distance,
                  ),
                );
          m.aim = enemies.isEmpty
              ? m.player + Offset(math.cos(m.facing), math.sin(m.facing)) * 300
              : enemies.first.position;
        }
      } else {
        _touchMove = direction;
      }
    }

    void release(PointerEvent e) {
      if (fire) {
        _touchFire = false;
      } else {
        _touchMove = Offset.zero;
      }
    }

    return Listener(
      key: ValueKey(fire ? 'town-aim' : 'town-move'),
      onPointerDown: (e) {
        if (_model!.active) update(e);
      },
      onPointerMove: (e) {
        if (_model!.active) update(e);
      },
      onPointerUp: release,
      onPointerCancel: release,
      child: Container(
        width: 104,
        height: 104,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0x940c1b22),
          border: Border.all(color: const Color(0x88687974)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              fire ? Icons.gps_fixed : Icons.open_with,
              color: fire ? _gold : _muted,
              size: 30,
            ),
            const SizedBox(height: 7),
            Text(
              fire ? 'NGẮM / BẮN' : 'DI CHUYỂN',
              style: const TextStyle(
                color: _muted,
                fontSize: 8,
                letterSpacing: 1,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _overlay(ExplorationModel m) {
    if (_awaitingTwoHands) {
      return ColoredBox(
        color: const Color(0xdc08151c),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: _panel(
              Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  key: ValueKey(
                    _awaitingResume
                        ? 'two-hands-resume-wait'
                        : 'two-hands-start-wait',
                  ),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.check_circle_outline,
                      color: _teal,
                      size: 40,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      _awaitingResume ? 'ĐÃ NHẬN TIẾP TỤC' : 'ĐÃ NHẬN BẮT ĐẦU',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: _cream,
                        fontSize: 21,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      _twoHandMode
                          ? 'Thả tay phải và mở rõ cả hai bàn tay trước ${hand.cameraLabel}.\nVán sẽ chạy khi hai tay sẵn sàng.'
                          : _awaitingResume
                          ? 'Mở bàn tay trước ${hand.cameraLabel} để tiếp tục ván hiện tại.'
                          : 'Đã nhận nắm tay. Mở bàn tay trước ${hand.cameraLabel} để vào Sinh tồn có quái.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: _muted, height: 1.6),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Thời gian đang dừng · Máu và đạn được giữ nguyên',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: _teal, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    final won = m.phase == FieldPhase.won;
    final paused = m.phase == FieldPhase.paused;
    final wheel = _handInput.wheelOpen || _handInput.waitingRelease;
    if (wheel) return _actionWheel(m);
    return ColoredBox(
      color: const Color(0xc9050e14),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: _panel(
              Padding(
                padding: const EdgeInsets.all(26),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      wheel
                          ? Icons.back_hand_outlined
                          : paused
                          ? Icons.pause_circle_outline
                          : won
                          ? Icons.radar
                          : Icons.heart_broken_outlined,
                      size: 36,
                      color: won
                          ? _teal
                          : !paused
                          ? const Color(0xffdc8b75)
                          : _gold,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      wheel
                          ? 'CHỌN THAO TÁC'
                          : paused
                          ? 'TẠM DỪNG'
                          : won
                          ? (_practiceMode
                                ? 'HOÀN THÀNH THỰC HÀNH'
                                : 'BẠN ĐÃ SỐNG SÓT')
                          : 'TÍN HIỆU ĐÃ MẤT',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: _cream,
                        fontSize: 23,
                        letterSpacing: 2,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      wheel
                          ? (_handInput.waitingRelease
                                ? 'Mở tay ổn định để trở lại ván chơi.'
                                : 'Hàng trên: nạp đạn / ẩn / lướt né. Hạ tay để chọn đứng / ngồi / nằm. Chụm thả để chọn.')
                          : paused
                          ? (_bodyMode
                                ? (_startingBody
                                      ? 'Đã nhận nắm tay. Đang chờ camera thấy rõ hai vai để tiếp tục.'
                                      : 'Mở một bàn tay rõ vào camera, rồi nắm giữ 3 giây để tiếp tục ván hiện tại.')
                                : _twoHandMode
                                ? 'Nắm tay phải khoảng 0,5 giây để bấm Tiếp tục.\nSau đó thả và mở cả hai tay để chơi tiếp.'
                                : _handMode
                                ? (!hand.valid || !hand.ready
                                      ? 'Đưa bàn tay mở rõ vào camera. Nắm bàn tay giữ 3 giây, rồi mở tay để tiếp tục.'
                                      : 'Nắm bàn tay giữ 3 giây, rồi mở tay để tiếp tục ván hiện tại.')
                                : 'Thị trấn đang chờ bạn trở lại.')
                          : won
                          ? (_practiceMode
                                ? 'Bạn đã hoàn thành 11 bài điều khiển. Sẵn sàng vào thị trấn!'
                                : 'Bạn đã giữ được tín hiệu trong 180 giây.')
                          : m.deathReason,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: _muted, height: 1.6),
                    ),
                    if (_twoHandMode && !paused)
                      const Padding(
                        padding: EdgeInsets.only(top: 10),
                        child: Text(
                          'Mở hai tay, chụm rồi thả tay ngắm để chơi lại.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: _teal, fontSize: 12),
                        ),
                      ),
                    if (_handMode && paused)
                      Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: Column(
                          children: [
                            LinearProgressIndicator(
                              key: const ValueKey('resume-fist-progress'),
                              value: _bodyMode && !_bodyEntry
                                  ? (_motionControl.confirmFor / .8).clamp(
                                      0.0,
                                      1.0,
                                    )
                                  : _handInput.fistProgress(_resumeHoldSeconds),
                              minHeight: 6,
                              color: _gold,
                              backgroundColor: const Color(0xff263b42),
                              semanticsLabel: _twoHandMode
                                  ? 'Nắm tay phải để tiếp tục'
                                  : 'Nắm một bàn tay 3 giây để tiếp tục',
                            ),
                            if (_bodyMode && !_bodyEntry && !_startingBody) ...[
                              const SizedBox(height: 7),
                              Text(
                                _bodyAwaitingRelease
                                    ? 'TÁCH HAI CỔ TAY ĐỂ TIẾP TỤC'
                                    : 'CHẮP CỔ TAY ${_motionControl.confirmFor.toStringAsFixed(1)} / 0,8s',
                                style: const TextStyle(
                                  color: _gold,
                                  fontSize: 11,
                                ),
                              ),
                            ] else if (!_twoHandMode) ...[
                              const SizedBox(height: 7),
                              Text(
                                'GIỮ NẮM ${(_handInput.fistProgress(_resumeHoldSeconds) * _resumeHoldSeconds).toStringAsFixed(1)} / 3s',
                                key: const ValueKey(
                                  'one-hand-resume-countdown',
                                ),
                                style: const TextStyle(
                                  color: _gold,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    if (wheel) ...[
                      const SizedBox(height: 22),
                      Row(
                        children: [
                          for (final i in [0, 2, 1])
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: OutlinedButton(
                                  onPressed: _handInput.waitingRelease
                                      ? null
                                      : () => setState(
                                          () => _handInput.select(i),
                                        ),
                                  style: OutlinedButton.styleFrom(
                                    side: BorderSide(
                                      color: _handInput.selection == i
                                          ? _gold
                                          : _muted,
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 14,
                                    ),
                                    child: Column(
                                      children: [
                                        Icon(
                                          i == 0
                                              ? Icons.refresh
                                              : i == 1
                                              ? Icons.directions_run
                                              : Icons.visibility_off_outlined,
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          i == 0
                                              ? 'Nạp đạn'
                                              : i == 1
                                              ? 'Lướt né'
                                              : m.hidden
                                              ? 'Rời chỗ ẩn'
                                              : 'Ẩn nấp',
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      _wheelPostures(m),
                      TextButton(
                        onPressed: () =>
                            setState(() => _handInput.select(null)),
                        child: const Text('Hủy chọn'),
                      ),
                    ] else ...[
                      if (!paused) ...[
                        if (m.expedition != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            '${m.expedition!.title} · ${m.expedition!.found.length}/3 vật phẩm',
                            textAlign: TextAlign.center,
                          ),
                          Text(
                            m.expedition!.extracted
                                ? 'Đã sơ tán · tiến trình được giữ lại'
                                : 'Chưa sơ tán · thành tích đã đạt vẫn được giữ',
                            textAlign: TextAlign.center,
                          ),
                          for (final badge in _newBadges)
                            Text(
                              'HUY HIỆU MỚI: $badge',
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: _gold),
                            ),
                          const SizedBox(height: 10),
                          Text(
                            _expedition.nextGoal,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: _teal),
                          ),
                          if (_expedition.saveFailed)
                            const Text(
                              'Chưa lưu được bộ sưu tập trên thiết bị.',
                              style: TextStyle(color: Colors.orange),
                            ),
                          TextButton(
                            onPressed: _openExpedition,
                            child: const Text('Xem huy hiệu và ngoại hình'),
                          ),
                        ],
                        const SizedBox(height: 22),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            _menuFact(_time(m.elapsed.floor()), 'THỜI GIAN'),
                            _menuFact('${m.kills}', 'HẠ GỤC'),
                            _menuFact('${m.score}', 'ĐIỂM'),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Lõi tín hiệu ${m.cores}/3  ·  Chính xác ${m.shots == 0 ? 0 : (m.hits / m.shots * 100).round()}%',
                          style: const TextStyle(color: _muted, fontSize: 12),
                        ),
                        if (!_practiceMode) ...[
                          const SizedBox(height: 12),
                          Text(
                            'Độ khó: ${m.difficulty.label}',
                            style: const TextStyle(color: _gold, fontSize: 13),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Máu ${m.health.ceil()}/100 · Túi máu ${m.medkits}/3\n${m.gun.name}: ${m.ammo} viên · Dự trữ ${m.reserve}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: _muted,
                              fontSize: 12,
                              height: 1.6,
                            ),
                          ),
                          if (widget.results != null &&
                              _completedResult != null) ...[
                            const SizedBox(height: 16),
                            ResultSaveNotice(
                              journal: widget.results!,
                              resultId: _completedResult!.id,
                            ),
                          ],
                          if (widget.onResultDetails != null &&
                              _completedResult != null)
                            TextButton.icon(
                              key: const ValueKey('last-result-detail'),
                              onPressed: () => _openPortal(
                                () =>
                                    widget.onResultDetails!(_completedResult!),
                              ),
                              icon: const Icon(
                                Icons.receipt_long_outlined,
                                size: 18,
                              ),
                              label: const Text('Xem chi tiết lượt chơi'),
                            ),
                        ],
                      ],
                      if (paused) ...[
                        if (_bodyMode) ...[
                          TextButton.icon(
                            onPressed: _motion.fresh
                                ? () {
                                    _motionControl.calibrate(_motion.frame!);
                                    setState(
                                      () => _hint =
                                          'Đã đặt lại tâm. Mở một tay rồi nắm giữ 3 giây để tiếp tục.',
                                    );
                                  }
                                : null,
                            icon: const Icon(Icons.center_focus_strong),
                            label: const Text(
                              'Đặt lại tâm theo tư thế hiện tại',
                            ),
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'CƠ THỂ + 1 TAY: Dịch người để chạy, tay phải ngắm, chụm cái–trỏ tay trái để bắn. Giơ tay phải 0,8s rồi hạ để nạp đạn/tương tác; giữ 2s rồi hạ để đổi súng. Ở màn tạm dừng: mở một tay rồi nắm giữ 3 giây để tiếp tục.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: _gold),
                          ),
                          Text(
                            _bodyEntry
                                ? (hand.ready
                                      ? 'Đã thấy tay · nắm giữ 3 giây'
                                      : 'Đưa một bàn tay rõ vào camera')
                                : _motion.fresh
                                ? 'Đã thấy nửa thân trên'
                                : 'Chưa thấy rõ nửa thân trên · Ngồi/đứng thẳng trước camera',
                          ),
                        ],
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            _controlChoice(false),
                            _controlChoice(true),
                            _controlChoice(true, twoHands: true),
                          ],
                        ),
                      ],
                      if (_hint.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            _hint,
                            style: const TextStyle(color: _gold),
                          ),
                        ),
                      const SizedBox(height: 24),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: paused
                              ? _resume
                              : () => _start(retry: !won),
                          child: Text(
                            paused
                                ? 'TIẾP TỤC'
                                : _practiceMode
                                ? 'LUYỆN LẠI'
                                : won
                                ? 'CHƠI LƯỢT MỚI'
                                : 'CHƠI LẠI MAP',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.5,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (paused) ...[
                        TextButton(
                          onPressed: _help,
                          child: const Text('Xem cách điều khiển'),
                        ),
                        TextButton(
                          onPressed: _settings,
                          child: const Text('Cài đặt'),
                        ),
                      ],
                      TextButton(
                        onPressed: _home,
                        child: const Text('Về trang chủ'),
                      ),
                      if (!paused && !won)
                        const Padding(
                          padding: EdgeInsets.only(top: 10),
                          child: Text(
                            'Quái bắn ma lực từ xa. Né ngang, nấp vật chắn; bắn quái gây nhiễu khi nó tụ phép để ngắt đòn. Boss hở giáp sau khi tung phép.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: _muted,
                              fontSize: 11,
                              height: 1.6,
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _mute() {
    setState(() => settings.muted = !settings.muted);
    if (settings.muted) unawaited(audio.silenceTension());
    unawaited(audio.sync(playing: _model?.active == true));
    unawaited(_saveSettings());
  }

  Future<void> _help() async {
    if (_model?.active == true) _pause();
    await showDialog<void>(
      context: _navigator.currentContext!,
      builder: (context) => AlertDialog(
        title: const Text('Sống sót trong thị trấn'),
        content: SingleChildScrollView(
          child: SizedBox(
            width: 470,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Giữ mạng sống trong 180 giây. Nhặt lõi tín hiệu để có thêm điểm; không bắt buộc để thắng.',
                  style: TextStyle(color: _cream, height: 1.6),
                ),
                const SizedBox(height: 20),
                _eyebrow('BÀN PHÍM VÀ CHUỘT'),
                const SizedBox(height: 8),
                const Text(
                  'WASD / mũi tên: đi lại\nChuột: ngắm · Giữ chuột trái hoặc F: bắn\n1/2/3: súng lục / súng trường / shotgun · V: đổi súng\nR: thay đạn · Chỉ súng gây sát thương\nH: băng bó 2,8 giây (+40 máu), túi chứa tối đa 3 túi máu\nI: túi đồ · E: mở/đóng cửa, lấy tiếp tế\nX: ngồi xổm / đứng · Z: nằm / đứng\nShift: chạy khi đứng · Space: lướt né\nKhi nằm: Space đứng dậy, bấm tiếp sau đó để lướt\nG: ẩn / rời chỗ ẩn · M: xem toàn thị trấn\nEsc / P: tạm dừng',
                  style: TextStyle(color: _muted, height: 1.8),
                ),
                const SizedBox(height: 20),
                if (_twoHandMode) ...[
                  _eyebrow('HAI TAY · CỬ CHỈ TRỰC TIẾP'),
                  const SizedBox(height: 8),
                  const Text(
                    'Trang đầu và màn Tạm dừng: nắm tay phải khoảng 0,5 giây để bấm Bắt đầu/Tiếp tục. Sau khi xác nhận, thả tay phải và mở cả hai tay để ván chạy.\nTay di chuyển (mặc định trái): mở/dịch để đi; hất lên để né.\nNắm ngắn rồi mở: đổi Đứng → Ngồi → Nằm.\nChụm/thả ngắn: mở cửa/lấy đồ khi ở gần, hoặc ẩn/rời ẩn.\nChụm giữ ≥0,8 giây rồi thả: băng bó.\nTay ngắm (mặc định phải): dịch để ngắm, chụm giữ để bắn.\nNắm ngắn/thả: nạp đạn; nắm ≥0,8 giây/thả: đổi súng.\nNắm tay di chuyển ≥0,8 giây: mở bảng 12 thao tác, chọn hoàn toàn bằng tay ngắm.\nNắm cả hai tay ≥0,8 giây: tạm dừng. Thả ra rồi nắm tay phải lần mới để tiếp tục.\nỞ màn kết quả: mở hai tay, chụm tay ngắm ≥0,12 giây rồi thả để chơi lại. Mất một tay tự tạm dừng.\nCó thể đổi vai hai tay trong Cài đặt.',
                    style: TextStyle(color: _muted, height: 1.7),
                  ),
                  const SizedBox(height: 20),
                ],
                _eyebrow(_bodyMode ? 'CƠ THỂ + TAY' : 'MỘT BÀN TAY'),
                const SizedBox(height: 8),
                Text(
                  _bodyMode
                      ? 'Dịch thân để đi, tay phải ngắm. Chụm cái–trỏ tay trái để bắn, thả để ngừng. Giơ tay phải cao hơn vai giữ 0,8 giây rồi hạ để mở cửa/lấy tiếp tế khi ở gần; ở chỗ khác thì nạp đạn. Giữ đủ 2 giây rồi hạ để đổi súng. Theo dõi tên hành động và thanh tiến độ. Mở một tay rồi nắm giữ 3 giây để bắt đầu/tiếp tục.'
                      : 'Mở tay và dịch lòng bàn tay: di chuyển\nChụm ngón cái với ngón trỏ: ngắm và bắn ở mọi tư thế\nNâng nhanh bàn tay đang mở: lướt; về tâm để dùng lại\nNắm ngắn rồi mở: thay đạn\nNắm 0,8 giây: mở vòng thao tác\nHàng trên: trái nạp đạn, giữa ẩn, phải lướt né\nHàng giữa: trái đứng, giữa ngồi, phải nằm\nHàng dưới: trái băng bó, giữa đổi súng, phải tương tác\nChụm rồi thả để chọn, mở tay để trở lại\nF1: hiệu chỉnh tay mở · F2: hiệu chỉnh chụm\nC: đặt lại tâm di chuyển\nMở tay trước camera, nắm giữ 3 giây rồi mở tay để Bắt đầu hoặc Tiếp tục. Mất tay: ván tự tạm dừng; nhận lại tay rồi thực hiện cử chỉ này để chơi tiếp.',
                  style: TextStyle(color: _muted, height: 1.8),
                ),
                const SizedBox(height: 20),
                _eyebrow('CẢM ỨNG'),
                const SizedBox(height: 8),
                const Text(
                  'Cần trái để đi. Kéo cần phải để ngắm và bắn. Chạm giữa cần phải để bắn quái gần nhất. Nút mũi tên giữa màn để lướt.',
                  style: TextStyle(color: _muted, height: 1.7),
                ),
                const SizedBox(height: 20),
                _eyebrow('ĐỌC ĐÒN TẤN CÔNG'),
                const SizedBox(height: 8),
                const Text(
                  'Rời vòng đỏ trước khi quái đánh. Boss có giáp; bắn lúc vòng vàng sáng để gây đủ sát thương. Dưới nửa máu, boss chuyển giai đoạn hai: cầu ma lực nhanh hơn và hai vùng nổ báo trước 1,4 giây.\nPhòng trú có tiếp tế và cửa đóng để cắt truy đuổi; quái có thể phá cửa. Tìm chìa ở phố cổ để mở kho. Băng bó bị ngắt khi di chuyển, bắn hoặc trúng đòn, nhưng chưa mất túi máu. Quái có thể giết bạn khi máu về 0.',
                  style: TextStyle(color: _muted, height: 1.7),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Đã hiểu'),
          ),
        ],
      ),
    );
  }

  Future<void> _settings() async {
    await showDialog<void>(
      context: _navigator.currentContext!,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Cài đặt'),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 350,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Tắt âm thanh'),
                    value: settings.muted,
                    onChanged: (v) {
                      update(() => settings.muted = v);
                      unawaited(audio.sync(playing: _model?.active == true));
                    },
                  ),
                  SwitchListTile(
                    title: const Text('Đổi vai hai tay'),
                    subtitle: const Text('Tay phải di chuyển, tay trái ngắm'),
                    contentPadding: EdgeInsets.zero,
                    value: settings.swapHands,
                    onChanged: (value) {
                      if (_model?.active == true) _pause();
                      update(() => settings.swapHands = value);
                      _handInput.swapHands = value;
                      _handInput.reset();
                      setState(() {});
                    },
                  ),
                  const Text('Âm nền', style: TextStyle(color: _muted)),
                  Slider(
                    value: settings.music,
                    onChanged: (v) {
                      update(() => settings.music = v);
                      unawaited(audio.sync(playing: _model?.active == true));
                    },
                  ),
                  const Text(
                    'Hiệu ứng âm thanh',
                    style: TextStyle(color: _muted),
                  ),
                  Slider(
                    value: settings.effects,
                    onChanged: (v) => update(() => settings.effects = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Giảm hiệu ứng'),
                    subtitle: const Text('Giảm mưa, sương và nhịp cảnh báo đỏ'),
                    value: _reducedEffects,
                    onChanged: (v) {
                      update(() => _reducedEffects = v);
                      settings.reducedEffects = v;
                      setState(() {});
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Hiện camera góc nhỏ khi chơi'),
                    subtitle: Text(
                      hand.usesPhoneCamera
                          ? 'Hiển thị hình ảnh bàn tay ở góc màn hình trong trận (tốn thêm một chút pin)'
                          : 'Hiển thị khung hình bàn tay ở góc màn hình trong trận',
                    ),
                    value: settings.inGameCamera,
                    onChanged: (v) {
                      update(() => settings.inGameCamera = v);
                      settings.inGameCamera = v;
                      _syncHandPreview();
                      setState(() {});
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                unawaited(_saveSettings());
                setState(() {});
                Navigator.pop(context);
              },
              child: const Text('Xong'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _handPreview({
    bool compact = false,
    bool inGame = false,
  }) => RepaintBoundary(
    child: _panel(
      Padding(
        padding: EdgeInsets.all(inGame ? 4 : 7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: _showBodyCamera
                  ? _motion.aspect
                  : hand.previewAspectRatio,
              child: _showBodyCamera
                  ? AnimatedBuilder(
                      animation: _motion,
                      builder: (context, _) => _motion.preview == null
                          ? const Center(
                              child: Icon(
                                Icons.accessibility_new,
                                color: _muted,
                                size: 28,
                              ),
                            )
                          : Stack(
                              fit: StackFit.expand,
                              children: [
                                Image.memory(
                                  _motion.preview!,
                                  gaplessPlayback: true,
                                  fit: BoxFit.contain,
                                ),
                                if (_motion.fresh && _motion.frame != null)
                                  CustomPaint(
                                    painter: BodyOverlay(
                                      _motion.frame!,
                                      _motion.aspect,
                                    ),
                                  ),
                              ],
                            ),
                    )
                  : ValueListenableBuilder<Uint8List?>(
                      valueListenable: hand.preview,
                      builder: (context, bytes, child) => bytes == null
                          ? const Center(
                              child: Icon(
                                Icons.videocam_outlined,
                                color: _muted,
                                size: 28,
                              ),
                            )
                          : Stack(
                              fit: StackFit.expand,
                              children: [
                                Image.memory(
                                  bytes,
                                  gaplessPlayback: true,
                                  fit: BoxFit.contain,
                                ),
                                CustomPaint(
                                  painter: _twoHandMode
                                      ? TownHandsPreviewPainter(
                                          hand.latest,
                                          swap: settings.swapHands,
                                        )
                                      : HandPreviewPainter(
                                          hand.latest?.points ?? [],
                                          hand.pinched,
                                        ),
                                ),
                              ],
                            ),
                    ),
            ),
            if (inGame)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        _showBodyCamera
                            ? (_motion.fresh
                                  ? 'CƠ THỂ SẴN SÀNG'
                                  : 'TÌM CƠ THỂ...')
                            : _twoHandMode
                            ? (hand.twoHandsReady
                                  ? '2 TAY SẴN SÀNG'
                                  : 'TÌM 2 TAY...')
                            : (hand.ready
                                  ? (hand.pinched ? 'CHỤM' : 'SẴN SÀNG')
                                  : 'TÌM TAY...'),
                        style: TextStyle(
                          color:
                              (_showBodyCamera
                                  ? _motion.fresh
                                  : (_twoHandMode
                                        ? hand.twoHandsReady
                                        : hand.ready))
                              ? _teal
                              : _gold,
                          fontSize: 8,
                          fontWeight: FontWeight.w600,
                          letterSpacing: .5,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 4),
                    if (_showBodyCamera || hand.usesLocalCamera)
                      GestureDetector(
                        onTap: _showVisionPerformance,
                        child: Text(
                          _showBodyCamera
                              ? '${_motion.telemetry['result_fps'] != null ? (_motion.telemetry['result_fps'] as num).toStringAsFixed(0) : '—'} FPS'
                              : '${hand.latest?.number('result_fps')?.toStringAsFixed(0) ?? '—'} FPS',
                          style: const TextStyle(color: _muted, fontSize: 8),
                        ),
                      ),
                  ],
                ),
              )
            else ...[
              const SizedBox(height: 7),
              Text(
                _showBodyCamera
                    ? (_motion.fresh
                          ? 'CƠ THỂ SẴN SÀNG · TAY PHẢI NGẮM, CHỤM CÁI–TRỎ TAY TRÁI ĐỂ BẮN'
                          : _motion.status)
                    : _twoHandMode
                    ? (_model == null
                          ? (hand.handReady('right')
                                ? (_practiceMode
                                      ? 'TAY PHẢI SẴN SÀNG · NẮM 3s VÀO SINH TỒN'
                                      : 'TAY PHẢI SẴN SÀNG · NẮM KHOẢNG 0,5s ĐỂ BẮT ĐẦU')
                                : hand.statusMessage)
                          : !hand.twoHandsReady
                          ? 'Cần hai tay rõ, tách nhau trong khung. ${hand.statusMessage}'
                          : 'HAI TAY SẴN SÀNG · ${settings.swapHands ? 'PHẢI ĐI / TRÁI NGẮM' : 'TRÁI ĐI / PHẢI NGẮM'}')
                    : !hand.ready
                    ? hand.statusMessage
                    : hand.pinched
                    ? 'CHỤM: NGẮM VÀ BẮN'
                    : 'TAY ĐÃ SẴN SÀNG',
                maxLines: 3,
                style: TextStyle(
                  color:
                      (_showBodyCamera
                          ? _motion.fresh
                          : (_twoHandMode
                                ? (_model == null
                                      ? hand.handReady('right')
                                      : hand.twoHandsReady)
                                : hand.ready))
                      ? _teal
                      : _gold,
                  fontSize: 10,
                  height: 1.4,
                ),
              ),
              if (_showBodyCamera || hand.usesLocalCamera) ...[
                const SizedBox(height: 6),
                Text(
                  _showBodyCamera
                      ? '${_motion.telemetry['accelerator']?.toString().toUpperCase() ?? 'GPU'} · ${_motion.telemetry['result_fps'] != null ? (_motion.telemetry['result_fps'] as num).toStringAsFixed(1) : '—'} FPS · ${_motion.telemetry['processing_ms'] != null ? (_motion.telemetry['processing_ms'] as num).toStringAsFixed(0) : '—'} ms'
                      : '${hand.latest?.text('accelerator', 'Đang nạp').toUpperCase() ?? 'ĐANG NẠP'} · ${hand.latest?.number('result_fps')?.toStringAsFixed(1) ?? '—'} FPS · ${hand.latest?.number('processing_ms')?.toStringAsFixed(0) ?? '—'} ms',
                  key: const ValueKey('hand-preview-performance'),
                  style: const TextStyle(color: _muted, fontSize: 10),
                ),
                TextButton.icon(
                  key: const ValueKey('show-vision-performance'),
                  onPressed: _showVisionPerformance,
                  icon: const Icon(Icons.speed, size: 14),
                  label: const Text(
                    'Thông số FPS / GPU',
                    style: TextStyle(fontSize: 10),
                  ),
                ),
                TextButton.icon(
                  key: const ValueKey('hand-preview-diagnostics'),
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(
                        text:
                            '${hand.cameraDiagnostics}\n${VisionMetrics(hand.latest?.data).report(pointerSensitivity: settings.sensitivity, movementSensitivity: settings.movementSensitivity)}',
                      ),
                    );
                    if (mounted) {
                      setState(
                        () => _hint =
                            'Đã sao chép chẩn đoán camera. Bạn có thể dán vào cuộc trò chuyện.',
                      );
                    }
                  },
                  icon: const Icon(Icons.copy, size: 14),
                  label: const Text(
                    'Sao chép chẩn đoán camera',
                    style: TextStyle(fontSize: 10),
                  ),
                ),
              ],
              if (!compact && _twoHandMode && _model == null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: LinearProgressIndicator(
                    key: const ValueKey('start-fist-progress'),
                    value: _handInput.startFistProgress,
                    minHeight: 6,
                    color: _gold,
                    backgroundColor: const Color(0xff263b42),
                    semanticsLabel: 'Nắm tay phải để bắt đầu sinh tồn',
                  ),
                ),
              if (!compact && _twoHandMode && _model == null)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(
                    'NẮM TAY PHẢI 0,5s: BẮT ĐẦU SINH TỒN.\nSau đó thả tay phải và mở cả hai tay để vào ván.\nNắm ngắn tay đi: đổi tư thế. Chụm ngắn: cửa/ẩn; giữ 0,8s/thả: băng bó.\nNắm ngắn tay ngắm: nạp; giữ 0,8s/thả: đổi súng.\nNắm tay đi 0,8s: bảng chọn bằng tay.',
                    style: TextStyle(color: _muted, fontSize: 10, height: 1.5),
                  ),
                ),
              if (!(_showBodyCamera
                  ? _motion.fresh
                  : (_twoHandMode
                        ? (_model == null
                              ? hand.handReady('right')
                              : hand.twoHandsReady)
                        : hand.ready)))
                TextButton(
                  onPressed: () {
                    if (_showBodyCamera) {
                      _motion.start(cameraIndex: settings.cameraIndex);
                    } else {
                      hand.retry();
                    }
                  },
                  child: const Text(
                    'Kết nối lại',
                    style: TextStyle(fontSize: 10),
                  ),
                ),
            ],
          ],
        ),
      ),
    ),
  );
  Widget _panel(Widget child) => Container(
    decoration: BoxDecoration(
      color: const Color(0xd90c1a21),
      border: Border.all(color: const Color(0x66556766)),
      borderRadius: BorderRadius.circular(4),
    ),
    child: child,
  );
  Widget _eyebrow(String text) => Text(
    text,
    style: const TextStyle(
      color: _gold,
      fontSize: 10,
      letterSpacing: 2.5,
      fontWeight: FontWeight.w600,
    ),
  );
}
