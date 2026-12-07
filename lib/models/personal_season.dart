import 'workout_models.dart';

/// Monthly by civil date, not elapsed hours; no server, stored claims or XP.
class PersonalSeason {
  static const activeDaysGoal = 6;

  final DateTime startsOn;
  final DateTime nextStartsOn;
  final int daysWithWorkout;

  const PersonalSeason._(
      this.startsOn, this.nextStartsOn, this.daysWithWorkout);

  String get key => WorkoutAttribution.dayOf(startsOn);
  bool get goalReached => daysWithWorkout >= activeDaysGoal;

  static PersonalSeason current({
    required DateTime today,
    required Iterable<WorkoutRecord> history,
  }) {
    final start = DateTime.utc(today.year, today.month);
    final end = DateTime.utc(today.year, today.month + 1);
    final cutoff = DateTime.utc(today.year, today.month, today.day);
    final trainingDays = <DateTime>{};
    for (final entry in history) {
      if (entry.totalReps <= 0) continue;
      final day = WorkoutAttribution.parseDay(entry.dateISO);
      if (day != null && !day.isBefore(start) && !day.isAfter(cutoff)) {
        trainingDays.add(day);
      }
    }
    return PersonalSeason._(start, end, trainingDays.length);
  }
}
