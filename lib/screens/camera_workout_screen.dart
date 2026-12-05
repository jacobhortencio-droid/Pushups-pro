import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import '../core/theme/app_theme.dart';
import '../core/workout/pose_camera_image.dart';
import '../core/workout/push_up_pose_counter.dart';
import '../core/workout/push_up_pose_geometry.dart';

class CameraWorkoutScreen extends StatefulWidget {
  final ValueChanged<PushUpPoseResult> onPoseResult;

  const CameraWorkoutScreen({super.key, required this.onPoseResult});

  @override
  State<CameraWorkoutScreen> createState() => _CameraWorkoutScreenState();
}

class _CameraWorkoutScreenState extends State<CameraWorkoutScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  late final PoseDetector _detector;
  final _counter = PushUpPoseCounter();
  final _geometry = PushUpPoseGeometry();
  List<CameraDescription> _cameras = const [];
  CameraDescription? _preferredCamera;
  Timer? _frameWatchdog;
  DeviceOrientation? _lastOrientation;
  int _reps = 0;
  int _frameFailures = 0;
  final _frameClock = Stopwatch()..start();
  final _frameEpoch = DateTime.utc(2000);
  Future<void> _cameraOperations = Future<void>.value();
  Future<void>? _inference;
  int _generation = 0;
  bool _foreground = false;
  bool _disposed = false;
  String _status = 'A iniciar câmara…';
  static const _initialResult = PushUpPoseResult(
    phase: PushUpPhase.unknown,
    confidence: 0,
    repCompleted: false,
    message: 'A preparar a análise de movimento…',
  );
  PushUpPoseResult _lastResult = _initialResult;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _detector = PoseDetector(
      options: PoseDetectorOptions(mode: PoseDetectionMode.stream),
    );
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == null || state == AppLifecycleState.resumed) {
      _resumeCamera();
    }
  }

  bool _isCurrent(int generation) =>
      mounted && !_disposed && _foreground && generation == _generation;

  void _enqueueCameraOperation(Future<void> Function() operation) {
    _cameraOperations = _cameraOperations.then((_) => operation()).catchError((
      Object error,
      StackTrace stackTrace,
    ) {
      // A failed cleanup must not prevent a new foreground session.
      debugPrint('Falha no ciclo de vida da câmara: ${error.runtimeType}');
    });
  }

  void _resumeCamera() {
    if (_foreground || _disposed) return;
    _foreground = true;
    final generation = ++_generation;
    setState(() => _status = 'A iniciar câmara…');
    _enqueueCameraOperation(() => _initCamera(generation));
  }

  Future<void> _initCamera(int generation) async {
    if (!_isCurrent(generation)) return;
    CameraController? pending;
    try {
      final cameras = await availableCameras();
      if (!_isCurrent(generation)) return;
      if (cameras.isEmpty) throw StateError('Nenhuma câmara encontrada');
      _cameras = cameras;
      final camera = cameras.firstWhere(
        (c) => c.name == _preferredCamera?.name,
        orElse: () => cameras.firstWhere(
          (c) => c.lensDirection == CameraLensDirection.front,
          orElse: () => cameras.first,
        ),
      );
      _preferredCamera = camera;
      final android = defaultTargetPlatform == TargetPlatform.android;
      final controller = CameraController(
        camera,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup:
            android ? ImageFormatGroup.yuv420 : ImageFormatGroup.bgra8888,
      );
      pending = controller;
      await controller.initialize();
      if (!_isCurrent(generation)) return;
      await controller.startImageStream(
        (image) => _onFrame(image, controller, generation),
      );
      if (!_isCurrent(generation)) return;
      setState(() => _controller = controller);
      _armFrameWatchdog(generation);
      pending = null;
    } catch (_) {
      if (_isCurrent(generation)) {
        setState(() => _status =
            'Câmara indisponível. Confirma a permissão ou usa o modo manual.');
      }
    } finally {
      await _releaseController(pending);
    }
  }

  void _onFrame(
    CameraImage image,
    CameraController controller,
    int generation,
  ) {
    if (!_isCurrent(generation) ||
        !identical(controller, _controller) ||
        _inference != null) {
      return;
    }
    _armFrameWatchdog(generation);
    final orientation = controller.value.deviceOrientation;
    if (orientation != _lastOrientation) {
      _lastOrientation = orientation;
      _counter.reset();
      _geometry.reset();
    }
    final at = _frameEpoch.add(_frameClock.elapsed);
    _inference = _analyzeFrame(
      image,
      controller,
      orientation,
      generation,
      at,
    ).whenComplete(() => _inference = null);
  }

  Future<void> _analyzeFrame(
    CameraImage image,
    CameraController controller,
    DeviceOrientation orientation,
    int generation,
    DateTime at,
  ) async {
    try {
      final input = poseCameraImage(
        image,
        controller.description,
        orientation,
        android: defaultTargetPlatform == TargetPlatform.android,
      );
      if (input == null) {
        if (_frameFailures == 0 && _isCurrent(generation)) {
          final layout = image.planes
              .map(
                (plane) =>
                    '${plane.bytesPerRow}/${plane.bytesPerPixel}/${plane.bytes.length}',
              )
              .join(',');
          debugPrint('FlexPose: rejected ${image.format.group.name} '
              '${image.width}x${image.height} [$layout]');
        }
        _frameError(at, generation);
        return;
      }
      final poses = await _detector.processImage(input);
      if (!mounted ||
          !_isCurrent(generation) ||
          ModalRoute.of(context)?.isCurrent == false) {
        return;
      }
      _frameFailures = 0;
      final sample = poses.isEmpty ? null : _geometry.sample(poses.first, at);
      final result = sample == null
          ? _counter.trackingUnavailable(at)
          : _counter.add(sample);
      _publishResult(result, generation);
    } catch (error) {
      if (_frameFailures == 0 && _isCurrent(generation)) {
        final code =
            error is PlatformException ? error.code : error.runtimeType;
        debugPrint('FlexPose: analysis failed ($code)');
      }
      _frameError(at, generation);
    }
  }

  void _frameError(DateTime at, int generation) {
    if (!_isCurrent(generation)) return;
    final tracking = _counter.trackingUnavailable(at);
    if (++_frameFailures < 3) return;
    _publishResult(
      PushUpPoseResult(
        phase: tracking.phase,
        confidence: 0,
        repCompleted: false,
        message:
            'Não consegui analisar a imagem. Experimenta trocar de câmara.',
      ),
      generation,
    );
  }

  void _armFrameWatchdog(int generation) {
    _frameWatchdog?.cancel();
    _frameWatchdog = Timer(const Duration(seconds: 4), () {
      final at = _frameEpoch.add(_frameClock.elapsed);
      if (_isCurrent(generation) && _frameFailures == 0) {
        debugPrint('FlexPose: no completed camera frame in four seconds');
      }
      _frameFailures = 2;
      _frameError(at, generation);
    });
  }

  void _publishResult(PushUpPoseResult result, int generation) {
    if (!_isCurrent(generation) || ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    final last = _lastResult;
    if (result.repCompleted ||
        result.phase != last.phase ||
        result.message != last.message ||
        result.confidence != last.confidence) {
      setState(() {
        _lastResult = result;
        if (result.repCompleted) _reps++;
      });
    }
    widget.onPoseResult(result);
  }

  void _switchCamera() {
    if (!_foreground || _cameras.length < 2) return;
    final current = _controller;
    if (current == null) return;
    _preferredCamera = _cameras.firstWhere(
      (c) => c.lensDirection != current.description.lensDirection,
      orElse: () =>
          _cameras.firstWhere((c) => c.name != current.description.name),
    );
    _frameWatchdog?.cancel();
    _counter.reset();
    _geometry.reset();
    _lastOrientation = null;
    _frameFailures = 0;
    final generation = ++_generation;
    setState(() {
      _controller = null;
      _lastResult = _initialResult;
      _status = 'A trocar de câmara…';
    });
    _enqueueCameraOperation(() async {
      await _releaseController(current);
      await _initCamera(generation);
    });
  }

  Future<void> _releaseController(CameraController? controller) async {
    if (controller == null) return;
    try {
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
    } finally {
      await controller.dispose();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _resumeCamera();
      return;
    }
    if (!_foreground) return;
    _foreground = false;
    ++_generation;
    _frameWatchdog?.cancel();
    _counter.reset();
    _geometry.reset();
    _lastOrientation = null;
    _frameFailures = 0;
    final controller = _controller;
    setState(() {
      _controller = null;
      _lastResult = _initialResult;
      _status = 'Câmara em pausa';
    });
    _enqueueCameraOperation(() => _releaseController(controller));
  }

  @override
  void dispose() {
    _disposed = true;
    _foreground = false;
    ++_generation;
    _frameClock.stop();
    _frameWatchdog?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    final controller = _controller;
    _controller = null;
    _enqueueCameraOperation(() async {
      try {
        await _releaseController(controller);
      } finally {
        await _inference;
        await _detector.close();
      }
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Contagem inteligente'),
        actions: [
          if (controller != null && _cameras.length > 1)
            IconButton(
              tooltip: 'Trocar de câmara',
              onPressed: _switchCamera,
              icon: const Icon(Icons.cameraswitch_outlined),
            ),
        ],
      ),
      body: controller?.value.isInitialized == true
          ? Stack(children: [
              Positioned.fill(child: Center(child: CameraPreview(controller!))),
              _hud(),
            ])
          : Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.videocam_off_outlined, size: 56),
                  const SizedBox(height: 16),
                  Text(_status, textAlign: TextAlign.center),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.touch_app),
                      label: const Text('Usar modo manual')),
                ]),
              ),
            ),
    );
  }

  Widget _hud() => Positioned(
        left: 12,
        right: 12,
        bottom: 12,
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.49,
            ),
            child: Card(
              margin: EdgeInsets.zero,
              color: AppColors.surface.withValues(alpha: 0.96),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '$_reps ${_reps == 1 ? 'flexão nesta câmara' : 'flexões nesta câmara'}',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _lastResult.confidence <= 0
                          ? 'Enquadramento'
                          : switch (_lastResult.phase) {
                              PushUpPhase.unknown => 'Enquadramento',
                              PushUpPhase.top => 'Posição superior',
                              PushUpPhase.descending => 'Descida',
                              PushUpPhase.bottom => 'Posição inferior',
                              PushUpPhase.ascending => 'Subida',
                            },
                      style: const TextStyle(
                          color: AppColors.violet, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 5),
                    Text(_lastResult.message,
                        style: const TextStyle(color: AppColors.text)),
                    if (_lastResult.confidence <= 0)
                      const Padding(
                        padding: EdgeInsets.only(top: 4),
                        child: Text(
                          'Apoia o telemóvel de lado. Se precisares de mais espaço, roda-o na horizontal.',
                          style: TextStyle(color: AppColors.text),
                        ),
                      ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: _lastResult.confidence.clamp(0.0, 1.0),
                      semanticsLabel: 'Confiança do enquadramento',
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => Navigator.maybePop(context),
                        icon: const Icon(Icons.touch_app_outlined),
                        label: const Text('Usar modo manual'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}
