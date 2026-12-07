import 'dart:async';
import 'dart:math';
import 'dart:ui' show FontFeature;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/workout_models.dart';
import '../models/workout_draft.dart';
import '../services/workout_draft_store.dart';
import '../services/feedback_service.dart';
import '../core/theme/app_theme.dart';
import '../core/widgets/liquid_glass_card.dart';
import '../core/widgets/rep_signal.dart';
import '../core/widgets/session_review.dart';
import '../core/workout/push_up_pose_counter.dart';
import '../core/workout/rep_input_controller.dart';
import 'camera_workout_screen.dart';

typedef WorkoutCameraBuilder = Widget Function(
  ValueChanged<PushUpPoseResult> onPoseResult,
  WorkoutCameraProgress progress,
  Widget? pausedContent,
);

enum WorkoutEntryStatus { ready, loading, recoverable, active, checkDraft }

class WorkoutScreen extends StatefulWidget {
  final PushUpRoutine activeRoutine;
  final List<PushUpRoutine> routines;
  final AppSettings settings;
  final FeedbackService feedback;
  final ValueChanged<PushUpRoutine> onSelectRoutine;
  final DateTime Function()? clock;
  final DateTime Function()? wallClock;
  final WorkoutDraftStore? draftStore;
  final WorkoutCameraBuilder? cameraBuilder;
  final void Function(List<int> setsCompleted, int totalReps, int durationSec)?
      onFinishWorkout;
  final Future<void> Function(WorkoutDraft draft)? onPersistWorkout;
  final int draftGeneration;
  final ValueChanged<WorkoutEntryStatus>? onEntryStatusChanged;

  const WorkoutScreen({
    super.key,
    required this.activeRoutine,
    required this.routines,
    required this.settings,
    required this.feedback,
    required this.onSelectRoutine,
    this.onFinishWorkout,
    this.onPersistWorkout,
    this.draftGeneration = 0,
    this.onEntryStatusChanged,
    this.clock,
    this.wallClock,
    this.draftStore,
    this.cameraBuilder,
  }) : assert(onFinishWorkout != null || onPersistWorkout != null);

  @override
  WorkoutScreenState createState() => WorkoutScreenState();
}

