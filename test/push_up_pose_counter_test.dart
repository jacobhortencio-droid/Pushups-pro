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

  test('a posição inicial tem de ser observada, não apenas recordada', () {
    final counter = PushUpPoseCounter(
      config: const PushUpPosePhaseConfig(smoothing: 1),
    );
    expect(counter.add(s(95)).readyAtTop, isFalse);
    expect(counter.add(s(172, ms: 100)).readyAtTop, isTrue);
    final hysteresis = counter.add(s(145, ms: 200));
    expect(hysteresis.phase, PushUpPhase.top);
    expect(hysteresis.readyAtTop, isFalse);
    expect(counter.trackingUnavailable(s(0, ms: 220).at).readyAtTop, isFalse);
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

  test('distingue parte baixa não observada de perda de seguimento', () {
    final counter = PushUpPoseCounter(
      config: const PushUpPosePhaseConfig(smoothing: 1),
    );
    counter.add(s(170));
    expect(counter.add(s(130, ms: 150)).feedback, isNull);
    final shallow = counter.add(s(170, ms: 350));
    expect(shallow.repCompleted, isFalse);
    expect(shallow.feedback, PushUpFeedback.depthNotSeen);

    counter.add(s(130, ms: 470));
    expect(counter.trackingUnavailable(s(0, ms: 600).at).feedback,
        PushUpFeedback.trackingUnclear);
    final interrupted = counter.add(s(170, ms: 700));
    expect(interrupted.repCompleted, isFalse);
    expect(interrupted.feedback, PushUpFeedback.trackingInterrupted);

    counter.add(s(95, ms: 830));
    expect(counter.trackingUnavailable(s(0, ms: 1630).at).feedback,
        PushUpFeedback.trackingInterrupted);
    expect(counter.add(s(170, ms: 1700)).repCompleted, isFalse);
  });

  test('distingue sequência imediata, intervalo curto e posição incerta', () {
    final counter = PushUpPoseCounter(
      config: const PushUpPosePhaseConfig(smoothing: 1),
    );
    counter.add(s(170));
    counter.add(s(95, ms: 100));
    final fast = counter.add(s(170, ms: 240));
    expect(fast.repCompleted, isFalse);
    expect(fast.feedback, PushUpFeedback.tooQuick);

    counter.add(s(95, ms: 450));
    final good = counter.add(s(170, ms: 570));
    expect(good.repCompleted, isTrue);
    expect(good.feedback, isNull);
    counter.add(s(95, ms: 720));
    final cooldown = counter.add(s(170, ms: 900));
    expect(cooldown.repCompleted, isFalse);
    expect(cooldown.feedback, PushUpFeedback.tooCloseTogether);

    counter.add(s(130, ms: 1100));
    final poorAlignment = counter.add(s(95, ms: 1200, bodyDeviation: 65));
    expect(poorAlignment.feedback, PushUpFeedback.alignmentUnclear);
    final uncertain = counter.add(s(170, ms: 1400));
    expect(uncertain.repCompleted, isFalse);
    expect(uncertain.feedback, PushUpFeedback.trackingInterrupted);
  });

  test('perda breve não muda uma repetição que o detetor já podia contar', () {
    final counter = PushUpPoseCounter(
      config: const PushUpPosePhaseConfig(smoothing: 1),
    );
    counter.add(s(170));
    counter.add(s(95, ms: 180));
    counter.trackingUnavailable(s(0, ms: 250).at);
    final result = counter.add(s(170, ms: 400));
    expect(result.repCompleted, isTrue);
    expect(result.feedback, isNull);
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
