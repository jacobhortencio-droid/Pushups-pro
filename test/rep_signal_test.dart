import 'package:flexoes_pro/core/widgets/rep_signal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> show(WidgetTester tester, int count, {bool reduce = false}) =>
    tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          disableAnimations: reduce,
          textScaler: const TextScaler.linear(2),
        ),
        child: Scaffold(
          body: Center(
            child: SizedBox(
              width: 250,
              child: RepSignal(count: count, accent: Colors.lime),
            ),
          ),
        ),
      ),
    ));

double scale(WidgetTester tester) => tester
    .widget<Transform>(find
        .descendant(
          of: find.byType(RepSignal),
          matching: find.byType(Transform),
        )
        .first)
    .transform
    .entry(0, 0);

void main() {
  testWidgets('o sinal arranca e termina só em repetições aceites',
      (tester) async {
    await show(tester, 10);
    expect(scale(tester), 1);
    await show(tester, 11);
    expect(find.text('11'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 180));
    expect(scale(tester), greaterThan(1.02));
    await tester.pumpAndSettle();
    expect(scale(tester), 1);
    await show(tester, 10);
    await tester.pump(const Duration(milliseconds: 180));
    expect(scale(tester), 1);
    await show(tester, 0);
    expect(scale(tester), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a contagem continua estática quando se reduz movimento',
      (tester) async {
    await show(tester, 99, reduce: true);
    await show(tester, 100, reduce: true);
    await tester.pump(const Duration(milliseconds: 180));
    expect(find.text('100'), findsOneWidget);
    expect(scale(tester), 1);
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.takeException(), isNull);
  });
}