class WorkoutScreenState extends State<WorkoutScreen>
    with WidgetsBindingObserver {
  late final WorkoutDraftStore? _draftStore = widget.draftStore ??
      (widget.onPersistWorkout != null
          ? SharedPreferencesWorkoutDraftStore.instance
          : null);
  WorkoutEntryStatus? _publishedEntryStatus;
  bool _entryNotificationScheduled = false;
  bool _loadingDraft = false;
  bool _invalidDraft = false;
  bool _draftReadFailed = false;
  bool _draftWriteFailed = false;
  bool _busy = false;
  int _draftWriteEpoch = 0;
  WorkoutDraft? _recoverable;
  WorkoutDraft? _restoring;
  WorkoutDraft? _commitPending;
  String? _sessionId;
  PushUpRoutine? _sessionRoutine;
  WorkoutAttribution? _attribution;
  String? _legacyDay;
  PushUpRoutine get _routine => _sessionRoutine ?? widget.activeRoutine;

  int _currentSetIndex = 0;
  int _currentReps = 0;
  int _totalRepsSession = 0;
  int _elapsedSeconds = 0;
  int _restRemaining = 60;
  bool _isResting = false;
  int? _restCompletedSeries;
  bool _isRunning = false;
  bool _cooldownActive = false;
  bool _cameraRouteActive = false;
  VoidCallback? _refreshCameraRoute;
  VoidCallback? _interruptCameraRest;
  ValueChanged<bool>? _onCameraRestFinished;

  bool get _appForeground {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return lifecycle == null || lifecycle == AppLifecycleState.resumed;
  }

  final GlobalKey _repSurfaceKey = GlobalKey();
  final _repInput = RepInputController();
  DateTime? _sessionStartedAt;
  DateTime? _restDeadline;
  final List<int> _completedSetsReps = [];

  Timer? _durationTimer;
  Timer? _restTimer;
  Timer? _cooldownTimer;
  final Stopwatch _clock = Stopwatch()..start();

  DateTime _now() =>
      widget.clock?.call() ?? DateTime.utc(2000).add(_clock.elapsed);

  DateTime _wallNow() => widget.wallClock?.call() ?? DateTime.now();

  int _elapsedAt(DateTime now) => _sessionStartedAt == null
      ? 0
      : now.difference(_sessionStartedAt!).inSeconds;

  int get _defaultRestSeconds =>
      _attribution?.routineRestSeconds ??
      _routine.restAfterSet(-1, widget.settings.restSeconds);

  int get _restDurationSeconds =>
      _routine.restAfterSet(_currentSetIndex, _defaultRestSeconds);

  PushUpVariant _selectedVariant = PushUpVariant.floor;

  String? get _variantId =>
      _sessionId == null ? _selectedVariant.id : _attribution?.variantId;

  // Preserve the existing camera path for older drafts lacking a variant.
  bool get _variantAllowsCamera =>
      _variantId == null ||
      PushUpVariant.fromId(_variantId)?.supportsCamera == true;

  void _recordSource(RepInputSource source) {
    final mode = source == RepInputSource.camera
        ? CountingMode.camera
        : CountingMode.manual;
    if (_sessionId == null) {
      final wall = _wallNow();
      _sessionId = _newSessionId();
      _sessionRoutine = widget.activeRoutine.frozen();
      _attribution = WorkoutAttribution(
        startedAtUtc: wall,
        localDay: WorkoutAttribution.dayOf(wall),
        offsetMinutes: wall.timeZoneOffset.inMinutes,
        routineId: _routine.id,
        targetSets: _routine.sets,
        configuredMode: _selectedVariant.supportsCamera
            ? widget.settings.countingMode
            : CountingMode.manual,
        variantId: _selectedVariant.id,
        effectiveMode: source == RepInputSource.camera
            ? EffectiveCountingMode.camera
            : EffectiveCountingMode.manual,
        bodyPart: widget.settings.bodyPart,
        routineRestSeconds: _defaultRestSeconds,
        setRestSeconds: _routine.setRestSeconds,
        natalKey: _routine.natalKey,
      );
      return;
    }
    // Do not fabricate a first source/settings for a recovered v1 session.
    _attribution = _attribution?.registerSource(mode);
  }

  bool get _mustResolveDraft =>
      _loadingDraft ||
      _invalidDraft ||
      _draftReadFailed ||
      _recoverable != null ||
      _restoring != null ||
      _commitPending != null ||
      _busy;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_draftStore != null) {
      _loadingDraft = true;
      unawaited(_loadDraft());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Android may have suspended the periodic timer. Treat a deadline that
      // passed away from the workout as already elapsed, without a late cue.
      _syncRest(announceExpiry: false);
      return;
    }
    _interruptCameraRest?.call();
    if (!_mustResolveDraft && _totalRepsSession > 0) {
      _checkpoint();
    }
  }

  Future<void> _loadDraft() async {
    WorkoutDraft? draft;
    bool invalid = false;
    bool readFailed = false;
    try {
      draft = await _draftStore?.load();
    } on FormatException {
      invalid = true;
    } catch (_) {
      readFailed = true;
    }
    if (!mounted) return;
    if (draft != null && draft.generation < widget.draftGeneration) {
      draft = null;
    } else if (draft != null && draft.generation > widget.draftGeneration) {
      invalid = true;
      draft = null;
    }
    setState(() {
      _loadingDraft = false;
      _invalidDraft = invalid;
      _draftReadFailed = readFailed;
      _recoverable = draft;
    });
  }

  String _newSessionId() {
    final random = Random.secure();
    return 'wk_${List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join()}';
  }

  int _restMillisecondsAt(DateTime now) => _restDeadline == null
      ? 0
      : _restDeadline!
          .difference(now)
          .inMilliseconds
          .clamp(0, WorkoutDraft.maxRestMs)
          .toInt();

  WorkoutDraft _snapshot({bool finishing = false}) {
    final now = _now();
    return WorkoutDraft(
      sessionId: _sessionId!,
      routine: _routine,
      generation: widget.draftGeneration,
      attribution: _attribution,
      legacyDay: _legacyDay,
      completedSets: _completedSetsReps,
      currentReps: _currentReps,
      elapsedSeconds: _elapsedAt(now),
      savedAt: _wallNow(),
      restMs: finishing ? 0 : _restMillisecondsAt(now),
      finishing: finishing,
    );
  }

  void _checkpoint() {
    final store = _draftStore;
    if (store == null || _mustResolveDraft) return;
    final epoch = ++_draftWriteEpoch;
    unawaited(() async {
      bool failed = false;
      try {
        if (_totalRepsSession == 0) {
          await store.clear();
        } else {
          await store.save(_snapshot());
        }
      } catch (_) {
        failed = true;
      }
      if (mounted && epoch == _draftWriteEpoch && failed != _draftWriteFailed) {
        setState(() => _draftWriteFailed = failed);
      }
    }());
  }

  void _resumeDraft(WorkoutDraft draft) {
    if (_busy ||
        _restoring != null ||
        draft != _recoverable ||
        draft.generation != widget.draftGeneration) {
      return;
    }
    final routine = widget.activeRoutine;
    if (WorkoutDraft.fingerprint(routine) ==
            WorkoutDraft.fingerprint(draft.routine) &&
        routine.name == draft.routine.name &&
        routine.restSeconds == draft.routine.restSeconds) {
      _applyDraft(draft);
      return;
    }
    // Resume using the exact recorded definition, including seasonal or
    // archived routines no longer available in the normal picker.
    setState(() => _restoring = draft);
    widget.onSelectRoutine(draft.routine);
  }

  void _applyDraft(WorkoutDraft draft) {
    final restMs = draft.remainingRestAt(_wallNow());
    setState(() {
      _recoverable = null;
      _restoring = null;
      _sessionId = draft.sessionId;
      _sessionRoutine = draft.routine;
      _attribution = draft.attribution;
      _selectedVariant = PushUpVariant.fromId(draft.attribution?.variantId) ??
          _selectedVariant;
      _legacyDay = draft.legacyDay;
      _completedSetsReps.addAll(draft.completedSets);
      _currentSetIndex = draft.completedSets.length;
      _currentReps = draft.currentReps;
      _totalRepsSession = draft.totalReps;
      _elapsedSeconds = draft.elapsedSeconds;
      _sessionStartedAt =
          _now().subtract(Duration(seconds: draft.elapsedSeconds));
      _isRunning = !draft.finishing;
      _isResting = !draft.finishing && restMs > 0;
      _restCompletedSeries = null;
      _restRemaining = (restMs / 1000).ceil();
      _restDeadline =
          _isResting ? _now().add(Duration(milliseconds: restMs)) : null;
      _commitPending = draft.finishing ? draft : null;
    });
    if (draft.finishing) {
      unawaited(_commitDraft(draft));
    } else {
      _startDurationTimer();
      if (_isResting) _scheduleRestTimer();
      _checkpoint();
    }
  }

  @override
  void didUpdateWidget(covariant WorkoutScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.draftGeneration != widget.draftGeneration) {
      ++_draftWriteEpoch;
      _resetWorkout();
      _recoverable = null;
      _restoring = null;
      _commitPending = null;
      _busy = false;
      _invalidDraft = false;
      _draftReadFailed = false;
      _draftWriteFailed = false;
      return;
    }
    final previous = oldWidget.activeRoutine;
    final current = widget.activeRoutine;
    final restoring = _restoring;
    if (restoring != null &&
        WorkoutDraft.fingerprint(restoring.routine) ==
            WorkoutDraft.fingerprint(current)) {
      // The shell updates the routine during its own rebuild; apply the
      // checkpoint before the next frame, without navigating from build().
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(_restoring, restoring)) _applyDraft(restoring);
      });
    } else if (_sessionRoutine == null &&
        (previous.id != current.id ||
            !listEquals(previous.sets, current.sets))) {
      _resetWorkout();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _durationTimer?.cancel();
    _restTimer?.cancel();
    _cooldownTimer?.cancel();
    _clock.stop();
    super.dispose();
  }

  void _startDurationTimer() {
    _sessionStartedAt ??= _now();
    _durationTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
      final elapsed = _elapsedAt(_now());
      if (mounted && elapsed != _elapsedSeconds) {
        final shouldCheckpoint = elapsed ~/ 10 != _elapsedSeconds ~/ 10;
        setState(() => _elapsedSeconds = elapsed);
        if (shouldCheckpoint && _totalRepsSession > 0) _checkpoint();
      }
    });
  }

  void _resetWorkout() {
    _durationTimer?.cancel();
    _durationTimer = null;
    _restTimer?.cancel();
    _restTimer = null;
    _cooldownTimer?.cancel();
    _cooldownTimer = null;
    setState(() {
      _currentSetIndex = 0;
      _currentReps = 0;
      _totalRepsSession = 0;
      _elapsedSeconds = 0;
      _restRemaining = _restDurationSeconds;
      _isResting = false;
      _restCompletedSeries = null;
      _isRunning = false;
      _cooldownActive = false;
      _repInput.reset();
      _sessionStartedAt = null;
      _restDeadline = null;
      _completedSetsReps.clear();
      _sessionId = null;
      _sessionRoutine = null;
      _attribution = null;
      _legacyDay = null;
    });
  }

  void _handleTouch() => _registerRep(RepInputSource.manual);

  void _registerRep(RepInputSource source) {
    if (_isResting ||
        _mustResolveDraft ||
        _cameraRouteActive != (source == RepInputSource.camera)) {
      return;
    }

    final now = _now();
    if (!_repInput.tryAccept(source, now,
        cooldownMs: widget.settings.cooldownMs)) {
      return;
    }
    _recordSource(source);

    if (!_isRunning) {
      _isRunning = true;
      _startDurationTimer();
    }

    setState(() {
      _currentReps++;
      _totalRepsSession++;
      _cooldownActive = true;
    });

    _cooldownTimer?.cancel();
    _cooldownTimer = Timer(
      Duration(milliseconds: widget.settings.cooldownMs),
      () {
        if (mounted) setState(() => _cooldownActive = false);
      },
    );

    widget.feedback.onRepCounted(_currentReps, widget.settings);

    final sets = _routine.sets;
    if (sets.isNotEmpty && _currentReps >= sets[_currentSetIndex]) {
      _completeCurrentSet();
    } else {
      _checkpoint();
    }
  }

  WorkoutCameraProgress _cameraProgress() {
    final sets = _routine.sets;
    return (
      setNumber: _currentSetIndex + 1,
      setCount: sets.length,
      accepted: _currentReps,
      target: _currentSetIndex < sets.length ? sets[_currentSetIndex] : null,
    );
  }

  bool get canStartQuickly =>
      !hasActiveSession && !_cameraRouteActive && !_isResting;

  bool get canQuickStartCamera => canStartQuickly && _variantAllowsCamera;

  Future<void> quickStart(CountingMode mode) async {
    if (!canStartQuickly) return;
    if (mode == CountingMode.camera && canQuickStartCamera) {
      await _openCamera(startWithFraming: true);
    }
    if (!mounted || _mustResolveDraft || _isResting || _cameraRouteActive) {
      return;
    }
    final target = _repSurfaceKey.currentContext;
    if (target != null && target.mounted) {
      await Scrollable.ensureVisible(target, alignment: .1);
    }
  }

  Future<void> _openCamera({bool startWithFraming = false}) async {
    if (_cameraRouteActive ||
        !_variantAllowsCamera ||
        !_appForeground ||
        _isResting ||
        _mustResolveDraft) {
      return;
    }
    final navigator = Navigator.of(context);
    setState(() => _cameraRouteActive = true);
    late final MaterialPageRoute<void> route;
    var betweenSets = false;
    var autoResume = true; // Applies only to this deliberately opened route.
    var segment = 0;
    var waitingForStartPose = false;
    var automaticStartPending = false;
    var cameraRestInterrupted = false;
    final generation = widget.draftGeneration;
    final ui = ValueNotifier((
      progress: _cameraProgress(),
      betweenSets: false,
      restSeconds: null as int?,
      completedReps: null as int?,
      autoResume: autoResume,
      restInterrupted: false,
    ));

    void refresh() {
      ui.value = (
        progress: _cameraProgress(),
        betweenSets: betweenSets,
        restSeconds: _isResting ? _restRemaining : null,
        completedReps: _completedSetsReps.lastOrNull,
        autoResume: autoResume,
        restInterrupted: cameraRestInterrupted,
      );
    }

    ValueChanged<PushUpPoseResult> forSegment(int cameraSegment) => (result) {
          if (!mounted ||
              !_appForeground ||
              !route.isCurrent ||
              widget.draftGeneration != generation ||
              cameraSegment != segment ||
              betweenSets ||
              _isResting ||
              _mustResolveDraft) {
            return;
          }
          if (result.readyAtTop || result.repCompleted) {
            automaticStartPending = false;
          }
          if (waitingForStartPose && result.readyAtTop) {
            waitingForStartPose = false;
            // If the movement was already accepted, don't overlap its signal.
            if (!result.repCompleted) {
              unawaited(widget.feedback.onCameraReady(widget.settings));
            }
          }
          if (!result.repCompleted) return;
          _registerRep(RepInputSource.camera);
          if ((!_isRunning || _commitPending != null) && route.isCurrent) {
            navigator.pop();
            return;
          }
          if (_isResting) {
            betweenSets = true;
            cameraRestInterrupted = !_appForeground;
            // Discard any final in-flight result from this camera segment.
            segment++;
          }
          refresh();
        };

    var onPoseResult = forSegment(segment);

    bool canStartNextSegment() =>
        mounted &&
        _appForeground &&
        route.isCurrent &&
        betweenSets &&
        !_isResting &&
        !_mustResolveDraft &&
        widget.draftGeneration == generation;

    bool resumeNextSegment({bool automatic = false}) {
      if (!canStartNextSegment()) return false;
      betweenSets = false;
      automaticStartPending = automatic;
      waitingForStartPose = true;
      onPoseResult = forSegment(segment);
      refresh();
      return true;
    }

    _refreshCameraRoute = refresh;
    _interruptCameraRest = () {
      if (automaticStartPending) {
        // Expiry is not permission to reopen after the app loses focus.
        // Also retire results queued for the abandoned automatic segment.
        automaticStartPending = false;
        waitingForStartPose = false;
        betweenSets = true;
        segment++;
      } else if (!betweenSets) {
        return;
      }
      cameraRestInterrupted = true;
      refresh();
    };
    _onCameraRestFinished = (timerElapsed) {
      if (!cameraRestInterrupted && canStartNextSegment()) {
        if (autoResume && resumeNextSegment(automatic: true)) return;
        // With auto-resume deliberately off, this signals the rest deadline,
        // not camera readiness. Manual reopening still waits for a valid top.
        if (!autoResume && timerElapsed) {
          unawaited(widget.feedback.onRestFinished(widget.settings));
        }
      }
      refresh();
    };
    route = MaterialPageRoute<void>(
      builder: (_) => ValueListenableBuilder(
        valueListenable: ui,
        builder: (context, state, _) {
          final pausedContent = state.betweenSets
              ? _CameraRestView(
                  progress: state.progress,
                  time: state.restSeconds == null
                      ? null
                      : _fmt(state.restSeconds!),
                  completedReps: state.completedReps,
                  autoResume: state.autoResume,
                  restInterrupted: state.restInterrupted,
                  onSkip: _endRest,
                  onAutoResumeChanged: (value) {
                    autoResume = value;
                    refresh();
                  },
                  onStart: () => resumeNextSegment(),
                )
              : null;
          return widget.cameraBuilder
                  ?.call(onPoseResult, state.progress, pausedContent) ??
              CameraWorkoutScreen(
                onPoseResult: onPoseResult,
                progress: state.progress,
                pausedContent: pausedContent,
                canActivate: () =>
                    mounted &&
                    _appForeground &&
                    !betweenSets &&
                    widget.draftGeneration == generation,
                startWithFraming: startWithFraming,
                suggestedDescentSeconds:
                    _routine.id == PushUpChallenge.tempoRoutine.id
                        ? PushUpChallenge.tempoDescentSeconds
                        : 2,
              );
        },
      ),
    );
    try {
      await navigator.push(route);
    } finally {
      _refreshCameraRoute = null;
      _interruptCameraRest = null;
      _onCameraRestFinished = null;
      if (mounted) setState(() => _cameraRouteActive = false);
      // The route can still be visible during its exit transition.
      await route.completed;
      ui.dispose();
    }
  }

  void _completeCurrentSet() {
    if (_isResting || _mustResolveDraft || _currentReps == 0) return;
    final sets = _routine.sets;
    if (sets.isNotEmpty && _currentSetIndex >= sets.length - 1) {
      _finishSession();
      return;
    }

    setState(() {
      _completedSetsReps.add(_currentReps);
      _currentSetIndex++;
      _currentReps = 0;
    });
    _startRest(afterSet: true);
  }

  void _startRest({bool afterSet = false}) {
    if (_isResting || _mustResolveDraft || !_isRunning) return;
    final duration = afterSet
        ? _routine.restAfterSet(_currentSetIndex - 1, _defaultRestSeconds)
        : _defaultRestSeconds;
    setState(() {
      _isResting = true;
      // Only a live, goal-reaching manual set earns the visual cue. The
      // restored draft and camera HUD never replay this presentation state.
      _restCompletedSeries = afterSet &&
              !_cameraRouteActive &&
              _routine.sets.isNotEmpty &&
              _completedSetsReps.last >= _routine.sets[_currentSetIndex - 1]
          ? _currentSetIndex
          : null;
      _restRemaining = duration;
      _restDeadline = _now().add(Duration(seconds: duration));
    });

    _scheduleRestTimer();
    _checkpoint();
  }

  void _scheduleRestTimer() {
    _restTimer?.cancel();
    _restTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _syncRest(announceExpiry: _appForeground);
    });
  }

  void _syncRest({required bool announceExpiry}) {
    final deadline = _restDeadline;
    if (!_isResting || deadline == null) return;
    final remaining =
        (deadline.difference(_now()).inMilliseconds / 1000).ceil();
    if (remaining <= 0) {
      _endRest(timerElapsed: announceExpiry, announce: announceExpiry);
    } else if (remaining != _restRemaining) {
      setState(() => _restRemaining = remaining);
      _refreshCameraRoute?.call();
    }
  }

  void _adjustRest(int seconds) {
    final deadline = _restDeadline;
    if (!_isResting || deadline == null) return;
    final now = _now();
    final currentMs = deadline.difference(now).inMilliseconds;
    if (currentMs <= 0) {
      _endRest(timerElapsed: true);
      return;
    }
    final minMs = currentMs < 5000 ? currentMs : 5000;
    final adjustedMs =
        (currentMs + seconds * 1000).clamp(minMs, 600000).toInt();
    setState(() {
      _restDeadline = now.add(Duration(milliseconds: adjustedMs));
      _restRemaining = (adjustedMs / 1000).ceil();
    });
    _checkpoint();
  }

  void _endRest({bool timerElapsed = false, bool announce = true}) {
    if (!_isResting) return;
    _restTimer?.cancel();
    _restTimer = null;
    setState(() {
      _isResting = false;
      _restCompletedSeries = null;
      _restDeadline = null;
    });
    final finishCameraRest = _onCameraRestFinished;
    if (finishCameraRest != null) {
      finishCameraRest(timerElapsed);
    } else if (announce) {
      unawaited(widget.feedback.onRestFinished(widget.settings));
    }
    _checkpoint();
  }

  void _undoLastRep() {
    if (_currentReps <= 0 || _isResting || _mustResolveDraft) return;
    if (_totalRepsSession == 1) {
      // At zero there is no session left to resume or attribute.
      _resetWorkout();
    } else {
      setState(() {
        _currentReps--;
        _totalRepsSession--;
      });
    }
    _checkpoint();
  }

  Future<void> _reviewSession() async {
    if (_totalRepsSession == 0 ||
        _mustResolveDraft ||
        _isResting ||
        _cameraRouteActive) return;
    final id = _sessionId;
    final startOrigin = _attribution?.effectiveMode;
    final hadCurrent = _currentReps > 0;
    final reviewed = await showSessionReview(
      context,
      name: _routine.name,
      reps: [..._completedSetsReps, if (hadCurrent) _currentReps],
      source: switch (startOrigin) {
        EffectiveCountingMode.camera => 'Câmara',
        EffectiveCountingMode.manual => 'Manual',
        EffectiveCountingMode.mixed => 'Câmara e manual',
        null => 'Origem não registada',
      },
      duration: _fmt(_elapsedAt(_now())),
    );
    if (!mounted ||
        reviewed == null ||
        _sessionId != id ||
        _mustResolveDraft ||
        _isResting) return;
    setState(() {
      _completedSetsReps
        ..clear()
        ..addAll(hadCurrent ? reviewed.take(reviewed.length - 1) : reviewed);
      if (hadCurrent) _currentReps = reviewed.last;
      _totalRepsSession = reviewed.fold(0, (sum, reps) => sum + reps);
    });
    _finishSession();
  }

  void _finishSession() {
    if (_totalRepsSession == 0 || _mustResolveDraft) return;
    if (_draftStore == null) {
      final sets = [..._completedSetsReps, if (_currentReps > 0) _currentReps];
      final total = _totalRepsSession;
      final elapsed = _elapsedAt(_now());
      _resetWorkout();
      widget.onFinishWorkout!(sets, total, elapsed);
      return;
    }
    final draft = _snapshot(finishing: true);
    _durationTimer?.cancel();
    _durationTimer = null;
    setState(() => _commitPending = draft);
    unawaited(_commitDraft(draft));
  }

  Future<void> _commitDraft(WorkoutDraft draft) async {
    if (_busy || !identical(_commitPending, draft)) return;
    final epoch = ++_draftWriteEpoch;
    bool stillCurrent() => mounted && epoch == _draftWriteEpoch;
    setState(() => _busy = true);
    final persist = widget.onPersistWorkout;
    final finish = widget.onFinishWorkout;
    try {
      await _draftStore?.save(draft);
      if (!stillCurrent()) return;
      if (persist != null) {
        await persist(draft);
      } else {
        finish!(draft.resultSets, draft.totalReps, draft.elapsedSeconds);
      }
      if (!stillCurrent()) return;
      await _draftStore?.clear();
      if (!stillCurrent()) return;
      _resetWorkout();
      setState(() {
        _commitPending = null;
        _busy = false;
        _draftWriteFailed = false;
      });
    } catch (_) {
      if (stillCurrent()) setState(() => _busy = false);
    }
  }

  bool get hasActiveSession =>
      _mustResolveDraft || _totalRepsSession > 0 || _draftWriteFailed;

  WorkoutEntryStatus get _entryStatus {
    if (_busy || _loadingDraft || _restoring != null) {
      return WorkoutEntryStatus.loading;
    }
    if (_invalidDraft ||
        _draftReadFailed ||
        _commitPending != null ||
        _recoverable?.finishing == true) {
      return WorkoutEntryStatus.checkDraft;
    }
    if (_recoverable != null) return WorkoutEntryStatus.recoverable;
    if (hasActiveSession) return WorkoutEntryStatus.active;
    return WorkoutEntryStatus.ready;
  }

  void _publishEntryStatus() {
    if (widget.onEntryStatusChanged == null ||
        _entryNotificationScheduled ||
        _publishedEntryStatus == _entryStatus) {
      return;
    }
    _entryNotificationScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _entryNotificationScheduled = false;
      final status = _entryStatus;
      if (_publishedEntryStatus != status) {
        _publishedEntryStatus = status;
        widget.onEntryStatusChanged?.call(status);
      }
    });
  }

  void resumeFromDashboard() {
    final draft = _recoverable;
    if (draft != null && _entryStatus == WorkoutEntryStatus.recoverable) {
      _resumeDraft(draft);
    }
  }

  Future<bool> confirmDiscard() async {
    if (_busy || _loadingDraft || _draftReadFailed || _restoring != null) {
      return false;
    }
    if (!hasActiveSession) return true;
    final committing =
        _commitPending != null || (_recoverable?.finishing ?? false);
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Descartar treino em curso?'),
            content: Text(
              committing
                  ? 'O rascunho será apagado. Um treino já gravado no histórico não será apagado.'
                  : 'As repetições desta sessão não serão guardadas.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Continuar treino'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Descartar'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed || !mounted) return false;
    return _discardDraft();
  }

  Future<bool> _discardDraft() async {
    if (_busy) return false;
    ++_draftWriteEpoch;
    setState(() => _busy = true);
    try {
      await _draftStore?.clear();
      if (!mounted) return false;
      _resetWorkout();
      setState(() {
        _busy = false;
        _recoverable = null;
        _restoring = null;
        _commitPending = null;
        _invalidDraft = false;
        _draftWriteFailed = false;
      });
      return true;
    } catch (_) {
      if (!mounted) return false;
      setState(() {
        _busy = false;
        _draftWriteFailed = true;
      });
      return false;
    }
  }

  Future<void> _requestReset() async {
    if (await confirmDiscard() && mounted && !hasActiveSession) _resetWorkout();
  }

  Widget _draftGate() {
    final draft = _recoverable;
    final commit = _commitPending;
    final loading = _loadingDraft || _restoring != null || _busy;
    final title =
        switch ((loading, _invalidDraft, _draftReadFailed, draft, commit)) {
      (true, _, _, _, _) => 'A preparar o treino',
      (_, true, _, _, _) => 'Rascunho incompatível',
      (_, _, true, _, _) => 'Não foi possível ler o rascunho',
      (_, _, _, _, WorkoutDraft()) => 'Não foi possível concluir a gravação',
      _ => 'Treino por terminar',
    };
    final description =
        switch ((loading, _invalidDraft, _draftReadFailed, draft, commit)) {
      (true, _, _, _, _) => null,
      (_, true, _, _, _) =>
        'O rascunho não pôde ser validado. Só será apagado se confirmares.',
      (_, _, true, _, _) =>
        'Tenta novamente para evitar substituir um treino guardado.',
      (_, _, _, _, WorkoutDraft()) =>
        'As repetições continuam disponíveis. Podes tentar gravar novamente.',
      (_, _, _, WorkoutDraft(), _) =>
        '${draft!.routine.name} · ${draft.totalReps} flexões',
      _ => null,
    };
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: LiquidGlassCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              if (description != null) ...[
                const SizedBox(height: 12),
                Text(description, textAlign: TextAlign.center),
              ],
              if (_draftWriteFailed && !loading) ...[
                const SizedBox(height: 12),
                const Text(
                    'Não foi possível atualizar o rascunho. Tenta novamente.'),
              ],
              const SizedBox(height: 16),
              if (loading)
                const CircularProgressIndicator(
                    semanticsLabel: 'A preparar o treino')
              else
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (_draftReadFailed)
                      FilledButton(
                        onPressed: () {
                          setState(() => _loadingDraft = true);
                          unawaited(_loadDraft());
                        },
                        child: const Text('Tentar novamente'),
                      ),
                    if (draft != null)
                      FilledButton(
                        onPressed: () => _resumeDraft(draft),
                        child: Text(draft.finishing
                            ? 'Concluir gravação'
                            : 'Retomar treino'),
                      ),
                    if (commit != null)
                      FilledButton(
                        onPressed: () => unawaited(_commitDraft(commit)),
                        child: const Text('Tentar guardar novamente'),
                      ),
                    if (!_draftReadFailed)
                      TextButton(
                        onPressed: () => unawaited(confirmDiscard()),
                        child: const Text('Descartar rascunho'),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _fmt(int sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    _publishEntryStatus();
    if (_mustResolveDraft) return _draftGate();
    final sets = _routine.sets;
    final isRoutine = sets.isNotEmpty;
    final target = isRoutine ? sets[_currentSetIndex] : 0;
    final progress =
        isRoutine && target > 0 ? (_currentReps / target).clamp(0.0, 1.0) : 0.0;
    final type = Theme.of(context).textTheme;
    final preferCamera = _variantAllowsCamera &&
        (_attribution?.configuredMode ?? widget.settings.countingMode) ==
            CountingMode.camera;
    final countingLocked = _isResting || _cameraRouteActive;

    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: _isResting,
          child: ExcludeSemantics(
            excluding: _isResting,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 650),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_draftWriteFailed)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              const Text(
                                  'Não foi possível guardar o progresso neste dispositivo.'),
                              TextButton(
                                onPressed: _checkpoint,
                                child: const Text('Tentar guardar novamente'),
                              ),
                            ],
                          ),
                        ),
                      LiquidGlassCard(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _SessionTag(
                              text: isRoutine ? 'ROTINA' : 'TREINO LIVRE',
                              icon: isRoutine
                                  ? Icons.layers_outlined
                                  : Icons.bolt_rounded,
                              accent: AppColors.violet,
                            ),
                            DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: widget.routines.any((r) =>
                                        r.id == _routine.id &&
                                        r.name == _routine.name &&
                                        listEquals(r.sets, sets))
                                    ? _routine.id
                                    : null,
                                hint: Text(_routine.name,
                                    style: type.titleMedium),
                                style: type.titleMedium
                                    ?.copyWith(color: AppColors.text),
                                dropdownColor: AppColors.surfaceRaised,
                                isExpanded: true,
                                items: widget.routines
                                    .map((r) => DropdownMenuItem(
                                          value: r.id,
                                          child: Text(r.name,
                                              overflow: TextOverflow.ellipsis),
                                        ))
                                    .toList(),
                                onChanged: _isResting
                                    ? null
                                    : (id) async {
                                        if (id == null || id == _routine.id) {
                                          return;
                                        }
                                        final routine = widget.routines
                                            .firstWhere(
                                                (entry) => entry.id == id);
                                        if (await confirmDiscard() && mounted) {
                                          widget.onSelectRoutine(routine);
                                        }
                                      },
                              ),
                            ),
                            Text(
                              isRoutine
                                  ? 'Séries: ${sets.join(' · ')}  |  Pausa: ${_restDurationSeconds}s'
                                  : 'Sem meta fixa · Pausa: ${_restDurationSeconds}s',
                              style: type.bodySmall
                                  ?.copyWith(color: AppColors.muted),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      LiquidGlassCard(
                        padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Variante da flexão'),
                            if (_sessionId == null)
                              DropdownButton<PushUpVariant>(
                                isExpanded: true,
                                value: _selectedVariant,
                                items: [
                                  for (final variant in PushUpVariant.values)
                                    DropdownMenuItem(
                                      value: variant,
                                      child: Text(variant.label),
                                    ),
                                ],
                                onChanged: countingLocked
                                    ? null
                                    : (variant) {
                                        if (variant != null &&
                                            _sessionId == null) {
                                          setState(
                                              () => _selectedVariant = variant);
                                        }
                                      },
                              )
                            else
                              Text(PushUpVariant.labelFor(_variantId),
                                  style: type.titleSmall),
                            if (!_variantAllowsCamera)
                              const Text('Contagem manual nesta variante.'),
                          ],
                        ),
                      ),
                      if (_routine.id == PushUpChallenge.tempoRoutine.id)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(PushUpChallenge.tempoRoutine.description),
                        ),
                      if (preferCamera) ...[
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: countingLocked ? null : _openCamera,
                          icon: const Icon(Icons.videocam_outlined),
                          label: const Text('Contar com câmara'),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Ou conta por toque, na mesma série.',
                          textAlign: TextAlign.center,
                          style: type.bodySmall?.copyWith(
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _MiniStat(
                            label: 'Série',
                            value: isRoutine
                                ? '${_currentSetIndex + 1}/${sets.length}'
                                : 'S${_currentSetIndex + 1}',
                          ),
                          const SizedBox(width: 8),
                          _MiniStat(
                              label: 'Total da sessão',
                              value: '$_totalRepsSession',
                              highlight: true),
                          const SizedBox(width: 8),
                          _MiniStat(
                              label: 'Duração', value: _fmt(_elapsedSeconds)),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _RepSurface(
                        key: _repSurfaceKey,
                        count: _currentReps,
                        prompt:
                            (_attribution?.bodyPart ?? widget.settings.bodyPart)
                                .instruction,
                        subtitle: isRoutine
                            ? 'Meta da série: $target'
                            : 'Toque para contar',
                        progress:
                            isRoutine ? progress : (_currentReps % 10) / 10,
                        cooling: _cooldownActive,
                        onTap: countingLocked ? null : _handleTouch,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _cooldownActive
                            ? 'Proteção anti-duplo-toque ativa'
                            : 'Pronto para o próximo toque',
                        textAlign: TextAlign.center,
                        style: type.bodySmall?.copyWith(
                          color: _cooldownActive
                              ? AppColors.amber
                              : AppColors.muted,
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (preferCamera)
                        OutlinedButton.icon(
                          onPressed: countingLocked ? null : _handleTouch,
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('+1 flexão'),
                        )
                      else ...[
                        FilledButton.icon(
                          onPressed: countingLocked ? null : _handleTouch,
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('+1 flexão'),
                        ),
                        if (_variantAllowsCamera) ...[
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: countingLocked ? null : _openCamera,
                            icon: const Icon(Icons.videocam_outlined, size: 20),
                            label: const Text('Contar com câmara'),
                          ),
                        ],
                      ],
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 7,
                        runSpacing: 6,
                        alignment: WrapAlignment.center,
                        children: [
                          TextButton.icon(
                            onPressed: !_isResting && _currentReps > 0
                                ? _undoLastRep
                                : null,
                            icon: const Icon(Icons.undo_rounded, size: 18),
                            label: const Text('-1'),
                          ),
                          TextButton.icon(
                            onPressed:
                                !_isResting && _isRunning ? _startRest : null,
                            icon: const Icon(Icons.timer_outlined, size: 18),
                            label: const Text('Pausa'),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: !_isResting && _currentReps > 0
                                ? _completeCurrentSet
                                : null,
                            icon: const Icon(Icons.double_arrow_rounded,
                                size: 18),
                            label: const Text('Concluir Série'),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: !_isResting && _totalRepsSession > 0
                                ? _finishSession
                                : null,
                            icon: const Icon(Icons.check_circle_outline_rounded,
                                size: 18),
                            label: const Text('Finalizar'),
                          ),
                          TextButton.icon(
                            onPressed: !countingLocked && _totalRepsSession > 0
                                ? _reviewSession
                                : null,
                            icon:
                                const Icon(Icons.fact_check_outlined, size: 18),
                            label: const Text('Rever antes de guardar'),
                          ),
                          TextButton.icon(
                            onPressed: _isResting ? null : _requestReset,
                            style: TextButton.styleFrom(
                                foregroundColor: AppColors.danger),
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Reiniciar'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_isResting)
          _RestSurface(
            completedSeries: _restCompletedSeries,
            time: _fmt(_restRemaining),
            detail: isRoutine
                ? 'Próxima: Série ${_currentSetIndex + 1} (${sets[_currentSetIndex]} flexões)'
                : 'Prepare-se para a próxima série',
            onShorter: () => _adjustRest(-15),
            onLonger: () => _adjustRest(15),
            onSkip: _endRest,
          ),
      ],
    );
  }
}

class _SessionTag extends StatelessWidget {
  final String text;
  final IconData icon;
  final Color accent;

  const _SessionTag(
      {required this.text, required this.icon, required this.accent});

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(30),
          color: accent.withValues(alpha: 0.13),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          child: Wrap(
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.center,
            children: [
              Icon(icon, size: 16, color: accent),
              Text(
                text,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: accent,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.7,
                    ),
              ),
            ],
          ),
        ),
      );
}

