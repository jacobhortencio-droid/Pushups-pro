import 'package:flexoes_pro/models/personal_season.dart';
import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/screens/routines_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

WorkoutRecord session(String day, {int reps = 4, String id = 'session'}) =>
    WorkoutRecord(
      id: id,
      dateISO: day,
      routineName: 'Livre',
      setsCompleted: [reps],
      totalReps: reps,
      durationSec: 15,
      bodyPart: WorkoutRecord.unknownBodyPart,
    );

void main() {
  test('one day per civil date, no future entries, no empty activity', () {
    final result = PersonalSeason.current(
      today: DateTime(2026, 12, 6, 19),
      history: [
        session('2026-11-30'),
        session('2026-12-01'),
        session('2026-12-01', id: 'second-session'),
        session('2026-12-05', reps: 0),
        session('2026-12-06'),
        session('2026-12-07'),
        session('2026-12-32'),
      ],
    );
    expect(result.key, '2026-12-01');
    expect(result.daysWithWorkout, 2);
    expect(result.goalReached, isFalse);
  });

  test('year rollover resets the displayed goal without modifying history', () {
    final data = [
      for (var d = 1; d <= 6; d++) session('2026-12-0$d', id: 'day$d'),
      session('2027-01-01'),
    ];
    final december =
        PersonalSeason.current(today: DateTime(2026, 12, 31), history: data);
    final january =
        PersonalSeason.current(today: DateTime(2027, 1, 1), history: data);
    expect(december.nextStartsOn, january.startsOn);
    expect(december.goalReached, isTrue);
    expect(january.daysWithWorkout, 1);
    expect(january.goalReached, isFalse);
    expect(data, hasLength(7));
  });
  testWidgets('monthly card is readable at 320 dp and 200% text',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(MaterialApp(
      home: RoutinesScreen(
        routines: const [],
        plans: const [],
        challenges: kPushUpChallenges,
        gamification: GamificationState(xp: 20),
        history: [session('2026-12-02'), session('2026-12-02', id: 'same-day')],
        clock: () => DateTime(2026, 12, 10),
        onStartRoutine: (_) {},
        onChangeRoutines: (_) {},
        onEnrollFoundation: (_, __) async {},
        onCompleteChallenge: (_) {},
      ),
    ));
    final section = find.text('Desafios pessoais');
    await tester.scrollUntilVisible(section, 200);
    await Scrollable.ensureVisible(tester.element(section), alignment: .4);
    await tester.pumpAndSettle();
    await tester.tap(section);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Temporada de dezembro'), 150);
    expect(find.text('1 de 6 dias de treino'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
