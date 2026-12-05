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
import '../services/screen_awake.dart';

enum _CameraQuality {
  sharp('Mais nítida', ResolutionPreset.high),
  smooth('Mais fluida', ResolutionPreset.medium);

  const _CameraQuality(this.label, this.preset);
  final String label;
  final ResolutionPreset preset;
}

class CameraWorkoutScreen extends StatefulWidget {
  final ValueChanged<PushUpPoseResult> onPoseResult;

  const CameraWorkoutScreen({super.key, required this.onPoseResult});

  @override
  State<CameraWorkoutScreen> createState() => _CameraWorkoutScreenState();
}

class _CameraWorkoutScreenState extends State<CameraWorkoutScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  PoseDetector _detector = _newDetector();
  final _counter = PushUpPoseCounter();
  final _geometry = PushUpPoseGeometry();
  List<CameraDescription> _cameras = const [];
  CameraDescription? _preferredCamera;
  Timer? _frameWatchdog;
  DeviceOrientation? _lastOrientation;
  int _reps = 0;
  int _frameFailures = 0;
  bool _holdingScreen = false;
  bool _recoveryAvailable = false;
  _CameraQuality _quality = _CameraQuality.sharp;
  _CameraQuality _activeQuality = _CameraQuality.sharp;
  int _hudConfidence = 0;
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
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == null || state == AppLifecycleState.resumed) {
      _resumeCamera();
    }
  }

  static PoseDetector _newDetector() => PoseDetector(
        options: PoseDetectorOptions(mode: PoseDetectionMode.stream),
      );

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
    _setScreenAwake(true);
    final generation = ++_generation;
    setState(() => _status = 'A iniciar câmara…');
    _enqueueCameraOperation(() => _initCamera(generation));
  }

  void _setScreenAwake(bool value) {
    if (_holdingScreen == value) return;
    _holdingScreen = value;
    unawaited(ScreenAwake.set(ScreenAwakeScope.camera, value));
  }

  static bool _isPermissionError(Object error) =>
      error is CameraException &&
      (error.code.contains('AccessDenied') ||
          error.code.contains('AccessRestricted'));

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
      final quality = _quality;
      for (final attempt in [
        quality,
        if (quality != _CameraQuality.smooth) _CameraQuality.smooth,
      ]) {
        final controller = CameraController(
          camera,
          attempt.preset,
          enableAudio: false,
          imageFormatGroup:
              android ? ImageFormatGroup.yuv420 : ImageFormatGroup.bgra8888,
        );
        pending = controller;
        try {
          await controller.initialize();
          if (!_isCurrent(generation)) return;
          await controller.startImageStream(
            (image) => _onFrame(image, controller, generation),
          );
          if (!_isCurrent(generation)) return;
          setState(() {
            _controller = controller;
            _activeQuality = attempt;
          });
          _armFrameWatchdog(generation);
          pending = null;
          return;
        } catch (error) {
          if (!_isCurrent(generation) ||
              _isPermissionError(error) ||
              attempt == _CameraQuality.smooth) {
            rethrow;
          }
          pending = null;
          await _releaseController(controller);
          if (!_isCurrent(generation)) return;
        }
      }
    } catch (_) {
      if (_isCurrent(generation)) {
        _setScreenAwake(false);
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
    final inference = _analyzeFrame(
      image,
      controller,
      orientation,
      generation,
      at,
    );
    _inference = inference;
    unawaited(inference.whenComplete(() {
      if (identical(_inference, inference)) _inference = null;
    }));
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
    if (!_recoveryAvailable) setState(() => _recoveryAvailable = true);
    _publishResult(
      PushUpPoseResult(
        phase: tracking.phase,
        confidence: 0,
        repCompleted: false,
        message: 'Não consegui analisar a imagem. Podes reiniciar a câmara.',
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
    // Confidence jitter alone should not rebuild the camera for every frame.
    final confidence = (result.confidence.clamp(0.0, 1.0) * 10).round();
    final recovered = _recoveryAvailable && _frameFailures == 0;
    if (result.repCompleted ||
        recovered ||
        result.phase != last.phase ||
        result.message != last.message ||
        confidence != _hudConfidence) {
      setState(() {
        _lastResult = result;
        _hudConfidence = confidence;
        if (recovered) _recoveryAvailable = false;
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
    _restartCamera('A trocar de câmara…');
  }

  void _changeQuality(_CameraQuality value) {
    if (!_foreground || _controller == null || _activeQuality == value) return;
    _quality = value;
    _restartCamera('A ajustar a qualidade…');
  }

  void _clearFrameState() {
    _frameWatchdog?.cancel();
    _counter.reset();
    _geometry.reset();
    _lastOrientation = null;
    _frameFailures = 0;
    _hudConfidence = 0;
    _recoveryAvailable = false;
  }

  void _restartCamera(String status) {
    final controller = _controller;
    if (!_foreground || controller == null) return;
    // A native call can stall. Retire that detector so a manual restart
    // can use a fresh one rather than waiting forever for the old callback.
    if (_recoveryAvailable && _inference != null) {
      final oldDetector = _detector;
      final oldInference = _inference;
      _detector = _newDetector();
      _inference = null;
      unawaited(_closeDetector(oldDetector, oldInference));
    }
    _clearFrameState();
    final generation = ++_generation;
    setState(() {
      _controller = null;
      _lastResult = _initialResult;
      _status = status;
    });
    _enqueueCameraOperation(() async {
      await _releaseController(controller);
      await _initCamera(generation);
    });
  }

  Future<void> _closeDetector(
    PoseDetector detector,
    Future<void>? pending,
  ) async {
    try {
      await pending?.timeout(const Duration(seconds: 2));
    } on TimeoutException {
      // Closing cancels/abandons the stuck native detector.
    }
    try {
      await detector.close().timeout(const Duration(seconds: 2));
    } catch (error) {
      debugPrint('FlexPose: detector cleanup (${error.runtimeType})');
    }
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
    _setScreenAwake(false);
    ++_generation;
    _clearFrameState();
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
    _setScreenAwake(false);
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
        await _closeDetector(_detector, _inference);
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
          if (controller != null)
            PopupMenuButton<_CameraQuality>(
              tooltip: 'Qualidade da câmara',
              icon: const Icon(Icons.hd_outlined),
              onSelected: _changeQuality,
              itemBuilder: (_) => [
                for (final quality in _CameraQuality.values)
                  CheckedPopupMenuItem(
                    value: quality,
                    checked: quality == _activeQuality,
                    child: Text(quality.label),
                  ),
              ],
            ),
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
              _hud(controller.value.previewSize),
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

  Widget _hud(Size? previewSize) => Positioned(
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
                    if (previewSize != null)
                      Text(
                        'Pré-visualização: ${previewSize.width.round()} × ${previewSize.height.round()}',
                        style: Theme.of(context).textTheme.bodySmall,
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
                      value: _hudConfidence / 10,
                      semanticsLabel: 'Confiança do enquadramento',
                    ),
                    if (_recoveryAvailable)
                      TextButton.icon(
                        onPressed: () => _restartCamera('A reiniciar câmara…'),
                        icon: const Icon(Icons.refresh),
                        label: const Text('Reiniciar câmara'),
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
