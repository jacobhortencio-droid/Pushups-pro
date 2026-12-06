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
  });
}
