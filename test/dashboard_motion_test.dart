import 'package:flexoes_pro/core/widgets/dashboard_energy_artwork.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _tracesKey = ValueKey('dashboard-energy-traces');

Widget _artwork({
  required int reps,
  bool reduced = false,
  bool accessible = false,
}) =>
    MaterialApp(
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: reduced,
            accessibleNavigation: accessible,
          ),
          child: Center(
            child: SizedBox(
              width: 290,
              height: 132,
              child: DashboardEnergyArtwork(repsToday: reps),
            ),
          ),
        ),
      ),
    );

CustomPainter _traces(WidgetTester tester) =>
    tester.widget<CustomPaint>(find.byKey(_tracesKey)).painter!;

void main() {
  testWidgets('movimento abre uma vez e reage ao progresso real',
      (tester) async {
    await tester.pumpWidget(_artwork(reps: 0));
    final opening = _traces(tester);
    expect(find.text('FORÇA EM\nMOVIMENTO'), findsOneWidget);
    expect(find.text('FLEXÕES HOJE'), findsNothing);

    await tester.pumpAndSettle();
    final settled = _traces(tester);
    expect(settled.shouldRepaint(opening), isTrue);

    await tester.pumpWidget(_artwork(reps: 0));
    await tester.pump(const Duration(seconds: 1));
    expect(_traces(tester).shouldRepaint(settled), isFalse);
    expect(tester.binding.transientCallbackCount, 0);

    await tester.pumpWidget(_artwork(reps: 14));
    final newlyActive = _traces(tester);
    expect(find.text('14'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(_traces(tester).shouldRepaint(newlyActive), isTrue);
    expect(tester.binding.transientCallbackCount, 0);
  });

  for (final setting in ['movimento reduzido', 'navegação acessível']) {
    testWidgets('$setting mantém a arte no estado final imediato',
        (tester) async {
      final reduced = setting == 'movimento reduzido';
      await tester.pumpWidget(
          _artwork(reps: 0, reduced: reduced, accessible: !reduced));
      final start = _traces(tester);
      await tester.pump(const Duration(milliseconds: 250));
      expect(_traces(tester).shouldRepaint(start), isFalse);
      expect(tester.binding.transientCallbackCount, 0);

      await tester.pumpWidget(
          _artwork(reps: 5, reduced: reduced, accessible: !reduced));
      final updated = _traces(tester);
      expect(find.text('5'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 250));
      expect(_traces(tester).shouldRepaint(updated), isFalse);
      expect(tester.binding.transientCallbackCount, 0);
    });
  }
}
