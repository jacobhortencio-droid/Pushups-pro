// Run with dart experiments/history/benchmark_filters.dart.
// Compares a repeated filter with and without sorting; not an Android benchmark.
import 'dart:io';
import 'dart:math';
import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/services/history_index.dart';

int sink = 0;
void main() {
  final random = Random(42);
  final today = DateTime.utc(2026, 12, 7);
  final from = DateTime.utc(2026, 12, 1);
  final rows = List.generate(10000, (i) {
    final date = today.subtract(Duration(days: random.nextInt(365)));
    final reps = 1 + random.nextInt(80);
    return WorkoutRecord(
      id: '$i',
      dateISO: HistoryIndex.calendarKey(date),
      routineName: 'Treino sintético',
      setsCompleted: [reps],
      totalReps: reps,
      durationSec: 20,
      bodyPart: 'queixo',
    );
  });
  final all = HistoryIndex(rows);
  int withSort(int i) =>
      HistoryIndex(rows.where((r) => r.totalReps % 3 == i % 3)).records.length;
  int withoutSort(int i) =>
      all.filtered((r) => r.totalReps % 3 == i % 3).records.length;
  int bench(int Function(int) body, int runs) {
    final clock = Stopwatch()..start();
    for (var i = 0; i < runs; i++) {
      sink += body(i);
    }
    return clock.elapsedMicroseconds;
  }

  for (var i = 0; i < 3; i++) {
    if (withSort(i) != withoutSort(i)) throw StateError('Different totals');
  }
  bench(withSort, 60);
  bench(withoutSort, 60);
  final old = <int>[];
  final current = <int>[];
  for (var sample = 0; sample < 7; sample++) {
    if (sample.isEven) {
      old.add(bench(withSort, 120));
      current.add(bench(withoutSort, 120));
    } else {
      current.add(bench(withoutSort, 120));
      old.add(bench(withSort, 120));
    }
  }
  old.sort();
  current.sort();
  final window = all.recordsInRange(from: from, through: today).length;
  stdout.writeln(
      'Synthetic 10000: median 120 filters: old ${old[3]} us; new ${current[3]} us; window $window; sink $sink');
}
