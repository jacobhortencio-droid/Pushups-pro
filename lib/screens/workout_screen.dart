import 'dart:async';
import 'package:flutter/material.dart';
import '../models/workout_models.dart';
import '../services/feedback_service.dart';
import '../core/widgets/liquid_glass_card.dart';
import '../core/workout/touch_counter_controller.dart';
import '../core/workout/push_up_pose_counter.dart';
import 'camera_workout_screen.dart';

class WorkoutScreen extends StatefulWidget {
  final PushUpRoutine activeRoutine;
  final List<PushUpRoutine> routines;
  final AppSettings settings;
  final FeedbackService feedback;
  final ValueChanged<PushUpRoutine> onSelectRoutine;
  final void Function(List<int> setsCompleted, int totalReps, int durationSec)
      onFinishWorkout;

  const WorkoutScreen({
    super.key,
    required this.activeRoutine,
    required this.routines,
    required this.settings,
    required this.feedback,
    required this.onSelectRoutine,
    required this.onFinishWorkout,
  });

  @override
  State<WorkoutScreen> createState() => _WorkoutScreenState();
}

class _WorkoutScreenState extends State<WorkoutScreen> {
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

  @override
  void didUpdateWidget(covariant WorkoutScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeRoutine.id != widget.activeRoutine.id ||
        oldWidget.activeRoutine.name != widget.activeRoutine.name) {
      _resetWorkout();
    }
  }

  @override
  void dispose() {
    _durationTimer?.cancel();
    _restTimer?.cancel();
    super.dispose();
  }

  void _startDurationTimer() {
    _sessionStartedAt ??= DateTime.now();
    _durationTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (_isRunning || _isResting) {
        final startedAt = _sessionStartedAt;
        if (startedAt != null && mounted) {
          setState(() =>
              _elapsedSeconds = DateTime.now().difference(startedAt).inSeconds);
        }
      }
    });
  }

  void _resetWorkout() {
    _durationTimer?.cancel();
    _durationTimer = null;
    _restTimer?.cancel();
    _restTimer = null;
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
    });
  }

  void _handleTouch() {
    if (_isResting) return;
    _touchCounter.cooldownMs = widget.settings.cooldownMs;
    if (!_touchCounter.tryRegister()) {
      return;
    }

    _registerRep();
  }

  void _registerRep() {
    if (_isResting) return;

    if (!_isRunning) {
      _isRunning = true;
      _startDurationTimer();
    }

    setState(() {
      _currentReps++;
      _totalRepsSession++;
      _cooldownActive = true;
    });

    Future.delayed(Duration(milliseconds: widget.settings.cooldownMs), () {
      if (mounted) setState(() => _cooldownActive = false);
    });

    widget.feedback.onRepCounted(_currentReps, widget.settings);

    final sets = widget.activeRoutine.sets;
    if (sets.isNotEmpty && _currentReps >= sets[_currentSetIndex]) {
      _completeCurrentSet();
    }
  }

  Future<void> _openCamera() async {
    if (_isResting) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CameraWorkoutScreen(
        onPoseResult: (result) {
          if (result.repCompleted && mounted) _registerRep();
        },
      ),
    ));
  }

  void _completeCurrentSet() {
    if (_currentReps == 0 && widget.activeRoutine.sets.isEmpty) return;
    _completedSetsReps.add(_currentReps);

    final sets = widget.activeRoutine.sets;
    if (sets.isNotEmpty && _currentSetIndex >= sets.length - 1) {
      _finishSession();
      return;
    }

    setState(() {
      _currentSetIndex++;
      _currentReps = 0;
    });
    _startRest();
  }

  void _startRest() {
    _startDurationTimer();
    final duration = widget.activeRoutine.restSeconds > 0
        ? widget.activeRoutine.restSeconds
        : widget.settings.restSeconds;
    setState(() {
      _isResting = true;
      _restRemaining = duration;
      _restDeadline = DateTime.now().add(Duration(seconds: duration));
    });

    _restTimer?.cancel();
    _restTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final deadline = _restDeadline;
      final remaining = deadline == null
          ? _restRemaining
          : (deadline.difference(DateTime.now()).inMilliseconds / 1000).ceil();
      if (remaining <= 0) {
        _endRest();
      } else {
        setState(() => _restRemaining = remaining);
      }
    });
  }

  void _endRest() {
    _restTimer?.cancel();
    _restTimer = null;
    setState(() {
      _isResting = false;
      _restDeadline = null;
    });
    widget.feedback.onRestFinished(widget.settings);
  }

  void _undoLastRep() {
    if (_currentReps <= 0 || _isResting) return;
    setState(() {
      _currentReps--;
      if (_totalRepsSession > 0) _totalRepsSession--;
    });
  }

  void _finishSession() {
    if (_currentReps > 0) {
      _completedSetsReps.add(_currentReps);
    }
    final total = _totalRepsSession;
    final duration = _elapsedSeconds;
    final setsDone = List<int>.from(_completedSetsReps);
    _resetWorkout();
    if (total > 0) {
      widget.onFinishWorkout(setsDone, total, duration);
    }
  }

  String _fmt(int sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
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
                              value: widget.routines.any(
                                      (r) => r.id == widget.activeRoutine.id)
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
                              onChanged: (id) {
                                if (id == null) return;
                                final r = widget.routines
                                    .firstWhere((e) => e.id == id);
                                widget.onSelectRoutine(r);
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
                onTapDown: (_) => _handleTouch(),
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
                  OutlinedButton.icon(
                    onPressed: _openCamera,
                    icon: const Icon(Icons.videocam_outlined, size: 18),
                    label: const Text('Contar com câmera'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _currentReps > 0 ? _undoLastRep : null,
                    icon: const Icon(Icons.undo, size: 18),
                    label: const Text('-1'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _startRest,
                    icon: const Icon(Icons.timer, size: 18),
                    label: const Text('Pausa'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _completeCurrentSet,
                    icon: const Icon(Icons.skip_next, size: 18),
                    label: const Text('Concluir Série'),
                  ),
                  FilledButton.icon(
                    onPressed: _totalRepsSession > 0 ? _finishSession : null,
                    icon: const Icon(Icons.check_circle, size: 18),
                    label: const Text('Finalizar'),
                  ),
                  TextButton.icon(
                    onPressed: _resetWorkout,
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
            child: Container(
              color: const Color(0xFF090D16).withOpacity(0.96),
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B).withOpacity(0.18),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text('TEMPO DE PAUSA',
                        style: TextStyle(
                            color: Color(0xFFFBBF24),
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.2)),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    isRoutine
                        ? 'Próxima: Série ${_currentSetIndex + 1} (${sets[_currentSetIndex]} flexões)'
                        : 'Prepare-se para a próxima série',
                    style:
                        const TextStyle(color: Color(0xFFCBD5E1), fontSize: 15),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _fmt(_restRemaining),
                    style: const TextStyle(
                        fontSize: 72,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFFFBBF24)),
                  ),
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      OutlinedButton(
                        onPressed: () => setState(() => _restRemaining =
                            (_restRemaining - 15).clamp(5, 600)),
                        child: const Text('-15s'),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton(
                        onPressed: () => setState(() => _restRemaining += 15),
                        child: const Text('+15s'),
                      ),
                      const SizedBox(width: 10),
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
