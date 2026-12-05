import 'dart:math' as math;
import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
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
  bool _processing = false;
  String _status = 'A iniciar câmera…';
  PushUpPoseResult _lastResult = const PushUpPoseResult(
    phase: PushUpPhase.unknown,
    confidence: 0,
    repCompleted: false,
    message: 'Coloque-se de lado a cerca de 2 metros',
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _detector = PoseDetector(
      options: PoseDetectorOptions(mode: PoseDetectionMode.stream),
    );
    _initCamera();
  }

  Future<void> _initCamera() async {
    try {
      final cameras = await availableCameras();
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
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      _controller = controller;
      await controller.startImageStream(_processImage);
      setState(() => _status =
          'Procure a posição lateral e mantenha o corpo inteiro visível');
    } catch (error) {
      if (mounted)
        setState(() => _status =
            'Câmera indisponível: ${error.toString().split(':').last.trim()}');
    }
  }

  Future<void> _processImage(CameraImage image) async {
    final controller = _controller;
    if (_processing || controller == null || !controller.value.isInitialized)
      return;
    _processing = true;
    try {
      final bytes = image.planes.fold<List<int>>(
        <int>[],
        (all, plane) => all..addAll(plane.bytes),
      );
      final rotation = _rotation(controller.description.sensorOrientation);
      final input = InputImage.fromBytes(
        bytes: Uint8List.fromList(bytes),
        metadata: InputImageMetadata(
          size: Size(image.width.toDouble(), image.height.toDouble()),
          rotation: rotation,
          format: InputImageFormat.nv21,
          bytesPerRow: image.planes.first.bytesPerRow,
        ),
      );
      final poses = await _detector.processImage(input);
      if (poses.isEmpty) return;
      final result = _counter.add(_toSample(poses.first));
      if (!mounted) return;
      setState(() => _lastResult = result);
      widget.onPoseResult(result);
    } catch (_) {
      // Frames individuais podem ser descartados; o stream continua ativo.
    } finally {
      _processing = false;
    }
  }

  PushUpPoseSample _toSample(Pose pose) {
    final lm = pose.landmarks;
    final shoulder = lm[PoseLandmarkType.leftShoulder] ??
        lm[PoseLandmarkType.rightShoulder]!;
    final elbow =
        lm[PoseLandmarkType.leftElbow] ?? lm[PoseLandmarkType.rightElbow]!;
    final wrist =
        lm[PoseLandmarkType.leftWrist] ?? lm[PoseLandmarkType.rightWrist]!;
    final hip = lm[PoseLandmarkType.leftHip] ?? lm[PoseLandmarkType.rightHip]!;
    final ankle =
        lm[PoseLandmarkType.leftAnkle] ?? lm[PoseLandmarkType.rightAnkle]!;
    final elbowAngle = _angle(shoulder, elbow, wrist);
    final bodyDeviation = _lineDeviation(shoulder, hip, ankle);
    final confidence = [shoulder, elbow, wrist, hip, ankle]
        .map((p) => p.likelihood)
        .reduce(math.min);
    return PushUpPoseSample(
      elbowAngle: elbowAngle,
      bodyDeviation: bodyDeviation,
      confidence: confidence,
      at: DateTime.now(),
    );
  }

  double _angle(PoseLandmark a, PoseLandmark b, PoseLandmark c) {
    final abx = a.x - b.x, aby = a.y - b.y;
    final cbx = c.x - b.x, cby = c.y - b.y;
    final dot = abx * cbx + aby * cby;
    final den =
        math.sqrt(abx * abx + aby * aby) * math.sqrt(cbx * cbx + cby * cby);
    if (den == 0) return 180;
    return math.acos((dot / den).clamp(-1.0, 1.0)) * 180 / math.pi;
  }

  double _lineDeviation(
      PoseLandmark shoulder, PoseLandmark hip, PoseLandmark ankle) {
    final dx = ankle.x - shoulder.x;
    final dy = ankle.y - shoulder.y;
    final angle = math.atan2(dy.abs(), dx.abs()) * 180 / math.pi;
    final hipDistance =
        ((hip.x - shoulder.x) * dy - (hip.y - shoulder.y) * dx).abs();
    final length = math.sqrt(dx * dx + dy * dy);
    final lateral = length == 0
        ? 90
        : math.asin((hipDistance / length).clamp(0.0, 1.0)) * 180 / math.pi;
    return math.min(angle, lateral).toDouble();
  }

  InputImageRotation _rotation(int degrees) => switch (degrees) {
        90 => InputImageRotation.rotation90deg,
        180 => InputImageRotation.rotation180deg,
        270 => InputImageRotation.rotation270deg,
        _ => InputImageRotation.rotation0deg,
      };

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (state == AppLifecycleState.inactive) {
      controller.stopImageStream();
      controller.dispose();
      _controller = null;
    } else if (state == AppLifecycleState.resumed) {
      _initCamera();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    _detector.close();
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
        left: 16,
        right: 16,
        bottom: 24,
        child: Card(
          color: const Color(0xEE0B1220),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_lastResult.phase.name.toUpperCase(),
                  style: const TextStyle(
                      color: Color(0xFF6EE7B7), fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Text(_lastResult.message,
                  style: const TextStyle(color: Colors.white)),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                  value: _lastResult.confidence.clamp(0.0, 1.0)),
              const SizedBox(height: 5),
              Text(
                  'Confiança ${(100 * _lastResult.confidence).round()}% · só conta cima → baixo → cima',
                  style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ]),
          ),
        ),
      );
}

class _GuidePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xAA6EE7B7)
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
