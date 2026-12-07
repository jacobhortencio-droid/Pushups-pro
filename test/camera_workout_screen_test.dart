import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

// The platform interface is used only to replace the device plugin in tests.
// ignore: depend_on_referenced_packages
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flexoes_pro/core/workout/push_up_pose_counter.dart';
import 'package:flexoes_pro/main.dart';
import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/services/storage_service.dart';
import 'package:flexoes_pro/services/workout_draft_store.dart';
import 'package:flexoes_pro/screens/camera_workout_screen.dart';
import 'package:flexoes_pro/screens/workout_screen.dart';
import 'package:flexoes_pro/services/feedback_service.dart';
import 'package:flexoes_pro/services/screen_awake.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show DeviceOrientation, MethodChannel, PlatformException, SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeCamera extends CameraPlatform {
  final disposedIds = <int>[];
  final streamingIds = <int>[];
  final stoppedIds = <int>[];
  final openedIds = <int>[];
  final presets = <ResolutionPreset?>[];
  final formats = <ImageFormatGroup>[];
  bool rejectHd = false;
  bool denyPermission = false;
  bool rejectLight = false;
  int previewWidth = 640;
  int previewHeight = 480;
  final _frames = <int, StreamController<CameraImageData>>{};
  Completer<void>? firstInitialization;
  Completer<void>? secondInitialization;
  final orientations =
      StreamController<DeviceOrientationChangedEvent>.broadcast();

  @override
  Future<List<CameraDescription>> availableCameras() async => const [
        CameraDescription(
          name: 'fake',
          lensDirection: CameraLensDirection.front,
          sensorOrientation: 90,
        ),
        CameraDescription(
          name: 'rear',
          lensDirection: CameraLensDirection.back,
          sensorOrientation: 270,
        ),
      ];

  @override
  Future<int> createCameraWithSettings(
    CameraDescription cameraDescription,
    MediaSettings mediaSettings,
  ) async {
    final id = openedIds.length + 1;
    openedIds.add(id);
    presets.add(mediaSettings.resolutionPreset);
    if (denyPermission) {
      throw CameraException('CameraAccessDenied', 'private-native-error');
    }
    if (rejectHd && mediaSettings.resolutionPreset == ResolutionPreset.high) {
      throw CameraException('ResolutionUnsupported', 'HD unavailable');
    }
    return id;
  }

  @override
  Future<void> initializeCamera(
    int cameraId, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {
    formats.add(imageFormatGroup);
    if (rejectLight && imageFormatGroup == ImageFormatGroup.nv21) {
      throw CameraException('AnalysisFormatUnsupported', 'NV21 unavailable');
    }
    if (cameraId == 1) await firstInitialization?.future;
    if (cameraId == 2) await secondInitialization?.future;
  }

  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) =>
      Stream.value(
        CameraInitializedEvent(
          cameraId,
          previewWidth.toDouble(),
          previewHeight.toDouble(),
          ExposureMode.auto,
          false,
          FocusMode.auto,
          false,
        ),
      );

  @override
  Stream<CameraErrorEvent> onCameraError(int cameraId) => Stream.multi((_) {});

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      orientations.stream;

  @override
  bool supportsImageStreaming() => true;

  @override
  Stream<CameraImageData> onStreamedFrameAvailable(
    int cameraId, {
    CameraImageStreamOptions? options,
  }) {
    streamingIds.add(cameraId);
    final controller = StreamController<CameraImageData>(
      // Keep the cancel future in the widget test's fake-async zone.
      onCancel: () async {
        stoppedIds.add(cameraId);
      },
    );
    _frames[cameraId] = controller;
    return controller.stream;
  }

  void emitFrame(
    int cameraId, {
    bool invalid = false,
    int size = 4,
    int? height,
    int light = 0,
  }) {
    final rows = height ?? size;
    final length = invalid ? 3 : size * rows * 3 ~/ 2;
    _frames[cameraId]!.add(CameraImageData(
      format: const CameraImageFormat(ImageFormatGroup.nv21, raw: 17),
      planes: [
        CameraImagePlane(
          bytes: Uint8List(length)..fillRange(0, length, light),
          bytesPerRow: size,
        ),
      ],
      height: rows,
      width: size,
    ));
  }

  @override
  Widget buildPreview(int cameraId) =>
      SizedBox(key: ValueKey('camera-$cameraId'));

  @override
  Future<void> dispose(int cameraId) async {
    disposedIds.add(cameraId);
  }
}

class _ReadyFeedback extends FeedbackService {
  int restAlerts = 0;
  int readyAlerts = 0;

  @override
  Future<void> onRestFinished(AppSettings settings) async => restAlerts++;

  @override
  Future<void> onCameraReady(AppSettings settings) async => readyAlerts++;
}

