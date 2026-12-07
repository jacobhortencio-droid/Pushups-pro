import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flexoes_pro/core/theme/app_theme.dart';
import 'package:flexoes_pro/main.dart';
import 'package:flexoes_pro/models/foundation_plan.dart';
import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/services/sqlite_migration_shadow.dart';
import 'package:flexoes_pro/services/sqlite_migration_source.dart';
import 'package:flexoes_pro/services/storage_service.dart';
import 'package:flexoes_pro/services/training_backup.dart';
import 'package:flexoes_pro/services/workout_draft_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FailingTrainingStore extends StorageService {
  bool failNext = true;

  @override
  Future<void> saveTrainingState(TrainingState state) async {
    if (failNext) {
      failNext = false;
      throw StateError('falha de escrita simulada');
    }
    await super.saveTrainingState(state);
  }
}

class _InterruptedTrainingSave extends StorageService {
  _InterruptedTrainingSave({required this.historyWritten});

  final bool historyWritten;
  final reached = Completer<void>();
  final release = Completer<void>();

  @override
  Future<void> saveTrainingState(TrainingState state) async {
    if (historyWritten) await super.saveTrainingState(state);
    reached.complete();
    await release.future;
    if (!historyWritten) throw StateError('gravação interrompida');
  }
}

class _FailingDraftCleanup extends SharedPreferencesWorkoutDraftStore {
  @override
  Future<void> clear() async => throw StateError('falha de limpeza simulada');

  @override
  Future<void> clearObsolete(int generation,
          {bool removeUnreadable = false}) async =>
      throw StateError('falha de limpeza simulada');
}

Future<void> _open(
  WidgetTester tester, {
  StorageService? storage,
  SharedPreferencesWorkoutDraftStore? drafts,
  DateTime Function()? clock,
}) async {
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.dark(),
    home: HomeShell(
        storage: storage, draftStore: drafts, workoutWallClock: clock),
  ));
  await tester.pumpAndSettle();
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _tapText(WidgetTester tester, String text) =>
    _tap(tester, find.text(text).last);

