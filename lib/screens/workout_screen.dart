import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/workout_models.dart';
import '../models/workout_draft.dart';
import '../services/workout_draft_store.dart';
import '../services/feedback_service.dart';
import '../core/widgets/liquid_glass_card.dart';
import '../core/workout/touch_counter_controller.dart';
import 'camera_workout_screen.dart';

class WorkoutScreen extends StatefulWidget {
  final PushUpRoutine activeRoutine;
  final List<PushUpRoutine> routines;
  final AppSettings settings;
  final FeedbackService feedback;
  final ValueChanged<PushUpRoutine> onSelectRoutine;
  final DateTime Function()? clock;
  final DateTime Function()? wallClock;
  final WorkoutDraftStore? draftStore;
  final void Function(List<int> setsCompleted, int totalReps, int durationSec)?
      onFinishWorkout;
  final Future<void> Function(
    List<int> setsCompleted,
    int totalReps,
    int durationSec,
    String sessionId,
  )? onPersistWorkout;

  const WorkoutScreen({
    super.key,
    required this.activeRoutine,
    required this.routines,
    required this.settings,
    required this.feedback,
    required this.onSelectRoutine,
    this.onFinishWorkout,
    this.onPersistWorkout,
    this.clock,
    this.wallClock,
    this.draftStore,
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

  int _currentSetIndex = 0;
  int _currentReps = 0;
  int _totalRepsSession = 0;
  int _elapsedSeconds = 0;
  int _restRemaining = 60;
  bool _isResting = false;
  bool _isRunning = false;
  bool _cooldownActive = false;
  final TouchCounterController _touchCounter = TouchCounterController();
  DateTime? _sessionStartedAt;
  DateTime? _restDeadline;
  final List<int> _completedSetsReps = [];

  Timer? _durationTimer;
  Timer? _restTimer;
  Timer? _cooldownTimer;
  final Stopwatch _clock = Stopwatch()..start();

  DateTime _now() =>
      widget.clock?.call() ?? DateTime.utc(2000).add(_clock.elapsed);

  DateTime _wallNow() => (widget.wallClock?.call() ?? DateTime.now()).toUtc();

  int _elapsedAt(DateTime now) => _sessionStartedAt == null
      ? 0
      : now.difference(_sessionStartedAt!).inSeconds;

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
    if (_draftStore != null) {
      WidgetsBinding.instance.addObserver(this);
      _loadingDraft = true;
      unawaited(_loadDraft());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed &&
        !_mustResolveDraft &&
        _totalRepsSession > 0) {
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
      sessionId: _sessionId ??= _newSessionId(),
      routine: widget.activeRoutine,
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
    if (_busy || _restoring != null || draft != _recoverable) return;
    final routine = widget.activeRoutine;
    if (WorkoutDraft.fingerprint(routine) ==
            WorkoutDraft.fingerprint(draft.routine) &&
        routine.name == draft.routine.name &&
        routine.restSeconds == draft.routine.restSeconds) {
      _applyDraft(draft);
      return;
    }
    // Seasonal and removed/edited routines can be resumed using the exact
    // saved definition; the parent also sees it when constructing history.
    setState(() => _restoring = draft);
    widget.onSelectRoutine(draft.routine);
  }

  void _applyDraft(WorkoutDraft draft) {
    final restMs = draft.remainingRestAt(_wallNow());
    setState(() {
      _recoverable = null;
      _restoring = null;
      _sessionId = draft.sessionId;
      _completedSetsReps.addAll(draft.completedSets);
      _currentSetIndex = draft.completedSets.length;
      _currentReps = draft.currentReps;
      _totalRepsSession = draft.totalReps;
      _elapsedSeconds = draft.elapsedSeconds;
      _sessionStartedAt =
          _now().subtract(Duration(seconds: draft.elapsedSeconds));
      _isRunning = !draft.finishing;
      _isResting = !draft.finishing && restMs > 0;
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
    } else if (previous.id != current.id ||
        !listEquals(previous.sets, current.sets)) {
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
      _restRemaining = widget.activeRoutine.restSeconds;
      _isResting = false;
      _isRunning = false;
      _cooldownActive = false;
      _touchCounter.reset();
      _sessionStartedAt = null;
      _restDeadline = null;
      _completedSetsReps.clear();
      _sessionId = null;
    });
  }

  void _handleTouch() {
    if (_isResting || _mustResolveDraft) return;
    _touchCounter.cooldownMs = widget.settings.cooldownMs;
    if (!_touchCounter.tryRegister(at: _now())) {
      return;
    }

    _registerRep();
  }

  void _registerRep() {
    if (_isResting || _mustResolveDraft) return;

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

    final sets = widget.activeRoutine.sets;
    if (sets.isNotEmpty && _currentReps >= sets[_currentSetIndex]) {
      _completeCurrentSet();
    } else {
      _checkpoint();
    }
  }

  Future<void> _openCamera() async {
    if (_isResting || _mustResolveDraft) return;
    final navigator = Navigator.of(context);
    late final MaterialPageRoute<void> route;
    route = MaterialPageRoute<void>(
      builder: (_) => CameraWorkoutScreen(
        onPoseResult: (result) {
          if (!mounted ||
              !route.isCurrent ||
              !result.repCompleted ||
              _isResting ||
              _mustResolveDraft) {
            return;
          }
          _registerRep();
          // Auto-finishing the final set must not leave the camera counting
          // repetitions into a new, invisible workout.
          if ((!_isRunning || _commitPending != null) && route.isCurrent) {
            navigator.pop();
          }
        },
      ),
    );
    await navigator.push(route);
  }

  void _completeCurrentSet() {
    if (_isResting || _mustResolveDraft || _currentReps == 0) return;
    final sets = widget.activeRoutine.sets;
    if (sets.isNotEmpty && _currentSetIndex >= sets.length - 1) {
      _finishSession();
      return;
    }

    setState(() {
      _completedSetsReps.add(_currentReps);
      _currentSetIndex++;
      _currentReps = 0;
    });
    _startRest();
  }

  void _startRest() {
    if (_isResting || _mustResolveDraft || !_isRunning) return;
    final duration = (widget.activeRoutine.restSeconds > 0
            ? widget.activeRoutine.restSeconds
            : widget.settings.restSeconds)
        .clamp(1, 600)
        .toInt();
    setState(() {
      _isResting = true;
      _restRemaining = duration;
      _restDeadline = _now().add(Duration(seconds: duration));
    });

    _scheduleRestTimer();
    _checkpoint();
  }

  void _scheduleRestTimer() {
    _restTimer?.cancel();
    _restTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final deadline = _restDeadline;
      final remaining = deadline == null
          ? _restRemaining
          : (deadline.difference(_now()).inMilliseconds / 1000).ceil();
      if (remaining <= 0) {
        _endRest();
      } else {
        setState(() => _restRemaining = remaining);
      }
    });
  }