List<Map<String, num>> _sidePose(double elbowAngle) {
  Map<String, num> landmark(int type, double x, double y) =>
      {'type': type, 'x': x, 'y': y, 'z': 0.0, 'likelihood': .9};
  final radians = elbowAngle * math.pi / 180;
  return [
    landmark(11, 90, 70),
    landmark(13, 90, 100),
    landmark(15, 90 + math.sin(radians) * 35, 100 - math.cos(radians) * 35),
    landmark(23, 160, 80),
  ];
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const detectorChannel = MethodChannel('google_mlkit_pose_detector');
  late CameraPlatform previousPlatform;
  late _FakeCamera camera;
  late List<bool> wakeCalls;

  setUp(() {
    wakeCalls = [];
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      ScreenAwake.channel,
      (call) async {
        expect(call.arguments['scope'], 'camera');
        wakeCalls.add(call.arguments['enabled'] as bool);
        return null;
      },
    );
    previousPlatform = CameraPlatform.instance;
    camera = _FakeCamera();
    CameraPlatform.instance = camera;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      detectorChannel,
      (call) async =>
          call.method == 'vision#startPoseDetector' ? <Object>[] : null,
    );
  });

  tearDown(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      ScreenAwake.channel,
      null,
    );
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      detectorChannel,
      null,
    );
    CameraPlatform.instance = previousPlatform;
  });

  Future<void> open(WidgetTester tester) async {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      MaterialApp(home: CameraWorkoutScreen(onPoseResult: (_) {})),
    );
    await tester.pumpAndSettle();
  }

  for (final deny in [false, true]) {
    testWidgets('primeiro treino com câmara: permissão negada=$deny',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        ScreenAwake.channel,
        (_) async => null,
      );
      camera.denyPermission = deny;
      var clock = DateTime.utc(2026, 12, 7);
      await tester
          .pumpWidget(MaterialApp(home: HomeShell(workoutClock: () => clock)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Treinar'));
      await tester.pumpAndSettle();
      expect(camera.openedIds, isEmpty);

      await tester.tap(find.text('Testar enquadramento'));
      await tester.pumpAndSettle();
      expect(camera.openedIds, [1]);
      expect(find.byType(CameraWorkoutScreen), findsOneWidget);
      expect(find.byTooltip('Voltar à contagem'), findsNothing);
      expect(find.text('Voltar à contagem'), findsNothing);
      if (deny) {
        expect(find.textContaining('não tem permissão'), findsOneWidget);
      } else {
        final start = find.widgetWithText(FilledButton, 'Começar a contar');
        expect(tester.widget<FilledButton>(start).onPressed, isNull);
        var angle = 172.0;
        binding.defaultBinaryMessenger.setMockMethodCallHandler(
          detectorChannel,
          (call) async => call.method == 'vision#startPoseDetector'
              ? [_sidePose(angle)]
              : null,
        );
        Future<void> simulateRep() async {
          for (final value in [172.0, 90.0, 172.0]) {
            await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 170)));
            angle = value;
            camera.emitFrame(1);
            await tester.pumpAndSettle();
          }
        }

        await simulateRep();
        expect(
            await SharedPreferencesWorkoutDraftStore.instance.load(), isNull);
        await tester.ensureVisible(start);
        expect(tester.widget<FilledButton>(start).onPressed, isNotNull);
        await tester.tap(start);
        await tester.pumpAndSettle();
        expect(find.text('Série 1 · 0 repetições'), findsOneWidget);
        expect(camera.openedIds, [1]);
        await simulateRep();
        expect(find.text('Série 1 · 1 repetição'), findsOneWidget);
        expect(
            (await SharedPreferencesWorkoutDraftStore.instance.load())
                ?.totalReps,
            1);
        clock = clock.add(const Duration(seconds: 1));
      }

      final manual = find.text('Usar modo manual');
      await tester.tap(manual);
      await tester.pumpAndSettle();
      expect(find.byType(CameraWorkoutScreen), findsNothing);
      expect(
          (await SharedPreferencesWorkoutDraftStore.instance.load())?.totalReps,
          deny ? null : 1);
      expect((await StorageService().loadTrainingState()).history, isEmpty);
      final add = find.text('+1 flexão');
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(
          (await SharedPreferencesWorkoutDraftStore.instance.load())?.totalReps,
          deny ? 1 : 2);
      expect(camera.openedIds, [1]);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }

  testWidgets(
      'mostra contagem aceite; liberta a lente na pausa e não reabre ao voltar do fundo',
      (tester) async {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    Future<void> show(bool paused, int accepted) async {
      await tester.pumpWidget(MaterialApp(
          home: CameraWorkoutScreen(
        onPoseResult: (_) {},
        progress: (setNumber: 1, setCount: 2, accepted: accepted, target: 10),
        pausedContent:
            paused ? const Scaffold(body: Text('Pausa de teste')) : null,
      )));
      await tester.pumpAndSettle();
    }

    await show(false, 4);
    expect(find.text('Série 1 de 2 · 4 / 10 repetições'), findsOneWidget);
    expect(find.textContaining('flexões nesta câmara'), findsNothing);

    await show(true, 0);
    expect(find.text('Pausa de teste'), findsOneWidget);
    expect(camera.stoppedIds, [1]);
    expect(camera.disposedIds, [1]);
    expect(wakeCalls, [true, false]);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(camera.openedIds, [1]);

    await show(false, 0);
    expect(camera.openedIds, [1, 2]);
    expect(camera.streamingIds, [1, 2]);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(wakeCalls, [true, false, true, false]);
  });

  testWidgets(
      'treino mantém a câmara desligada por 60 s e abre a próxima série',
      (tester) async {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    const routine = PushUpRoutine(
      id: 'simulado',
      name: 'Duas séries de 10',
      sets: [10, 10],
      restSeconds: 60,
      description: '',
    );
    const completedRep = PushUpPoseResult(
      phase: PushUpPhase.top,
      confidence: .9,
      repCompleted: true,
      message: 'Teste',
    );
    camera.secondInitialization = Completer<void>();
    final feedback = _ReadyFeedback();
    var angle = 90.0;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
        detectorChannel,
        (call) async => call.method == 'vision#startPoseDetector'
            ? [_sidePose(angle)]
            : null);
    var time = DateTime.utc(2026, 12, 6);
    final finishes = <List<int>>[];
    late ValueChanged<PushUpPoseResult> reportPose;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WorkoutScreen(
          activeRoutine: routine,
          routines: const [routine],
          settings: AppSettings(
            countingMode: CountingMode.camera,
            soundMode: SoundMode.mute,
            vibrate: false,
          ),
          feedback: feedback,
          clock: () => time,
          onSelectRoutine: (_) {},
          onFinishWorkout: (sets, total, _) {
            expect(total, 20);
            finishes.add(sets);
          },
          cameraBuilder: (report, progress, paused) {
            reportPose = report;
            return CameraWorkoutScreen(
              onPoseResult: report,
              progress: progress,
              pausedContent: paused,
            );
          },
        ),
      ),
    ));
    await tester.tap(find.text('Contar com câmara'));
    await tester.pumpAndSettle();
    expect(camera.streamingIds, [1]);
    final first = reportPose;
    for (var rep = 0; rep < 10; rep++) {
      first(completedRep);
    }
    await tester.pumpAndSettle();
    expect(find.text('Série 1 concluída · 10 flexões'), findsOneWidget);
    expect(camera.stoppedIds, [1]);
    expect(camera.disposedIds, [1]);
    time = time.add(const Duration(seconds: 59));
    await tester.pump(const Duration(seconds: 59));
    expect(camera.openedIds, [1]);
    time = time.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(camera.openedIds, [1, 2]);
    expect(camera.streamingIds, [1]); // second camera is still opening
    expect(feedback.restAlerts, 0);
    expect(feedback.readyAlerts, 0);
    camera.secondInitialization!.complete();
    await tester.pumpAndSettle();
    expect(camera.streamingIds, [1, 2]);
    first(completedRep); // resultado atrasado da primeira série
    await tester.pump();
    expect(find.text('Série 2 de 2 · 0 / 10 repetições'), findsOneWidget);

    Future<void> sample(double value) async {
      angle = value;
      camera.emitFrame(2);
      await tester.pumpAndSettle();
    }

    await sample(90);
    expect(feedback.readyAlerts, 0); // streaming isn't the same as readiness
    await sample(172);
    expect(feedback.readyAlerts, 1);
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 170)));
    await sample(90);
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 170)));
    await sample(172);
    expect(feedback.readyAlerts, 1);
    expect(find.text('Série 2 de 2 · 1 / 10 repetições'), findsOneWidget);
    for (var rep = 0; rep < 9; rep++) {
      reportPose(completedRep);
    }
    await tester.pumpAndSettle();
    expect(finishes, [
      [10, 10]
    ]);
    expect(camera.openedIds, [1, 2]); // não abre uma terceira vez
    expect(camera.disposedIds, [1, 2]);
    await tester.pumpWidget(const SizedBox());
  });

  for (final delayOpening in [true, false]) {
    testWidgets(
        'interrupção depois do prazo da pausa exige retoma manual: abertura pendente=$delayOpening',
        (tester) async {
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      if (delayOpening) camera.secondInitialization = Completer<void>();
      const routine = PushUpRoutine(
        id: 'camera_interruption',
        name: 'Duas séries',
        sets: [1, 2],
        restSeconds: 60,
        description: '',
      );
      var clock = DateTime.utc(2026, 12, 7);
      var angle = 172.0;
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        detectorChannel,
        (call) async => call.method == 'vision#startPoseDetector'
            ? [_sidePose(angle)]
            : null,
      );
      final feedback = _ReadyFeedback();
      final finished = <List<int>>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: WorkoutScreen(
            activeRoutine: routine,
            routines: const [routine],
            settings: AppSettings(countingMode: CountingMode.camera),
            feedback: feedback,
            onSelectRoutine: (_) {},
            onFinishWorkout: (sets, _, __) => finished.add(sets),
            clock: () => clock,
          ),
        ),
      ));
      await tester.tap(find.text('Contar com câmara'));
      await tester.pumpAndSettle();

      Future<void> rep(int id) async {
        for (final value in [172.0, 90.0, 172.0]) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 175)));
          angle = value;
          camera.emitFrame(id);
          await tester.pumpAndSettle();
        }
      }

      await rep(1);
      expect(find.text('Série 1 concluída · 1 flexão'), findsOneWidget);
      clock = clock.add(const Duration(seconds: 60));
      await tester.pump(const Duration(seconds: 60));
      await tester.pumpAndSettle();
      expect(camera.openedIds, [1, 2]);
      expect(feedback.readyAlerts, 0);
      // The previous build still shows the new camera segment when these
      // events arrive. It must not reactivate based on that stale widget.
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      camera.secondInitialization?.complete();
      await tester.pumpAndSettle();
      expect(camera.openedIds, [1, 2]);
      expect(camera.disposedIds, [1, 2]);
      expect(find.text('Pausa concluída'), findsOneWidget);
      expect(find.text('Série 1 concluída · 1 flexão'), findsOneWidget);
      expect(feedback.readyAlerts, 0);
      expect(finished, isEmpty);
      await tester.tap(find.text('Iniciar próxima série com câmara'));
      await tester.pumpAndSettle();
      expect(camera.streamingIds.last, 3);
      expect(find.text('Série 2 de 2 · 0 / 2 repetições'), findsOneWidget);
      await rep(3);
      expect(find.text('Série 2 de 2 · 1 / 2 repetições'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }

  for (final ending in ['elapsed', 'skip', 'interrupted']) {
    testWidgets(
        'sem retoma automática: pausa $ending respeita o aviso e a lente',
        (tester) async {
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      const routine = PushUpRoutine(
        id: 'manual_camera_resume',
        name: 'Duas séries',
        sets: [1, 2],
        restSeconds: 60,
        description: '',
      );
      final feedback = _ReadyFeedback();
      var time = DateTime.utc(2026, 12, 6);
      late ValueChanged<PushUpPoseResult> reportPose;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: WorkoutScreen(
            activeRoutine: routine,
            routines: const [routine],
            settings: AppSettings(countingMode: CountingMode.camera),
            feedback: feedback,
            clock: () => time,
            onSelectRoutine: (_) {},
            onFinishWorkout: (_, __, ___) {},
            cameraBuilder: (report, progress, paused) {
              reportPose = report;
              return CameraWorkoutScreen(
                onPoseResult: report,
                progress: progress,
                pausedContent: paused,
              );
            },
          ),
        ),
      ));
      await tester.tap(find.text('Contar com câmara'));
      await tester.pumpAndSettle();
      reportPose(const PushUpPoseResult(
        phase: PushUpPhase.top,
        confidence: .9,
        repCompleted: true,
        message: 'Teste',
      ));
      await tester.pumpAndSettle();
      expect(camera.disposedIds, [1]);
      await tester.tap(find.text('Retomar câmara automaticamente'));
      await tester.pump();

      if (ending == 'skip') {
        await tester.tap(find.text('Saltar pausa'));
      } else {
        time = time.add(const Duration(seconds: 59));
        await tester.pump(const Duration(seconds: 59));
        expect(feedback.restAlerts, 0);
        expect(camera.openedIds, [1]);
        if (ending == 'interrupted') {
          binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
          await tester.pump();
          binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
          await tester.pump();
        }
        time = time.add(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pumpAndSettle();
      expect(find.text('Pausa concluída'), findsOneWidget);
      expect(camera.openedIds, [1]);
      expect(feedback.restAlerts, ending == 'elapsed' ? 1 : 0);
      expect(feedback.readyAlerts, 0);
      time = time.add(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));
      expect(feedback.restAlerts, ending == 'elapsed' ? 1 : 0);

      await tester.tap(find.text('Iniciar próxima série com câmara'));
      await tester.pumpAndSettle();
      expect(camera.streamingIds, [1, 2]);
      expect(feedback.readyAlerts, 0);
      reportPose(const PushUpPoseResult(
        phase: PushUpPhase.top,
        confidence: .9,
        repCompleted: false,
        readyAtTop: true,
        message: 'Teste',
      ));
      expect(feedback.readyAlerts, 1);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }

  testWidgets(
      'estimation is opt-in, preserves reps across gaps and clears on pause',
      (tester) async {
    var angle = 172.0;
    var elapsed = Duration.zero;
    var counted = 0;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
        detectorChannel,
        (call) async => call.method == 'vision#startPoseDetector'
            ? [_sidePose(angle)]
            : null);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(MaterialApp(
      home: CameraWorkoutScreen(
        frameElapsed: () => elapsed,
        onPoseResult: (result) {
          if (result.repCompleted) counted++;
        },
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Cadência estimada'), findsNothing);

    await tester.tap(find.byTooltip('Qualidade da câmara'));
    await tester.pumpAndSettle();
    final estimate = find.text('Estimar cadência pela câmara');
    final menuItem = find.ancestor(
        of: estimate,
        matching: find.byWidgetPredicate((w) => w is CheckedPopupMenuItem));
    await tester.ensureVisible(menuItem);
    await tester.pumpAndSettle();
    await tester.tap(menuItem);
    await tester.pumpAndSettle();

    Future<void> frame(double value, int delta) async {
      angle = value;
      elapsed += Duration(milliseconds: delta);
      camera.emitFrame(camera.streamingIds.last);
      await tester.pump();
      await tester.pump();
    }

    const wait = 'Cadência estimada: à espera de uma flexão bem acompanhada';
    const measured = 'Última flexão: cerca de 0,6 s · 7 fotogramas';
    await frame(172, 0);
    expect(find.text(wait), findsOneWidget);
    for (final value in [122.0, 120.0, 91.0, 136.0, 141.0, 172.0]) {
      await frame(value, 100);
    }
    expect(counted, 1);
    expect(find.text(measured), findsOneWidget);
    expect(find.textContaining('Ritmo sugerido:'), findsNothing);

    for (final (value, delta) in [
      (122.0, 100),
      (120.0, 100),
      (91.0, 320),
      (136.0, 100),
      (141.0, 100),
      (172.0, 100),
    ]) {
      await frame(value, delta);
    }
    expect(counted, 2);
    expect(find.text(measured), findsNothing);
    expect(find.text(wait), findsOneWidget);

    for (final value in [122.0, 120.0, 91.0, 136.0, 141.0, 172.0]) {
      await frame(value, 100);
    }
    expect(counted, 3);
    expect(find.text(measured), findsOneWidget);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    await frame(172, 100);
    expect(find.text(measured), findsNothing);
    expect(find.text(wait), findsOneWidget);
    expect(counted, 3);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  for (final seconds in [2, 3]) {
    testWidgets('guia de $seconds s espera pelo topo e não soma repetições',
        (tester) async {
      var angle = 90.0;
      var visible = true;
      var counted = 0;
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
          detectorChannel,
          (call) async => call.method == 'vision#startPoseDetector'
              ? visible
                  ? [_sidePose(angle)]
                  : <Object>[]
              : null);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(MaterialApp(
        home: CameraWorkoutScreen(
            suggestedDescentSeconds: seconds,
            onPoseResult: (result) {
              if (result.repCompleted) counted++;
            }),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining('Ritmo:'), findsNothing);
      await tester.tap(find.byTooltip('Qualidade da câmara'));
      await tester.pumpAndSettle();
      await tester.tap(find.ancestor(
        of: find.text('Guia visual de ritmo'),
        matching: find.byWidgetPredicate((widget) => widget is PopupMenuItem),
      ));
      await tester.pumpAndSettle();
      camera.emitFrame(1);
      await tester.pumpAndSettle();
      expect(find.text('Ritmo: à espera da posição inicial'), findsOneWidget);
      angle = 172;
      camera.emitFrame(1);
      await tester.pumpAndSettle();
      expect(find.text('Ritmo sugerido: Desce · $seconds s'), findsOneWidget);
      for (var frame = 0; frame < seconds * 4; frame++) {
        camera.emitFrame(1);
        await tester.pump();
        expect(find.text('Ritmo sugerido: Desce · $seconds s'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(find.text('Ritmo sugerido: Sobe · 1 s'), findsOneWidget);
      // The guide also stops when frames cease, even before the camera reports
      // a broken stream. It can restart if a valid starting pose returns.
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Ritmo: à espera da posição inicial'), findsOneWidget);
      camera.emitFrame(1);
      await tester.pumpAndSettle();
      expect(find.text('Ritmo sugerido: Desce · $seconds s'), findsOneWidget);
      visible = false;
      camera.emitFrame(1);
      await tester.pumpAndSettle();
      expect(find.text('Ritmo: à espera da posição inicial'), findsOneWidget);
      expect(counted, 0);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }

  testWidgets('diagnóstico só copia após confirmação e exclui dados pessoais',
      (tester) async {
    final clipboard = <String>[];
    binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(() => binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(MaterialApp(
      home: CameraWorkoutScreen(
        onPoseResult: (_) {},
        progress: (setNumber: 1, setCount: 2, accepted: 9, target: 10),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Testar enquadramento'));
    await tester.pumpAndSettle();
    camera.emitFrame(1, size: 320, height: 240);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final show = find.widgetWithText(TextButton, 'Ver diagnóstico');
    await tester.ensureVisible(show);
    await tester.pumpAndSettle();
    await tester.tap(show);
    await tester.pumpAndSettle();
    expect(find.text('Diagnóstico da câmara'), findsOneWidget);
    expect(clipboard, isEmpty);
    expect(find.byType(AlertDialog), findsOneWidget);
    final copy = find.widgetWithText(FilledButton, 'Copiar relatório');
    expect(copy.hitTestable(), findsOneWidget);
    expect(tester.getSize(copy).height, greaterThanOrEqualTo(48));
    await tester.tap(find.widgetWithText(TextButton, 'Fechar'));
    await tester.pumpAndSettle();
    expect(clipboard, isEmpty);

    await tester.tap(show);
    await tester.pumpAndSettle();
    final preview = tester
        .widget<Text>(
            find.textContaining('Flexões Pro | Diagnóstico da câmara v1'))
        .data;
    // Watchdog counters can tick while the preview is open. Copy what the
    // person reviewed, never a newly sampled replacement.
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(copy);
    await tester.pumpAndSettle();
    final report = clipboard.single;
    expect(report, preview);
    expect(report, contains('Lente: frontal'));
    expect(report, contains('Pré-visualização: 640 × 480'));
    expect(report, contains('Imagem para análise: 320 × 240'));
    expect(report, contains('Formato recebido: NV21'));
    expect(report, contains(RegExp(r'\d+ recebidas · \d+ analisadas')));
    expect(report, isNot(contains('fake')));
    expect(report, isNot(contains('repetições')));
    expect(report, isNot(contains('Série')));
    expect(find.text('Relatório copiado. Nada foi enviado pela app.'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('diagnostica permissão sem expor erros do plugin ou fingir cópia',
      (tester) async {
    camera.denyPermission = true;
    String? attempted;
    binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        attempted = (call.arguments as Map)['text'] as String;
        throw PlatformException(code: 'test-clipboard-error');
      }
      return null;
    });
    addTearDown(() => binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    await open(tester);
    expect(find.textContaining('não tem permissão'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Ver diagnóstico'));
    await tester.pumpAndSettle();
    expect(attempted, isNull);
    await tester.tap(find.widgetWithText(FilledButton, 'Copiar relatório'));
    await tester.pumpAndSettle();
    expect(attempted, contains('Estado: A câmara não tem permissão'));
    expect(attempted, contains('Último intervalo: ainda sem amostra'));
    expect(attempted, isNot(contains('private-native-error')));
    expect(find.text('Não foi possível copiar o relatório.'), findsOneWidget);
    expect(find.textContaining('Relatório copiado'), findsNothing);
    expect(find.text('Usar modo manual'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('reinicia a pré-visualização ao regressar de segundo plano', (
    tester,
  ) async {
    await open(tester);
    expect(find.byKey(const ValueKey('camera-1')), findsOneWidget);

    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('camera-1')), findsNothing);
    expect(find.text('Usar modo manual'), findsOneWidget);
    expect(camera.stoppedIds, [1]);
    expect(camera.disposedIds, [1]);

    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('camera-2')), findsOneWidget);
    expect(camera.streamingIds, [1, 2]);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(camera.disposedIds, [1, 2]);
    expect(wakeCalls, [true, false, true, false]);
  });

  testWidgets('liberta uma abertura tardia sem ativar o fluxo obsoleto', (
    tester,
  ) async {
    camera.firstInitialization = Completer<void>();
    await open(tester);
    expect(camera.openedIds, [1]);
    expect(camera.streamingIds, isEmpty);

    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(camera.openedIds, [1]);

    camera.firstInitialization!.complete();
    await tester.pumpAndSettle();
    expect(camera.disposedIds, [1]);
    expect(camera.openedIds, [1, 2]);
    expect(camera.streamingIds, [2]);
    expect(find.byKey(const ValueKey('camera-2')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(camera.disposedIds, [1, 2]);
  });

  testWidgets(
      'câmara lenta e laboratório mantêm a saída manual com texto a 200%',
      (tester) async {
    tester.view.physicalSize = const Size(640, 320);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(left: 26, bottom: 24);
    final semantics = tester.ensureSemantics();
    addTearDown(tester.view.resetPadding);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    camera.firstInitialization = Completer<void>();
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => CameraWorkoutScreen(
                    onPoseResult: (_) {},
                    progress: (
                      setNumber: 1,
                      setCount: 2,
                      accepted: 4,
                      target: 10
                    ),
                  ),
                )),
            child: const Text('Abrir câmara'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Abrir câmara'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    final manual = find.ancestor(
      of: find.text('Usar modo manual'),
      matching: find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
    );
    expect(tester.takeException(), isNull);
    expect(
      find.bySemanticsLabel('Série 1 de 2. 4 de 10 repetições'),
      findsOneWidget,
    );
    expect(manual.hitTestable(), findsOneWidget);
    expect(tester.getSize(manual).height, greaterThanOrEqualTo(48));

    camera.firstInitialization!.complete();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Testar enquadramento'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(manual.hitTestable(), findsOneWidget);
    expect(tester.getSize(manual).height, greaterThanOrEqualTo(48));
    expect(tester.getRect(manual).bottom, lessThanOrEqualTo(320 - 24));
    semantics.dispose();
    expect(tester.getRect(manual).left, greaterThanOrEqualTo(26));
    await tester.tap(manual);
    await tester.pumpAndSettle();
    expect(find.text('Abrir câmara').hitTestable(), findsOneWidget);
    expect(camera.disposedIds, [1]);
    expect(wakeCalls.last, isFalse);
  });

  testWidgets('uma abertura lenta mantém o modo manual como saída',
      (tester) async {
    camera.firstInitialization = Completer<void>();
    await open(tester);
    await tester.pump(const Duration(seconds: 9));
    expect(find.textContaining('abertura da câmara está a demorar'),
        findsOneWidget);
    expect(find.text('Usar modo manual'), findsOneWidget);
    expect(camera.streamingIds, isEmpty);
    expect(wakeCalls, [true, false]);
    camera.firstInitialization!.complete();
    await tester.pumpAndSettle();
    expect(camera.streamingIds, [1]);
    expect(wakeCalls, [true, false, true]);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('ignora uma deteção iniciada antes da pausa', (tester) async {
    final firstDetection = Completer<Object?>();
    int detections = 0;
    int published = 0;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(detectorChannel, (
      call,
    ) async {
      if (call.method != 'vision#startPoseDetector') return null;
      if (++detections == 1) return firstDetection.future;
      return <Object>[];
    });
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      MaterialApp(home: CameraWorkoutScreen(onPoseResult: (_) => published++)),
    );
    await tester.pumpAndSettle();
    camera.emitFrame(1);
    await tester.pump();
    expect(detections, 1);

    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(camera.streamingIds, [1, 2]);

    camera.emitFrame(2);
    await tester.pumpAndSettle();
    expect(detections, 2);
    expect(published, 1);
    firstDetection.complete(<Object>[]);
    await tester.pumpAndSettle();
    expect(published, 1);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('distingue imagem inválida de ausência de pessoa',
      (tester) async {
    await open(tester);
    for (var n = 0; n < 3; n++) {
      camera.emitFrame(1, invalid: true);
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(
        find.textContaining('Não consegui analisar a imagem'), findsOneWidget);
    camera.emitFrame(1);
    await tester.pumpAndSettle();
    expect(find.textContaining('cotovelo, pulso e anca'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('muda de lente e liberta a anterior', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Trocar de câmara'));
    await tester.pumpAndSettle();
    expect(camera.disposedIds, [1]);
    expect(camera.streamingIds, [1, 2]);
    expect(find.byKey(const ValueKey('camera-2')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('conta uma flexão por fotogramas sem o tornozelo visível',
      (tester) async {
    var counted = 0;
    var elbowAngle = 172.0;
    Map<String, num> landmark(int type, double x, double y) =>
        {'type': type, 'x': x, 'y': y, 'z': 0.0, 'likelihood': .9};
    binding.defaultBinaryMessenger.setMockMethodCallHandler(detectorChannel,
        (call) async {
      if (call.method != 'vision#startPoseDetector') return null;
      final radians = elbowAngle * math.pi / 180;
      return [
        [
          landmark(11, 90, 70),
          landmark(13, 90, 100),
          landmark(
              15, 90 + math.sin(radians) * 35, 100 - math.cos(radians) * 35),
          landmark(23, 160, 80),
        ],
      ];
    });
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(MaterialApp(
      home: CameraWorkoutScreen(
        onPoseResult: (result) {
          if (result.repCompleted) counted++;
        },
      ),
    ));
    await tester.pumpAndSettle();
    camera.emitFrame(1);
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Posição inicial detetada'), findsOneWidget);
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 170)));
    elbowAngle = 88;
    camera.emitFrame(1);
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Amplitude detetada'), findsOneWidget);
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 170)));
    elbowAngle = 172;
    camera.emitFrame(1);
    await tester.pump();
    await tester.pump();
    expect(counted, 1);
    expect(find.text('1 flexão nesta câmara'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('explica amplitude e perda de enquadramento sem somar flexões',
      (tester) async {
    var counted = 0;
    var elbowAngle = 172.0;
    var visible = true;
    Map<String, num> landmark(int type, double x, double y) =>
        {'type': type, 'x': x, 'y': y, 'z': 0.0, 'likelihood': .9};
    binding.defaultBinaryMessenger.setMockMethodCallHandler(detectorChannel,
        (call) async {
      if (call.method != 'vision#startPoseDetector') return null;
      if (!visible) return <Object>[];
      final radians = elbowAngle * math.pi / 180;
      return [
        [
          landmark(11, 90, 70),
          landmark(13, 90, 100),
          landmark(
              15, 90 + math.sin(radians) * 35, 100 - math.cos(radians) * 35),
          landmark(23, 160, 80),
        ],
      ];
    });
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(MaterialApp(
      home: CameraWorkoutScreen(
        onPoseResult: (result) {
          if (result.repCompleted) counted++;
        },
      ),
    ));
    await tester.pumpAndSettle();
    Future<void> sample(double angle) async {
      elbowAngle = angle;
      camera.emitFrame(1);
      await tester.pumpAndSettle();
    }

    await sample(172);
    await sample(120);
    expect(find.text('Descida'), findsOneWidget);
    expect(find.text('Posição mais baixa não detetada'), findsNothing);
    await sample(172);
    expect(find.text('Posição mais baixa não detetada'), findsOneWidget);
    await sample(172); // The next normal frame must not erase the explanation.
    expect(find.text('Posição mais baixa não detetada'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Posição mais baixa não detetada'), findsNothing);

    await sample(120);
    visible = false;
    await sample(90);
    expect(find.text('Enquadramento incerto'), findsOneWidget);
    visible = true;
    await sample(172);
    expect(find.text('Perdi o enquadramento durante a flexão'), findsOneWidget);
    expect(find.text('Posição mais baixa não detetada'), findsNothing);
    expect(find.text('0 flexões nesta câmara'), findsOneWidget);
    expect(counted, 0);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('pede HD, mostra a resolução efetiva e permite modo fluido',
      (tester) async {
    await open(tester);
    expect(camera.presets, [ResolutionPreset.high]);
    expect(find.text('Pré-visualização: 640 × 480'), findsOneWidget);
    await tester.tap(find.byTooltip('Qualidade da câmara'));
    await tester.pumpAndSettle();
    await tester.tap(find.ancestor(
      of: find.text('Mais fluida'),
      matching: find.byWidgetPredicate((widget) => widget is PopupMenuItem),
    ));
    await tester.pumpAndSettle();
    expect(camera.presets, [ResolutionPreset.high, ResolutionPreset.medium]);
    expect(camera.disposedIds, [1]);
    expect(wakeCalls, [true]);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(wakeCalls, [true, false]);
  });

  testWidgets('usa o perfil médio se o dispositivo recusar HD', (tester) async {
    camera.rejectHd = true;
    await open(tester);
    expect(camera.presets, [ResolutionPreset.high, ResolutionPreset.medium]);
    expect(camera.streamingIds, [2]);
    expect(find.byKey(const ValueKey('camera-2')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(wakeCalls, [true, false]);
  });

  testWidgets('reinicia após ausência de imagem sem desligar o ecrã',
      (tester) async {
    await open(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.textContaining('não enviou imagem'), findsOneWidget);
    await tester.tap(find.text('Reiniciar câmara'));
    await tester.pumpAndSettle();
    expect(camera.streamingIds, [1, 2]);
    expect(wakeCalls, [true]);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('reiniciar abandona uma inferência que deixou de responder',
      (tester) async {
    final stuck = Completer<Object?>();
    var called = 0;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(detectorChannel,
        (call) async {
      if (call.method != 'vision#startPoseDetector') return null;
      if (++called == 1) return stuck.future;
      return <Object>[];
    });
    await open(tester);
    camera.emitFrame(1);
    await tester.pump();
    expect(called, 1);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    await tester.tap(find.text('Reiniciar câmara'));
    await tester.pumpAndSettle();
    camera.emitFrame(2);
    await tester.pumpAndSettle();
    expect(called, 2);
    expect(find.textContaining('cotovelo, pulso e anca'), findsOneWidget);
    stuck.complete(<Object>[]);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('a chegada de frames não mascara análise bloqueada ou cria fila',
      (tester) async {
    final stuck = Completer<Object?>();
    var called = 0;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(detectorChannel,
        (call) async {
      if (call.method != 'vision#startPoseDetector') return null;
      return ++called == 1 ? stuck.future : <Object>[];
    });
    await open(tester);
    for (var second = 0; second < 5; second++) {
      camera.emitFrame(1);
      camera.emitFrame(1);
      await tester.pump(const Duration(seconds: 1));
    }
    expect(called, 1);
    expect(
        find.textContaining('a análise deixou de responder'), findsOneWidget);
    expect(find.textContaining('não enviou imagem'), findsNothing);
    stuck.complete(<Object>[]);
    await tester.pumpAndSettle();
    expect(called, 1); // No old frame runs after the current inference returns.
    camera.emitFrame(1);
    await tester.pumpAndSettle();
    expect(called, 2);
    expect(find.textContaining('a análise deixou de responder'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('laboratório distingue preview HD e análise mais leve',
      (tester) async {
    camera.previewWidth = 1280;
    camera.previewHeight = 720;
    Map<Object?, Object?>? imageData;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(detectorChannel,
        (call) async {
      if (call.method != 'vision#startPoseDetector') return null;
      imageData = (call.arguments as Map)['imageData'] as Map<Object?, Object?>;
      return <Object>[];
    });
    await open(tester);
    expect(camera.formats, [ImageFormatGroup.yuv420]);
    await tester.tap(find.byTooltip('Qualidade da câmara'));
    await tester.pumpAndSettle();
    await tester.tap(find.ancestor(
      of: find.text('Análise mais leve'),
      matching: find.byWidgetPredicate((widget) => widget is PopupMenuItem),
    ));
    await tester.pumpAndSettle();
    expect(camera.formats, [ImageFormatGroup.yuv420, ImageFormatGroup.nv21]);
    expect(camera.presets, [ResolutionPreset.high, ResolutionPreset.high]);
    await tester.tap(find.byTooltip('Testar enquadramento'));
    await tester.pumpAndSettle();
    camera.emitFrame(2, size: 640, height: 360, light: 150);
    await tester.pumpAndSettle();
    expect(find.text('Pré-visualização: 1280 × 720'), findsOneWidget);
    expect(find.text('Imagem para análise: 640 × 360'), findsOneWidget);
    expect((imageData!['bytes'] as Uint8List).length, 345600);
    final metadata = imageData!['metadata'] as Map;
    expect(metadata['width'], 640);
    expect(metadata['height'], 360);
    expect(metadata['bytes_per_row'], 640);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(camera.disposedIds, [1, 2]);
  });

  testWidgets('mantém a pré-visualização HD se a análise leve falhar',
      (tester) async {
    camera.rejectLight = true;
    await open(tester);
    await tester.tap(find.byTooltip('Qualidade da câmara'));
    await tester.pumpAndSettle();
    await tester.tap(find.ancestor(
      of: find.text('Análise mais leve'),
      matching: find.byWidgetPredicate((widget) => widget is PopupMenuItem),
    ));
    await tester.pumpAndSettle();
    expect(camera.formats, [
      ImageFormatGroup.yuv420,
      ImageFormatGroup.nv21,
      ImageFormatGroup.yuv420,
    ]);
    expect(camera.presets, List.filled(3, ResolutionPreset.high));
    expect(camera.streamingIds, [1, 3]);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(camera.disposedIds, [1, 2, 3]);
  });

  testWidgets('laboratório mostra a câmara real sem alimentar a contagem',
      (tester) async {
    var publications = 0;
    var wristX = 142.0;
    var hipX = 175.0; // initially too small in the oriented frame
    binding.defaultBinaryMessenger.setMockMethodCallHandler(detectorChannel,
        (call) async {
      if (call.method != 'vision#startPoseDetector') return null;
      Map<String, num> point(int type, double x, double y) =>
          {'type': type, 'x': x, 'y': y, 'z': 0.0, 'likelihood': .9};
      return [
        [
          point(11, 140, 150),
          point(13, 140, 170),
          point(15, wristX, 195),
          point(23, hipX, 160)
        ]
      ];
    });
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(MaterialApp(
      home: CameraWorkoutScreen(onPoseResult: (_) => publications++),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Testar enquadramento'));
    await tester.pumpAndSettle();
    Future<void> frames(int session, int count, int light) async {
      for (var frame = 0; frame < count; frame++) {
        camera.emitFrame(session, size: 640, height: 480, light: light);
        await tester.pumpAndSettle();
      }
    }

    await frames(1, 2, 15);
    expect(find.textContaining('Pareces longe'), findsNothing);
    await frames(1, 1, 15);
    expect(find.text('Laboratório de câmara'), findsOneWidget);
    expect(find.textContaining('Imagem escura'), findsOneWidget);
    expect(find.textContaining('Lente frontal'), findsOneWidget);
    expect(find.text('Pré-visualização: 640 × 480'), findsOneWidget);
    expect(find.text('Imagem para análise: 640 × 480'), findsOneWidget);
    expect(find.textContaining('Pareces longe'), findsOneWidget);
    hipX = 285;
    wristX = 4;
    await frames(1, 3, 15);
    expect(find.textContaining('junto à margem'), findsOneWidget);
    wristX = 142;
    await frames(1, 3, 15);
    expect(find.textContaining('Tronco próximo da horizontal'), findsOneWidget);
    expect(publications, 0);

    await tester.tap(find.byTooltip('Trocar de câmara'));
    await tester.pumpAndSettle();
    camera.orientations.add(
        const DeviceOrientationChangedEvent(DeviceOrientation.landscapeRight));
    await tester.pump();
    await frames(2, 1, 100);
    expect(find.textContaining('Tronco próximo da horizontal'), findsNothing);
    expect(find.textContaining('Lente traseira'), findsOneWidget);
    expect(find.textContaining('horizontal à direita'), findsOneWidget);
    expect(find.textContaining('não parece escura'), findsOneWidget);
    expect(publications, 0);
    await tester.tap(find.byTooltip('Voltar à contagem'));
    await tester.pumpAndSettle();
    await frames(2, 1, 100);
    expect(publications, 1);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