Future<void> _nav(WidgetTester tester, IconData icon) => _tap(
      tester,
      find.descendant(
          of: find.byType(NavigationBar), matching: find.byIcon(icon)),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  void tallScreen(WidgetTester tester) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 1280);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
  }

  for (final historyWritten in [false, true]) {
    testWidgets(
        'reconstruir durante finalização preserva sessão e XP: histórico escrito=$historyWritten',
        (tester) async {
      tallScreen(tester);
      final interrupted =
          _InterruptedTrainingSave(historyWritten: historyWritten);
      final drafts = SharedPreferencesWorkoutDraftStore();
      await _open(tester, storage: interrupted, drafts: drafts);
      await _nav(tester, Icons.touch_app);
      await _tapText(tester, '+1 flexão');
      final finalize = find.text('Finalizar');
      await tester.ensureVisible(finalize);
      await tester.tap(finalize);
      await tester.pump();
      expect(interrupted.reached.isCompleted, isTrue);
      final pending = (await drafts.load())!;
      expect(pending.finishing, isTrue);
      expect(pending.resultSets, [1]);

      // Destroy the screen before its continuation can clear the draft.
      await _close(tester);
      interrupted.release.complete();
      await tester.pump();
      expect((await drafts.load())!.sessionId, pending.sessionId);
      final before = await StorageService().loadTrainingState();
      expect(before.history.length, historyWritten ? 1 : 0);
      expect(before.gamification.xp, historyWritten ? 10 : 0);

      await _open(tester, drafts: drafts);
      await _tapText(tester, 'Verificar treino');
      expect((await drafts.load())!.sessionId, pending.sessionId);
      await _tapText(tester, 'Concluir gravação');
      final after = await StorageService().loadTrainingState();
      expect(after.history.single.id, pending.sessionId);
      expect(after.history.single.setsCompleted, [1]);
      expect(after.gamification.xp, 10);
      expect(await drafts.load(), isNull);
      await _close(tester);
    });
  }

  testWidgets(
      'fixture Android preserva o estado em arranques frios e grava uma vez',
      (tester) async {
    tallScreen(tester);
    final training = File('test/fixtures/natal_transfer_training_v2.json')
        .readAsStringSync();
    final retired = File('test/fixtures/natal_migration_retired_draft_v2.json')
        .readAsStringSync();
    final draftJson = jsonDecode(retired) as Map<String, dynamic>;
    final base = jsonDecode(training) as Map<String, dynamic>;
    draftJson['generation'] = base['draftGeneration'];
    SharedPreferences.setMockInitialValues({
      SqliteMigrationSource.training: training,
      SqliteMigrationSource.draft: jsonEncode(draftJson),
      SqliteMigrationSource.history: '[]\n',
      SqliteMigrationSource.natal: '{"ensaio":false}',
      SqliteMigrationSource.gamification: '{"xp":1}',
    });
    Future<Map<String, Object>> snapshot() async {
      final prefs = await SharedPreferences.getInstance();
      return {for (final key in prefs.getKeys()) key: prefs.get(key)!};
    }

    final source = await snapshot();
    await _open(tester);
    await _tapText(tester, 'Verificar treino');
    final before = await StorageService().loadTrainingState();
    expect(before.history, hasLength(3));
    expect(before.gamification.xp, 30);
    expect((await SharedPreferencesWorkoutDraftStore().load())?.resultSets,
        [2, 3]);
    await _close(tester);
    final afterOpening = await snapshot();
    for (final key in source.keys) {
      expect(afterOpening[key], source[key], reason: key);
    }
    SharedPreferences.setMockInitialValues(afterOpening);
    await _open(tester);
    await _tapText(tester, 'Verificar treino');
    await _tapText(tester, 'Concluir gravação');
    await _close(tester);
    SharedPreferences.setMockInitialValues(await snapshot());
    await _open(tester);
    final after = await StorageService().loadTrainingState();
    expect(after.history, hasLength(4));
    final workout = after.history.first;
    expect(after.history.skip(1).map((entry) => entry.toJson()),
        before.history.map((entry) => entry.toJson()));
    expect(workout.id, draftJson['sessionId']);
    expect(workout.setsCompleted, [2, 3]);
    expect(workout.totalReps, 5);
    expect(after.gamification.xp, 40);
    expect(after.natalDone, before.natalDone);
    expect(await SharedPreferencesWorkoutDraftStore().load(), isNull);
    expect(find.text('Verificar treino'), findsNothing);
    await _close(tester);
  });

  testWidgets('retoma verificação depois de guardar treino sem repetir XP',
      (tester) async {
    tallScreen(tester);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final messenger = tester.binding.defaultBinaryMessenger;
    const channel = SqliteMigrationShadow.channel;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const trainingKey = SqliteMigrationSource.training;
    const draftKey = SqliteMigrationSource.draft;
    final training = File('test/fixtures/natal_transfer_training_v2.json')
        .readAsStringSync();
    final retired = File('test/fixtures/natal_migration_retired_draft_v2.json')
        .readAsStringSync();
    SharedPreferences.setMockInitialValues({
      trainingKey: training,
      draftKey: retired,
    });
    final candidates = <String, Map<String, String>>{};
    String? firstFingerprint;
    int verified = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'verifyHistory');
      final request = call.arguments as Map;
      final snapshot = request['snapshot'] as Map;
      final fingerprint = snapshot['fingerprint'] as String;
      final original = (snapshot['original'] as Map).cast<String, Uint8List>();
      final raw =
          original.map((key, value) => MapEntry(key, utf8.decode(value)));
      expect(candidates.putIfAbsent(fingerprint, () => raw), raw);
      if (firstFingerprint == null) {
        // The original verification process committed the base but never
        // returned a receipt. The next attempt starts after a normal save.
        firstFingerprint = fingerprint;
        throw PlatformException(code: 'shadow_io');
      }
      expect(fingerprint, isNot(firstFingerprint));
      expect((request['rows'] as List).length, 4);
      verified++;
      return {
        'fingerprint': fingerprint,
        'sourceVersion': snapshot['sourceVersion'],
        'valueCount': original.length,
        'rowCount': 4,
        'pageCount': 1,
      };
    });
    await expectLater(
      SqliteMigrationShadow.verifyCurrentHistory(),
      throwsA(isA<PlatformException>()),
    );

    final storage = StorageService();
    final drafts = _FailingDraftCleanup();
    await _open(tester,
        storage: storage,
        drafts: drafts,
        clock: () => DateTime(2026, 12, 7, 13));
    await _nav(tester, Icons.touch_app);
    await _tapText(tester, '+1 flexão');
    await _tapText(tester, 'Finalizar');
    await _close(tester);
    final saved = await storage.loadTrainingState();
    expect(saved.history, hasLength(4));
    expect(saved.history.map((record) => record.id).toSet(), hasLength(4));
    expect(saved.gamification.xp, 40);
    expect(
        saved.natalDone, {'5_manha': true, '5_tarde': true, '6_manha': false});
    final active = await SqliteMigrationSource.capture();
    expect(active.draftDisposition, MigrationDraftDisposition.alreadyCommitted);
    expect(await SqliteMigrationShadow.verifyCurrentHistory(),
        (rowCount: 4, pageCount: 1));
    expect(await SqliteMigrationShadow.verifyCurrentHistory(),
        (rowCount: 4, pageCount: 1));
    expect(verified, 2);
    expect(candidates, hasLength(2));
    expect(candidates[firstFingerprint],
        {trainingKey: training, draftKey: retired});
    expect(candidates[active.fingerprint],
        active.original.map((key, value) => MapEntry(key, utf8.decode(value))));
    expect((await SqliteMigrationSource.capture()).fingerprint,
        active.fingerprint);
  });

  testWidgets('variante manual fica fixa e sobrevive à retoma e ao backup',
      (tester) async {
    tallScreen(tester);
    final storage = StorageService();
    final drafts = SharedPreferencesWorkoutDraftStore();
    await storage.saveSettings(AppSettings(countingMode: CountingMode.camera));
    await _open(tester, storage: storage, drafts: drafts);
    await _nav(tester, Icons.touch_app);
    final picker = find.byType(DropdownButton<PushUpVariant>);
    await _tap(tester, picker);
    await _tapText(tester, 'Na parede');
    expect(find.text('Contar com câmara'), findsNothing);
    expect(find.text('Contagem manual nesta variante.'), findsOneWidget);
    expect(await drafts.load(), isNull);

    await _tapText(tester, '+1 flexão');
    final draft = (await drafts.load())!;
    expect(draft.attribution!.variantId, 'wall');
    expect(draft.attribution!.configuredMode, CountingMode.manual);
    expect(picker, findsNothing);

    await _close(tester);
    await _open(tester, storage: storage, drafts: drafts);
    await _nav(tester, Icons.touch_app);
    await _tapText(tester, 'Retomar treino');
    expect(find.text('Na parede'), findsOneWidget);
    expect(find.text('Contar com câmara'), findsNothing);
    expect(picker, findsNothing);
    await _tapText(tester, 'Finalizar');
    final history = (await storage.loadTrainingState()).history;
    expect(history.single.id, draft.sessionId);
    final backup = TrainingBackup.decode(TrainingBackup.encode(history));
    expect(backup.single.attribution!.variantId, 'wall');
    expect(await drafts.load(), isNull);
    await _nav(tester, Icons.bar_chart);
    await _tapText(tester, 'Calendário de treino');
    final day = find.bySemanticsLabel(RegExp(r', 1 treino$'));
    await _tap(tester, day);
    expect(find.textContaining('rep.\nNa parede'), findsOneWidget);
    await tester.tap(find.text('Fechar'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Na parede'), 150);
    expect(find.text('Na parede'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('desfazer a última flexão liberta a rotina e a data da sessão',
      (tester) async {
    tallScreen(tester);
    final storage = StorageService();
    final drafts = SharedPreferencesWorkoutDraftStore();
    var wall = DateTime(2026, 12, 5, 23, 59, 58);
    await _open(tester, storage: storage, drafts: drafts, clock: () => wall);
    await _nav(tester, Icons.touch_app);
    await _tapText(tester, '+1 flexão');
    final abandoned = (await drafts.load())!;
    expect(abandoned.dateISO, '2026-12-05');
    expect(abandoned.totalReps, 1);
    expect(abandoned.attribution!.variantId, 'floor');

    await _tapText(tester, '-1');
    expect(await drafts.load(), isNull);
    expect((await storage.loadTrainingState()).history, isEmpty);

    wall = DateTime(2026, 12, 6, 0, 0, 2);
    final other = kDefaultRoutines.firstWhere((r) => r.id == 'beginner');
    expect(abandoned.routine.id, isNot(other.id));
    final routinePicker = find.byType(DropdownButton<String>);
    await _tap(tester, routinePicker);
    await _tapText(tester, other.name);
    await _tap(tester, find.byType(DropdownButton<PushUpVariant>));
    await _tapText(tester, 'Com apoio nos joelhos');
    expect(find.text('Descartar treino em curso?'), findsNothing);
    expect(
        tester.widget<DropdownButton<String>>(routinePicker).value, other.id);

    await _tapText(tester, '+1 flexão');
    final current = (await drafts.load())!;
    expect(current.sessionId, isNot(abandoned.sessionId));
    expect(current.routine.id, other.id);
    expect(current.dateISO, '2026-12-06');
    expect(current.attribution!.variantId, 'knees');
    await _tapText(tester, 'Finalizar');

    final saved = await storage.loadTrainingState();
    expect(saved.history.single.id, current.sessionId);
    expect(saved.history.single.routineName, other.name);
    expect(saved.history.single.attribution!.routineId, other.id);
    expect(saved.history.single.attribution!.localDay, '2026-12-06');
    expect(saved.history.single.setsCompleted, [1]);
    expect(saved.gamification.xp, 10);
    expect(await drafts.load(), isNull);
    await _close(tester);
  });

  testWidgets('rever e corrigir guarda uma única sessão com origem original',
      (tester) async {
    tallScreen(tester);
    final storage = StorageService();
    await _open(tester, storage: storage);
    await _nav(tester, Icons.touch_app);
    await _tapText(tester, '+1 flexão');
    await _tapText(tester, 'Rever antes de guardar');
    await tester.enterText(find.byType(TextField).last, '3');
    await tester.pumpAndSettle();
    expect(find.text('Contagem original: 1'), findsOneWidget);
    expect((await storage.loadTrainingState()).history, isEmpty);
    await _tapText(tester, 'Guardar treino');
    final state = await storage.loadTrainingState();
    expect(state.history.single.totalReps, 3);
    expect(state.history.single.setsCompleted, [3]);
    expect(state.history.single.attribution!.effectiveMode,
        EffectiveCountingMode.manual);
    expect(state.gamification.xp, 10);
    await _close(tester);
  });

  testWidgets(
      'atribuição original sobrevive à meia-noite, nova preferência e falha de escrita',
      (tester) async {
    tallScreen(tester);
    final storage = _FailingTrainingStore();
    await storage.saveSettings(AppSettings(
      bodyPart: BodyPartTarget.nariz,
      countingMode: CountingMode.camera,
    ));
    final drafts = SharedPreferencesWorkoutDraftStore();
    final start = DateTime(2026, 12, 5, 23, 59, 58);
    var wall = start;
    DateTime clock() => wall;
    await _open(tester, storage: storage, drafts: drafts, clock: clock);
    await _nav(tester, Icons.touch_app);
    await _tapText(tester, '+1 flexão');
    final checkpoint = (await drafts.load())!;
    expect(checkpoint.dateISO, '2026-12-05');
    expect(checkpoint.attribution!.startedAtUtc, start.toUtc());
    expect(
        checkpoint.attribution!.offsetMinutes, start.timeZoneOffset.inMinutes);

    await _close(tester);
    wall = DateTime.utc(2026, 12, 6, 15);
    await storage.saveSettings(AppSettings(bodyPart: BodyPartTarget.testa));
    await _open(tester, storage: storage, drafts: drafts, clock: clock);
    await _nav(tester, Icons.touch_app);
    await _tapText(tester, 'Retomar treino');
    expect(find.text('Toque com o Nariz'), findsOneWidget);
    await _tapText(tester, 'Finalizar');
    expect(find.text('Não foi possível concluir a gravação'), findsOneWidget);
    expect((await storage.loadTrainingState()).history, isEmpty);
    expect((await drafts.load())!.sessionId, checkpoint.sessionId);
    wall = DateTime.utc(2026, 12, 7, 15);
    await _tapText(tester, 'Tentar guardar novamente');

    final saved = await storage.loadTrainingState();
    final record = saved.history.single;
    expect(record.id, checkpoint.sessionId);
    expect(record.dateISO, '2026-12-05');
    expect(record.bodyPart, 'nariz');
    expect(record.attribution!.toJson(), checkpoint.attribution!.toJson());
    expect(record.attribution!.configuredMode, CountingMode.camera);
    expect(record.attribution!.effectiveMode, EffectiveCountingMode.manual);
    expect(saved.gamification.xp, 10);
    expect(saved.gamification.lastActivityDate, '2026-12-05');
    final exportedRecord =
        TrainingBackup.decode(TrainingBackup.encode(saved.history)).single;
    expect(exportedRecord.attribution!.toJson(), record.attribution!.toJson());
    expect(await drafts.load(), isNull);
    await _close(tester);
  });

  testWidgets(
      'repetir finalização depois de limpar o rascunho falhar não duplica XP nem sessões',
      (tester) async {
    tallScreen(tester);
    final failingDraft = _FailingDraftCleanup();
    await _open(tester, drafts: failingDraft);
    await _nav(tester, Icons.touch_app);
    await _tapText(tester, '+1 flexão');
    await _tapText(tester, 'Finalizar');

    final training = await StorageService().loadTrainingState();
    final id = training.history.single.id;
    expect((await failingDraft.load())!.sessionId, id);
    expect(training.gamification.xp, 10);
    await _close(tester);

    final drafts = SharedPreferencesWorkoutDraftStore();
    await _open(tester, drafts: drafts);
    await _nav(tester, Icons.touch_app);
    await _tapText(tester, 'Concluir gravação');
    final retry = await StorageService().loadTrainingState();
    expect(retry.history.single.id, id);
    expect(retry.gamification.xp, 10);
    expect(await drafts.load(), isNull);
    await _close(tester);
  });

  testWidgets('excluir sessão alheia não perde o rascunho atual',
      (tester) async {
    tallScreen(tester);
    final storage = StorageService();
    await storage.saveTrainingState(TrainingState(
      history: const [
        WorkoutRecord(
          id: 'history-record',
          dateISO: '2026-12-05',
          routineName: 'Treino antigo',
          setsCompleted: [2],
          totalReps: 2,
          durationSec: 20,
          bodyPart: 'manual',
        ),
      ],
      natalDone: {},
      gamification: GamificationState(),
    ));
    final drafts = SharedPreferencesWorkoutDraftStore();
    await _open(tester, drafts: drafts);
    await _nav(tester, Icons.touch_app);
    await _tapText(tester, '+1 flexão');
    final draft = (await drafts.load())!;
    await _nav(tester, Icons.bar_chart);
    final delete = find.byTooltip('Eliminar treino');
    await tester.scrollUntilVisible(delete, 180);
    await Scrollable.ensureVisible(tester.element(delete), alignment: 0.65);
    await tester.pumpAndSettle();
    await tester.tap(delete.hitTestable());
    await tester.pumpAndSettle();
    await _tapText(tester, 'Eliminar');
    final history = await storage.loadTrainingState();
    expect(history.history, isEmpty);
    expect(history.draftGeneration, 0);
    expect((await drafts.load())!.sessionId, draft.sessionId);
    await _nav(tester, Icons.touch_app);
    await _tapText(tester, 'Finalizar');
    expect(
        (await storage.loadTrainingState()).history.single.id, draft.sessionId);
    await _close(tester);
  });

  testWidgets(
      'excluir uma sessão invalida apenas o seu rascunho e impede ressurreição',
      (tester) async {
    tallScreen(tester);
    final drafts = _FailingDraftCleanup();
    await _open(tester, drafts: drafts);
    await _nav(tester, Icons.touch_app);
    await _tapText(tester, '+1 flexão');
    await _tapText(tester, 'Finalizar');
    await _nav(tester, Icons.bar_chart);
    final delete = find.byTooltip('Eliminar treino');
    await tester.scrollUntilVisible(delete, 180);
    await Scrollable.ensureVisible(tester.element(delete), alignment: 0.65);
    await tester.pumpAndSettle();
    await tester.tap(delete.hitTestable());
    await tester.pumpAndSettle();
    expect(find.textContaining('O XP, a sequência'), findsOneWidget);
    await _tapText(tester, 'Eliminar');
    final erased = await StorageService().loadTrainingState();
    expect(erased.history, isEmpty);
    expect(erased.gamification.xp, 10);
    expect(erased.draftGeneration, 1);
    expect(
        (await drafts.load())!.generation, 0); // Cleanup failed deliberately.
    await _close(tester);

    await _open(tester);
    await _nav(tester, Icons.touch_app);
    expect(find.text('Concluir gravação'), findsNothing);
    expect(find.text('+1 flexão'), findsOneWidget);
    await _tapText(tester, '+1 flexão');
    await _tapText(tester, 'Finalizar');
    final afterNewWorkout = await StorageService().loadTrainingState();
    expect(afterNewWorkout.history, hasLength(1));
    expect(afterNewWorkout.gamification.xp, 10);
    await _close(tester);
  });

  testWidgets(
      'limpar todo o histórico reinicia dados pessoais mas não o XP e derrota bytes antigos',
      (tester) async {
    tallScreen(tester);
    final drafts = _FailingDraftCleanup();
    final storage = StorageService();
    final foundation =
        FoundationEnrollment.create(DateTime(2026, 12, 5), false);
    await storage.saveTrainingState(TrainingState(
      history: [],
      natalDone: {'dez05': true},
      foundation: foundation,
      gamification: GamificationState(
        xp: 250,
        streak: 2,
        lastActivityDate: '2026-12-05',
        completedPlanIds: {'foundation'},
      ),
    ));
    await _open(tester, storage: storage, drafts: drafts);
    await _nav(tester, Icons.touch_app);
    await _tapText(tester, '+1 flexão');
    expect((await drafts.load())!.generation, 0);
    await _tap(tester, find.byTooltip('Mais opções'));
    await _tapText(tester, 'Ajustes');
    final clear = find.text('Limpar Histórico');
    await tester.scrollUntilVisible(clear, 180);
    await _tap(tester, clear);
    expect(find.textContaining('o treino em curso'), findsOneWidget);
    expect(find.textContaining('conquistas já obtidos'), findsOneWidget);
    await _tapText(tester, 'Apagar');
    final state = await storage.loadTrainingState();
    expect(state.history, isEmpty);
    expect(state.natalDone, isEmpty);
    expect(state.foundation, isNull);
    expect(state.draftGeneration, 1);
    expect(state.gamification.xp, 250);
    expect(state.gamification.completedPlanIds, {'foundation'});
    expect((await drafts.load())!.generation, 0);
    await _close(tester);

    await _open(tester);
    await _nav(tester, Icons.touch_app);
    expect(find.text('Retomar treino'), findsNothing);
    expect(find.text('+1 flexão'), findsOneWidget);
    await _close(tester);
  });
}