class _RepSurface extends StatelessWidget {
  final int count;
  final String prompt;
  final String subtitle;
  final double progress;
  final bool cooling;
  final VoidCallback? onTap;

  const _RepSurface({
    super.key,
    required this.count,
    required this.prompt,
    required this.subtitle,
    required this.progress,
    required this.cooling,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final accent = cooling ? AppColors.amber : AppColors.mint;
    final radius = BorderRadius.circular(28);
    return Material(
      color: Colors.transparent,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF30343F), Color(0xFF1B1C24), Color(0xFF222639)],
          ),
          borderRadius: radius,
          border: Border.all(color: accent.withValues(alpha: 0.52)),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: Semantics(
            excludeSemantics: true,
            button: true,
            enabled: onTap != null,
            label: 'Contar uma flexão',
            value: count == 1
                ? '1 flexão nesta série'
                : '$count flexões nesta série',
            hint: onTap == null ? null : '$prompt. $subtitle.',
            child: Padding(
              padding: const EdgeInsets.fromLTRB(17, 16, 17, 17),
              child: Column(
                children: [
                  _SessionTag(
                      text: prompt,
                      icon: Icons.touch_app_outlined,
                      accent: accent),
                  const SizedBox(height: 7),
                  RepSignal(count: count, accent: accent),
                  const SizedBox(height: 5),
                  Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(color: AppColors.text),
                  ),
                  const SizedBox(height: 13),
                  LinearProgressIndicator(
                    value: progress,
                    color: accent,
                    minHeight: 4,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A one-shot accent for entering a manual rest, not a timer or a blocker.
class _CompletedSeriesMark extends StatelessWidget {
  final int series;

  const _CompletedSeriesMark({required this.series});

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    return Column(
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            'Série $series concluída',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: AppColors.mint,
                  fontWeight: FontWeight.w800,
                ),
          ),
        ),
        const SizedBox(height: 5),
        ExcludeSemantics(
          child: TweenAnimationBuilder<double>(
            key: const ValueKey('completed-series-rail'),
            tween: Tween(begin: reduceMotion ? 1.0 : 0.15, end: 1.0),
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            builder: (context, width, child) => FractionallySizedBox(
              widthFactor: reduceMotion ? 1.0 : width,
              child: child,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [
                  AppColors.violet,
                  AppColors.mint,
                  AppColors.violet,
                ]),
                borderRadius: BorderRadius.circular(2),
              ),
              child: const SizedBox(height: 3),
            ),
          ),
        ),
      ],
    );
  }
}

