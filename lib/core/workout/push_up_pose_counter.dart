import 'dart:math' as math;

enum PushUpPhase { unknown, top, descending, bottom, ascending }

class PushUpPoseSample {
  final double elbowAngle;
  final double bodyDeviation;
  final double confidence;
  final DateTime at;

  const PushUpPoseSample({
    required this.elbowAngle,
    required this.bodyDeviation,
    required this.confidence,
    required this.at,
  });
}

class PushUpPoseResult {
  final PushUpPhase phase;
  final double confidence;
  final bool repCompleted;
  final String message;

  const PushUpPoseResult({
    required this.phase,
    required this.confidence,
    required this.repCompleted,
    required this.message,
  });
}

/// Máquina de estados independente da câmera e do ML Kit.
/// Só aceita a sequência top -> bottom -> top.
class PushUpPoseCounter {
  PushUpPosePhaseConfig config;
  PushUpPhase phase = PushUpPhase.unknown;
  DateTime? _lastRepAt;
  DateTime? _lastTrackedAt;
  double _smoothedElbow = 180;
  double _smoothedBody = 0;
  bool _hasSample = false;

  PushUpPoseCounter({PushUpPosePhaseConfig? config})
      : config = config ?? const PushUpPosePhaseConfig();

  PushUpPoseResult add(PushUpPoseSample sample) {
    if (!sample.confidence.isFinite ||
        sample.confidence < config.minimumConfidence ||
        !sample.elbowAngle.isFinite ||
        !sample.bodyDeviation.isFinite) {
      return trackingUnavailable(sample.at, confidence: sample.confidence);
    }
    _expireTracking(sample.at);

    if (!_hasSample) {
      _smoothedElbow = sample.elbowAngle;
      _smoothedBody = sample.bodyDeviation;
      _hasSample = true;
    } else {
      final a = config.smoothing;
      _smoothedElbow = a * sample.elbowAngle + (1 - a) * _smoothedElbow;
      _smoothedBody = a * sample.bodyDeviation + (1 - a) * _smoothedBody;
    }

    final isAligned = _smoothedBody <= config.maximumBodyDeviation;
    if (!isAligned) {
      return PushUpPoseResult(
        phase: phase,
        confidence: sample.confidence,
        repCompleted: false,
        message: 'Alinhe ombros, ancas e pernas',
      );
    }

    _lastTrackedAt = sample.at;

    final top = _smoothedElbow >= config.topEnterAngle;
    final bottom = _smoothedElbow <= config.bottomEnterAngle;
    final topExit = _smoothedElbow >= config.topExitAngle;
    final bottomExit = _smoothedElbow <= config.bottomExitAngle;
    var counted = false;

    switch (phase) {
      case PushUpPhase.unknown:
        if (top) phase = PushUpPhase.top;
        break;
      case PushUpPhase.top:
        if (!topExit) phase = PushUpPhase.descending;
        break;
      case PushUpPhase.descending:
        if (bottom) {
          phase = PushUpPhase.bottom;
        } else if (top) {
          phase = PushUpPhase.top;
        }
        break;
      case PushUpPhase.bottom:
        if (!bottomExit) phase = PushUpPhase.ascending;
        break;
      case PushUpPhase.ascending:
        if (top) {
          final last = _lastRepAt;
          final allowed = last == null ||
              sample.at.difference(last).inMilliseconds >= config.cooldownMs;
          if (allowed) {
            counted = true;
            _lastRepAt = sample.at;
          }
          phase = PushUpPhase.top;
        } else if (bottom) {
          phase = PushUpPhase.bottom;
        }
        break;
    }

    return PushUpPoseResult(
      phase: phase,
      confidence: sample.confidence,
      repCompleted: counted,
      message: counted ? 'Flexão reconhecida' : _phaseMessage,
    );
  }

  String get _phaseMessage => switch (phase) {
        PushUpPhase.unknown => 'Prepare a posição superior',
        PushUpPhase.top => 'Posição superior — desça controlado',
        PushUpPhase.descending => 'Descida reconhecida',
        PushUpPhase.bottom => 'Boa amplitude — suba',
        PushUpPhase.ascending => 'Subida reconhecida',
      };

  /// Short tracking losses are tolerated; a long gap discards the partial rep.
  /// Call this even when the detector returns no pose.
  PushUpPoseResult trackingUnavailable(DateTime at, {double confidence = 0}) {
    _expireTracking(at);
    return PushUpPoseResult(
      phase: phase,
      confidence: confidence.isFinite ? confidence.clamp(0.0, 1.0) : 0,
      repCompleted: false,
      message: 'Aproxime-se e mantenha o corpo visível',
    );
  }

  void _expireTracking(DateTime at) {
    final last = _lastTrackedAt;
    if (last == null) return;
    final gap = at.difference(last);
    if (gap.isNegative) {
      reset();
    } else if (gap >= config.maximumTrackingGap) {
      _resetMovement();
    }
  }

  void _resetMovement() {
    phase = PushUpPhase.unknown;
    _lastTrackedAt = null;
    _hasSample = false;
    _smoothedElbow = 180;
    _smoothedBody = 0;
  }

  void reset() {
    _resetMovement();
    _lastRepAt = null;
  }
}

class PushUpPosePhaseConfig {
  final double topEnterAngle;
  final double topExitAngle;
  final double bottomEnterAngle;
  final double bottomExitAngle;
  final double maximumBodyDeviation;
  final double minimumConfidence;
  final double smoothing;
  final int cooldownMs;
  final Duration maximumTrackingGap;

  const PushUpPosePhaseConfig({
    this.topEnterAngle = 155,
    this.topExitAngle = 145,
    this.bottomEnterAngle = 105,
    this.bottomExitAngle = 118,
    this.maximumBodyDeviation = 35,
    this.minimumConfidence = 0.62,
    this.smoothing = 0.45,
    this.cooldownMs = 450,
    this.maximumTrackingGap = const Duration(milliseconds: 800),
  }) : assert(smoothing > 0 && smoothing <= 1);

  double get range => math.max(0, topEnterAngle - bottomEnterAngle);
}
