import 'package:flexoes_pro/core/theme/app_theme.dart';
import 'package:flexoes_pro/core/widgets/exercise_3d_demo.dart';
import 'package:flexoes_pro/core/widgets/exercise_form_stage.dart';
import 'package:flexoes_pro/main.dart';
import 'package:flexoes_pro/screens/guide_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flexoes_pro/core/widgets/local_guide_viewport.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _GuideController extends Guide3DController {
  final commands = <Object>[];
  bool unavailable = false;

  @override
  void setCameraOrbit(double theta, double phi, double radius) {
    if (unavailable) throw Exception('WebView fechado');
    commands.add((theta, phi, radius));
  }

  @override
  void playAnimation({required String animationName, required int loopCount}) {
    commands.add((animationName, loopCount));
  }

  @override
  void pauseAnimation() => commands.add('pause');

  @override
  void stopAnimation() => commands.add('stop');
}

void main() {
  testWidgets('Mais opções → Guia: instruções e passos com fonte a 200%',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
        MaterialApp(theme: AppTheme.dark(), home: const HomeShell()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mais opções'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guia de treino'));
    await tester.pumpAndSettle();

    expect(find.text('Domina a flexão clássica'), findsOneWidget);
    expect(find.text('Cria uma base forte'), findsOneWidget);
    expect(find.text('Ver uma repetição'), findsNothing);
    expect(tester.takeException(), isNull);

    for (final (step, cue) in [
      ('2. Descida', 'Desce com controlo'),
      ('3. Subida', 'Empurra o chão'),
      ('1. Base', 'Cria uma base forte'),
    ]) {
      final chip = find.widgetWithText(ChoiceChip, step);
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(tester.widget<ChoiceChip>(chip).selected, isTrue);
      expect(find.text(cue), findsOneWidget);
      expect(tester.takeException(), isNull);
    }

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Domina a flexão clássica'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Guia explica quatro apoios sem ativar a câmara ou o treino',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    await tester.pumpWidget(
        MaterialApp(theme: AppTheme.dark(), home: const HomeShell()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mais opções'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guia de treino'));
    await tester.pumpAndSettle();

    final guide = find.descendant(
        of: find.byType(GuideScreen), matching: find.byType(Scrollable));
    for (final (label, start, automatic) in [
      ('Na parede', 'parede firme', false),
      ('Com apoio elevado', 'superfície firme e estável', false),
      ('Com apoio nos joelhos', 'alinha ombros, anca e joelhos', false),
      ('Clássica no chão', 'mãos e pontas dos pés', true),
    ]) {
      final title = find.descendant(
        of: find.byType(ExpansionTile),
        matching: find.text(label),
      );
      await tester.scrollUntilVisible(title, 160, scrollable: guide);
      await tester.pumpAndSettle();
      final tile =
          find.ancestor(of: title, matching: find.byType(ExpansionTile));
      expect(tester.widget<ExpansionTile>(tile).expansionAnimationStyle,
          AnimationStyle.noAnimation);
      await tester.tap(title);
      await tester.pumpAndSettle();
      final inside = find.descendant(of: tile, matching: find.byType(Text));
      final texts =
          tester.widgetList<Text>(inside).map((text) => text.data).toList();
      expect(texts,
          containsAll(['1. Posição inicial', '2. Descida', '3. Subida']));
      expect(texts.any((text) => text?.contains(start) ?? false), isTrue);
      expect(texts.contains('Contagem manual ou por câmara no Treino.'),
          automatic);
      expect(texts.any((text) => text?.contains('não foi calibrada') ?? false),
          !automatic);
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(title);
      await tester.tap(title);
      await tester.pumpAndSettle();
      expect(
          find.descendant(of: tile, matching: find.text('1. Posição inicial')),
          findsNothing);
    }

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byType(NavigationBar),
        matching: find.byIcon(Icons.touch_app)));
    await tester.pumpAndSettle();
    expect(find.text('+1 flexão'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduzir movimento aplica a nova pose sem transição',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.dark(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: const Scaffold(body: ExerciseFormStage()),
    ));
    final animation = find.descendant(
      of: find.byType(ExerciseFormStage),
      matching: find.byType(TweenAnimationBuilder<double>),
    );
    expect(tester.widget<TweenAnimationBuilder<double>>(animation).duration,
        Duration.zero);
    await tester.tap(find.text('2. Descida'));
    await tester.pump();
    expect(find.text('Desce com controlo'), findsOneWidget);
    expect(
        tester.widget<TweenAnimationBuilder<double>>(animation).tween.end, 1.0);
  });

  testWidgets('visão local é opcional, fecha e ignora resultados atrasados',
      (tester) async {
    var mounts = 0;
    final assets = <String>[];
    late VoidCallback loaded;
    late VoidCallback failed;
    final controller = _GuideController();
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    Future<void> press(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pump();
    }

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.dark(),
      home: Scaffold(
        body: ListView(children: [
          Exercise3DDemo(
            controllerFactory: () => controller,
            loadTimeout: const Duration(seconds: 1),
            viewportBuilder: (context, controller, asset, onLoad, onError) {
              ++mounts;
              assets.add(asset);
              loaded = onLoad;
              failed = onError;
              return const SizedBox(key: ValueKey('fake-viewport'));
            },
          ),
        ]),
      ),
    ));

    final viewport = find.byKey(const ValueKey('fake-viewport'));
    expect(mounts, 0);
    expect(viewport, findsNothing);
    await press(find.text('Abrir demonstração 3D'));
    await tester.pump();
    expect(viewport, findsOneWidget);
    expect(find.textContaining('Não é preciso descarregar'), findsOneWidget);
    expect(find.text('Ver uma repetição'), findsNothing);
    final obsoleteLoad = loaded;

    await tester.pump(const Duration(seconds: 1));
    expect(viewport, findsNothing);
    expect(find.textContaining('O 3D demorou a abrir'), findsOneWidget);
    await press(find.text('Tentar 3D novamente'));
    await tester.pump();
    obsoleteLoad();
    await tester.pump();
    expect(find.text('Ver uma repetição'), findsNothing);

    loaded();
    await tester.pump();
    expect(viewport, findsOneWidget);
    expect(find.text('Ver uma repetição'), findsOneWidget);
    expect(controller.commands, [(90.0, 82.0, 105.0)]);
    await press(find.text('Vista diagonal'));
    await press(find.text('Vista lateral'));
    await press(find.text('Ver uma repetição'));
    await press(find.byTooltip('Pausar a demonstração 3D'));
    await press(find.text('Voltar à posição inicial'));
    expect(controller.commands, [
      (90.0, 82.0, 105.0),
      (55.0, 65.0, 110.0),
      (90.0, 82.0, 105.0),
      ('Human.rig', 1),
      'pause',
      'stop',
    ]);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(controller.commands.skip(6), ['pause']);
    final obsoleteFailure = failed;
    await press(find.text('Fechar 3D'));
    await tester.pump();
    obsoleteFailure();
    await tester.pump();
    expect(viewport, findsNothing);
    expect(find.text('Abrir demonstração 3D'), findsOneWidget);
    expect(assets.last, 'assets/models/push_up.glb');

    await press(find.text('Abrir demonstração 3D'));
    final staleClassicLoad = loaded;
    await press(find.widgetWithText(ChoiceChip, 'Apoio elevado'));
    expect(viewport, findsNothing);
    staleClassicLoad();
    await tester.pump();
    expect(find.text('Ver uma repetição'), findsNothing);
    await press(find.text('Abrir demonstração 3D'));
    expect(assets.last, 'assets/models/push_up_incline.glb');
    loaded();
    await tester.pump();
    expect(controller.commands.last, (0.0, 82.0, 106.0));
    await press(find.text('Ver uma repetição'));
    expect(controller.commands.last, ('InclinePushUp', 1));
    expect(find.textContaining('Mantém as mãos no apoio e os pés no chão'),
        findsOneWidget);
    controller.unavailable = true;
    await press(find.text('Vista diagonal'));
    await tester.pump();
    expect(viewport, findsNothing);
    expect(find.textContaining('ilustração e as instruções'), findsOneWidget);

    controller.unavailable = false;
    await press(find.widgetWithText(ChoiceChip, 'Na parede'));
    await press(find.text('Abrir demonstração 3D'));
    expect(assets.last, 'assets/models/push_up_wall.glb');
    loaded();
    await tester.pump();
    expect(controller.commands.last, (0.0, 86.0, 107.0));
    await press(find.text('Ver uma repetição'));
    expect(controller.commands.last, ('WallPushUp', 1));
    expect(find.textContaining('Mantém as palmas na parede'), findsOneWidget);

    await press(find.widgetWithText(ChoiceChip, 'Nos joelhos'));
    expect(viewport, findsNothing);
    await press(find.text('Abrir demonstração 3D'));
    expect(assets.last, 'assets/models/push_up_knees.glb');
    loaded();
    await tester.pump();
    expect(controller.commands.last, (0.0, 82.0, 108.0));
    await press(find.text('Ver uma repetição'));
    expect(controller.commands.last, ('KneePushUp', 1));
    expect(find.textContaining('Apoia os joelhos no tapete'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
