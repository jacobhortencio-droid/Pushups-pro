import 'package:flexoes_pro/models/routine_limits.dart';
import 'package:flexoes_pro/models/workout_draft.dart';
import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/screens/routines_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('limites de descanso são coerentes com a edição', () {
    expect(RoutineLimits.parseRest('600'), 600);
    for (final bad in ['-1', '0', '601', '1.5', 'abc']) {
      expect(RoutineLimits.parseRest(bad), isNull);
    }
    expect(RoutineLimits.parseSets('3 ; 5, 7'), [3, 5, 7]);
    for (final bad in ['', '2 e 3', '2,,3', '-2', '2,0', '1000001']) {
      expect(RoutineLimits.parseSets(bad), isNull);
    }
  });

  testWidgets('explica erro, aceita correção e produz rascunho válido',
      (tester) async {
    PushUpRoutine? saved;
    await tester.pumpWidget(MaterialApp(
      home: RoutinesScreen(
        routines: const [],
        plans: const [],
        challenges: const [],
        gamification: GamificationState(),
        onStartRoutine: (_) {},
        onChangeRoutines: (routines) => saved = routines.single,
        onEnrollFoundation: (_, __) async {},
        onCompleteChallenge: (_) {},
      ),
    ));
    await tester.tap(find.text('Nova rotina'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Prática A');
    await tester.enterText(fields.at(1), '2,erro,3');
    await tester.enterText(fields.at(2), '601');
    await tester.ensureVisible(find.text('Guardar rotina'));
    await tester.tap(find.text('Guardar rotina'));
    await tester.pumpAndSettle();
    expect(
        find.text('Escolhe uma pausa entre 1 e 600 segundos.'), findsOneWidget);
    expect(find.text('Separa repetições inteiras positivas por vírgulas.'),
        findsOneWidget);
    expect(saved, isNull);
    await tester.enterText(fields.at(1), '2,3');
    await tester.enterText(fields.at(2), '600');
    await tester.ensureVisible(find.text('Guardar rotina'));
    await tester.tap(find.text('Guardar rotina'));
    await tester.pumpAndSettle();
    final draft = WorkoutDraft(
      sessionId: 'wk_0123456789abcdef0123456789abcdef',
      routine: saved!,
      completedSets: [2],
      currentReps: 3,
      elapsedSeconds: 20,
      savedAt: DateTime.utc(2026, 12, 6),
      restMs: 0,
      finishing: true,
    );
    expect(WorkoutDraft.decode(draft.encode()).totalReps, 5);
  });
}
