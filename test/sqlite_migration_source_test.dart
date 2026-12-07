import 'dart:convert';
import 'dart:io';

import 'package:flexoes_pro/models/foundation_plan.dart';
import 'package:flexoes_pro/models/workout_draft.dart';
import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/services/history_index.dart';
import 'package:flexoes_pro/services/sqlite_migration_source.dart';
import 'package:flexoes_pro/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _session = 'wk_0123456789abcdef0123456789abcdef';
const _legacyId = 'wk_1796400000000';
const _secret = 'ALICE PRIVATE CONTENT';

Map<String, dynamic> _row({
  String id = _legacyId,
  String name = 'Treino',
  int total = 5,
  List<int> sets = const [2, 3],
}) =>
    WorkoutRecord(
      id: id,
      dateISO: '2026-12-05',
      routineName: name,
      setsCompleted: sets,
      totalReps: total,
      durationSec: 12,
      bodyPart: 'manual',
    ).toJson();

String _v2({
  List<Map<String, dynamic>> history = const [],
  int generation = 0,
  bool recovery = false,
  Object? xp = 340,
  FoundationEnrollment? foundation,
}) =>
    jsonEncode({
      'version': 2,
      'history': history,
      'natalDone': {'5_manha': true},
      'gamification': {'xp': xp, 'streak': 2, 'lastActivityDate': '2026-12-05'},
      'draftGeneration': generation,
      'legacyRecoveryNeeded': recovery,
      if (foundation != null) 'foundation': foundation.toJson(),
    });

String _draft(
    {int generation = 0, bool finishing = false, bool legacy = false}) {
  final draft = WorkoutDraft(
    sessionId: _session,
    routine: const PushUpRoutine(
      id: 'free',
      name: 'Treino livre',
      sets: [],
      restSeconds: 0,
      description: '',
    ),
    completedSets: const [2],
    currentReps: 3,
    elapsedSeconds: 15,
    savedAt: DateTime.utc(2026, 12, 5),
    restMs: 0,
    finishing: finishing,
    generation: generation,
  );
  if (!legacy) return draft.encode();
  final old = jsonDecode(draft.encode()) as Map<String, dynamic>;
  old['version'] = 1;
  old.remove('generation');
  old.remove('legacyDay');
  return jsonEncode(old);
}

