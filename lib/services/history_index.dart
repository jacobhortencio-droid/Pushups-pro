import 'dart:math' as math;

import '../models/workout_models.dart';

/// A local-calendar view over completed workouts. Old records keep their
/// existing calendar date; no time zone is invented during aggregation.
final class HistoryIndex {
  static const pageSize = 40;
  final List<WorkoutRecord> records;
  final Map<String, DayActivity> _activity;
  final Map<String, List<WorkoutRecord>> _recordsOnDay;

  HistoryIndex(Iterable<WorkoutRecord> source) : this._(_sortRecords(source));

  HistoryIndex._(this.records)
      : _activity = <String, DayActivity>{},
        _recordsOnDay = <String, List<WorkoutRecord>>{} {
    for (final record in records) {
      _recordsOnDay.putIfAbsent(record.dateISO, () => []).add(record);
      if (record.totalReps <= 0) continue;
      final previous = _activity[record.dateISO] ?? const DayActivity();
      _activity[record.dateISO] = DayActivity(
        reps: previous.reps + record.totalReps,
        sessions: previous.sessions + 1,
        best: math.max(previous.best, record.totalReps),
      );
    }
  }

  /// Shared date/ordinal order for the UI and the independent shadow check.
  static int compareOrder(String aDay, int aIndex, String bDay, int bIndex) {
    final byDate = bDay.compareTo(aDay);
    return byDate != 0 ? byDate : aIndex.compareTo(bIndex);
  }

  static List<WorkoutRecord> _sortRecords(Iterable<WorkoutRecord> source) {
    final indexed = source.indexed.toList()
      ..sort((a, b) => compareOrder(a.$2.dateISO, a.$1, b.$2.dateISO, b.$1));
    return List.unmodifiable(indexed.map((item) => item.$2));
  }

  static String calendarKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  DayActivity activityOn(DateTime day) =>
      _activity[calendarKey(day)] ?? const DayActivity();

  Iterable<WorkoutRecord> recordsOn(DateTime day) =>
      _recordsOnDay[calendarKey(day)]?.map((record) => record) ??
      const <WorkoutRecord>[];

  List<DateTime> monthDays(DateTime month) => List.generate(
        DateTime(month.year, month.month + 1, 0).day,
        (index) => DateTime(month.year, month.month, index + 1),
        growable: false,
      );

  List<WorkoutRecord> page(int offset) {
    if (offset < 0) throw RangeError.value(offset, 'offset');
    if (offset >= records.length) return const [];
    return List.unmodifiable(
      records.getRange(offset, math.min(offset + pageSize, records.length)),
    );
  }
}

final class DayActivity {
  final int reps;
  final int sessions;
  final int best;

  const DayActivity({this.reps = 0, this.sessions = 0, this.best = 0});
}
