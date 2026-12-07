import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/services/history_index.dart';
import 'package:flexoes_pro/services/variant_progress.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  WorkoutRecord row(String date, String? variant, List<int> sets,
          {int? total}) =>
      WorkoutRecord(
        id: '$date-$variant-$sets',
        dateISO: date,
        routineName: 'Treino',
        setsCompleted: sets,
        totalReps: total ?? sets.fold(0, (a, b) => a + b),
        durationSec: 30,
        bodyPart: 'queixo',
        attribution: variant == null
            ? null
            : WorkoutAttribution(
                startedAtUtc: DateTime.utc(2026),
                localDay: date,
                offsetMinutes: 0,
                routineId: 'free',
                targetSets: const [],
                configuredMode: CountingMode.manual,
                effectiveMode: EffectiveCountingMode.manual,
                bodyPart: BodyPartTarget.queixo,
                routineRestSeconds: 60,
                variantId: variant,
              ),
      );

  test('separa apoios e compara semanas civis completas na viragem do ano', () {
    final index = HistoryIndex([
      row('2026-01-06', 'floor', [100]), // futuro
      row('2026-01-05', 'floor',
          [3, 5]), // segunda atual; não entra na comparação
      row('2026-01-04', 'floor', [3, 4]),
      row('2025-12-29', 'floor', [5, 2]),
      row('2025-12-28', 'floor', [10]),
      row('2026-01-03', 'wall', [21]),
      row('2026-01-02', 'wall', [88], total: 4), // não é recorde de série
      row('2026-01-02', 'future', [500]),
      row('2026-01-02', null, [700]),
      row('2025-12-32', 'floor', [500]), // data impossível
    ]);
    final progress =
        VariantProgress.fromIndex(index, today: DateTime(2026, 1, 5), days: 7);
    expect(progress.previousWeekStart, DateTime.utc(2025, 12, 22));
    expect(progress.lastWeekStart, DateTime.utc(2025, 12, 29));
    expect(progress.marks, [
      (
        variant: PushUpVariant.wall,
        bestSet: 21,
        bestSession: 21,
        lastWeek: 25,
        previousWeek: 0
      ),
      (
        variant: PushUpVariant.floor,
        bestSet: 5,
        bestSession: 8,
        lastWeek: 14,
        previousWeek: 10
      ),
    ]);
    final wider =
        VariantProgress.fromIndex(index, today: DateTime(2026, 1, 5), days: 30);
    expect(wider.marks.last.bestSet, 10);
    expect(wider.marks.last.bestSession, 10);
    expect(wider.marks.last.previousWeek, 10);
  });
}
