import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/services/sqlite_migration_shadow.dart';
import 'package:flexoes_pro/services/sqlite_migration_source.dart';
import 'package:flexoes_pro/services/storage_service.dart';
import 'package:flexoes_pro/services/workout_draft_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// Delay the real plugin's storage boundary without adding a runtime dependency.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

const history = SqliteMigrationSource.history;
const natal = SqliteMigrationSource.natal;

Map<String, Object?> _receipt(MethodCall call, String status) {
  final request = call.arguments as Map;
  return {
    'status': status,
    'sourceVersion': request['sourceVersion'],
    'fingerprint': request['fingerprint'],
    'valueCount': (request['original'] as Map).length,
  };
}

const _training = SqliteMigrationSource.training;
const _draft = SqliteMigrationSource.draft;

class _DelayedPreferences extends InMemorySharedPreferencesStore {
  _DelayedPreferences() : super.withData({'flutter.$history': '[]'});

  final writeStarted = Completer<void>();
  final allowWrite = Completer<void>();
  bool rejectWrite = false;
  bool delayNext = true;
  final mutations = <String>[];

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key == 'flutter.$_training' && delayNext) {
      delayNext = false;
      writeStarted.complete();
      await allowWrite.future;
      if (rejectWrite) return false;
    }
    mutations.add(key);
    return super.setValue(valueType, key, value);
  }

  @override
  Future<bool> remove(String key) {
    mutations.add(key);
    return super.remove(key);
  }
}

