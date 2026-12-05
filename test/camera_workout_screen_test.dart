import 'dart:async';
import 'dart:typed_data';

// The platform interface is used only to replace the device plugin in tests.
// ignore: depend_on_referenced_packages
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flexoes_pro/screens/camera_workout_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';

class _FakeCamera extends CameraPlatform {
  final disposedIds = <int>[];
  final streamingIds = <int>[];
  final stoppedIds = <int>[];
  final openedIds = <int>[];
  final _frames = <int, StreamController<CameraImageData>>{};
  Completer<void>? firstInitialization;

  @override
  Future<List<CameraDescription>> availableCameras() async => const [
        CameraDescription(
          name: 'fake',
          lensDirection: CameraLensDirection.front,
          sensorOrientation: 90,
        ),
      ];

  @override
  Future<int> createCameraWithSettings(
    CameraDescription cameraDescription,
    MediaSettings mediaSettings,
  ) async {
    final id = openedIds.length + 1;
    openedIds.add(id);
    return id;
  }

  @override
  Future<void> initializeCamera(
    int cameraId, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {
    if (cameraId == 1) await firstInitialization?.future;
  }

  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) =>
      Stream.value(
        CameraInitializedEvent(
          cameraId,
          640,
          480,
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
      const Stream.empty();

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

  void emitFrame(int cameraId) => _frames[cameraId]!.add(
        CameraImageData(
          format: const CameraImageFormat(ImageFormatGroup.nv21, raw: 17),
          planes: [CameraImagePlane(bytes: Uint8List(24), bytesPerRow: 4)],
          height: 4,
          width: 4,
        ),
      );

  @override
  Widget buildPreview(int cameraId) =>
      SizedBox(key: ValueKey('camera-$cameraId'));

  @override
  Future<void> dispose(int cameraId) async {
    disposedIds.add(cameraId);
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const detectorChannel = MethodChannel('google_mlkit_pose_detector');
  late CameraPlatform previousPlatform;
  late _FakeCamera camera;

  setUp(() {
    previousPlatform = CameraPlatform.instance;
    camera = _FakeCamera();
    CameraPlatform.instance = camera;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      detectorChannel,
      (_) async => null,
    );
  });

  tearDown(() {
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

    firstDetection.complete(<Object>[]);
    await tester.pump();
    expect(published, 0);
    camera.emitFrame(2);
    await tester.pumpAndSettle();
    expect(detections, 2);
    expect(published, 1);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
