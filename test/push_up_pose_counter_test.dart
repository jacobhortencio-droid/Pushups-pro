import 'package:flutter_test/flutter_test.dart';
import 'package:flexoes_pro/core/workout/push_up_pose_counter.dart';

void main() {
  PushUpPoseSample s(
    double elbow, {
    int ms = 0,
    double confidence = .95,
    double bodyDeviation = 8,
  }) =>
      PushUpPoseSample(
        elbowAngle: elbow,
        bodyDeviation: bodyDeviation,
        confidence: confidence,
        at: DateTime(2026, 12, 5).add(Duration(milliseconds: ms)),
      );

  test('conta apenas a sequência cima-baixo-cima', () {
    final counter = PushUpPoseCounter(
      config: const PushUpPosePhaseConfig(smoothing: 1),
    );
    expect(counter.add(s(170)).phase, PushUpPhase.top);
    expect(counter.add(s(130, ms: 50)).phase, PushUpPhase.descending);
    expect(counter.add(s(95, ms: 100)).phase, PushUpPhase.bottom);
    counter.add(s(130, ms: 700));
    final result = counter.add(s(170, ms: 800));
    expect(result.phase, PushUpPhase.top);
    expect(result.repCompleted, isTrue);
  });

  test('movimento incompleto não conta', () {
    final counter = PushUpPoseCounter(
      config: const PushUpPosePhaseConfig(smoothing: 1),
    );
    counter.add(s(170));
    final result = counter.add(s(130, ms: 100));
    expect(result.repCompleted, isFalse);
    expect(counter.phase, PushUpPhase.descending);
  });

  test('histerese e cooldown evitam contagem dupla por ruído', () {
    final counter = PushUpPoseCounter(
      config: const PushUpPosePhaseConfig(smoothing: 1),
    );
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
    final counter = PushUpPoseCounter(
      config: const PushUpPosePhaseConfig(smoothing: 1),
    );
    counter.add(s(170));
    final result = counter.add(s(95, ms: 100, confidence: .2));
    expect(result.phase, PushUpPhase.top);
    expect(result.repCompleted, isFalse);
  });

  test('reaparecer já em subida não completa a repetição anterior', () {
    final counter = PushUpPoseCounter(
      config: const PushUpPosePhaseConfig(smoothing: 1),
    );
    counter.add(s(170));
    counter.add(s(130, ms: 100));
    expect(counter.add(s(95, ms: 200)).phase, PushUpPhase.bottom);

    expect(counter.add(s(130, ms: 1050)).phase, PushUpPhase.unknown);
    expect(counter.add(s(170, ms: 1150)).repCompleted, isFalse);
    expect(counter.phase, PushUpPhase.top);

    counter.add(s(130, ms: 1250));
    counter.add(s(95, ms: 1350));
    counter.add(s(130, ms: 1450));
    expect(counter.add(s(170, ms: 1550)).repCompleted, isTrue);
  });

  test('ausência ou baixa confiança prolongada descarta a fase anterior', () {
    final counter = PushUpPoseCounter(
      config: const PushUpPosePhaseConfig(smoothing: 1),
    );
    counter.add(s(170));
    counter.add(s(130, ms: 100));
    counter.add(s(95, ms: 200));
    expect(
      counter.trackingUnavailable(s(0, ms: 450).at).phase,
      PushUpPhase.bottom,
    );
    expect(
      counter.add(s(130, ms: 1010, confidence: .2)).phase,
      PushUpPhase.unknown,
    );
    expect(counter.add(s(170, ms: 1100)).repCompleted, isFalse);
  });

  test('amostras desalinhadas não renovam o prazo de rastreamento', () {
    final counter = PushUpPoseCounter(
      config: const PushUpPosePhaseConfig(smoothing: 1),
    );
    counter.add(s(170));
    counter.add(s(130, ms: 100));
    counter.add(s(95, ms: 200));
    counter.add(s(130, ms: 600, bodyDeviation: 70));
    expect(
      counter.add(s(130, ms: 1010, bodyDeviation: 70)).phase,
      PushUpPhase.unknown,
    );
    expect(counter.add(s(170, ms: 1100)).repCompleted, isFalse);
  });

  test('reset devolve a máquina ao estado desconhecido', () {
    final counter = PushUpPoseCounter(
      config: const PushUpPosePhaseConfig(smoothing: 1),
    );
    counter.add(s(170));
    counter.reset();
    expect(counter.phase, PushUpPhase.unknown);
    expect(counter.add(s(170, ms: 100)).phase, PushUpPhase.top);
  });

  test('conta os extremos separados quando a câmara perde frames intermédios',
      () {
    final counter = PushUpPoseCounter();
    expect(counter.add(s(171)).phase, PushUpPhase.top);
    expect(counter.add(s(92, ms: 220)).phase, PushUpPhase.bottom);
    expect(counter.add(s(169, ms: 410)).repCompleted, isTrue);
  });

  test('recusa mudanças instantâneas e movimentos com o tronco vertical', () {
    final counter = PushUpPoseCounter();
    counter.add(s(171));
    counter.add(s(92, ms: 40));
    expect(counter.add(s(169, ms: 95)).repCompleted, isFalse);

    counter.reset();
    for (final entry in [(171.0, 0), (92.0, 300), (169.0, 650)]) {
      final result = counter.add(s(entry.$1, ms: entry.$2, bodyDeviation: 82));
      expect(result.phase, PushUpPhase.unknown);
      expect(result.repCompleted, isFalse);
    }
  });
}
