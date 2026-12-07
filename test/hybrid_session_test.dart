import 'package:flexoes_pro/models/hybrid_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Duration now;
  late HybridSession session;
  void advance(int seconds) => now += Duration(seconds: seconds);

  setUp(() {
    now = Duration.zero;
    session = HybridSession(HybridPlan.starter(), monotonicNow: () => now);
  });

  test('starter is one repeated circuit with different measurement units', () {
    expect(session.round, 1);
    expect(session.current!.exercise, 'pushup.classic');
    expect(session.current!.targetReps, 5);
    expect(session.startOrResume(session.revision), isTrue);
    advance(2);
    expect(session.finishBlock(session.revision, repetitions: 3), isTrue);
    expect(session.results.single.repetitions, 3);
    expect(session.results.single.declaredJumps, isNull);
    expect(session.current!.kind, HybridBlockKind.rope);
    expect(session.current!.targetReps, isNull);
    expect(session.remaining, const Duration(seconds: 30));
  });

  test('pauses the rope clock and rejects old timer callbacks on resume', () {
    session.startOrResume(session.revision);
    session.finishBlock(session.revision, repetitions: 5);
    session.startOrResume(session.revision);
    final lateTimer = session.revision;
    advance(10);
    expect(session.pause(session.revision), isTrue);
    advance(100);
    expect(session.remaining, const Duration(seconds: 20));
    expect(session.startOrResume(session.revision), isTrue);
    expect(session.finishBlock(lateTimer), isFalse);
    advance(19);
    expect(session.finishBlock(session.revision), isFalse);
    expect(session.remaining, const Duration(seconds: 1));
    advance(6);
    expect(session.remaining, Duration.zero);
    expect(session.finishBlock(session.revision, declaredJumps: 43), isTrue);
    expect(session.results.last.declaredJumps, 43);
    expect(session.results.last.repetitions, isNull);
    expect(session.results.last.activeTime, const Duration(seconds: 30));
    expect(session.current!.exercise, 'squat.bodyweight');
  });

  test('same command cannot complete two blocks or skip the next round', () {
    for (int round = 1; round <= 2; round++) {
      expect(session.round, round);
      for (final block in session.plan.blocks) {
        expect(session.current, same(block));
        expect(session.startOrResume(session.revision), isTrue);
        final ticket = session.revision;
        expect(session.skipBlock(ticket), isTrue);
        expect(session.skipBlock(ticket), isFalse);
      }
    }
    expect(session.status, HybridStatus.finished);
    expect(session.round, isNull);
    expect(session.current, isNull);
    expect(session.startOrResume(session.revision), isFalse);
    expect(session.results.length, 8);
    expect(session.results.every((item) => item.skipped), isTrue);
  });

  test('rejects mixes of repetitions and declared jumps', () {
    session.startOrResume(session.revision);
    expect(session.finishBlock(session.revision, declaredJumps: 12), isFalse);
    expect(session.finishBlock(session.revision, repetitions: 0), isFalse);
    expect(session.finishBlock(session.revision, repetitions: 5), isTrue);
    session.startOrResume(session.revision);
    advance(30);
    expect(session.finishBlock(session.revision, repetitions: 17), isFalse);
    expect(session.finishBlock(session.revision, declaredJumps: -1), isFalse);
    expect(session.finishBlock(session.revision), isTrue);
    expect(session.results.last.declaredJumps, isNull);
  });

  test('validates plan and protects its block list', () {
    expect(() => HybridPlan([], rounds: 1), throwsArgumentError);
    expect(() => HybridPlan.starter().blocks.clear(), throwsUnsupportedError);
    expect(() => HybridBlock.rope('rope.basic', Duration.zero),
        throwsArgumentError);
    expect(() => HybridBlock.repetitions(' ', 5), throwsArgumentError);
  });

  test('rejects a backwards clock without mutating block progress', () {
    session.startOrResume(session.revision);
    advance(5);
    expect(session.elapsed, const Duration(seconds: 5));
    now = Duration.zero;
    expect(() => session.pause(session.revision), throwsStateError);
    expect(session.status, HybridStatus.running);
    expect(session.results, isEmpty);
  });

  test('times isometric holds and rest as different kinds of blocks', () {
    session = HybridSession(
      HybridPlan([
        HybridBlock.hold('plank.forearms', const Duration(seconds: 20)),
        HybridBlock.rest(const Duration(seconds: 10)),
      ], rounds: 1),
      monotonicNow: () => now,
    );
    session.startOrResume(session.revision);
    advance(20);
    expect(session.finishBlock(session.revision), isTrue);
    session.startOrResume(session.revision);
    advance(10);
    expect(session.finishBlock(session.revision), isTrue);
    expect(session.results.map((result) => result.block.kind),
        [HybridBlockKind.hold, HybridBlockKind.rest]);
    expect(session.status, HybridStatus.finished);
  });
}
