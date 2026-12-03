import 'package:flutter_test/flutter_test.dart';
import 'package:flexoes_pro/main.dart';

void main() {
  testWidgets('abre o shell principal do Flexões Pro', (tester) async {
    await tester.pumpWidget(const FlexoesProApp());
    await tester.pump();

    expect(find.text('Flexões Pro'), findsOneWidget);
    expect(find.text('Treinar'), findsOneWidget);
  });
}
