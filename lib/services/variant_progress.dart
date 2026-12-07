import 'dart:math' as math;

import '../models/workout_models.dart';
import 'history_index.dart';

typedef VariantMark = ({
  PushUpVariant variant,
  int bestSet,
  int bestSession,
  int lastWeek,
  int previousWeek,
});

/// Only recognised supports earn records. General volume still includes
/// unidentified workouts elsewhere, without reclassifying their support.
final class VariantProgress {
  final DateTime lastWeekStart;
  final DateTime previousWeekStart;
  final List<VariantMark> marks;

  const VariantProgress._(
    this.lastWeekStart,
    this.previousWeekStart,
    this.marks,
  );

  factory VariantProgress.fromIndex(
    HistoryIndex index, {
    required DateTime today,
    required int days,
  }) {
    assert(days > 0);
    final date = DateTime.utc(today.year, today.month, today.day);
    final periodStart = date.subtract(Duration(days: days - 1));
    final currentMonday =
        date.subtract(Duration(days: date.weekday - DateTime.monday));
    final lastMonday = currentMonday.subtract(const Duration(days: 7));
    final previousMonday = currentMonday.subtract(const Duration(days: 14));
    final earliest =
        periodStart.isBefore(previousMonday) ? periodStart : previousMonday;
    final earliestKey = HistoryIndex.calendarKey(earliest);
    final latestKey = HistoryIndex.calendarKey(date);
    final totals = <PushUpVariant, VariantMark>{};

    // Records are already in descending civil-day order. Do not walk the
    // full history for a chosen window or change the persistence index.
    for (final workout in index.records) {
      if (workout.dateISO.compareTo(earliestKey) < 0) break;
      if (workout.dateISO.compareTo(latestKey) > 0 || workout.totalReps <= 0) {
        continue;
      }
      final variant = PushUpVariant.fromId(workout.attribution?.variantId);
      if (variant == null) continue;
      final day = WorkoutAttribution.parseDay(workout.dateISO);
      if (day == null) continue;
      final original = totals[variant] ??
          (
            variant: variant,
            bestSet: 0,
            bestSession: 0,
            lastWeek: 0,
            previousWeek: 0
          );
      final inPeriod = !day.isBefore(periodStart);
      final consistentSets = workout.setsCompleted.every((reps) => reps > 0) &&
          workout.setsCompleted.fold(0, (sum, reps) => sum + reps) ==
              workout.totalReps;
      totals[variant] = (
        variant: variant,
        bestSet: inPeriod && consistentSets
            ? workout.setsCompleted.fold(original.bestSet, math.max)
            : original.bestSet,
        bestSession: inPeriod
            ? math.max(original.bestSession, workout.totalReps)
            : original.bestSession,
        lastWeek: original.lastWeek +
            (!day.isBefore(lastMonday) && day.isBefore(currentMonday)
                ? workout.totalReps
                : 0),
        previousWeek: original.previousWeek +
            (!day.isBefore(previousMonday) && day.isBefore(lastMonday)
                ? workout.totalReps
                : 0),
      );
    }
    return VariantProgress._(
      lastMonday,
      previousMonday,
      List.unmodifiable([
        for (final variant in PushUpVariant.values)
          if (totals[variant] case final mark?
              when mark.bestSession > 0 ||
                  mark.lastWeek > 0 ||
                  mark.previousWeek > 0)
            mark,
      ]),
    );
  }
}
