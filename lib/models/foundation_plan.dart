import 'dart:math';

import 'workout_models.dart';

/// Immutable local enrollment for the first guided plan.
class FoundationEnrollment {
  static const planId = 'foundation';
  static const _version = 1;
  static const _dayOffsets = [0, 2, 4, 7, 9, 11, 14, 16, 18, 21, 23, 25];
  static const _targets = [
    [4, 3, 3],
    [4, 3, 3],
    [4, 3, 3],
    [4, 4, 4],
    [5, 5, 4],
    [5, 5, 4],
    [6, 5, 5],
    [6, 6, 5],
    [6, 6, 5],
    [7, 7, 6],
    [7, 7, 6],
    [7, 7, 6],
  ];
  static final _noncePattern = RegExp(r'^[0-9a-f]{32}$');
  static final _datePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  static final _sessionPattern =
      RegExp(r'^foundation_v1_[0-9a-f]{32}_(?:[0-9]|1[01])_[sl]$');

  static bool isSessionId(String? id) =>
      id != null && _sessionPattern.hasMatch(id);

  static const sessionCount = 12;
  final String _nonce;
  final DateTime startDate;
  final bool lighter;
  final List<DateTime> _completedDays;

  FoundationEnrollment._(
    this._nonce,
    this.startDate,
    this.lighter,
    List<DateTime> completedDays,
  ) : _completedDays = List.unmodifiable(completedDays);

  factory FoundationEnrollment.create(DateTime startDate, bool lighter) {
    final random = Random.secure();
    final nonce = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return FoundationEnrollment._(nonce, day(startDate), lighter, []);
  }

  /// UTC midnight represents the local calendar day, not a wall-clock instant.
  static DateTime day(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day);
  static String _isoDay(DateTime date) =>
      date.toIso8601String().substring(0, 10);

  int get completedCount => _completedDays.length;
  bool get isComplete => completedCount == sessionCount;

  DateTime _dueFor(int index, List<DateTime> completedDays) {
    final nominal = startDate.add(Duration(days: _dayOffsets[index]));
    if (index == 0) return nominal;
    final gap = _dayOffsets[index] - _dayOffsets[index - 1];
    final recovered = completedDays.last.add(Duration(days: gap));
    return recovered.isAfter(nominal) ? recovered : nominal;
  }

  DateTime? get nextDate =>
      isComplete ? null : _dueFor(completedCount, _completedDays);

  /// Completion dates are actual dates; future dates shift after a late session.
  DateTime scheduledDate(int index) {
    if (index < 0 || index >= sessionCount) {
      throw RangeError.index(index, _dayOffsets);
    }
    if (index < completedCount) return _completedDays[index];
    final next = nextDate!;
    return next.add(
      Duration(days: _dayOffsets[index] - _dayOffsets[completedCount]),
    );
  }

  PushUpRoutine? nextRoutine({bool? useLighter}) {
    if (isComplete) return null;
    final useLight = useLighter ?? lighter;
    final targets = _targets[completedCount];
    final sets = useLight
        ? targets.map((reps) => (reps * 2 + 2) ~/ 3).toList()
        : targets;
    final position = completedCount + 1;
    return PushUpRoutine(
      id: 'foundation_v${_version}_${_nonce}_${completedCount}_${useLight ? 'l' : 's'}',
      name: 'Fundação Técnica · Sessão $position',
      sets: List.unmodifiable(sets),
      restSeconds: 90,
      description: useLight ? 'Meta reduzida' : 'Meta padrão',
    );
  }

  /// Credits exactly one matching session, only after its target is met.
  /// Call in the transaction that writes the completed workout. Do not call
  /// when importing history: an imported workout isn't a plan submission.
  FoundationEnrollment credit({
    required PushUpRoutine routine,
    required String dateISO,
    required List<int> setsCompleted,
  }) {
    final due = nextDate;
    final workoutDay = _parseDay(dateISO);
    if (due == null || workoutDay == null || workoutDay.isBefore(due)) {
      return this;
    }
    final target = nextRoutine(useLighter: routine.id.endsWith('_l'))!;
    if (routine.id != target.id || setsCompleted.length != target.sets.length) {
      return this;
    }
    for (var i = 0; i < target.sets.length; i++) {
      if (setsCompleted[i] < target.sets[i]) return this;
    }
    return FoundationEnrollment._(_nonce, startDate, lighter, [
      ..._completedDays,
      workoutDay,
    ]);
  }

  Map<String, dynamic> toJson() => {
        'version': _version,
        'id': _nonce,
        'start': _isoDay(startDate),
        'lighter': lighter,
        'completed': _completedDays.map(_isoDay).toList(),
      };

  factory FoundationEnrollment.fromJson(Object? json) {
    if (json is! Map<String, dynamic> || json['version'] != _version) {
      throw const FormatException('Versão de plano incompatível');
    }
    final nonce = json['id'];
    final lighter = json['lighter'];
    final start = _parseDay(json['start']);
    final completed = json['completed'];
    if (nonce is! String ||
        nonce.length != 32 ||
        !_noncePattern.hasMatch(nonce) ||
        start == null ||
        lighter is! bool ||
        completed is! List ||
        completed.length > sessionCount) {
      throw const FormatException('Inscrição no plano inválida');
    }
    final dates = <DateTime>[];
    final enrollment = FoundationEnrollment._(nonce, start, lighter, dates);
    for (final value in completed) {
      final date = _parseDay(value);
      if (date == null ||
          date.isBefore(enrollment._dueFor(dates.length, dates))) {
        throw const FormatException('Progresso do plano inválido');
      }
      dates.add(date);
    }
    return FoundationEnrollment._(nonce, start, lighter, dates);
  }

  static DateTime? _parseDay(Object? raw) {
    if (raw is! String || raw.length != 10 || !_datePattern.hasMatch(raw)) {
      return null;
    }
    final parsed = DateTime.tryParse('${raw}T00:00:00Z');
    return parsed != null && _isoDay(parsed) == raw ? parsed : null;
  }
}
