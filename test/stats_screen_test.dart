import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/screens/stats_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

String dateWithOffset(int offset) {
  final today = DateTime.now();
  return DateTime(today.year, today.month, today.day + offset)
      .toIso8601String()
      .substring(0, 10);
}

WorkoutRecord session(String id, int offset, int reps) => WorkoutRecord(
      id: id,
      dateISO: dateWithOffset(offset),
      routineName: 'Treino $id',
      setsCompleted: [reps],
      totalReps: reps,
      durationSec: 30,
      bodyPart: 'queixo',
    );

Future<void> openStats(
  WidgetTester tester,
  List<WorkoutRecord> history, {
  ValueChanged<WorkoutRecord>? onDelete,
  String Function()? buildCsv,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: StatsScreen(
        history: history,
        onDeleteRecord: onDelete ?? (_) {},
        buildCsv: buildCsv ?? () => 'test',
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('7/30/90 dias agrega sessões pelo dia local, incluindo zeros',
      (tester) async {
    await openStats(tester, [
      session('hoje A', 0, 4),
      session('hoje B', 0, 8),
      session('há seis dias', -6, 5),
      session('há sete dias', -7, 20),
      session('há 30 dias', -30, 60),
      session('futuro', 1, 70),
    ]);

    expect(
      find.bySemanticsLabel(
          RegExp('Gráfico de 7 dias: 17 repetições, máximo de 12')),
      findsOneWidget,
    );
    await tester.tap(find.text('30 dias'));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel(
          RegExp('Gráfico de 30 dias: 37 repetições, máximo de 20')),
      findsOneWidget,
    );
    await tester.tap(find.text('90 dias'));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel(
          RegExp('Gráfico de 90 dias: 97 repetições, máximo de 60')),
      findsOneWidget,
    );

    final detail = find.text('Ver detalhe diário');
    await tester.ensureVisible(detail);
    await tester.pumpAndSettle();
    await tester.tap(detail);
    await tester.pumpAndSettle();
    expect(find.text('12 repetições · 2 sessões'), findsOneWidget);
    expect(find.text('0 repetições · 0 sessões'), findsWidgets);
  });

  testWidgets('período vazio não omite o histórico mais antigo',
      (tester) async {
    await openStats(tester, [session('Antigo', -110, 8)]);
    expect(find.text('Sem treinos registados neste período.'), findsOneWidget);
    final oldWorkout = find.text('Treino Antigo');
    await tester.scrollUntilVisible(oldWorkout, 200);
    expect(oldWorkout, findsOneWidget);
  });

  testWidgets(
      'histórico extenso é criado sob demanda e exige confirmar remoção',
      (tester) async {
    final removed = <String>[];
    await openStats(
      tester,
      List.generate(800, (index) => session('$index', 0, 5)),
      onDelete: (record) => removed.add(record.id),
    );
    expect(find.text('Treino 799'), findsNothing);
    await tester.scrollUntilVisible(find.text('Treino 0'), 200);
    expect(find.text('Treino 799'), findsNothing);
    final delete = find.byTooltip('Eliminar treino').first;
    await tester.ensureVisible(delete);
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(removed, isEmpty);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(removed, isEmpty);
    await tester.tap(delete);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar'));
    await tester.pumpAndSettle();
    expect(removed, ['0']);
  });

  testWidgets('botão CSV só constrói o conteúdo quando solicitado',
      (tester) async {
    String? clipboard;
    var builds = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });
    await openStats(
      tester,
      [session('1', 0, 5)],
      buildCsv: () {
        builds++;
        return 'conteúdo';
      },
    );
    expect(builds, 0);
    final copy = find.text('Copiar CSV');
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -260));
    await tester.pumpAndSettle();
    await tester.ensureVisible(copy);
    await tester.tap(copy);
    await tester.pumpAndSettle();
    expect(builds, 1);
    expect(clipboard, 'conteúdo');
  });

  testWidgets('calendário anuncia a contagem e mostra os treinos do dia',
      (tester) async {
    await openStats(tester, [session('Hoje', 0, 9)]);
    final calendar = find.widgetWithText(TextButton, 'Calendário de treino');
    await tester.ensureVisible(calendar);
    await tester.pumpAndSettle();
    await tester.tap(calendar);
    await tester.pumpAndSettle();

    final active = find.bySemanticsLabel(RegExp(r', 1 treino$'));
    expect(active, findsOneWidget);
    await tester.ensureVisible(active);
    await tester.pumpAndSettle();
    await tester.tap(active);
    await tester.pumpAndSettle();
    expect(find.text('Treino Hoje · 9 rep.'), findsOneWidget);

    final prior = find.byTooltip('Mês anterior');
    await tester.ensureVisible(prior);
    await tester.pumpAndSettle();
    await tester.tap(prior);
    await tester.pumpAndSettle();
    expect(find.text('Treino Hoje · 9 rep.'), findsNothing);
    expect(find.text('Escolhe um dia para ver os treinos.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('origem e plano filtram sem reclassificar sessões legadas',
      (tester) async {
    final local = DateTime.now();
    final day = dateWithOffset(0);
    final withPlan = WorkoutRecord(
      id: 'based',
      dateISO: day,
      routineName: 'Fundação técnica',
      setsCompleted: const [8],
      totalReps: 8,
      durationSec: 20,
      bodyPart: 'queixo',
      attribution: WorkoutAttribution(
        startedAtUtc: local.toUtc(),
        localDay: day,
        offsetMinutes: local.timeZoneOffset.inMinutes,
        routineId: 'foundation_v1_0123456789abcdef0123456789abcdef_0_s',
        targetSets: const [8],
        configuredMode: CountingMode.manual,
        effectiveMode: EffectiveCountingMode.manual,
        bodyPart: BodyPartTarget.queixo,
        routineRestSeconds: 45,
      ),
    );
    await openStats(tester, [session('sem origem', 0, 12), withPlan]);
    final filter = find.widgetWithText(TextButton, 'Filtrar');
    await tester.ensureVisible(filter);
    await tester.pumpAndSettle();
    await tester.tap(filter);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Origem não registada'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aplicar'));
    await tester.pumpAndSettle();
    expect(find.text('Filtros ativos'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('Gráfico de 7 dias: 12 repetições')),
      findsOneWidget,
    );
    await tester.tap(find.text('Filtros ativos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Todas as origens'));
    await tester.tap(find.text('Só Fundação Técnica'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aplicar'));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel(RegExp('Gráfico de 7 dias: 8 repetições')),
      findsOneWidget,
    );
  });

  testWidgets('filtro de variante separa apoios no gráfico e calendário',
      (tester) async {
    final now = DateTime.now();
    final day = dateWithOffset(0);
    WorkoutRecord withVariant(String id, String variant, int reps) {
      return WorkoutRecord(
        id: id,
        dateISO: day,
        routineName: id,
        setsCompleted: [reps],
        totalReps: reps,
        durationSec: 30,
        bodyPart: 'queixo',
        attribution: WorkoutAttribution(
          startedAtUtc: now.toUtc(),
          localDay: day,
          offsetMinutes: now.timeZoneOffset.inMinutes,
          routineId: 'free',
          targetSets: const [],
          configuredMode: CountingMode.manual,
          effectiveMode: EffectiveCountingMode.manual,
          bodyPart: BodyPartTarget.queixo,
          routineRestSeconds: 60,
          variantId: variant,
        ),
      );
    }

    final variantHistory = [
      withVariant('Treino parede', 'wall', 4),
      withVariant('Treino chão', 'floor', 8),
      withVariant('Treino futuro', 'future_support', 16),
      session('legado', 0, 32),
    ];
    await openStats(tester, variantHistory);

    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Future<void> filter(String variant) async {
      await tap(find.widgetWithText(TextButton, 'Filtrar').evaluate().isEmpty
          ? find.widgetWithText(TextButton, 'Filtros ativos')
          : find.widgetWithText(TextButton, 'Filtrar'));
      await tap(find.widgetWithText(ChoiceChip, variant));
      await tap(find.text('Aplicar'));
    }

    final records = find.text('Recordes por variante');
    await tap(records);
    final marks = find.byType(ExpansionTile);
    expect(
        find.descendant(
            of: marks, matching: find.text('Melhor sessão: 4 rep.')),
        findsOneWidget);
    expect(
        find.descendant(
            of: marks, matching: find.text('Melhor sessão: 8 rep.')),
        findsOneWidget);
    expect(find.text('Melhor sessão: 32 rep.'), findsNothing);
    await filter('Na parede');
    expect(find.text('Variante: Na parede'), findsOneWidget);
    expect(find.text('Melhor sessão: 4 rep.'), findsOneWidget);
    expect(find.text('Melhor sessão: 8 rep.'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('Gráfico de 7 dias: 4 repetições')),
        findsOneWidget);
    await tap(find.widgetWithText(TextButton, 'Calendário de treino'));
    await tap(find.bySemanticsLabel(RegExp(r', 1 treino$')));
    expect(find.text('Treino parede · 4 rep.\nNa parede'), findsOneWidget);
    expect(find.textContaining('Treino chão ·'), findsNothing);
    await tap(find.text('Fechar'));

    // A history change must refresh cached marks without losing the filter,
    // even if the owner hands us the same list instance.
    variantHistory.add(withVariant('Novo treino parede', 'wall', 11));
    await openStats(tester, variantHistory);
    expect(find.text('Variante: Na parede'), findsOneWidget);
    expect(find.text('Melhor sessão: 11 rep.'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Gráfico de 7 dias: 15 repetições')),
        findsOneWidget);

    await filter('Sem variante identificada');
    expect(find.bySemanticsLabel(RegExp('Gráfico de 7 dias: 48 repetições')),
        findsOneWidget);
    expect(find.text('Sem treinos com variante identificada nesta seleção.'),
        findsOneWidget);
    await filter('Todas as variantes');
    expect(find.bySemanticsLabel(RegExp('Gráfico de 7 dias: 71 repetições')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ecrã a 320 dp e texto a 200% sem overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openStats(tester, [session('Sessão em ecrã pequeno', 0, 42)]);
    await tester.scrollUntilVisible(
        find.text('Treino Sessão em ecrã pequeno'), 160);
    final calendar = find.widgetWithText(TextButton, 'Calendário de treino');
    await tester.ensureVisible(calendar);
    await tester.pumpAndSettle();
    await tester.tap(calendar);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text('Fechar'));
    await tester.pumpAndSettle();
    final filter = find.widgetWithText(TextButton, 'Filtrar');
    await tester.ensureVisible(filter);
    await tester.pumpAndSettle();
    await tester.tap(filter);
    await tester.pumpAndSettle();
    final unidentified =
        find.widgetWithText(ChoiceChip, 'Sem variante identificada');
    await tester.ensureVisible(unidentified);
    await tester.pumpAndSettle();
    await tester.tap(unidentified);
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(unidentified).selected, isTrue);
    expect(tester.takeException(), isNull);
  });
}
