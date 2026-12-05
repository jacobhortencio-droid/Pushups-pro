import 'package:flutter_test/flutter_test.dart';
import 'package:flexoes_pro/core/workout/push_up_pose_counter.dart';

void main() {
  PushUpPoseSample s(double elbow, {int ms = 0, double confidence = .95}) =>
      PushUpPoseSample(
        elbowAngle: elbow,
        bodyDeviation: 8,
        confidence: confidence,
        at: DateTime(2026, 12, 5).add(Duration(milliseconds: ms)),
      );

  test('conta apenas a sequência cima-baixo-cima', () {
    final counter =
        PushUpPoseCounter(config: const PushUpPosePhaseConfig(smoothing: 1));
    expect(counter.add(s(170)).phase, PushUpPhase.top);
    expect(counter.add(s(130, ms: 50)).phase, PushUpPhase.descending);
    expect(counter.add(s(95, ms: 100)).phase, PushUpPhase.bottom);
    counter.add(s(130, ms: 700));
    final result = counter.add(s(170, ms: 800));
    expect(result.phase, PushUpPhase.top);
    expect(result.repCompleted, isTrue);
  });

  test('movimento incompleto não conta', () {
    final counter =
        PushUpPoseCounter(config: const PushUpPosePhaseConfig(smoothing: 1));
    counter.add(s(170));
    final result = counter.add(s(130, ms: 100));
    expect(result.repCompleted, isFalse);
    expect(counter.phase, PushUpPhase.descending);
  });

  test('histerese e cooldown evitam contagem dupla por ruído', () {
    final counter =
        PushUpPoseCounter(config: const PushUpPosePhaseConfig(smoothing: 1));
    counter.add(s(170));
    counter.add(s(130, ms: 50));
    counter.add(s(95, ms: 100));
    counter.add(s(130, ms: 700));
    expect(counter.add(s(170, ms: 800)).repCompleted, isTrue);
    counter.add(s(130, ms: 850));
    counter.add(s(95, ms: 900));
    counter.add(s(130, ms: 1100));
    expect(counter.add(s(170, ms: 1200)).repCompleted, isFalse);
  });

  test('baixa confiança não altera o estado', () {
    final counter =
        PushUpPoseCounter(config: const PushUpPosePhaseConfig(smoothing: 1));
    counter.add(s(170));
    final result = counter.add(s(95, ms: 100, confidence: .2));
    expect(result.phase, PushUpPhase.top);
    expect(result.repCompleted, isFalse);
  });

  test('reset devolve a máquina ao estado desconhecido', () {
    final counter =
        PushUpPoseCounter(config: const PushUpPosePhaseConfig(smoothing: 1));
    counter.add(s(170));
    counter.reset();
    expect(counter.phase, PushUpPhase.unknown);
    expect(counter.add(s(170, ms: 100)).phase, PushUpPhase.top);
  });
}
