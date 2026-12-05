import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import '../core/theme/app_theme.dart';
import '../core/workout/push_up_pose_counter.dart';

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
  final _frameClock = Stopwatch()..start();
  final _frameEpoch = DateTime.utc(2000);
  Future<void> _cameraOperations = Future<void>.value();
  Future<void>? _inference;
  int _generation = 0;
  bool _foreground = false;
  bool _disposed = false;
  String _status = 'A iniciar câmera…';
  static const _initialResult = PushUpPoseResult(
    phase: PushUpPhase.unknown,
    confidence: 0,
    repCompleted: false,
    message: 'Coloque-se de lado a cerca de 2 metros',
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
      debugPrint('Falha no ciclo de vida da câmera: ${error.runtimeType}');
    });
  }

  void _resumeCamera() {
    if (_foreground || _disposed) return;
    _foreground = true;
    final generation = ++_generation;
    setState(() => _status = 'A iniciar câmera…');
    _enqueueCameraOperation(() => _initCamera(generation));
  }

  Future<void> _initCamera(int generation) async {
    if (!_isCurrent(generation)) return;
    CameraController? pending;
    try {
      final cameras = await availableCameras();
      if (!_isCurrent(generation)) return;
      if (cameras.isEmpty) throw StateError('Nenhuma câmera encontrada');
      final camera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        camera,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.nv21,
      );
      pending = controller;
      await controller.initialize();
      if (!_isCurrent(generation)) return;
      await controller.startImageStream(
        (image) => _onFrame(image, controller, generation),
      );
      if (!_isCurrent(generation)) return;
      setState(() => _controller = controller);
      pending = null;
    } catch (_) {
      if (_isCurrent(generation)) {
        setState(
          () => _status =
              'Câmera indisponível. Verifique a permissão ou use o modo manual.',
        );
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
    final at = _frameEpoch.add(_frameClock.elapsed);
    _inference = _analyzeFrame(
      image,
      controller,
      generation,
      at,
    ).whenComplete(() => _inference = null);
  }

  Future<void> _analyzeFrame(
    CameraImage image,
    CameraController controller,
    int generation,
    DateTime at,
  ) async {
    try {
      // The bundled Android camera adapter converts YUV to packed NV21.
      // Do not concatenate unexpected planes and label them as valid NV21.
      if (image.format.group != ImageFormatGroup.nv21 ||
          image.planes.length != 1) {
        _publishResult(_counter.trackingUnavailable(at), generation);
        return;
      }
      final plane = image.planes.single;
      final rotation = _rotation(controller.description.sensorOrientation);
      final input = InputImage.fromBytes(
        bytes: plane.bytes,
        metadata: InputImageMetadata(
          size: Size(image.width.toDouble(), image.height.toDouble()),
          rotation: rotation,
          format: InputImageFormat.nv21,
          bytesPerRow: plane.bytesPerRow,
        ),
      );
      final poses = await _detector.processImage(input);
      if (!mounted ||
          !_isCurrent(generation) ||
          ModalRoute.of(context)?.isCurrent == false) {
        return;
      }
      final sample = poses.isEmpty ? null : _toSample(poses.first, at);
      final result = sample == null
          ? _counter.trackingUnavailable(at)
          : _counter.add(sample);
      _publishResult(result, generation);
    } catch (_) {
      if (_isCurrent(generation)) {
        _publishResult(_counter.trackingUnavailable(at), generation);
      }
    }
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
      setState(() => _lastResult = result);
    }
    widget.onPoseResult(result);
  }

  PushUpPoseSample? _toSample(Pose pose, DateTime at) {
    final lm = pose.landmarks;
    final left = [
      lm[PoseLandmarkType.leftShoulder],
      lm[PoseLandmarkType.leftElbow],
      lm[PoseLandmarkType.leftWrist],
      lm[PoseLandmarkType.leftHip],
      lm[PoseLandmarkType.leftAnkle],
    ].whereType<PoseLandmark>().toList();
    final right = [
      lm[PoseLandmarkType.rightShoulder],
      lm[PoseLandmarkType.rightElbow],
      lm[PoseLandmarkType.rightWrist],
      lm[PoseLandmarkType.rightHip],
      lm[PoseLandmarkType.rightAnkle],
    ].whereType<PoseLandmark>().toList();
    double confidence(List<PoseLandmark> side) {
      if (side.length != 5 ||
          side.any(
            (p) => !p.x.isFinite || !p.y.isFinite || !p.likelihood.isFinite,
          )) {
        return -1;
      }
      return side.map((p) => p.likelihood).reduce(math.min);
    }

    final leftConfidence = confidence(left);
    final rightConfidence = confidence(right);
    if (leftConfidence < 0 && rightConfidence < 0) return null;
    final side = leftConfidence >= rightConfidence ? left : right;
    return PushUpPoseSample(
      elbowAngle: _angle(side[0], side[1], side[2]),
      bodyDeviation: _lineDeviation(side[0], side[3], side[4]),
      confidence: math.max(leftConfidence, rightConfidence),
      at: at,
    );
  }

  double _angle(PoseLandmark a, PoseLandmark b, PoseLandmark c) {
    final abx = a.x - b.x, aby = a.y - b.y;
    final cbx = c.x - b.x, cby = c.y - b.y;
    final dot = abx * cbx + aby * cby;
    final den =
        math.sqrt(abx * abx + aby * aby) * math.sqrt(cbx * cbx + cby * cby);
    if (den == 0) return double.nan;
    return math.acos((dot / den).clamp(-1.0, 1.0)) * 180 / math.pi;
  }

  double _lineDeviation(
    PoseLandmark shoulder,
    PoseLandmark hip,
    PoseLandmark ankle,
  ) {
    final dx = ankle.x - shoulder.x;
    final dy = ankle.y - shoulder.y;
    final angle = math.atan2(dy.abs(), dx.abs()) * 180 / math.pi;
    final hipDistance =
        ((hip.x - shoulder.x) * dy - (hip.y - shoulder.y) * dx).abs();
    final length = math.sqrt(dx * dx + dy * dy);
    if (length == 0) return double.nan;
    final lateral =
        math.asin((hipDistance / length).clamp(0.0, 1.0)) * 180 / math.pi;
    return math.min(angle, lateral).toDouble();
  }

  InputImageRotation _rotation(int degrees) => switch (degrees) {
        90 => InputImageRotation.rotation90deg,
        180 => InputImageRotation.rotation180deg,
        270 => InputImageRotation.rotation270deg,
        _ => InputImageRotation.rotation0deg,
      };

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
    _counter.reset();
    final controller = _controller;
    setState(() {
      _controller = null;
      _lastResult = _initialResult;
      _status = 'Câmera em pausa';
    });
    _enqueueCameraOperation(() => _releaseController(controller));
  }

  @override
  void dispose() {
    _disposed = true;
    _foreground = false;
    ++_generation;
    _frameClock.stop();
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
      appBar: AppBar(title: const Text('Contagem inteligente')),
      body: controller?.value.isInitialized == true
          ? Stack(children: [
              Positioned.fill(child: CameraPreview(controller!)),
              Positioned.fill(
                  child: IgnorePointer(
                      child: CustomPaint(painter: _GuidePainter()))),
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
                      switch (_lastResult.phase) {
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

class _GuidePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.violet.withValues(alpha: 0.66)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final rect = Rect.fromCenter(
        center: Offset(size.width / 2, size.height / 2),
        width: size.width * .78,
        height: size.height * .58);
    canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(24)), paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
