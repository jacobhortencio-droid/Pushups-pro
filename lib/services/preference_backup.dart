import 'dart:convert';

import '../models/routine_limits.dart';
import '../models/workout_models.dart';
import 'training_backup.dart';

/// A plain-text portable preferences document. Never contains workout state,
/// plan enrollment, XP, platform permissions, draft data or device identity.
class PreferenceBackup {
  static const format = 'flexoes-pro-preferences';
  static const version = 2;
  static const maxRoutines = 2000;

  PreferenceBackup._(this._settings, List<PushUpRoutine> routines)
      : routines = List.unmodifiable(routines);

  final Map<String, dynamic> _settings;
  final List<PushUpRoutine> routines;
  AppSettings get settings => AppSettings.fromJson(_settings);

  static PreferenceBackup capture(
    AppSettings settings,
    Iterable<PushUpRoutine> routines,
  ) {
    final settingsMap = settings.toJson();
    // Portable v2 does not include the device-local opt-in to speech.
    if (settings.soundMode == SoundMode.voice ||
        settings.soundMode == SoundMode.offlineVoice) {
      settingsMap['soundMode'] = 'beep';
    }
    return fromJson({
      'format': format,
      'version': version,
      'settings': settingsMap,
      'routines': [
        for (final routine in routines)
          if (routine.isCustom) routine.toJson(),
      ],
    });
  }

  String encode() {
    final value = jsonEncode({
      'format': format,
      'version': version,
      'settings': _settings,
      'routines': routines.map((routine) => routine.toJson()).toList(),
    });
    checkSize(value);
    return value;
  }

  static void checkSize(String content) {
    if (content.length > TrainingBackup.maxBytes ||
        utf8.encode(content).length > TrainingBackup.maxBytes) {
      throw const FormatException('A cópia excede o limite de 4 MiB.');
    }
  }

  static Object? parseJson(String raw) {
    checkSize(raw);
    try {
      return jsonDecode(raw);
    } on FormatException {
      // The Dart parser may expose the original private document in errors.
      throw const FormatException('A cópia não contém JSON válido.');
    }
  }

  static PreferenceBackup decode(String raw) => fromJson(parseJson(raw));

  static PreferenceBackup fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['format'] != format ||
        value['version'] != version ||
        value['version'] is! int ||
        !_keys(value, const ['format', 'version', 'settings', 'routines'])) {
      _invalid();
    }
    final settings = value['settings'];
    final rows = value['routines'];
    if (settings is! Map<String, dynamic> ||
        !_keys(settings, const [
          'bodyPart',
          'countingMode',
          'restSeconds',
          'cooldownMs',
          'soundMode',
          'vibrate',
          'keepScreenOn',
          'doubleSessionNatal',
        ]) ||
        !BodyPartTarget.values.any(
          (part) => part.name == settings['bodyPart'],
        ) ||
        !CountingMode.values.any(
          (mode) => mode.name == settings['countingMode'],
        ) ||
        !SoundMode.values.any(
          (mode) =>
              mode != SoundMode.voice &&
              mode != SoundMode.offlineVoice &&
              mode.name == settings['soundMode'],
        ) ||
        !_between(settings['restSeconds'], 15, 180) ||
        !_between(settings['cooldownMs'], 300, 1500) ||
        settings['vibrate'] is! bool ||
        settings['keepScreenOn'] is! bool ||
        settings['doubleSessionNatal'] is! bool ||
        rows is! List ||
        rows.length > maxRoutines) {
      _invalid();
    }

    final routines = <PushUpRoutine>[];
    final ids = <String>{};
    for (final row in rows) {
      if (row is! Map<String, dynamic> ||
          !_keys(
            row,
            const [
              'id',
              'name',
              'sets',
              'restSeconds',
              'description',
              'isCustom',
            ],
            optional: const ['archived', 'setRestSeconds'],
          )) {
        _invalid();
      }
      final id = row['id'];
      final name = row['name'];
      final description = row['description'];
      final sets = row['sets'];
      final archived = row['archived'];
      if (id is! String ||
          id.length > 135 ||
          !_customId.hasMatch(id) ||
          !ids.add(id) ||
          name is! String ||
          name.trim().isEmpty ||
          name.length > RoutineLimits.maxNameLength ||
          description is! String ||
          description.length > RoutineLimits.maxDescriptionLength ||
          row['isCustom'] != true ||
          (row.containsKey('archived') && archived is! bool) ||
          !_between(row['restSeconds'], 0, RoutineLimits.maxRestSeconds) ||
          sets is! List ||
          sets.isEmpty ||
          sets.length > RoutineLimits.maxSets ||
          sets.any((set) => !_between(set, 1, RoutineLimits.maxRepsPerSet))) {
        _invalid();
      }
      routines.add(PushUpRoutine.fromJson(row).frozen());
    }
    return PreferenceBackup._(Map.unmodifiable(settings), routines);
  }

  static bool _keys(
    Map<String, dynamic> json,
    List<String> required, {
    List<String> optional = const [],
  }) =>
      required.every(json.containsKey) &&
      json.keys.every(
        (key) => required.contains(key) || optional.contains(key),
      );

  static bool _between(Object? value, int min, int max) =>
      value is int && value >= min && value <= max;

  static final _customId = RegExp(r'^custom_[0-9a-zA-Z_-]+$');

  static Never _invalid() => throw const FormatException(
        'A cópia de definições ou rotinas é inválida.',
      );
}