class _RestSurface extends StatelessWidget {
  final int? completedSeries;
  final String time;
  final String detail;
  final VoidCallback onShorter;
  final VoidCallback onLonger;
  final VoidCallback onSkip;

  const _RestSurface({
    required this.completedSeries,
    required this.time,
    required this.detail,
    required this.onShorter,
    required this.onLonger,
    required this.onSkip,
  });

  @override
  Widget build(BuildContext context) => Semantics(
        scopesRoute: true,
        explicitChildNodes: true,
        namesRoute: true,
        label: 'Tempo de pausa',
        child: ColoredBox(
          color: AppColors.ink,
          child: LayoutBuilder(
            builder: (context, limits) => SingleChildScrollView(
              padding: const EdgeInsets.all(17),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    minHeight:
                        (limits.maxHeight - 34).clamp(0.0, double.infinity)),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 430),
                    child: LiquidGlassCard(
                      tint: AppColors.violet.withValues(alpha: 0.14),
                      padding: const EdgeInsets.fromLTRB(16, 24, 16, 18),
                      child: Column(
                        children: [
                          const _SessionTag(
                              text: 'TEMPO DE PAUSA',
                              icon: Icons.timer_outlined,
                              accent: AppColors.violet),
                          if (completedSeries case final series?) ...[
                            const SizedBox(height: 10),
                            _CompletedSeriesMark(series: series),
                          ],
                          const SizedBox(height: 15),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              time,
                              style: const TextStyle(
                                fontSize: 58,
                                height: 1.06,
                                fontWeight: FontWeight.w900,
                                color: AppColors.text,
                                fontFeatures: [FontFeature.tabularFigures()],
                                letterSpacing: -2,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(detail,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: AppColors.muted)),
                          const SizedBox(height: 18),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            alignment: WrapAlignment.center,
                            children: [
                              OutlinedButton(
                                  onPressed: onShorter,
                                  child: const Text('-15s')),
                              OutlinedButton(
                                  onPressed: onLonger,
                                  child: const Text('+15s')),
                            ],
                          ),
                          const SizedBox(height: 9),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                                onPressed: onSkip,
                                child: const Text('Pular Pausa')),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

class _CameraRestView extends StatelessWidget {
  const _CameraRestView({
    required this.progress,
    required this.time,
    required this.completedReps,
    required this.autoResume,
    required this.restInterrupted,
    required this.onSkip,
    required this.onStart,
    required this.onAutoResumeChanged,
  });

  final WorkoutCameraProgress progress;
  final String? time;
  final int? completedReps;
  final bool autoResume;
  final bool restInterrupted;
  final VoidCallback onSkip;
  final VoidCallback onStart;
  final ValueChanged<bool> onAutoResumeChanged;

  @override
  Widget build(BuildContext context) {
    final resting = time != null;
    final theme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Treino com câmara')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(resting ? 'Tempo de pausa' : 'Pausa concluída',
                    style: theme.headlineSmall, textAlign: TextAlign.center),
                if (time case final remaining?)
                  Text(remaining, style: theme.displayMedium),
                const SizedBox(height: 12),
                if (completedReps case final reps?)
                  Text(
                    'Série ${progress.setNumber - 1} concluída · '
                    '$reps ${reps == 1 ? 'flexão' : 'flexões'}',
                    textAlign: TextAlign.center,
                    style: theme.titleMedium,
                  ),
                Text(
                  'Próxima série: ${progress.setNumber} de ${progress.setCount}'
                  ' · ${progress.target} repetições',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  resting && autoResume && !restInterrupted
                      ? 'A câmara volta no fim da pausa. Espera pela posição inicial detetada.'
                      : 'A câmara está desligada. Podes retomá-la manualmente.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                if (resting) ...[
                  SwitchListTile(
                    title: const Text('Retomar câmara automaticamente'),
                    value: autoResume && !restInterrupted,
                    onChanged: restInterrupted ? null : onAutoResumeChanged,
                  ),
                  OutlinedButton(
                      onPressed: onSkip, child: const Text('Saltar pausa')),
                ] else
                  FilledButton.icon(
                    onPressed: onStart,
                    icon: const Icon(Icons.videocam_outlined),
                    label: const Text('Iniciar próxima série com câmara'),
                  ),
                TextButton(
                  onPressed: () => Navigator.maybePop(context),
                  child: const Text('Voltar ao treino manual'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  final String label;
  final String value;
  final bool highlight;

  const _MiniStat({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Expanded(
      child: LiquidGlassCard(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 7),
        borderRadius: BorderRadius.circular(18),
        tint: highlight ? AppColors.violet.withValues(alpha: 0.15) : null,
        child: Column(
          children: [
            Text(
              label,
              style: text.labelSmall?.copyWith(color: AppColors.muted),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            Text(
              value,
              textAlign: TextAlign.center,
              style: text.titleMedium?.copyWith(
                color: highlight ? AppColors.mint : AppColors.text,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
