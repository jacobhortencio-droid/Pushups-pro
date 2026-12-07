import 'dart:io';

import 'package:flexoes_pro/main.dart';
import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/services/sqlite_migration_source.dart';
import 'package:flexoes_pro/services/storage_service.dart';
import 'package:flexoes_pro/services/training_backup.dart';
import 'package:flexoes_pro/services/training_backup_files.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('importação mostra prévia e repeti-la não duplica o histórico',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(420, 1280);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final messenger = tester.binding.defaultBinaryMessenger;
    var file = TrainingBackup.encode([
      const WorkoutRecord(
        id: 'test-record-1',
        dateISO: '2026-12-05',
        routineName: 'Rotina sintética',
        setsCompleted: [6, 4],
        totalReps: 10,
        durationSec: 25,
        bodyPart: 'manual',
      ),
    ]);
    messenger.setMockMethodCallHandler(
      TrainingBackupFiles.channel,
      (call) async => call.method == 'import' ? file : true,
    );
    addTearDown(() =>
        messenger.setMockMethodCallHandler(TrainingBackupFiles.channel, null));

    await tester.pumpWidget(MaterialApp(
      home: HomeShell(
          historyDecoder: (value) async => TrainingBackup.decode(value)),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mais opções'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ajustes').last);
    await tester.pumpAndSettle();

    final open = find.text('Importar JSON ou CSV antigo');
    await tester.ensureVisible(open);

    Future<void> chooseFile() async {
      await tester.tap(open);
      await tester.pumpAndSettle();
    }

    await chooseFile();
    expect(find.textContaining('1 a adicionar'), findsOneWidget);
    expect((await StorageService().loadTrainingState()).history, isEmpty);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect((await StorageService().loadTrainingState()).history, isEmpty);

    await chooseFile();
    await tester.tap(find.text('Importar treinos'));
    await tester.pumpAndSettle();
    expect(
        (await StorageService().loadTrainingState()).history.single.totalReps,
        10);

    await chooseFile();
    expect(
        find.textContaining('0 a adicionar · 1 já existentes'), findsOneWidget);
    expect(find.text('Importar treinos'), findsNothing);
    await tester.tap(find.text('Fechar'));
    await tester.pumpAndSettle();

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    file = '{"corrupto":';
    await chooseFile();
    expect(find.textContaining('Ficheiro incompatível'), findsOneWidget);
    expect((await StorageService().loadTrainingState()).history.length, 1);
  });
  testWidgets('cópia de histórico vazio conserva dois treinos com o mesmo ID',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(420, 1450);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final messenger = tester.binding.defaultBinaryMessenger;
    final original = [8, 12]
        .map((reps) => WorkoutRecord(
              id: 'legacy-collision',
              dateISO: '2026-12-05',
              routineName: 'Treino sintético de $reps',
              setsCompleted: [reps ~/ 2, reps ~/ 2],
              totalReps: reps,
              durationSec: 35,
              bodyPart: 'manual',
            ))
        .toList();
    final file = TrainingBackup.encode(original);
    messenger.setMockMethodCallHandler(
      TrainingBackupFiles.channel,
      (call) async => call.method == 'import' ? file : true,
    );
    addTearDown(() =>
        messenger.setMockMethodCallHandler(TrainingBackupFiles.channel, null));

    Future<void> openApp() async {
      await tester.pumpWidget(MaterialApp(
          home: HomeShell(
        historyDecoder: (value) async => TrainingBackup.decode(value),
      )));
      await tester.pumpAndSettle();
    }

    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await openApp();
    await tap(find.byTooltip('Mais opções'));
    await tap(find.text('Ajustes').last);
    final open = find.text('Importar JSON ou CSV antigo');
    await tester.ensureVisible(open);
    await tap(open);
    expect(
        find.textContaining('2 a adicionar · 0 já existentes · 0 em conflito'),
        findsOneWidget);
    await tap(find.text('Importar treinos'));
    final storage = StorageService();
    expect((await storage.loadTrainingState()).history.map((r) => r.toJson()),
        original.map((r) => r.toJson()));
    final snapshot = await SqliteMigrationSource.capture();
    expect(snapshot.rows.map((row) => row.sourceIndex), [0, 1]);
    expect(snapshot.rows.map((row) => row.record.toJson()),
        original.map((r) => r.toJson()));

    await tap(open);
    expect(
        find.textContaining('0 a adicionar · 2 já existentes · 0 em conflito'),
        findsOneWidget);
    expect(find.text('Importar treinos'), findsNothing);
    await tap(find.text('Fechar'));
    await tap(find.byType(BackButton));
    await tap(find.byIcon(Icons.bar_chart));
    final target = find.ancestor(
      of: find.text('Treino sintético de 8'),
      matching: find.byType(Card),
    );
    final remove = find.descendant(
        of: target, matching: find.byTooltip('Eliminar treino'));
    await tester.scrollUntilVisible(remove, 200);
    await Scrollable.ensureVisible(tester.element(remove), alignment: 0.65);
    await tester.pumpAndSettle();
    await tap(remove.hitTestable());
    await tap(find.text('Cancelar'));
    expect((await storage.loadTrainingState()).history.length, 2);
    await tap(remove.hitTestable());
    await tap(find.text('Eliminar'));
    expect((await storage.loadTrainingState()).history.map((r) => r.toJson()),
        [original.last.toJson()]);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await openApp();
    await tap(find.byIcon(Icons.bar_chart));
    await tester.scrollUntilVisible(find.text('Treino sintético de 12'), 200);
    expect(find.text('Treino sintético de 8'), findsNothing);
    expect(find.text('Treino sintético de 12'), findsOneWidget);
  });
  testWidgets('importação informa que as marcações Natal ficam no destino',
      (tester) async {
    final sample = SqliteMigrationSource.validate({
      SqliteMigrationSource.training:
          File('test/fixtures/natal_transfer_training_v2.json')
              .readAsStringSync(),
    });
    SharedPreferences.setMockInitialValues({});
    final storage = StorageService();
    final existing = TrainingState(
      history: [],
      natalDone: {'5_manha': false, '6_tarde': true},
      gamification: GamificationState(xp: 75),
    );
    await storage.saveTrainingState(existing);
    tester.view.physicalSize = const Size(420, 1450);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final messenger = tester.binding.defaultBinaryMessenger;
    final file =
        TrainingBackup.encode(sample.rows.map((row) => row.record).toList());
    messenger.setMockMethodCallHandler(
      TrainingBackupFiles.channel,
      (call) async => call.method == 'import' ? file : true,
    );
    addTearDown(() =>
        messenger.setMockMethodCallHandler(TrainingBackupFiles.channel, null));
    await tester.pumpWidget(const MaterialApp(
      home: HomeShell(decodeBackupInline: true),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mais opções'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ajustes').last);
    await tester.pumpAndSettle();
    final open = find.text('Importar JSON ou CSV antigo');
    await tester.ensureVisible(open);
    await tester.tap(open);
    await tester.pumpAndSettle();
    final preview = find.byType(AlertDialog);
    expect(
        find.descendant(
            of: preview,
            matching: find.textContaining(
              'As marcações do Desafio de Natal',
            )),
        findsOneWidget);
    expect(find.textContaining('3 a adicionar'), findsOneWidget);
    await tester.tap(find.text('Importar treinos'));
    await tester.pumpAndSettle();
    final after = await storage.loadTrainingState();
    expect(after.history.map((record) => record.attribution?.natalKey),
        ['5_manha', '6_manha', '6_tarde']);
    expect(after.natalDone, existing.natalDone);
    expect(after.gamification.xp, 75);
  });
}
