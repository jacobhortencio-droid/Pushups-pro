import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flexoes_pro/core/theme/app_theme.dart';
import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/screens/workout_screen.dart';
import 'package:flexoes_pro/services/feedback_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('arte editorial WebP incluída e limitada à resolução necessária',
      () async {
    final data =
        await rootBundle.loadString('assets/artwork/flex-hero.webp.b64');
    final image = await ui.instantiateImageCodec(base64Decode(data.trim()));
    final frame = await image.getNextFrame();
    expect(frame.image.width, 700);
    expect(frame.image.height, 875);
    frame.image.dispose();
    image.dispose();
  });

  testWidgets('contagem e pausa funcionam a 320 dp com fonte a 200%',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const routine = PushUpRoutine(
      id: 'premium-layout',
      name: 'Treino de teste',
      sets: [1, 1],
      restSeconds: 60,
      description: '',
    );

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.dark(),
      home: Scaffold(
        body: WorkoutScreen(
          activeRoutine: routine,
          routines: const [routine],
          settings: AppSettings(vibrate: false, soundMode: SoundMode.mute),
          feedback: FeedbackService(),
          onSelectRoutine: (_) {},
          onFinishWorkout: (_, __, ___) {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final count = find.text('+1 flexão');
    await tester.ensureVisible(count);
    expect(
        tester
            .getSize(find
                .ancestor(of: count, matching: find.byType(FilledButton))
                .first)
            .height,
        greaterThanOrEqualTo(48));
    await tester.tap(count);
    await tester.pumpAndSettle();

    expect(find.text('TEMPO DE PAUSA'), findsOneWidget);
    expect(find.text('01:00'), findsOneWidget);
    expect(tester.takeException(), isNull);
    final skip = find.text('Pular Pausa');
    await tester.ensureVisible(skip);
    await tester.tap(skip);
    await tester.pumpAndSettle();
    expect(find.text('TEMPO DE PAUSA'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
