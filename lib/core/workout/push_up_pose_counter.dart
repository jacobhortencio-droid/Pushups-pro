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
  DateTime? _topAt;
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
      final angle = sample.elbowAngle;
      _smoothedElbow = angle >= config.topEnterAngle + 8 ||
              angle <= config.bottomEnterAngle - 8
          ? angle
          : a * angle + (1 - a) * _smoothedElbow;
      _smoothedBody = a * sample.bodyDeviation + (1 - a) * _smoothedBody;
    }

    final isAligned = _smoothedBody <= config.maximumBodyDeviation;
    if (!isAligned) {
      return PushUpPoseResult(
        phase: phase,
        confidence: sample.confidence,
        repCompleted: false,
        message: 'Fica de lado, com o tronco perto da horizontal',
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
        if (top) {
          phase = PushUpPhase.top;
          _topAt = sample.at;
        }
        break;
      case PushUpPhase.top:
        if (bottom) {
          phase = PushUpPhase.bottom;
        } else if (!topExit) {
          phase = PushUpPhase.descending;
        } else if (top) {
          _topAt = sample.at;
        }
        break;
      case PushUpPhase.descending:
        if (bottom) {
          phase = PushUpPhase.bottom;
        } else if (top) {
          phase = PushUpPhase.top;
          _topAt = sample.at;
        }
        break;
      case PushUpPhase.bottom:
      case PushUpPhase.ascending:
        if (top) {
          final last = _lastRepAt;
          final started = _topAt;
          final allowed = started != null &&
              sample.at.difference(started).inMilliseconds >= 300 &&
              (last == null ||
                  sample.at.difference(last).inMilliseconds >=
                      config.cooldownMs);
          if (allowed) {
            counted = true;
            _lastRepAt = sample.at;
          }
          phase = PushUpPhase.top;
          _topAt = sample.at;
        } else if (phase == PushUpPhase.bottom && !bottomExit) {
          phase = PushUpPhase.ascending;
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
        PushUpPhase.unknown => 'Começa em cima, com os braços estendidos',
        PushUpPhase.top => 'Posição inicial detetada. Podes descer.',
        PushUpPhase.descending =>
          'Continua a descer para completar a amplitude',
        PushUpPhase.bottom => 'Amplitude detetada. Volta a subir.',
        PushUpPhase.ascending => 'Estende os braços para concluir',
      };

  /// Short tracking losses are tolerated; a long gap discards the partial rep.
  /// Call this even when the detector returns no pose.
  PushUpPoseResult trackingUnavailable(DateTime at, {double confidence = 0}) {
    _expireTracking(at);
    return PushUpPoseResult(
      phase: phase,
      confidence: confidence.isFinite ? confidence.clamp(0.0, 1.0) : 0,
      repCompleted: false,
      message: 'Fica de lado e deixa ombro, cotovelo, pulso e anca visíveis',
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
    _topAt = null;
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
    this.topEnterAngle = 148,
    this.topExitAngle = 138,
    this.bottomEnterAngle = 108,
    this.bottomExitAngle = 118,
    this.maximumBodyDeviation = 47,
    this.minimumConfidence = 0.54,
    this.smoothing = 0.72,
    this.cooldownMs = 450,
    this.maximumTrackingGap = const Duration(milliseconds: 800),
  }) : assert(smoothing > 0 && smoothing <= 1);

  double get range => math.max(0, topEnterAngle - bottomEnterAngle);
}
