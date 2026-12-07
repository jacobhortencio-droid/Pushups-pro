import 'dart:async';

import 'package:flexoes_pro/core/widgets/progress_share_card.dart';
import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/screens/progress_card_dialog.dart';
import 'package:flexoes_pro/screens/stats_screen.dart';
import 'package:flexoes_pro/services/training_backup_files.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('PNG is rendered locally at 1080 × 1350 from selected aggregates',
      () async {
    final painter = ProgressShareCardPainter(30, [
      (metric: ProgressCardMetric.activeDays, value: 12),
    ]);
    expect(painter.accessibleLabel,
        'Cartão de evolução, últimos 30 dias. Dias ativos: 12');
    expect(ProgressShareCardPainter.formatValue(1000000), '1 000 000');
    final bytes = await painter.renderPng();
    expect(bytes.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
    final header = ByteData.sublistView(bytes);
    expect((header.getUint32(16), header.getUint32(20)), (1080, 1350));
    expect(bytes.length, lessThan(2 * 1024 * 1024));
    final chunks = <String>{};
    for (var offset = 8; offset + 12 <= bytes.length;) {
      final length = header.getUint32(offset);
      final tag = String.fromCharCodes(bytes.sublist(offset + 4, offset + 8));
      chunks.add(tag);
      offset += 12 + length;
    }
    expect(chunks, containsAll(['IHDR', 'IDAT', 'IEND']));
    expect(chunks.intersection({'iTXt', 'tEXt', 'zTXt', 'eXIf'}), isEmpty);
    await expectLater(
        ProgressShareCardPainter(7, const []).renderPng(), throwsStateError);
  });

  testWidgets('preview starts empty and never copies unselected details',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(TrainingBackupFiles.channel, (call) async {
      calls.add(call);
      return false;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(TrainingBackupFiles.channel, null));
    final today = WorkoutAttribution.dayOf(DateTime.now());
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: StatsScreen(
        history: [
          WorkoutRecord(
            id: 'private-id',
            dateISO: today,
            routineName: 'Nome privado',
            setsCompleted: const [20, 8],
            totalReps: 28,
            durationSec: 150,
            bodyPart: 'queixo',
          ),
        ],
        buildCsv: () => throw StateError('Card must never request the CSV'),
        onDeleteRecord: (_) {},
      ),
    )));
    final open = find.widgetWithText(TextButton, 'Cartão de evolução');
    await tester.scrollUntilVisible(open, 180);
    await tester.ensureVisible(open);
    await tester.pumpAndSettle();
    await tester.tap(open);
    await tester.pumpAndSettle();
    final dialog = find.byType(ProgressCardDialog);
    final save = find.widgetWithText(FilledButton, 'Guardar PNG');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    final reps = find.descendant(of: dialog, matching: find.text('Flexões'));
    await tester.ensureVisible(reps);
    await tester.pumpAndSettle();
    await tester.tap(reps);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
    final preview = find.descendant(
      of: dialog,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is CustomPaint && widget.painter is ProgressShareCardPainter,
      ),
    );
    final painter = tester.widget<CustomPaint>(preview).painter!
        as ProgressShareCardPainter;
    expect(painter.accessibleLabel, contains('Flexões: 28'));
    expect(painter.accessibleLabel, isNot(contains('Treinos:')));
    expect(painter.accessibleLabel, isNot(contains('Nome privado')));
    expect(painter.accessibleLabel, isNot(contains(today)));
    await tester.tap(find.widgetWithText(TextButton, 'Fechar'));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('explicit export sends only PNG to the local document selector',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final request = Completer<MethodCall>();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(TrainingBackupFiles.channel,
        (call) async {
      request.complete(call);
      return true;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(TrainingBackupFiles.channel, null);
      debugDefaultTargetPlatformOverride = null;
    });
    final realImage = await tester.runAsync(() => ProgressShareCardPainter(7, [
          (metric: ProgressCardMetric.repetitions, value: 85),
        ]).renderPng());
    expect(realImage, isNotNull);
    await tester.pumpWidget(MaterialApp(
      home: ProgressCardDialog(
        days: 7,
        totals: const {ProgressCardMetric.repetitions: 85},
        renderForTesting: (painter) async {
          expect(painter.entries.single.value, 85);
          return realImage!;
        },
      ),
    ));
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Flexões'));
    await tester.pumpAndSettle();
    expect(request.isCompleted, isFalse);
    await tester.tap(find.widgetWithText(FilledButton, 'Guardar PNG'));
    await tester.pumpAndSettle();
    expect(request.isCompleted, isTrue);
    final call = await request.future;
    expect(call.method, 'exportProgressCard');
    final args = call.arguments as Map;
    expect(args.keys, ['png']);
    final bytes = args['png'] as Uint8List;
    expect(bytes.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
    expect(find.text('Imagem guardada. Nada foi enviado pela app.'),
        findsOneWidget);
  });
}