class PreferenceBackupPreview {
  PreferenceBackupPreview._(
    this.settingsChanges,
    this.additions,
    this.skipped,
    this.conflicts,
    this.resultingRoutines,
  );

  final List<({String label, String local, String imported})> settingsChanges;
  final List<PushUpRoutine> additions;
  final int skipped;
  final List<({PushUpRoutine local, PushUpRoutine imported})> conflicts;
  final List<PushUpRoutine> resultingRoutines;

  factory PreferenceBackupPreview.inspect(
    AppSettings localSettings,
    List<PushUpRoutine> localRoutines,
    PreferenceBackup incoming,
  ) {
    final local = <String, PushUpRoutine>{};
    for (final routine in localRoutines) {
      local.putIfAbsent(routine.id, () => routine);
    }
    final additions = <PushUpRoutine>[];
    final conflicts = <({PushUpRoutine local, PushUpRoutine imported})>[];
    var skipped = 0;
    for (final routine in incoming.routines) {
      final existing = local[routine.id];
      if (existing == null) {
        additions.add(routine);
      } else if (jsonEncode(existing.toJson()) ==
          jsonEncode(routine.toJson())) {
        skipped++;
      } else {
        conflicts.add((local: existing, imported: routine));
      }
    }

    final imported = incoming.settings;
    final changes = <({String label, String local, String imported})>[];
    void compare(String label, String current, String newValue) {
      if (current != newValue) {
        changes.add((label: label, local: current, imported: newValue));
      }
    }

    String flag(bool value) => value ? 'Sim' : 'Não';
    compare(
      'Modo preferido',
      localSettings.countingMode.label,
      imported.countingMode.label,
    );
    compare(
      'Parte do corpo',
      localSettings.bodyPart.shortLabel,
      imported.bodyPart.shortLabel,
    );
    compare(
      'Pausa do treino livre',
      '${localSettings.restSeconds} s',
      '${imported.restSeconds} s',
    );
    compare(
      'Proteção anti-duplo-toque',
      '${localSettings.cooldownMs} ms',
      '${imported.cooldownMs} ms',
    );
    compare('Som', localSettings.soundMode.label, imported.soundMode.label);
    compare('Vibração', flag(localSettings.vibrate), flag(imported.vibrate));
    compare(
      'Manter ecrã ligado',
      flag(localSettings.keepScreenOn),
      flag(imported.keepScreenOn),
    );
    compare(
      'Natal com duas sessões',
      flag(localSettings.doubleSessionNatal),
      flag(imported.doubleSessionNatal),
    );

    return PreferenceBackupPreview._(
      List.unmodifiable(changes),
      List.unmodifiable(additions),
      skipped,
      List.unmodifiable(conflicts),
      List.unmodifiable([...localRoutines, ...additions]),
    );
  }
}
