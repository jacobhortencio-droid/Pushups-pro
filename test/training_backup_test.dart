import 'dart:convert';

import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/services/training_backup.dart';
import 'package:flutter_test/flutter_test.dart';

WorkoutRecord record(
  String id, {
  String day = '2026-12-06',
  int reps = 8,
  List<int> sets = const [4, 4],
  String name = 'Flexões: João',
}) =>
    WorkoutRecord(
      id: id,
      dateISO: day,
      routineName: name,
      setsCompleted: sets,
      totalReps: reps,
      durationSec: 17,
      bodyPart: 'queixo',
    );

String envelope(
  List<Object?> history, {
  Object version = TrainingBackup.version,
  String format = TrainingBackup.format,
}) =>
    jsonEncode({'format': format, 'version': version, 'history': history});

void main() {
  test(
    'round trip preserves history and legacy rows without adding app state',
    () {
      final original = [
        record(
          'wk_${DateTime.utc(2026, 1, 1).millisecondsSinceEpoch}',
          day: '2024-02-29',
          reps: 11,
          sets: [6, 5, 5],
        ),
        record('2', reps: 13, sets: const [], name: 'A < B: “mãos” 💪'),
      ];
      final encoded = TrainingBackup.encode(original);
      final doc = jsonDecode(encoded) as Map<String, dynamic>;
      expect(doc.keys, unorderedEquals(['format', 'version', 'history']));
      expect(doc['format'], TrainingBackup.format);
      expect(doc['version'], TrainingBackup.version);
      final decoded = TrainingBackup.decode(encoded);
      expect(
        decoded.map((item) => item.toJson()),
        original.map((item) => item.toJson()),
      );
      expect(() => decoded.add(record('x')), throwsUnsupportedError);
      expect(() => decoded.first.setsCompleted.add(2), throwsUnsupportedError);
      expect(TrainingBackup.decode(TrainingBackup.encode([])), isEmpty);
    },
  );

  test('validates envelope, date, types, ranges and UTF-8 byte size', () {
    final valid = record('ok').toJson();
    for (final raw in [
      '[]',
      '{',
      '{ "format":"other", "version":1 }',
      '{"format":"${TrainingBackup.format}", "version":1, "history":{}}',
      envelope([valid], version: '1'),
      envelope([valid], version: 1.0),
      envelope([valid], version: 2),
      envelope([valid], format: 'other'),
      envelope(['row']),
      envelope([
        valid,
        {...valid, 'id': ' '},
      ]),
      envelope([
        {...valid, 'id': 'do\rco'},
      ]),
      envelope([
        {...valid, 'dateISO': '2026-02-29'},
      ]),
      envelope([
        {...valid, 'dateISO': '0000-12-06'},
      ]),
      envelope([
        {...valid, 'dateISO': '2026-12-06T00:00Z'},
      ]),
      envelope([
        {
          ...valid,
          'setsCompleted': [1, -2],
        },
      ]),
      envelope([
        {
          ...valid,
          'setsCompleted': [1, '4'],
        },
      ]),
      envelope([
        {...valid, 'totalReps': 0},
      ]),
      envelope([
        {...valid, 'totalReps': 8.0},
      ]),
      envelope([
        {...valid, 'durationSec': -1},
      ]),
      envelope([
        {...valid, 'routineName': null},
      ]),
      'é' * (TrainingBackup.maxBytes ~/ 2 + 1),
    ]) {
      expect(() => TrainingBackup.decode(raw), throwsFormatException);
    }
    expect(
      () => TrainingBackup.decode(
        envelope(List.filled(TrainingBackup.maxRecords + 1, null)),
      ),
      throwsFormatException,
    );
    expect(
      () => TrainingBackup.encode([record('one', day: '2026-02-30')]),
      throwsFormatException,
    );
  });

  test('malformed JSON parser errors do not attach the source', () {
    const raw = '{"note":"DADOS PRIVADOS"';
    expect(
      () => TrainingBackup.decode(raw),
      throwsA(
        isA<FormatException>()
            .having((error) => error.source, 'source', isNull)
            .having(
              (error) => error.toString(),
              'detail',
              isNot(contains('DADOS PRIVADOS')),
            ),
      ),
    );
  });

  test(
    'merge preserves local conflicts and is idempotent on repeated import',
    () {
      final existing = record('a');
      final anotherLocal = record('x', day: '2026-12-05');
      final imported = [
        record('a'),
        record('a', reps: 12),
        record('z', day: '2026-12-07'),
        record('b'),
        record('b'),
        record('z', reps: 15, day: '2026-12-07'),
      ];
      final result = TrainingBackup.merge([existing, anotherLocal], imported);
      expect(result.added, 2);
      expect(result.skipped, 2);
      expect(result.conflicts, 2);
      expect(result.history.map((item) => item.id), ['z', 'a', 'b', 'x']);
      expect(result.history[0].totalReps, 8);
      expect(result.history[1].totalReps, 8);
      expect(() => result.history.clear(), throwsUnsupportedError);
      final repeated = TrainingBackup.merge(result.history, imported);
      expect(repeated.added, 0);
      expect(repeated.skipped, 4);
      expect(repeated.conflicts, 2);
      expect(
        repeated.history.map((e) => e.toJson()),
        result.history.map((e) => e.toJson()),
      );
    },
  );

  test('merge does not discard local duplicate IDs or mutate the caller', () {
    final localSets = [7, 8];
    final local = [record('x', sets: localSets), record('x', reps: 4)];
    final result = TrainingBackup.merge(local, [record('y')]);
    expect(result.history.map((item) => item.id), ['x', 'x', 'y']);
    expect(local, hasLength(2));
    localSets.add(3);
    expect(result.history.first.setsCompleted, [7, 8]);
  });

  test(
      'restoring empty JSON preserves occurrence count and matches all rows on retry',
      () {
    final first = record('legacy', reps: 8);
    final second = record('legacy', reps: 12, sets: [6, 6]);
    final incoming =
        TrainingBackup.decode(TrainingBackup.encode([first, second, first]));
    final restore =
        TrainingBackup.merge([], incoming, restoreEmptyHistory: true);
    expect(restore.added, 3);
    expect(restore.history.map((r) => r.totalReps), [8, 12, 8]);
    final retry = TrainingBackup.merge(restore.history, incoming,
        restoreEmptyHistory: true);
    expect(retry.added, 0);
    expect(retry.skipped, 3);
    expect(retry.conflicts, 0);
    expect(retry.history.map((r) => r.totalReps), [8, 12, 8]);
  });

  test('a nonempty destination keeps its rows on an unmatched legacy conflict',
      () {
    final matchingSecond = record('legacy', reps: 12, sets: [6, 6]);
    final result = TrainingBackup.merge([
      record('legacy'),
      matchingSecond,
    ], [
      matchingSecond,
      record('legacy', reps: 14, sets: [7, 7]),
    ], restoreEmptyHistory: true);
    expect(result.added, 0);
    expect(result.skipped, 1);
    expect(result.conflicts, 1);
    expect(result.history.map((r) => r.totalReps), [8, 12]);
  });

  test('ten thousand ordinary sessions fit and round trip', () {
    final rows = List.generate(10000, (i) => record('wk_1234567890123-$i'));
    final encoded = TrainingBackup.encode(rows);
    expect(utf8.encode(encoded).length, lessThan(TrainingBackup.maxBytes));
    expect(TrainingBackup.decode(encoded), hasLength(10000));
  });
}