TrainingState _state() => TrainingState(
      history: [],
      natalDone: {},
      gamification: GamificationState(xp: 70),
      draftGeneration: 4,
    );

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  const channel = SqliteMigrationShadow.channel;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('sem origem, dados inválidos ou plataforma errada não abre base',
      () async {
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (_) async {
      calls++;
      return null;
    });
    expect(await SqliteMigrationShadow.stageCurrent(),
        ShadowStageOutcome.noSource);
    SharedPreferences.setMockInitialValues({history: '[null]'});
    await expectLater(
      SqliteMigrationShadow.stageCurrent(),
      throwsA(isA<MigrationSourceException>()),
    );
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await expectLater(SqliteMigrationShadow.stageCurrent(), throwsStateError);
    expect(calls, 0);
  });

  test('transporte guarda bytes exatos, permite repetição e não altera origem',
      () async {
    final source = {history: '[ ]\n', natal: '{"manhã":false}'};
    SharedPreferences.setMockInitialValues({
      ...source,
      'flexoes_pro_preferences_bundle_v2': 'privado',
    });
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'stage');
      final request = call.arguments as Map;
      final original = (request['original'] as Map).cast<String, Uint8List>();
      expect(request['sourceVersion'], 1);
      expect(
        request['fingerprint'],
        '6ebc1ca4f91ad7f57ca29fca556ef896fbda93509ed4af681eebdd041eff74d2',
      );
      expect(original.map((key, bytes) => MapEntry(key, utf8.decode(bytes))),
          source);
      return _receipt(call, ++calls == 1 ? 'created' : 'reused');
    });
    expect(
        await SqliteMigrationShadow.stageCurrent(), ShadowStageOutcome.created);
    expect(
        await SqliteMigrationShadow.stageCurrent(), ShadowStageOutcome.reused);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(history), source[history]);
    expect(prefs.getString(natal), source[natal]);
    expect(prefs.getString('flexoes_pro_preferences_bundle_v2'), 'privado');
  });

  test('caminho nativo recebe os resumos; a sombra conserva Natal e rascunho',
      () async {
    final training = File('test/fixtures/natal_transfer_training_v2.json')
        .readAsStringSync();
    final retired = File('test/fixtures/natal_migration_retired_draft_v2.json')
        .readAsStringSync();
    SharedPreferences.setMockInitialValues(
        {_training: training, _draft: retired});
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'verifyHistory');
      final request = call.arguments as Map;
      final snapshot = request['snapshot'] as Map;
      final original = (snapshot['original'] as Map).cast<String, Uint8List>();
      expect(
        original.map((k, v) => MapEntry(k, utf8.decode(v))),
        {_training: training, _draft: retired},
      );
      expect(request['rows'], [
        [1, '2026-12-06', 'natal-fixture-6_manha', 8],
        [2, '2026-12-06', 'natal-fixture-6_tarde', 2],
        [0, '2026-12-05', 'natal-fixture-5_manha', 8],
      ]);
      return {
        ..._receipt(MethodCall('stage', snapshot), 'reused'),
        'rowCount': 3,
        'pageCount': 1,
      };
    });
    expect(await SqliteMigrationShadow.verifyCurrentHistory(),
        (rowCount: 3, pageCount: 1));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(_training), training);
    expect(prefs.getString(_draft), retired);
  });

  test('verificação de páginas rejeita recibo divergente ou fonte alterada',
      () async {
    SharedPreferences.setMockInitialValues({history: '[]'});
    var stale = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final request = call.arguments as Map;
      if (stale) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(history, '[ ]');
      }
      return {
        ..._receipt(MethodCall('stage', request['snapshot']), 'reused'),
        'rowCount': 0,
        'pageCount': stale ? 0 : 1,
      };
    });
    await expectLater(
        SqliteMigrationShadow.verifyCurrentHistory(), throwsFormatException);
    stale = true;
    await expectLater(
      SqliteMigrationShadow.verifyCurrentHistory(),
      throwsA(isA<MigrationSourceException>().having(
          (e) => e.reason, 'reason', MigrationSourceFailure.sourceChanged)),
    );
  });

  test('mudança durante escrita invalida recibo e não desfaz trabalho novo',
      () async {
    SharedPreferences.setMockInitialValues({history: '[]'});
    messenger.setMockMethodCallHandler(channel, (call) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(history, '[ ]');
      return _receipt(call, 'created');
    });
    await expectLater(
      SqliteMigrationShadow.stageCurrent(),
      throwsA(isA<MigrationSourceException>().having(
        (e) => e.reason,
        'reason',
        MigrationSourceFailure.sourceChanged,
      )),
    );
    expect((await SharedPreferences.getInstance()).getString(history), '[ ]');
  });

  test('snapshot espera treino pendente e a limpeza legada anterior', () async {
    final platform = _DelayedPreferences();
    SharedPreferencesStorePlatform.instance = platform;
    final storage = StorageService();
    final write = storage.saveTrainingState(_state());
    await platform.writeStarted.future;
    var handedOff = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      handedOff = true;
      final original = ((call.arguments as Map)['original'] as Map)
          .cast<String, Uint8List>();
      expect(original.keys, [_training]);
      expect(
          jsonDecode(utf8.decode(original[_training]!))['gamification']['xp'],
          70);
      return _receipt(call, 'created');
    });
    final clear = storage.clearLegacyTrainingState();
    final result = SqliteMigrationShadow.stageCurrent();
    try {
      await Future<void>.delayed(Duration.zero);
      expect(handedOff, isFalse);
    } finally {
      platform.allowWrite.complete();
    }
    await write;
    await clear;
    expect(await result, ShadowStageOutcome.created);
    expect(platform.mutations, ['flutter.$_training', 'flutter.$history']);
  });

  test('recibo aguarda escrita em voo; treino e rascunho não são revertidos',
      () async {
    final platform = _DelayedPreferences();
    SharedPreferencesStorePlatform.instance = platform;
    final storage = StorageService();
    final nativeEntered = Completer<MethodCall>();
    final nativeResponse = Completer<Map<String, Object?>>();
    messenger.setMockMethodCallHandler(channel, (call) {
      nativeEntered.complete(call);
      return nativeResponse.future;
    });
    final result = SqliteMigrationShadow.stageCurrent();
    final call = await nativeEntered.future;
    final write = storage.saveTrainingState(_state());
    await platform.writeStarted.future; // Native staging did not lock workouts.
    final clear = SharedPreferencesWorkoutDraftStore().clear();
    var settled = false;
    final expectation = expectLater(
      result.whenComplete(() => settled = true),
      throwsA(isA<MigrationSourceException>().having(
        (e) => e.reason,
        'reason',
        MigrationSourceFailure.sourceChanged,
      )),
    );
    nativeResponse.complete(_receipt(call, 'created'));
    try {
      await Future<void>.delayed(Duration.zero);
      expect(settled, isFalse);
      expect(platform.mutations, isEmpty);
    } finally {
      platform.allowWrite.complete();
    }
    await write;
    await clear;
    await expectation;
    expect(platform.mutations, ['flutter.$_training', 'flutter.$_draft']);
    expect((await storage.loadTrainingState()).gamification.xp, 70);
  });

  test('escrita rejeitada não entra no snapshot nem bloqueia a fila', () async {
    final platform = _DelayedPreferences()..rejectWrite = true;
    SharedPreferencesStorePlatform.instance = platform;
    final storage = StorageService();
    final failedWrite = expectLater(
      storage.saveTrainingState(_state()),
      throwsStateError,
    );
    await platform.writeStarted.future;
    final snapshot = SqliteMigrationSource.capture();
    platform.allowWrite.complete();
    await failedWrite;
    expect((await snapshot).original.keys, [history]);
    await storage.saveTrainingState(_state());
    expect((await SqliteMigrationSource.capture()).original.keys,
        [history, _training]);
  });

  test('origem acima do teto real não abre o canal nem muda as preferências',
      () async {
    final oversized = ' ' * (SqliteMigrationSource.maxOriginalBytes + 1);
    SharedPreferences.setMockInitialValues({history: oversized});
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (_) async {
      calls++;
      return null;
    });
    await expectLater(
      SqliteMigrationShadow.stageCurrent(),
      throwsA(isA<MigrationSourceException>().having(
          (e) => e.reason, 'reason', MigrationSourceFailure.sourceTooLarge)),
    );
    expect(calls, 0);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {history});
    expect(prefs.getString(history), oversized);
  });

  test('falta de espaço conserva histórico, rascunho pendente e XP', () async {
    final training = File('test/fixtures/natal_transfer_training_v2.json')
        .readAsStringSync();
    final originalDraft =
        File('test/fixtures/natal_migration_retired_draft_v2.json')
            .readAsStringSync();
    final draft = jsonEncode({
      ...(jsonDecode(originalDraft) as Map<String, dynamic>),
      'generation': 2,
    });
    final original = {_training: training, _draft: draft};
    SharedPreferences.setMockInitialValues(original);
    final before = await SqliteMigrationSource.capture();
    expect(before.draftDisposition, MigrationDraftDisposition.pendingCommit);
    expect(before.eligibleDraft?.totalReps, 5);
    expect(before.gamification.xp, 30);
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final arguments = call.arguments as Map;
      expect(arguments['fingerprint'], before.fingerprint);
      expect(
          (arguments['original'] as Map)
              .cast<String, Uint8List>()
              .map((key, bytes) => MapEntry(key, utf8.decode(bytes))),
          original);
      if (++calls == 1) throw PlatformException(code: 'shadow_no_space');
      return _receipt(call, 'created');
    });
    await expectLater(
      SqliteMigrationShadow.stageCurrent(),
      throwsA(isA<PlatformException>()
          .having((e) => e.code, 'code', 'shadow_no_space')),
    );
    expect(
        await SqliteMigrationShadow.stageCurrent(), ShadowStageOutcome.created);
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    expect(prefs.getKeys(), original.keys.toSet());
    for (final entry in original.entries) {
      expect(prefs.getString(entry.key), entry.value);
    }
    final recovered = await SqliteMigrationSource.capture();
    expect(recovered.rows.map((row) => row.record.id),
        before.rows.map((row) => row.record.id));
    expect(recovered.gamification.xp, 30);
    expect(recovered.natalDone, before.natalDone);
    expect(recovered.eligibleDraft?.encode(), before.eligibleDraft?.encode());
  });

  test('conflito, recibo incorreto e concorrência terminam sem falso sucesso',
      () async {
    SharedPreferences.setMockInitialValues({history: '[]'});
    messenger.setMockMethodCallHandler(channel, (_) async {
      throw PlatformException(code: 'shadow_conflict');
    });
    await expectLater(
      SqliteMigrationShadow.stageCurrent(),
      throwsA(isA<PlatformException>()
          .having((e) => e.code, 'code', 'shadow_conflict')),
    );

    messenger.setMockMethodCallHandler(channel, (call) async {
      return {..._receipt(call, 'created'), 'valueCount': 2};
    });
    await expectLater(
        SqliteMigrationShadow.stageCurrent(), throwsFormatException);

    final gate = Completer<void>();
    final entered = Completer<void>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      entered.complete();
      await gate.future;
      return _receipt(call, 'reused');
    });
    final running = SqliteMigrationShadow.stageCurrent();
    await entered.future;
    try {
      await expectLater(SqliteMigrationShadow.stageCurrent(), throwsStateError);
    } finally {
      gate.complete();
    }
    expect(await running, ShadowStageOutcome.reused);
  });
}