  void _adjustRest(int seconds) {
    final deadline = _restDeadline;
    if (!_isResting || deadline == null) return;
    final now = _now();
    final currentMs = deadline.difference(now).inMilliseconds;
    if (currentMs <= 0) {
      _endRest();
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

  void _endRest() {
    if (!_isResting) return;
    _restTimer?.cancel();
    _restTimer = null;
    setState(() {
      _isResting = false;
      _restDeadline = null;
    });
    widget.feedback.onRestFinished(widget.settings);
    _checkpoint();
  }

  void _undoLastRep() {
    if (_currentReps <= 0 || _isResting || _mustResolveDraft) return;
    setState(() {
      _currentReps--;
      if (_totalRepsSession > 0) _totalRepsSession--;
    });
    _checkpoint();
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
    ++_draftWriteEpoch;
    setState(() => _busy = true);
    final persist = widget.onPersistWorkout;
    final finish = widget.onFinishWorkout;
    final sets = [
      ...draft.completedSets,
      if (draft.currentReps > 0) draft.currentReps
    ];
    try {
      await _draftStore?.save(draft);
      if (persist != null) {
        await persist(
            sets, draft.totalReps, draft.elapsedSeconds, draft.sessionId);
      } else {
        finish!(sets, draft.totalReps, draft.elapsedSeconds);
      }
      await _draftStore?.clear();
      if (!mounted) return;
      _resetWorkout();
      setState(() {
        _commitPending = null;
        _busy = false;
        _draftWriteFailed = false;
      });
    } catch (_) {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool get hasActiveSession =>
      _mustResolveDraft || _totalRepsSession > 0 || _draftWriteFailed;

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
    if (_mustResolveDraft) return _draftGate();
    final sets = widget.activeRoutine.sets;
    final isRoutine = sets.isNotEmpty;
    final target = isRoutine ? sets[_currentSetIndex] : 0;
    final progress =
        isRoutine && target > 0 ? (_currentReps / target).clamp(0.0, 1.0) : 0.0;

    return Stack(
      children: [
        SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              if (_draftWriteFailed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Wrap(
                    alignment: WrapAlignment.center,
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
              // Routine selector card
              LiquidGlassCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981).withOpacity(0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            isRoutine ? 'ROTINA' : 'LIVRE',
                            style: const TextStyle(
                                color: Color(0xFF34D399),
                                fontSize: 11,
                                fontWeight: FontWeight.bold),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              value: widget.routines.any((r) =>
                                      r.id == widget.activeRoutine.id &&
                                      r.name == widget.activeRoutine.name &&
                                      listEquals(r.sets, sets))
                                  ? widget.activeRoutine.id
                                  : null,
                              hint: Text(widget.activeRoutine.name,
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14)),
                              dropdownColor: const Color(0xFF0F172A),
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
                                      if (id == null ||
                                          id == widget.activeRoutine.id) {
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
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      isRoutine
                          ? 'Séries: ${sets.join(' · ')}  |  Pausa: ${widget.activeRoutine.restSeconds}s'
                          : 'Sem meta fixa · Pausa: ${widget.activeRoutine.restSeconds}s',
                      style: const TextStyle(
                          color: Color(0xFF94A3B8), fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // KPI Row
              Row(
                children: [
                  _MiniStat(
                      label: 'Série',
                      value: isRoutine
                          ? '${_currentSetIndex + 1}/${sets.length}'
                          : 'S${_currentSetIndex + 1}'),
                  const SizedBox(width: 8),
                  _MiniStat(
                      label: 'Total Sessão',
                      value: '$_totalRepsSession',
                      highlight: true),
                  const SizedBox(width: 8),
                  _MiniStat(label: 'Duração', value: _fmt(_elapsedSeconds)),
                ],
              ),
              const SizedBox(height: 20),

              // Giant Touch Pad
              GestureDetector(
                onTap: _isResting ? null : _handleTouch,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  width: 280,
                  height: 280,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFF1E293B), Color(0xFF090D16)],
                    ),
                    border: Border.all(
                      color: _cooldownActive
                          ? const Color(0xFFF59E0B)
                          : const Color(0xFF10B981),
                      width: 4,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF10B981).withOpacity(0.22),
                        blurRadius: 36,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox(
                        width: 252,
                        height: 252,
                        child: CircularProgressIndicator(
                          value:
                              isRoutine ? progress : (_currentReps % 10) / 10.0,
                          strokeWidth: 7,
                          backgroundColor: Colors.white10,
                          valueColor:
                              const AlwaysStoppedAnimation(Color(0xFF10B981)),
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981).withOpacity(0.15),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              widget.settings.bodyPart.instruction,
                              style: const TextStyle(
                                  color: Color(0xFF6EE7B7),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '$_currentReps',
                            style: const TextStyle(
                                fontSize: 72,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                                height: 1),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            isRoutine
                                ? 'Meta da série: $target'
                                : 'Toque para contar',
                            style: const TextStyle(
                                color: Color(0xFF94A3B8),
                                fontSize: 14,
                                fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                _cooldownActive
                    ? 'Proteção anti-duplo-toque ativa (${widget.settings.cooldownMs} ms)'
                    : 'Pronto para o próximo toque (${widget.settings.cooldownMs} ms)',
                style: TextStyle(
                  color: _cooldownActive
                      ? const Color(0xFFFBBF24)
                      : const Color(0xFF34D399),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 18),

              // Controls
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.tonal(
                    onPressed: _isResting ? null : _handleTouch,
                    child: const Text('+1 flexão'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _isResting ? null : _openCamera,
                    icon: const Icon(Icons.videocam_outlined, size: 18),
                    label: const Text('Contar com câmera'),
                  ),
                  OutlinedButton.icon(
                    onPressed:
                        !_isResting && _currentReps > 0 ? _undoLastRep : null,
                    icon: const Icon(Icons.undo, size: 18),
                    label: const Text('-1'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: !_isResting && _isRunning ? _startRest : null,
                    icon: const Icon(Icons.timer, size: 18),
                    label: const Text('Pausa'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: !_isResting && _currentReps > 0
                        ? _completeCurrentSet
                        : null,
                    icon: const Icon(Icons.skip_next, size: 18),
                    label: const Text('Concluir Série'),
                  ),
                  FilledButton.icon(
                    onPressed: !_isResting && _totalRepsSession > 0
                        ? _finishSession
                        : null,
                    icon: const Icon(Icons.check_circle, size: 18),
                    label: const Text('Finalizar'),
                  ),
                  TextButton.icon(
                    onPressed: _isResting ? null : _requestReset,
                    icon: const Icon(Icons.refresh,
                        size: 18, color: Color(0xFFF87171)),
                    label: const Text('Reiniciar',
                        style: TextStyle(color: Color(0xFFF87171))),
                  ),
                ],
              ),
            ],
          ),
        ),

        // Rest Overlay
        if (_isResting)
          Positioned.fill(
            child: Semantics(
              scopesRoute: true,
              explicitChildNodes: true,
              namesRoute: true,
              label: 'Tempo de pausa',
              child: Container(
                color: const Color(0xFF090D16).withOpacity(0.96),
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF59E0B).withOpacity(0.18),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Text(
                        'TEMPO DE PAUSA',
                        style: TextStyle(
                          color: Color(0xFFFBBF24),
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      isRoutine
                          ? 'Próxima: Série ${_currentSetIndex + 1} (${sets[_currentSetIndex]} flexões)'
                          : 'Prepare-se para a próxima série',
                      style: const TextStyle(
                        color: Color(0xFFCBD5E1),
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      _fmt(_restRemaining),
                      style: const TextStyle(
                        fontSize: 72,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFFFBBF24),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: () => _adjustRest(-15),
                          child: const Text('-15s'),
                        ),
                        OutlinedButton(
                          onPressed: () => _adjustRest(15),
                          child: const Text('+15s'),
                        ),
                        FilledButton(
                          onPressed: _endRest,
                          child: const Text('Pular Pausa'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _MiniStat extends StatelessWidget {
  final String label;
  final String value;
  final bool highlight;

  const _MiniStat(
      {required this.label, required this.value, this.highlight = false});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: LiquidGlassCard(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        child: Column(
          children: [
            Text(label,
                style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 11,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                color: highlight ? const Color(0xFF34D399) : Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
