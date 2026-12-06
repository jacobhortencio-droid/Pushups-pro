import 'package:flexoes_pro/core/widgets/session_review.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('correção exige contagem válida e só é aceite em Guardar',
      (tester) async {
    List<int>? result;
    final original = [8, 6];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showSessionReview(
                context,
                name: 'Fundação Técnica',
                reps: original,
                source: 'Câmara e manual',
                duration: '00:30',
              );
            },
            child: const Text('Finalizar'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Finalizar'));
    await tester.pumpAndSettle();
    expect(find.text('Câmara e manual · 00:30'), findsOneWidget);
    final first = find.byType(TextField).first;
    await tester.enterText(first, '0');
    await tester.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, 'Guardar treino');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tester.enterText(first, '7');
    await tester.pumpAndSettle();
    expect(find.text('Contagem original: 8'), findsOneWidget);
    expect(find.text('13 repetições'), findsOneWidget);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(result, [7, 6]);
    expect(original, [8, 6]);
  });
}