Matcher _blocked(MigrationSourceFailure reason, [String? sourceKey]) => throwsA(
      isA<MigrationSourceException>()
          .having((e) => e.reason, 'reason', reason)
          .having((e) => e.sourceKey, 'sourceKey', sourceKey)
          .having(
              (e) => e.toString(), 'safe message', isNot(contains(_secret))),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const training = SqliteMigrationSource.training;
  const history = SqliteMigrationSource.history;
  const natal = SqliteMigrationSource.natal;
  const gamification = SqliteMigrationSource.gamification;
  const draft = SqliteMigrationSource.draft;

  test('respeita os dois treinos legados com o mesmo ID sem reatribuir XP', () {
    final source = {
      history: jsonEncode([
        _row(name: 'Primeiro'),
        _row(name: 'Segundo', total: 10, sets: [5, 5, 5]),
      ]),
      natal: '{"5_manha":true}',
      gamification: '{"xp":340,"streak":2,"completedPlanIds":["foundation"]}',
    };
    final staged = SqliteMigrationSource.validate(source);
    final retry = SqliteMigrationSource.validate(source);
    expect(staged.sourceVersion, 1);
    expect(staged.rows.map((entry) => entry.sourceIndex), [0, 1]);
    expect(staged.rows.map((entry) => entry.record.id), [_legacyId, _legacyId]);
    expect(staged.rows.map((entry) => entry.record.routineName),
        ['Primeiro', 'Segundo']);
    expect(staged.rows[1].record.setsCompleted, [5, 5, 5]);
    expect(staged.rows[1].record.totalReps, 10);
    expect(retry.fingerprint, staged.fingerprint);
    expect(retry.rows, hasLength(2));
    expect(staged.natalDone, {'5_manha': true});
    expect(staged.gamification.xp, 340);
    final callerCopy = staged.gamification..completeChallenge('outro');
    expect(callerCopy.xp, 440);
    expect(staged.gamification.xp, 340);
  });

  test('mantém bytes e fingerprint compatíveis com o protótipo SQLite', () {
    final source = {natal: '{"manhã":false}', history: '[ ]\n'};
    final staged = SqliteMigrationSource.validate(source);
    expect(staged.original.map((k, v) => MapEntry(k, utf8.decode(v))), source);
    expect(staged.fingerprint,
        '6ebc1ca4f91ad7f57ca29fca556ef896fbda93509ed4af681eebdd041eff74d2');
    expect(() => staged.original[history]![0] = 0, throwsUnsupportedError);
    expect(() => staged.original.clear(), throwsUnsupportedError);
  });

  test('limite é partilhado pelas chaves e mede bytes UTF-8, não caracteres',
      () {
    final source = {history: '[ ]', natal: '{"manhã ① 💪":true}'};
    final bytes =
        source.values.fold<int>(0, (n, value) => n + utf8.encode(value).length);
    expect(source.values.fold<int>(0, (n, value) => n + value.length),
        lessThan(bytes - 1));
    final bounded = SqliteMigrationSource.validate(source, byteLimit: bytes);
    expect(bounded.fingerprint,
        SqliteMigrationSource.validate(source).fingerprint);
    expect(bounded.original[natal], utf8.encode(source[natal]!));
    expect(() => SqliteMigrationSource.validate(source, byteLimit: bytes - 1),
        _blocked(MigrationSourceFailure.sourceTooLarge));
    expect(
        () => SqliteMigrationSource.validate(source,
            byteLimit: SqliteMigrationSource.maxOriginalBytes + 1),
        throwsRangeError);
  });

  test('preflight rejeita UTF-16 sem par mas mantém o carácter de substituição',
      () {
    for (final units in [
      [0xd800],
      [0xdc00],
      [0xd800, 0x0061],
    ]) {
      final text = String.fromCharCodes(units);
      expect(() => SqliteMigrationSource.validate({natal: '{"$text":true}'}),
          _blocked(MigrationSourceFailure.invalidValue, natal));
    }
    final valid = SqliteMigrationSource.validate({natal: '{"�":true}'});
    expect(valid.natalDone['�'], isTrue);
  });

  test('v2 é a fonte ativa; legado saudável, Plano e Natal são retidos', () {
    final plan = FoundationEnrollment.create(DateTime(2026, 12, 5), true);
    final source = {
      history: jsonEncode([_row(name: 'Não importar a cópia antiga')]),
      training:
          _v2(history: [_row(name: 'Ativo')], generation: 3, foundation: plan),
    };
    final staged = SqliteMigrationSource.validate(source);
    expect(staged.sourceVersion, 2);
    expect(staged.rows.single.record.routineName, 'Ativo');
    expect(staged.draftGeneration, 3);
    expect(staged.foundation?.toJson(), plan.toJson());
    expect(staged.natalDone['5_manha'], isTrue);
    expect(staged.gamification.xp, 340);
    expect(utf8.decode(staged.original[history]!), source[history]);
    expect(utf8.decode(staged.original[training]!), source[training]);
  });

  test('captura Natal mantém marca manual, desmarcação explícita e parcial',
      () async {
    final raw = File('test/fixtures/natal_transfer_training_v2.json')
        .readAsStringSync();
    final retired = File('test/fixtures/natal_migration_retired_draft_v2.json')
        .readAsStringSync();
    SharedPreferences.setMockInitialValues({training: raw, draft: retired});
    final initial = await SqliteMigrationSource.capture();
    final reopened = SqliteMigrationSource.validate({
      training: utf8.decode(initial.original[training]!),
      draft: utf8.decode(initial.original[draft]!),
    });
    expect(reopened.fingerprint, initial.fingerprint);
    expect(utf8.decode(reopened.original[training]!), raw);
    expect(reopened.natalDone,
        {'5_manha': true, '5_tarde': true, '6_manha': false});
    final rows = {
      for (final row in reopened.rows)
        row.record.attribution?.natalKey: row.record
    };
    expect(rows.keys, unorderedEquals(['5_manha', '6_manha', '6_tarde']));
    expect(rows['6_tarde']?.setsCompleted, [2]);
    expect(rows['6_tarde']?.attribution?.targetSets, [4, 4]);
    expect(reopened.natalDone.containsKey('6_tarde'), isFalse);
    expect(reopened.draftDisposition, MigrationDraftDisposition.retired);
    expect(reopened.eligibleDraft, isNull);
    expect(utf8.decode(reopened.original[draft]!), retired);
    expect(
      HistoryIndex(reopened.rows.map((row) => row.record))
          .page(0)
          .map((record) => record.id),
      [
        'natal-fixture-6_manha',
        'natal-fixture-6_tarde',
        'natal-fixture-5_manha'
      ],
    );
  });

  test('estado incompleto ou ilegível nunca cai para v1 nem expõe conteúdo',
      () {
    expect(
      () => SqliteMigrationSource.validate(
          {training: '{"version":9}', history: '[]'}),
      _blocked(MigrationSourceFailure.invalidValue, training),
    );
    expect(
      () => SqliteMigrationSource.validate({training: _v2(recovery: true)}),
      _blocked(MigrationSourceFailure.recoveryRequired, training),
    );
    expect(
      () => SqliteMigrationSource.validate({history: '[{"name":"$_secret"},'}),
      _blocked(MigrationSourceFailure.invalidValue, history),
    );
    expect(
      () =>
          SqliteMigrationSource.validate({training: _v2(), history: '[false]'}),
      _blocked(MigrationSourceFailure.invalidValue, history),
    );
    expect(
      () => SqliteMigrationSource.validate({training: _v2(xp: 40.5)}),
      _blocked(MigrationSourceFailure.invalidValue, training),
    );
    expect(
      () => SqliteMigrationSource.validate({draft: 1}),
      _blocked(MigrationSourceFailure.invalidValue, draft),
    );
    expect(
      () =>
          SqliteMigrationSource.validate({'flexoes_pro_settings_v1': _secret}),
      _blocked(MigrationSourceFailure.unexpectedKey),
    );
  });

  test('classifica rascunhos v1 e v2 elegíveis sem criar treino ou XP', () {
    final inProgress = SqliteMigrationSource.validate({
      gamification: '{"xp":340}',
      draft: _draft(legacy: true),
    });
    expect(inProgress.draftDisposition, MigrationDraftDisposition.resumable);
    expect(inProgress.eligibleDraft?.sessionId, _session);
    expect(inProgress.rows, isEmpty);
    expect(inProgress.gamification.xp, 340);

    final closing = SqliteMigrationSource.validate({
      training: _v2(generation: 3),
      draft: _draft(finishing: true, generation: 3),
    });
    expect(closing.draftDisposition, MigrationDraftDisposition.pendingCommit);
    expect(closing.eligibleDraft?.sessionId, _session);
    expect(closing.rows, isEmpty);
    expect(closing.gamification.xp, 340);
  });

  test(
      'rascunho aposentado não ressuscita treino apagado; duplicado não recredita',
      () {
    final checkpoint = _draft(finishing: true, generation: 2);
    final retired = SqliteMigrationSource.validate({
      training: _v2(generation: 3),
      draft: checkpoint,
    });
    expect(retired.draftDisposition, MigrationDraftDisposition.retired);
    expect(retired.eligibleDraft, isNull);
    expect(retired.rows, isEmpty);
    expect(retired.gamification.xp, 340);
    expect(utf8.decode(retired.original[draft]!), checkpoint);
    final source = {
      training: _v2(history: [_row(id: _session)], generation: 2),
      draft: checkpoint,
    };
    final committed = SqliteMigrationSource.validate(source);
    final restart = SqliteMigrationSource.validate(source);
    for (final state in [committed, restart]) {
      expect(state.rows.single.record.id, _session);
      expect(
          state.draftDisposition, MigrationDraftDisposition.alreadyCommitted);
      expect(state.eligibleDraft, isNull);
      expect(state.gamification.xp, 340);
      expect(utf8.decode(state.original[draft]!), checkpoint);
    }
  });

  test('geração futura ou rascunho inválido impede estágio automático', () {
    expect(
      () => SqliteMigrationSource.validate({
        training: _v2(generation: 1),
        draft: _draft(generation: 2),
      }),
      _blocked(MigrationSourceFailure.futureDraftGeneration, draft),
    );
    expect(
      () => SqliteMigrationSource.validate(
          {training: _v2(generation: 10), draft: '{"bad":"$_secret"}'}),
      _blocked(MigrationSourceFailure.invalidValue, draft),
    );
  });

  test(
      'captura real é só leitura; releitura rejeita mudanças preservando a origem',
      () async {
    const privatePrefs = 'flexoes_pro_preferences_bundle_v2';
    final source = {
      training: _v2(history: [_row(), _row(name: 'Segundo')]),
      draft: _draft(),
      privatePrefs: _secret,
    };
    SharedPreferences.setMockInitialValues(source);
    final initial = await SqliteMigrationSource.capture();
    expect(initial.original.keys, unorderedEquals([training, draft]));
    expect(initial.rows, hasLength(2));
    await SqliteMigrationSource.verifyStillCurrent(initial);
    final store = await SharedPreferences.getInstance();
    expect(store.getKeys(), unorderedEquals(source.keys));
    for (final key in source.keys) {
      expect(store.get(key), source[key]);
    }

    final written = (await StorageService().loadTrainingState()).copy();
    written.gamification.completeChallenge('nova conquista');
    await StorageService().saveTrainingState(written);
    await expectLater(SqliteMigrationSource.verifyStillCurrent(initial),
        _blocked(MigrationSourceFailure.sourceChanged));
    expect((await StorageService().loadTrainingState()).gamification.xp, 440);
    expect(utf8.decode(initial.original[training]!), source[training]);
    expect(store.getString(privatePrefs), _secret);
  });
}
