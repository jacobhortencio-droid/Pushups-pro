import 'push_up_pose_counter.dart';

/// An estimate for one recognised repetition, not a new counting criterion.
class PoseCadenceEstimate {
  const PoseCadenceEstimate({
    required this.cycle,
    required this.frameCount,
  });

  final Duration cycle;
  final int frameCount;
}

/// Observe the counter independently. A rep can count even when this returns
/// null. Keep timestamps/counters for only the current cycle; no video, pose
/// history, inferred surrogate values or wall-clock duration.
class PoseCadenceObserver {
  static const maximumFrameGap = Duration(milliseconds: 250);
  static const maximumCycle = Duration(seconds: 12);
  static const minimumConfidence = .70;

  DateTime? _previous;
  DateTime? _start;
  PushUpTrackedArm? _arm;
  bool _reachedBottom = false;
  int _descending = 0;
  int _ascending = 0;
  int _frames = 0;

  void reset() {
    _previous = null;
    _start = null;
    _arm = null;
    _reachedBottom = false;
    _descending = 0;
    _ascending = 0;
    _frames = 0;
  }

  PoseCadenceEstimate? observe(
    PushUpPoseSample? sample,
    PushUpPoseResult result,
  ) {
    final arm = sample?.trackedArm;
    if (sample == null ||
        arm == null ||
        !sample.confidence.isFinite ||
        sample.confidence < minimumConfidence ||
        !sample.elbowAngle.isFinite ||
        !sample.bodyDeviation.isFinite ||
        sample.bodyDeviation > 45 ||
        result.feedback != null) {
      reset();
      return null;
    }
    final at = sample.at;
    final previous = _previous;
    final gap = previous == null ? null : at.difference(previous);
    if (gap == null ||
        gap <= Duration.zero ||
        gap > maximumFrameGap ||
        arm != _arm) {
      reset();
    }

    PoseCadenceEstimate? estimate;
    if (result.phase == PushUpPhase.top) {
      final start = _start;
      if (result.repCompleted &&
          start != null &&
          _reachedBottom &&
          _descending >= 2 &&
          _ascending >= 2) {
        final cycle = at.difference(start);
        if (cycle > Duration.zero && cycle <= maximumCycle) {
          estimate = PoseCadenceEstimate(cycle: cycle, frameCount: _frames + 1);
        }
      }
      // A held top pose establishes a fresh start; stationary time above the
      // first observed descent does not become part of the estimated rhythm.
      reset();
      if (result.readyAtTop) {
        _start = _previous = at;
        _arm = arm;
        _frames = 1;
      }
      return estimate;
    }

    final start = _start;
    if (start == null || at.difference(start) > maximumCycle) {
      reset();
      return null;
    }

    switch (result.phase) {
      case PushUpPhase.descending:
        if (_reachedBottom) {
          reset();
          return null;
        }
        _descending++;
      case PushUpPhase.bottom:
        if (_descending < 2 || _ascending > 0) {
          reset();
          return null;
        }
        _reachedBottom = true;
      case PushUpPhase.ascending:
        if (!_reachedBottom) {
          reset();
          return null;
        }
        _ascending++;
      case PushUpPhase.unknown:
      case PushUpPhase.top:
        reset();
        return null;
    }

    _previous = at;
    _frames++;
    return null;
  }
}
