/// Prescription and results deliberately use separate types. In particular,
/// an interval's target duration says nothing about how many jumps occurred.
enum HybridBlockKind { repetitions, hold, rope, rest }

class HybridBlock {
  HybridBlock.repetitions(String exercise, int goal)
      : this._(HybridBlockKind.repetitions, exercise, goal, null);

  HybridBlock.hold(String exercise, Duration goal)
      : this._(HybridBlockKind.hold, exercise, null, goal);

  HybridBlock.rope(String exercise, Duration goal)
      : this._(HybridBlockKind.rope, exercise, null, goal);

  HybridBlock.rest(Duration goal)
      : this._(HybridBlockKind.rest, null, null, goal);

  HybridBlock._(this.kind, this.exercise, this.targetReps, this.targetTime) {
    if (kind != HybridBlockKind.rest &&
        (exercise == null || exercise!.trim().isEmpty)) {
      throw ArgumentError.value(exercise, 'exercise');
    }
    if (targetReps != null && targetReps! <= 0) {
      throw ArgumentError.value(targetReps, 'targetReps');
    }
    if (targetTime != null && targetTime! <= Duration.zero) {
      throw ArgumentError.value(targetTime, 'targetTime');
    }
  }

  final HybridBlockKind kind;
  final String? exercise;
  final int? targetReps;
  final Duration? targetTime;
}

class HybridPlan {
  HybridPlan(Iterable<HybridBlock> blocks, {required this.rounds})
      : blocks = List.unmodifiable(blocks) {
    if (this.blocks.isEmpty ||
        this.blocks.every((block) => block.kind == HybridBlockKind.rest)) {
      throw ArgumentError.value(blocks, 'blocks', 'At least one exercise');
    }
    if (rounds <= 0) throw ArgumentError.value(rounds, 'rounds');
  }

  final List<HybridBlock> blocks;
  final int rounds;

  static HybridPlan starter() => HybridPlan([
        HybridBlock.repetitions('pushup.classic', 5),
        HybridBlock.rope('rope.basic', const Duration(seconds: 30)),
        HybridBlock.repetitions('squat.bodyweight', 8),
        HybridBlock.rest(const Duration(seconds: 45)),
      ], rounds: 2);
}

enum HybridStatus { ready, running, paused, finished }

class HybridBlockResult {
  const HybridBlockResult._({
    required this.round,
    required this.block,
    required this.activeTime,
    required this.skipped,
    this.repetitions,
    this.declaredJumps,
  });

  final int round;
  final HybridBlock block;
  final Duration activeTime;
  final bool skipped;
  final int? repetitions;
  final int? declaredJumps;
}

/// In-memory engine. The caller owns lifecycle and persistence. No camera,
/// OS alarms, wall-clock time, or changes to the legacy workout store.
class HybridSession {
  HybridSession(this.plan, {required Duration Function() monotonicNow})
      : _readClock = monotonicNow;

  final HybridPlan plan;
  final Duration Function() _readClock;
  final List<HybridBlockResult> _results = [];
  int _step = 0;
  int _revision = 0;
  Duration _carried = Duration.zero;
  Duration? _runningSince;
  Duration? _lastSample;
  HybridStatus _status = HybridStatus.ready;

  HybridStatus get status => _status;

  /// UI and timer callbacks pass the revision they were created for, so
  /// duplicate or stale commands cannot advance a different block.
  int get revision => _revision;
  int? get round =>
      _status == HybridStatus.finished ? null : _step ~/ plan.blocks.length + 1;
  HybridBlock? get current => _status == HybridStatus.finished
      ? null
      : plan.blocks[_step % plan.blocks.length];
  List<HybridBlockResult> get results => List.unmodifiable(_results);

  Duration _now() {
    final value = _readClock();
    final last = _lastSample;
    if (value < Duration.zero || (last != null && value < last)) {
      throw StateError('HybridSession requires a monotonic clock');
    }
    _lastSample = value;
    return value;
  }

  Duration get elapsed {
    final start = _runningSince;
    final measured =
        _carried + (start == null ? Duration.zero : _now() - start);
    final goal = current?.targetTime;
    // Waiting at zero to enter a count is not more exercise.
    return goal != null && measured > goal ? goal : measured;
  }

  Duration? get remaining {
    final goal = current?.targetTime;
    if (goal == null) return null;
    final difference = goal - elapsed;
    return difference.isNegative ? Duration.zero : difference;
  }

  bool startOrResume(int expectedRevision) {
    if (expectedRevision != _revision ||
        (_status != HybridStatus.ready && _status != HybridStatus.paused)) {
      return false;
    }
    _runningSince = _now();
    _status = HybridStatus.running;
    _revision++;
    return true;
  }

  bool pause(int expectedRevision) {
    if (expectedRevision != _revision || _status != HybridStatus.running) {
      return false;
    }
    _carried = elapsed;
    _runningSince = null;
    _status = HybridStatus.paused;
    _revision++;
    return true;
  }

  bool finishBlock(int expectedRevision,
      {int? repetitions, int? declaredJumps}) {
    if (expectedRevision != _revision || _status != HybridStatus.running) {
      return false;
    }
    final block = current!;
    if ((block.kind == HybridBlockKind.repetitions
            ? repetitions == null || repetitions <= 0
            : repetitions != null) ||
        (declaredJumps != null &&
            (block.kind != HybridBlockKind.rope || declaredJumps < 0))) {
      return false;
    }
    final active = elapsed;
    if (block.targetTime case final goal? when active < goal) return false;
    _advance(active, repetitions: repetitions, declaredJumps: declaredJumps);
    return true;
  }

  bool skipBlock(int expectedRevision) {
    if (expectedRevision != _revision ||
        (_status != HybridStatus.running && _status != HybridStatus.paused)) {
      return false;
    }
    _advance(elapsed, skipped: true);
    return true;
  }

  void _advance(
    Duration active, {
    bool skipped = false,
    int? repetitions,
    int? declaredJumps,
  }) {
    _results.add(HybridBlockResult._(
      round: round!,
      block: current!,
      activeTime: active,
      skipped: skipped,
      repetitions: repetitions,
      declaredJumps: declaredJumps,
    ));
    final lastBlock = _step % plan.blocks.length == plan.blocks.length - 1;
    final finalRound = round == plan.rounds;
    _step++;
    _carried = Duration.zero;
    _runningSince = null;
    _status =
        lastBlock && finalRound ? HybridStatus.finished : HybridStatus.ready;
    _revision++;
  }
}
