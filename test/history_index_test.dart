import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/services/history_index.dart';
import 'package:flutter_test/flutter_test.dart';

WorkoutRecord record(String id, String day, int reps) => WorkoutRecord(
      id: id,
      dateISO: day,
      routineName: 'Clássica',
      setsCompleted: [reps],
      totalReps: reps,
      durationSec: 0,
      bodyPart: 'peito',
    );

void main() {
  test('ordena por data, respeita ordem legada e mede só dias ativos', () {
    final index = HistoryIndex([
      record('old', '2024-02-28', 3),
      record('first', '2024-02-29', 6),
      record('second', '2024-02-29', 10),
      record('zero', '2024-02-29', 0),
    ]);
    final day = DateTime(2024, 2, 29);
    final activity = index.activityOn(day);
    expect(index.recordsOn(day).map((item) => item.id),
        ['first', 'second', 'zero']);
    expect((activity.reps, activity.sessions, activity.best), (16, 2, 10));
    expect(index.activityOn(DateTime(2024, 3, 1)).reps, 0);
    expect(index.monthDays(day).last.day, 29);
    expect(index.monthDays(DateTime(2023, 2)).length, 28);
  });

  test('filtro mantém ordem legada e recalcula o dia sem alterar a base', () {
    final source = HistoryIndex([
      record('old', '2024-02-28', 3),
      record('first', '2024-02-29', 6),
      record('excluded', '2024-02-29', 8),
      record('last', '2024-02-29', 10),
    ]);
    final filtered = source.filtered((r) => r.id != 'excluded');
    final date = DateTime(2024, 2, 29);
    expect(filtered.recordsOn(date).map((r) => r.id), ['first', 'last']);
    expect(filtered.activityOn(date).reps, 16);
    expect(source.activityOn(date).reps, 24);
    expect(() => filtered.records.clear(), throwsUnsupportedError);
  });

  test('janela indexada inclui os limites e exclui futuro e datas antigas', () {
    final index = HistoryIndex([
      record('future', '2027-01-05', 10),
      record('end', '2027-01-03', 3),
      record('start A', '2026-12-29', 5),
      record('start B', '2026-12-29', 4),
      record('too old', '2026-12-28', 3),
      record('middle', '2027-01-01', 6),
    ]);
    final from = DateTime.utc(2026, 12, 29, 15);
    final through = DateTime(2027, 1, 3, 23);
    expect(index.recordsInRange(from: from, through: through).map((r) => r.id),
        ['end', 'middle', 'start A', 'start B']);
    expect(index.recordsInRange(from: through, through: from), isEmpty);
    expect(index.recordsInRange(from: from, through: from).map((r) => r.id),
        ['start A', 'start B']);
    final missing = DateTime(2027, 1, 2);
    expect(index.recordsInRange(from: missing, through: missing), isEmpty);
    expect(HistoryIndex(const []).recordsInRange(from: from, through: through),
        isEmpty);
  });

  test('10 mil registos, com paginação sem perda nem duplicação', () {
    final source = List.generate(10000, (i) {
      final day = DateTime(2024, 1, 1 + i % 90);
      return record('workout-$i', HistoryIndex.calendarKey(day), 3);
    });
    final index = HistoryIndex(source);
    final seen = <String>{};
    for (int i = 0; i < source.length; i += HistoryIndex.pageSize) {
      for (final entry in index.page(i)) {
        expect(seen.add(entry.id), isTrue);
      }
    }
    expect(seen.length, source.length);
    expect(index.page(source.length), isEmpty);
    expect(() => index.page(-1), throwsRangeError);
    expect(index.recordsOn(DateTime(2024, 1, 1)).length, 112);
    expect(index.activityOn(DateTime(2024, 1, 1)).reps, 336);
    final filtered = index.filtered((r) => r.id.endsWith('0'));
    final expected = source.where((r) => r.id.endsWith('0')).toList();
    expect(filtered.records.map((r) => r.id),
        HistoryIndex(expected).records.map((r) => r.id));
    final from = DateTime(2024, 2, 27);
    final through = DateTime(2024, 3, 3);
    expect(
      filtered.recordsInRange(from: from, through: through).map((r) => r.id),
      filtered.records.where((r) {
        final day = WorkoutAttribution.parseDay(r.dateISO)!;
        return r.dateISO.compareTo(HistoryIndex.calendarKey(from)) >= 0 &&
            !day.isAfter(
                DateTime.utc(through.year, through.month, through.day));
      }).map((r) => r.id),
    );
  });
}
