import 'dart:convert';

import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/services/preference_backup.dart';
import 'package:flexoes_pro/services/storage_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const custom = PushUpRoutine(
  id: 'custom_17123456789',
  name: 'Flexões à noite',
  sets: [5, 12, 20],
  restSeconds: 80,
  description: 'Três séries: progressão lenta',
  isCustom: true,
  archived: true,
  setRestSeconds: [null, 90],
);

const conflict = PushUpRoutine(
  id: 'custom_17123456789',
  name: 'Versão neste aparelho',
  sets: [5, 15],
  restSeconds: 0,
  description: '',
  isCustom: true,
);

const newRoutine = PushUpRoutine(
  id: 'custom_84aaae',
  name: 'Treino matinal',
  sets: [10],
  restSeconds: 0,
  description: '',
  isCustom: true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('v2 é portátil e não contém catálogo padrão nem dados da sessão', () {
    final settings =
        AppSettings(countingMode: CountingMode.camera, vibrate: false);
    final backup =
        PreferenceBackup.capture(settings, [...kDefaultRoutines, custom]);
    final raw = backup.encode();
    final document = jsonDecode(raw) as Map<String, dynamic>;
    expect(document.keys,
        unorderedEquals(['format', 'version', 'settings', 'routines']));
    expect(document['version'], 2);
    expect(document['format'], PreferenceBackup.format);
    final recovered = PreferenceBackup.decode(raw);
    expect(recovered.settings.toJson(), settings.toJson());
    expect(recovered.routines.single.toJson(), custom.toJson());
    expect(() => recovered.routines.clear(), throwsUnsupportedError);
    expect(() => recovered.routines.single.setRestSeconds!.clear(),
        throwsUnsupportedError);
    settings.countingMode = CountingMode.manual;
    expect(backup.settings.countingMode, CountingMode.camera);
  });

  test('a descodificação real atravessa um isolate sem perder o conteúdo',
      () async {
    final backup =
        PreferenceBackup.capture(AppSettings(vibrate: false), [custom]);
    final recovered = await compute(PreferenceBackup.decode, backup.encode());
    expect(recovered.routines.single.setRestSeconds, [null, 90]);
    expect(recovered.settings.vibrate, isFalse);
  });

  test(
      'rejeita campos extras, versões, IDs duplicados/reservados e pausas inválidas',
      () {
    final doc =
        jsonDecode(PreferenceBackup.capture(AppSettings(), [custom]).encode())
            as Map<String, dynamic>;
    final row = custom.toJson();
    final settings = AppSettings().toJson();
    for (final invalid in [
      {...doc, 'version': 2.0},
      {...doc, 'version': 3},
      {...doc, 'xp': 10},
      {
        ...doc,
        'settings': {...settings, 'vibrate': 'true'}
      },
      {
        ...doc,
        'settings': {...settings, 'restSeconds': 14}
      },
      {
        ...doc,
        'settings': {...settings, 'deviceId': 'privado'}
      },
      {
        ...doc,
        'routines': [row, row]
      },
      {
        ...doc,
        'routines': [
          {...row, 'id': 'free'}
        ]
      },
      {
        ...doc,
        'routines': [
          {...row, 'id': 'custom_foo\n'}
        ]
      },
      {
        ...doc,
        'routines': [
          {
            ...row,
            'sets': [0, 3, 5]
          }
        ]
      },
      {
        ...doc,
        'routines': [
          {
            ...row,
            'setRestSeconds': [3]
          }
        ]
      },
      {
        ...doc,
        'routines': [
          {
            ...row,
            'setRestSeconds': [700, 3]
          }
        ]
      },
      {
        ...doc,
        'routines': [
          {...row, 'archived': null}
        ]
      },
      {
        ...doc,
        'routines': [
          {...row, 'natalKey': 'privado'}
        ]
      },
    ]) {
      expect(() => PreferenceBackup.decode(jsonEncode(invalid)),
          throwsFormatException);
    }
    expect(
        () => PreferenceBackup.decode('{"privado":'),
        throwsA(
          isA<FormatException>().having((e) => e.source, 'source', isNull),
        ));
    expect(
        () => PreferenceBackup.checkSize('ó' * 2200000), throwsFormatException);
  });

  test('prévia mantém todas as rotinas locais e repeti-la não duplica entradas',
      () {
    final localSettings = AppSettings();
    final file = PreferenceBackup.capture(
      AppSettings(keepScreenOn: false),
      [custom, newRoutine],
    );
    final preview =
        PreferenceBackupPreview.inspect(localSettings, [conflict], file);
    expect(preview.settingsChanges.single.label, 'Manter ecrã ligado');
    expect(preview.additions.single.id, newRoutine.id);
    expect(preview.conflicts.single.local.name, conflict.name);
    expect(preview.resultingRoutines.map((r) => r.name),
        [conflict.name, newRoutine.name]);
    final repeated = PreferenceBackupPreview.inspect(
      localSettings,
      preview.resultingRoutines,
      file,
    );
    expect(repeated.additions, isEmpty);
    expect(repeated.skipped, 1);
    expect(repeated.conflicts, hasLength(1));
  });

  test(
      'migra as duas secções numa escrita e guarda alterações concorrentes posteriores',
      () async {
    final storage = StorageService();
    await storage.saveSettings(AppSettings(restSeconds: 40));
    await storage.saveRoutines([conflict]);
    final settingsBefore = await storage.loadSettings();
    final routinesBefore = await storage.loadRoutines();

    expect(
        await storage.savePortablePreferences(
          expectedSettings: settingsBefore,
          expectedRoutines: routinesBefore,
          settings: AppSettings(restSeconds: 90),
          routines: [conflict, newRoutine],
        ),
        isTrue);

    final otherCaller = StorageService();
    await Future.wait([
      storage.saveSettings(AppSettings(restSeconds: 75)),
      otherCaller.saveRoutines([custom]),
    ]);
    expect((await otherCaller.loadSettings()).restSeconds, 75);
    expect((await storage.loadRoutines()).single.archived, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('flexoes_pro_settings_v1'), isTrue);
    expect(prefs.containsKey('flexoes_pro_routines_v1'), isTrue);
  });

  test(
      'prévia antiga não substitui uma alteração já enfileirada noutro serviço',
      () async {
    final storage = StorageService();
    final expectedSettings = await storage.loadSettings();
    final expectedRoutines = await storage.loadRoutines();
    final inProgress =
        StorageService().saveSettings(AppSettings(restSeconds: 150));
    final applied = storage.savePortablePreferences(
      expectedSettings: expectedSettings,
      expectedRoutines: expectedRoutines,
      settings: AppSettings(restSeconds: 90),
      routines: [...expectedRoutines, custom],
    );
    await inProgress;
    expect(await applied, isFalse);
    expect((await storage.loadSettings()).restSeconds, 150);
    expect((await storage.loadRoutines()).any((r) => r.isCustom), isFalse);
    expect(
        (await SharedPreferences.getInstance())
            .getString('flexoes_pro_preferences_bundle_v2'),
        isNull);
  });
}
