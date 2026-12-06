import 'package:flexoes_pro/main.dart';
import 'package:flexoes_pro/models/workout_models.dart';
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
}
