import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../models/routine_limits.dart';
import '../models/workout_draft.dart';
import '../models/workout_models.dart';

/// Reads the flat history CSV exported by older Flexões Pro installations.
/// A CSV has no session identifiers. A content digest and an occurrence index
/// let us retain identical sessions within a file without duplicating repeated
/// imports of the same rows.
abstract final class LegacyTrainingCsv {
  static const maxBytes = 4 * 1024 * 1024;
  static const maxRows = 10000;
  static const _maxNameLength = 4096;
  // Old versions could append the final series twice.
  static const _maxSeries = RoutineLimits.maxSets + 1;
  static const _header = [
    'Data',
    'Rotina',
    'Total Flexoes',
    'Series',
    'Duracao (s)',
    'Parte do Corpo',
  ];

  static final _isoDay = RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$');
  static final _decimal = RegExp(r'^[0-9]{1,10}$');
  static final _control = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]');
  static final _lineBreaks = RegExp(r'\r\n?');

  static List<WorkoutRecord> decode(String raw) {
    if (raw.length > maxBytes || utf8.encode(raw).length > maxBytes) {
      throw const FormatException('Ficheiro CSV demasiado grande.');
    }
    final csv = _CsvRows(raw);
    final header = csv.next();
    if (header == null ||
        header.length != _header.length ||
        List.generate(
          _header.length,
          (i) => header[i] != _header[i],
        ).any((different) => different)) {
      throw const FormatException('Cabeçalho CSV do Flexões Pro incompatível.');
    }

    final records = <WorkoutRecord>[];
    final counts = <String, int>{};
    List<String>? row;
    while ((row = csv.next()) != null) {
      if (records.length >= maxRows) {
        throw const FormatException('O CSV contém demasiados treinos.');
      }
      final r = row!;
      if (r.length != _header.length) _invalid();
      final date = _day(r[0]);
      final name = r[1].replaceAll(_lineBreaks, '\n');
      if (name.trim().isEmpty ||
          name.length > _maxNameLength ||
          _control.hasMatch(name)) {
        _invalid();
      }
      final total = _number(
        r[2],
        min: 1,
        max: RoutineLimits.maxSets * RoutineLimits.maxRepsPerSet,
      );
      final sets = _sets(r[3]);
      final duration = _number(
        r[4],
        min: 0,
        max: WorkoutDraft.maxElapsedSeconds,
      );
      final bodyPart = r[5];
      if (bodyPart != WorkoutRecord.unknownBodyPart &&
          !BodyPartTarget.values.any((target) => target.name == bodyPart)) {
        _invalid();
      }

      // Some older releases duplicated the last set in the breakdown. Do
      // not fabricate a corrected breakdown or reject those saved sessions
      // merely because the separately recorded session total differs.
      final canonical = jsonEncode([
        date,
        name,
        total,
        sets,
        duration,
        bodyPart,
      ]);
      final digest = sha256.convert(utf8.encode(canonical)).toString();
      final occurrence = counts.update(digest, (n) => n + 1, ifAbsent: () => 1);
      final id = sha256
          .convert(
            utf8.encode('flexoes-pro/csv-history/v1:$digest:$occurrence'),
          )
          .toString();
      records.add(
        WorkoutRecord(
          id: 'csv_$id',
          dateISO: date,
          routineName: name,
          setsCompleted: sets,
          totalReps: total,
          durationSec: duration,
          bodyPart: bodyPart,
        ),
      );
    }
    return List.unmodifiable(records);
  }

  static String _day(String value) {
    if (!_isoDay.hasMatch(value) ||
        value.length != 10 ||
        value.startsWith('0000')) {
      _invalid();
    }
    final day = DateTime.tryParse('${value}T00:00:00Z');
    if (day == null || day.toIso8601String().substring(0, 10) != value) {
      _invalid();
    }
    return value;
  }

  static int _number(String value, {required int min, required int max}) {
    if (_decimal.matchAsPrefix(value)?.end != value.length) _invalid();
    final parsed = int.tryParse(value);
    if (parsed == null || parsed < min || parsed > max) _invalid();
    return parsed;
  }

  static List<int> _sets(String value) {
    if (value.isEmpty) return const [];
    final parts = value.split('+');
    if (parts.length > _maxSeries) _invalid();
    return List.unmodifiable(
      parts.map(
        (part) => _number(part, min: 1, max: RoutineLimits.maxRepsPerSet),
      ),
    );
  }

  static Never _invalid() =>
      throw const FormatException('O CSV contém um treino inválido.');
}

/// A small CSV reader for the exact legacy format. Syntax is checked without
/// returning source snippets in exceptions. Quoted fields support commas,
/// CR/LF and doubled quotation marks.
final class _CsvRows {
  static const _comma = 0x2c;
  static const _quote = 0x22;
  static const _lf = 0x0a;
  static const _cr = 0x0d;
  static const _bom = 0xfeff;
  static const _maxField = LegacyTrainingCsv._maxSeries * 8 - 1;

  final String _source;
  int _cursor;

  _CsvRows(this._source)
      : _cursor = _source.isNotEmpty && _source.codeUnitAt(0) == _bom ? 1 : 0;

  List<String>? next() {
    if (_cursor >= _source.length) return null;
    final columns = <String>[];
    while (true) {
      if (columns.length == 6) _invalid();
      columns.add(_field());
      if (_cursor == _source.length) return columns;
      final separator = _source.codeUnitAt(_cursor++);
      if (separator == _comma) continue;
      if (separator == _lf) return columns;
      if (separator == _cr &&
          _cursor < _source.length &&
          _source.codeUnitAt(_cursor) == _lf) {
        _cursor++;
        return columns;
      }
      _invalid();
    }
  }

  String _field() {
    if (_cursor == _source.length) return '';
    if (_source.codeUnitAt(_cursor) != _quote) {
      final start = _cursor;
      while (_cursor < _source.length) {
        final char = _source.codeUnitAt(_cursor);
        if (char == _comma || char == _lf || char == _cr) break;
        if (char == _quote || _cursor - start >= _maxField) _invalid();
        _cursor++;
      }
      return _source.substring(start, _cursor);
    }

    final field = StringBuffer();
    var segment = ++_cursor;
    while (_cursor < _source.length) {
      final char = _source.codeUnitAt(_cursor);
      if (char != _quote) {
        if (field.length + _cursor - segment >= _maxField) _invalid();
        _cursor++;
        continue;
      }
      field.write(_source.substring(segment, _cursor++));
      if (_cursor == _source.length || _source.codeUnitAt(_cursor) != _quote) {
        return field.toString();
      }
      if (field.length >= _maxField) _invalid();
      field.writeCharCode(_quote);
      segment = ++_cursor;
    }
    _invalid();
  }

  static Never _invalid() =>
      throw const FormatException('O formato do ficheiro CSV é inválido.');
}
