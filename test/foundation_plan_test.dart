import 'package:flexoes_pro/models/foundation_plan.dart';
import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('datas civis e conclusão atrasada mantêm os dias de descanso', () {
    final planned = FoundationEnrollment.create(DateTime(2026, 12, 31), false);
    expect(planned.nextDate, DateTime.utc(2026, 12, 31));
    expect(planned.scheduledDate(1), DateTime.utc(2027, 1, 2));
    expect(planned.scheduledDate(3), DateTime.utc(2027, 1, 7));

    final first = planned.nextRoutine()!;
    final delayed = planned.credit(
        routine: first, dateISO: '2027-01-04', setsCompleted: first.sets);
    expect(delayed.completedCount, 1);
    expect(delayed.scheduledDate(0), DateTime.utc(2027, 1, 4));
    expect(delayed.nextDate, DateTime.utc(2027, 1, 6));
    expect(delayed.scheduledDate(3), DateTime.utc(2027, 1, 11));
    expect(FoundationEnrollment.fromJson(delayed.toJson()).nextDate,
        delayed.nextDate);
  });

  test('parciais, datas prematuras e rotinas alheias nunca contam', () {
    final plan = FoundationEnrollment.create(DateTime(2026, 12, 31), false);
    final first = plan.nextRoutine()!;
    FoundationEnrollment tryCredit(
            PushUpRoutine routine, String date, List<int> sets) =>
        plan.credit(routine: routine, dateISO: date, setsCompleted: sets);
    expect(tryCredit(first, '2026-12-30', first.sets), same(plan));
    expect(tryCredit(first, '2026-12-32', first.sets), same(plan));
    expect(tryCredit(first, '2026-12-31', [4, 3, 2]), same(plan));
    expect(tryCredit(first, '2026-12-31', [10]), same(plan));
    expect(tryCredit(kDefaultRoutines.first, '2026-12-31', first.sets),
        same(plan));
    final other = FoundationEnrollment.create(DateTime(2026, 12, 31), false);
    expect(
        tryCredit(other.nextRoutine()!, '2026-12-31', first.sets), same(plan));
  });

  test('meta reduzida é legítima, lance antigo não duplica nem avança no tempo',
      () {
    var plan = FoundationEnrollment.create(DateTime(2026, 12, 31), false);
    final reduced = plan.nextRoutine(useLighter: true)!;
    final standard = plan.nextRoutine()!;
    expect(reduced.totalReps, lessThan(standard.totalReps));
    expect(
        plan.credit(
            routine: standard,
            dateISO: '2026-12-31',
            setsCompleted: reduced.sets),
        same(plan));
    plan = plan.credit(
        routine: reduced, dateISO: '2026-12-31', setsCompleted: reduced.sets);
    expect(plan.completedCount, 1);
    expect(
        plan.credit(
            routine: reduced,
            dateISO: '2027-01-10',
            setsCompleted: reduced.sets),
        same(plan));
    expect(
        plan.credit(
            routine: plan.nextRoutine()!,
            dateISO: '2027-01-01',
            setsCompleted: plan.nextRoutine()!.sets),
        same(plan));
  });

  test('ciclo completo é serializável e não emite sessões adicionais', () {
    var plan = FoundationEnrollment.create(DateTime(2026, 3, 27), true);
    for (var i = 0; i < FoundationEnrollment.sessionCount; i++) {
      final routine = plan.nextRoutine()!;
      final date = plan.nextDate!.toIso8601String().substring(0, 10);
      plan = plan.credit(
          routine: routine, dateISO: date, setsCompleted: routine.sets);
      plan = FoundationEnrollment.fromJson(plan.toJson());
      expect(plan.completedCount, i + 1);
    }
    expect(plan.isComplete, isTrue);
    expect(plan.nextRoutine(), isNull);
    expect(plan.nextDate, isNull);
    expect(plan.scheduledDate(11), DateTime.utc(2026, 4, 21));
  });

  test('progresso incompatível não é reescrito silenciosamente', () {
    final snapshot =
        FoundationEnrollment.create(DateTime(2026, 12, 31), false).toJson();
    for (final corrupt in [
      {'version': 2},
      {'start': '2026-13-01'},
      {
        'completed': ['2026-12-30']
      },
      {
        'completed': ['2026-12-31', '2027-01-01']
      },
      {'completed': List.filled(13, '2026-12-31')},
      {'lighter': 1},
      {'id': 'unknown'},
    ]) {
      expect(() => FoundationEnrollment.fromJson({...snapshot, ...corrupt}),
          throwsFormatException);
    }
  });
}
