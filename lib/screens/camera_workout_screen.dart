import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import '../core/theme/app_theme.dart';
import '../core/workout/camera_framing_light.dart';
import '../core/workout/pose_cadence.dart';
import '../core/workout/pose_camera_image.dart';
import '../core/workout/pose_framing_advice.dart';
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

enum _CameraAnalysis {
  detailed('Análise em detalhe', ImageFormatGroup.yuv420),
  light('Análise mais leve', ImageFormatGroup.nv21);

  const _CameraAnalysis(this.label, this.format);
  final String label;
  final ImageFormatGroup format;
}

enum _CadenceOption { guide, measure }

enum _CadenceBeat {
  descend,
  ascend;

  int seconds(int descentSeconds) => this == descend ? descentSeconds : 1;
  String label(int descentSeconds) =>
      '${this == descend ? 'Desce' : 'Sobe'} · ${seconds(descentSeconds)} s';

  _CadenceBeat get next => this == descend ? ascend : descend;
}

enum _StreamHealth {
  waiting,
  receiving,
  noFrames,
  rejectedFrames,
  analysisStalled;

  bool get canRestart =>
      this == noFrames || this == rejectedFrames || this == analysisStalled;

  String get label => switch (this) {
        waiting => 'À espera do primeiro fotograma…',
        receiving => 'A receber imagem',
        noFrames => 'A câmara não enviou imagem recentemente.',
        rejectedFrames => 'Não consegui analisar a imagem.',
        analysisStalled => 'A imagem chega, mas a análise deixou de responder.',
      };
}

enum _CameraOpeningStatus {
  starting('A iniciar câmara…'),
  slow('A abertura da câmara está a demorar. Podes usar o modo manual.'),
  missing('Não foi encontrada uma câmara neste aparelho.'),
  permission('A câmara não tem permissão. Podes continuar no modo manual.'),
  failed('Não foi possível iniciar a câmara. Podes usar o modo manual.'),
  changingLens('A trocar de câmara…'),
  changingQuality('A ajustar a qualidade…'),
  changingAnalysis('A ajustar a análise…'),
  restarting('A reiniciar câmara…'),
  paused('Câmara em pausa');

  const _CameraOpeningStatus(this.label);
  final String label;
}

typedef WorkoutCameraProgress = ({
  int setNumber,
  int setCount,
  int accepted,
  int? target,
});

class CameraWorkoutScreen extends StatefulWidget {
  final ValueChanged<PushUpPoseResult> onPoseResult;

  final WorkoutCameraProgress? progress;

  /// Non-null while waiting between sets. The route stays open, but the
  /// camera and inference are stopped until the workout route resumes it.
  final Widget? pausedContent;

  /// Synchronous gate for lifecycle events arriving before the next build.
  final bool Function()? canActivate;
  final int suggestedDescentSeconds;
  final bool startWithFraming;
  @visibleForTesting
  final Duration Function()? frameElapsed;

  const CameraWorkoutScreen({
    super.key,
    required this.onPoseResult,
    this.progress,
    this.pausedContent,
    this.canActivate,
    this.suggestedDescentSeconds = 2,
    this.startWithFraming = false,
    this.frameElapsed,
  }) : assert(suggestedDescentSeconds > 0);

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
  Timer? _openingWatchdog;
  Timer? _frameWatchdog;
  DeviceOrientation? _lastOrientation;
  int _reps = 0;
  int _frameFailures = 0;
  bool _holdingScreen = false;
  _StreamHealth _streamHealth = _StreamHealth.waiting;
  Size? _streamSize;
  ImageFormatGroup? _streamFormat;
  bool _hasFrameInterval = false;
  int _arrivals = 0;
  int _analysed = 0;
  int _lastArrivals = 0;
  int _lastAnalysed = 0;
  int _idleTicks = 0;
  int _inferenceTicks = 0;
  int _viewRevision = 0;
  late bool _framingLab = widget.startWithFraming;
  // This introductory choice is used once, even if a later set pauses.
  late bool _introFraming = widget.startWithFraming;
  final _framingAdvice = StableFramingAdvice();
  CameraImageLight? _light;
  Duration? _lastLightSample;
  _CameraQuality _quality = _CameraQuality.sharp;
  _CameraQuality _activeQuality = _CameraQuality.sharp;
  // Keep the previous full-detail behaviour, especially for distant poses.
  _CameraAnalysis _analysis = _CameraAnalysis.detailed;
  int _hudConfidence = 0;
  final _frameClock = Stopwatch()..start();
  final _frameEpoch = DateTime.utc(2000);
  Future<void> _cameraOperations = Future<void>.value();
  Future<void>? _inference;
  int _generation = 0;
  bool _foreground = false;
  bool _disposed = false;
  _CameraOpeningStatus _status = _CameraOpeningStatus.starting;
  static const _initialResult = PushUpPoseResult(
    phase: PushUpPhase.unknown,
    confidence: 0,
    repCompleted: false,
    message: 'A preparar a análise de movimento…',
  );
  PushUpPoseResult _lastResult = _initialResult;
  PushUpFeedback? _recentMovementFeedback;
  Timer? _movementFeedbackTimer;
  bool _cadenceEnabled = false;
  bool _measureCadence = false;
  final _cadenceObserver = PoseCadenceObserver();
  PoseCadenceEstimate? _lastEstimate;
  Timer? _cadenceTimer;
  _CadenceBeat? _cadenceBeat;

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

  bool get _canActivate => widget.canActivate?.call() ?? true;

  bool _isCurrent(int generation) =>
      mounted &&
      !_disposed &&
      _foreground &&
      generation == _generation &&
      _canActivate;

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
    if (_foreground ||
        _disposed ||
        widget.pausedContent != null ||
        !_canActivate) {
      return;
    }
    _foreground = true;
    _setScreenAwake(true);
    final generation = ++_generation;
    setState(() => _status = _CameraOpeningStatus.starting);
    _startOpeningWatchdog(generation);
    _enqueueCameraOperation(() => _initCamera(generation));
  }

  void _startOpeningWatchdog(int generation) {
    _openingWatchdog?.cancel();
    _openingWatchdog = Timer(const Duration(seconds: 8), () {
      if (!_isCurrent(generation) || _controller != null) return;
      _setScreenAwake(false);
      setState(() => _status = _CameraOpeningStatus.slow);
    });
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
      if (cameras.isEmpty) {
        _setScreenAwake(false);
        setState(() => _status = _CameraOpeningStatus.missing);
        return;
      }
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
      final analysis = _analysis;
      final attempts = [
        for (final preset in [
          quality,
          if (quality != _CameraQuality.smooth) _CameraQuality.smooth,
        ]) ...[
          (quality: preset, analysis: analysis),
          if (android && analysis == _CameraAnalysis.light)
            (quality: preset, analysis: _CameraAnalysis.detailed),
        ],
      ];
      for (final attempt in attempts) {
        final controller = CameraController(
          camera,
          attempt.quality.preset,
          enableAudio: false,
          imageFormatGroup:
              android ? attempt.analysis.format : ImageFormatGroup.bgra8888,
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
            _activeQuality = attempt.quality;
            _analysis = attempt.analysis;
          });
          _setScreenAwake(true);
          _startFrameWatchdog(generation);
          pending = null;
          return;
        } catch (error) {
          if (!_isCurrent(generation) ||
              _isPermissionError(error) ||
              attempt == attempts.last) {
            rethrow;
          }
          pending = null;
          await _releaseController(controller);
          if (!_isCurrent(generation)) return;
        }
      }
    } catch (error) {
      if (_isCurrent(generation)) {
        _setScreenAwake(false);
        setState(() => _status = _isPermissionError(error)
            ? _CameraOpeningStatus.permission
            : _CameraOpeningStatus.failed);
      }
    } finally {
      if (_isCurrent(generation)) _openingWatchdog?.cancel();
      await _releaseController(pending);
    }
  }

  void _onFrame(
    CameraImage image,
    CameraController controller,
    int generation,
  ) {
    if (!_isCurrent(generation) || !identical(controller, _controller)) return;
    _arrivals++;
    _streamFormat = image.format.group;
    final orientation = controller.value.deviceOrientation;
    final validFrameSize = image.width > 0 && image.height > 0;
    final sizeChanged = validFrameSize
        ? _streamSize?.width != image.width ||
            _streamSize?.height != image.height
        : _streamSize != null;
    if (orientation != _lastOrientation || sizeChanged) {
      ++_viewRevision;
      _counter.reset();
      _geometry.reset();
      setState(() {
        _lastOrientation = orientation;
        _streamSize = validFrameSize
            ? Size(image.width.toDouble(), image.height.toDouble())
            : null;
        _resetFraming();
        _lastResult = _initialResult;
        _hudConfidence = 0;
      });
    }
    if (_streamHealth == _StreamHealth.noFrames ||
        _streamHealth == _StreamHealth.waiting) {
      _setStreamHealth(_inference != null && _inferenceTicks >= 4
          ? _StreamHealth.analysisStalled
          : _StreamHealth.receiving);
    }
    // Drop a frame while busy, before copying or converting its bytes.
    if (_inference != null) return;

    final acceptedAt = widget.frameElapsed?.call() ?? _frameClock.elapsed;
    _inferenceTicks = 0;
    final inference = _analyzeFrame(
        image, controller, orientation, generation, _viewRevision, acceptedAt);
    _inference = inference;
    unawaited(inference.whenComplete(() {
      if (identical(_inference, inference)) {
        _inference = null;
        _inferenceTicks = 0;
      }
    }));
  }

  Future<void> _analyzeFrame(
    CameraImage image,
    CameraController controller,
    DeviceOrientation orientation,
    int generation,
    int viewRevision,
    Duration acceptedAt,
  ) async {
    final at = _frameEpoch.add(acceptedAt);
    bool isCurrentView() =>
        _isCurrent(generation) &&
        _viewRevision == viewRevision &&
        orientation == controller.value.deviceOrientation;
    try {
      final input = poseCameraImage(
        image,
        controller.description,
        orientation,
        android: defaultTargetPlatform == TargetPlatform.android,
      );
      if (input == null) {
        if (_frameFailures == 0 && isCurrentView()) {
          final layout = image.planes
              .map(
                (plane) =>
                    '${plane.bytesPerRow}/${plane.bytesPerPixel}/${plane.bytes.length}',
              )
              .join(',');
          debugPrint('FlexPose: rejected ${image.format.group.name} '
              '${image.width}x${image.height} [$layout]');
        }
        if (isCurrentView()) _frameError(at, generation);
        return;
      }
      final lightDue = _framingLab &&
          (_lastLightSample == null ||
              acceptedAt - _lastLightSample! >=
                  const Duration(milliseconds: 250));
      final light = lightDue ? estimateCameraImageLight(image) : _light;
      if (lightDue) _lastLightSample = acceptedAt;
      final poses = await _detector.processImage(input);
      if (!mounted ||
          !isCurrentView() ||
          _inferenceTicks >= 4 ||
          ModalRoute.of(context)?.isCurrent == false) {
        return;
      }
      _analysed++;
      _frameFailures = 0;
      _setStreamHealth(_StreamHealth.receiving);
      final pose = poses.isEmpty ? null : poses.first;
      if (_framingLab) {
        final changed = _framingAdvice.update(PoseFramingAdvice.estimate(
          pose,
          input.metadata,
          maximumTorsoTilt: _counter.config.maximumBodyDeviation,
        ));
        if (changed || light != _light) setState(() => _light = light);
        return; // Framing never advances the counter or publishes repetitions.
      }
      final sample = pose == null ? null : _geometry.sample(pose, at);
      final result = sample == null
          ? _counter.trackingUnavailable(at)
          : _counter.add(sample);
      _publishResult(result, generation, sample);
    } catch (error) {
      if (_frameFailures == 0 && isCurrentView()) {
        final code =
            error is PlatformException ? error.code : error.runtimeType;
        debugPrint('FlexPose: analysis failed ($code)');
      }
      if (isCurrentView()) _frameError(at, generation);
    }
  }

  void _frameError(DateTime at, int generation) {
    if (!_isCurrent(generation)) return;
    _counter.trackingUnavailable(at);
    _cadenceObserver.reset();
    if (_cadenceBeat != null) setState(_stopCadence);
    if (_frameFailures < 3) _frameFailures++;
    if (_frameFailures == 3) _setStreamHealth(_StreamHealth.rejectedFrames);
  }

  void _setStreamHealth(_StreamHealth value) {
    if (_streamHealth == value) return;
    setState(() {
      _streamHealth = value;
      if (value.canRestart) {
        _counter.reset();
        _geometry.reset();
        _lastResult = _initialResult;
        _hudConfidence = 0;
        _resetFraming();
      }
    });
  }

  void _startFrameWatchdog(int generation) {
    _frameWatchdog?.cancel();
    _frameWatchdog = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!_isCurrent(generation)) {
        timer.cancel();
        return;
      }
      _hasFrameInterval = true;
      final received = _arrivals;
      final analysed = _analysed;
      _arrivals = _analysed = 0;
      if (_cadenceBeat != null && analysed == 0) setState(_stopCadence);
      _idleTicks = received == 0 ? _idleTicks + 1 : 0;
      if (_inference != null) _inferenceTicks++;
      if (_idleTicks >= 4) {
        _setStreamHealth(_StreamHealth.noFrames);
      } else if (_inferenceTicks >= 4) {
        _setStreamHealth(_StreamHealth.analysisStalled);
      }
      if (_framingLab &&
          (received != _lastArrivals || analysed != _lastAnalysed)) {
        setState(() {
          _lastArrivals = received;
          _lastAnalysed = analysed;
        });
      } else {
        _lastArrivals = received;
        _lastAnalysed = analysed;
      }
    });
  }

  void _resetFraming() {
    _framingAdvice.reset();
    _light = null;
    _lastLightSample = null;
    _clearMovementFeedback();
    _stopCadence();
    _clearCadenceEstimate();
  }

  void _clearMovementFeedback() {
    _movementFeedbackTimer?.cancel();
    _movementFeedbackTimer = null;
    _recentMovementFeedback = null;
  }

  void _toggleFramingLab() {
    if (_controller == null ||
        (_introFraming && _streamHealth != _StreamHealth.receiving)) {
      return;
    }
    ++_viewRevision;
    _counter.reset();
    _geometry.reset();
    setState(() {
      _framingLab = !_framingLab;
      _introFraming = false;
      _resetFraming();
      _lastResult = _initialResult;
      _hudConfidence = 0;
    });
  }

  void _publishResult(
      PushUpPoseResult result, int generation, PushUpPoseSample? sample) {
    if (!_isCurrent(generation) || ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    _updateCadence(result);
    final estimate =
        _measureCadence ? _cadenceObserver.observe(sample, result) : null;
    final last = _lastResult;
    final previous = _recentMovementFeedback;
    final feedback = result.feedback;
    if (result.repCompleted ||
        (result.phase != last.phase &&
            (result.phase == PushUpPhase.descending ||
                result.phase == PushUpPhase.bottom))) {
      _clearMovementFeedback();
    }
    if (feedback != null && feedback.isMovementOutcome) {
      _movementFeedbackTimer?.cancel();
      _recentMovementFeedback = feedback;
      _movementFeedbackTimer = Timer(const Duration(seconds: 2), () {
        if (!mounted || _disposed) return;
        setState(_clearMovementFeedback);
      });
    }
    // Confidence jitter alone should not rebuild the camera for every frame.
    final confidence = (result.confidence.clamp(0.0, 1.0) * 10).round();
    if (result.repCompleted ||
        result.phase != last.phase ||
        result.message != last.message ||
        feedback != last.feedback ||
        previous != _recentMovementFeedback ||
        confidence != _hudConfidence) {
      setState(() {
        _lastResult = result;
        _hudConfidence = confidence;
        if (result.repCompleted) {
          _reps++;
          // Do not keep the previous estimate after an unmeasurable rep.
          _lastEstimate = estimate;
        }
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
    _restartCamera(_CameraOpeningStatus.changingLens);
  }

  void _changeQuality(_CameraQuality value) {
    if (!_foreground || _controller == null || _activeQuality == value) return;
    _quality = value;
    _restartCamera(_CameraOpeningStatus.changingQuality);
  }

  void _changeCameraOption(Object option) {
    if (option == _CadenceOption.guide) {
      setState(() {
        _cadenceEnabled = !_cadenceEnabled;
        _stopCadence();
      });
    } else if (option == _CadenceOption.measure) {
      setState(() {
        _measureCadence = !_measureCadence;
        _clearCadenceEstimate();
      });
    } else if (option is _CameraQuality) {
      _changeQuality(option);
    } else if (option is _CameraAnalysis &&
        _foreground &&
        _controller != null &&
        option != _analysis) {
      _analysis = option;
      _restartCamera(_CameraOpeningStatus.changingAnalysis);
    }
  }

  void _updateCadence(PushUpPoseResult result) {
    if (!_cadenceEnabled) return;
    switch (result.feedback) {
      case PushUpFeedback.trackingUnclear:
      case PushUpFeedback.trackingInterrupted:
      case PushUpFeedback.alignmentUnclear:
        if (_cadenceBeat != null) setState(_stopCadence);
        return;
      default:
        if (_cadenceBeat == null && result.readyAtTop) {
          _showCadenceBeat(_CadenceBeat.descend);
        }
    }
  }

  void _showCadenceBeat(_CadenceBeat beat) {
    setState(() => _cadenceBeat = beat);
    final duration =
        Duration(seconds: beat.seconds(widget.suggestedDescentSeconds));
    _cadenceTimer = Timer(duration, () {
      if (!mounted || _disposed) return;
      if (!_foreground ||
          !_cadenceEnabled ||
          _framingLab ||
          widget.pausedContent != null ||
          ModalRoute.of(context)?.isCurrent == false) {
        setState(_stopCadence);
        return;
      }
      _showCadenceBeat(beat.next);
    });
  }

  void _clearCadenceEstimate() {
    _cadenceObserver.reset();
    _lastEstimate = null;
  }

  String _cadenceEstimateLabel(PoseCadenceEstimate? estimate) {
    if (estimate == null) {
      return 'Cadência estimada: à espera de uma flexão bem acompanhada';
    }
    final seconds =
        (estimate.cycle.inMicroseconds / Duration.microsecondsPerSecond)
            .toStringAsFixed(1)
            .replaceFirst('.', ',');
    return 'Última flexão: cerca de $seconds s · ${estimate.frameCount} fotogramas';
  }

  void _stopCadence() {
    _cadenceTimer?.cancel();
    _cadenceTimer = null;
    _cadenceBeat = null;
  }

  void _clearFrameState() {
    _openingWatchdog?.cancel();
    _frameWatchdog?.cancel();
    _counter.reset();
    _geometry.reset();
    _lastOrientation = null;
    _frameFailures = 0;
    _hudConfidence = 0;
    ++_viewRevision;
    _streamHealth = _StreamHealth.waiting;
    _streamSize = null;
    _streamFormat = null;
    _hasFrameInterval = false;
    _arrivals = _analysed = 0;
    _lastArrivals = _lastAnalysed = 0;
    _idleTicks = _inferenceTicks = 0;
    _resetFraming();
  }

  void _restartCamera(_CameraOpeningStatus status) {
    final controller = _controller;
    if (!_foreground || controller == null) return;
    final generation = ++_generation;
    _retireStaleDetector();
    _clearFrameState();
    setState(() {
      _controller = null;
      _lastResult = _initialResult;
      _status = status;
    });
    _startOpeningWatchdog(generation);
    _enqueueCameraOperation(() async {
      await _releaseController(controller);
      await _initCamera(generation);
    });
  }

  void _retireStaleDetector() {
    final pending = _inference;
    if (pending == null) return;
    final oldDetector = _detector;
    _detector = _newDetector();
    _inference = null;
    unawaited(_closeDetector(oldDetector, pending));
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
    } else {
      _pauseCamera();
    }
  }

  @override
  void didUpdateWidget(covariant CameraWorkoutScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pausedContent == null && widget.pausedContent != null) {
      _pauseCamera();
    } else if (oldWidget.pausedContent != null &&
        widget.pausedContent == null) {
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == null || state == AppLifecycleState.resumed) _resumeCamera();
    }
  }

  void _pauseCamera() {
    if (!_foreground) return;
    _foreground = false;
    _setScreenAwake(false);
    ++_generation;
    _retireStaleDetector();
    _clearFrameState();
    final controller = _controller;
    setState(() {
      _controller = null;
      _lastResult = _initialResult;
      _status = _CameraOpeningStatus.paused;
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
    _movementFeedbackTimer?.cancel();
    _stopCadence();
    _openingWatchdog?.cancel();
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
    if (widget.pausedContent case final content?) return content;
    final controller = _controller;
    return Scaffold(
      appBar: AppBar(
        title: Text(_introFraming
            ? 'Testar enquadramento'
            : _framingLab
                ? 'Laboratório de câmara'
                : 'Contagem inteligente'),
        actions: [
          if (controller != null && !_introFraming)
            IconButton(
              tooltip:
                  _framingLab ? 'Voltar à contagem' : 'Testar enquadramento',
              onPressed: _toggleFramingLab,
              icon: Icon(_framingLab ? Icons.check : Icons.center_focus_weak),
            ),
          if (controller != null)
            PopupMenuButton<Object>(
              tooltip: 'Qualidade da câmara',
              icon: const Icon(Icons.hd_outlined),
              onSelected: _changeCameraOption,
              itemBuilder: (_) => [
                for (final quality in _CameraQuality.values)
                  CheckedPopupMenuItem(
                    value: quality,
                    checked: quality == _activeQuality,
                    child: Text(quality.label),
                  ),
                if (defaultTargetPlatform == TargetPlatform.android) ...[
                  const PopupMenuDivider(),
                  for (final analysis in _CameraAnalysis.values)
                    CheckedPopupMenuItem(
                      value: analysis,
                      checked: analysis == _analysis,
                      child: Text(analysis.label),
                    ),
                  const PopupMenuDivider(),
                  CheckedPopupMenuItem(
                    value: _CadenceOption.guide,
                    checked: _cadenceEnabled,
                    child: const Text('Guia visual de ritmo'),
                  ),
                  CheckedPopupMenuItem(
                    value: _CadenceOption.measure,
                    checked: _measureCadence,
                    child: const Text('Estimar cadência pela câmara'),
                  ),
                ],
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
          ? LayoutBuilder(
              builder: (context, bounds) => Stack(children: [
                    Positioned.fill(
                      child: Center(
                        child: CameraPreview(
                          controller!,
                          child: _framingLab
                              ? IgnorePointer(
                                  child: Align(
                                    alignment: const Alignment(0, -0.4),
                                    child: FractionallySizedBox(
                                      widthFactor: 0.78,
                                      heightFactor: 0.43,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          border: Border.all(
                                              color: _framingAdvice.current ==
                                                      PoseFramingAdvice.ready
                                                  ? AppColors.mint
                                                  : AppColors.violet,
                                              width: 2),
                                        ),
                                      ),
                                    ),
                                  ),
                                )
                              : null,
                        ),
                      ),
                    ),
                    _hud(
                      controller.description,
                      controller.value.previewSize,
                      bounds.maxHeight,
                    ),
                  ]))
          : _unavailableCamera(),
    );
  }

  Widget _unavailableCamera() => SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    primary: false,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      children: [
                        const Icon(Icons.videocam_off_outlined, size: 56),
                        const SizedBox(height: 12),
                        if (widget.progress case final progress?) ...[
                          _workoutProgress(progress),
                          const SizedBox(height: 8),
                        ],
                        Semantics(
                          liveRegion: true,
                          child:
                              Text(_status.label, textAlign: TextAlign.center),
                        ),
                        const SizedBox(height: 8),
                        _diagnosticButton(),
                      ],
                    ),
                  ),
                ),
                _manualAction(prominent: true),
              ],
            ),
          ),
        ),
      );

  Widget _manualAction({required bool prominent}) {
    void onPressed() {
      Navigator.maybePop(context);
    }

    const icon = Icon(Icons.touch_app_outlined);
    const label = Text('Usar modo manual');
    const size = Size(48, 48);
    return prominent
        ? FilledButton.icon(
            onPressed: onPressed,
            style: FilledButton.styleFrom(minimumSize: size),
            icon: icon,
            label: label,
          )
        : TextButton.icon(
            onPressed: onPressed,
            style: TextButton.styleFrom(minimumSize: size),
            icon: icon,
            label: label,
          );
  }

  Widget _hud(
    CameraDescription camera,
    Size? previewSize,
    double availableHeight,
  ) =>
      Positioned(
        left: 12,
        right: 12,
        bottom: 8,
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: availableHeight * (availableHeight < 360 ? .65 : .54),
            ),
            child: Card(
              margin: EdgeInsets.zero,
              color: AppColors.surface.withValues(alpha: 0.96),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Flexible(
                    child: SingleChildScrollView(
                      primary: false,
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_streamHealth == _StreamHealth.waiting ||
                              _streamHealth.canRestart)
                            Semantics(
                              liveRegion: true,
                              child: Text(_streamHealth.label),
                            ),
                          if (_streamHealth.canRestart)
                            TextButton.icon(
                              onPressed: () => _restartCamera(
                                  _CameraOpeningStatus.restarting),
                              icon: const Icon(Icons.refresh),
                              label: const Text('Reiniciar câmara'),
                            ),
                          if (_introFraming) ...[
                            const Text(
                                'Apoia o telemóvel de lado para a câmara ver o corpo inteiro. Neste teste não são contadas flexões.'),
                            FilledButton(
                              onPressed:
                                  _streamHealth == _StreamHealth.receiving
                                      ? _toggleFramingLab
                                      : null,
                              child: const Text('Começar a contar',
                                  textAlign: TextAlign.center),
                            ),
                          ],
                          if (_framingLab)
                            ..._framingDetails(camera, previewSize)
                          else
                            ..._countingDetails(previewSize),
                        ],
                      ),
                    ),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: _manualAction(prominent: false),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _workoutProgress(WorkoutCameraProgress progress) {
    final set = progress.setCount > 0
        ? 'Série ${progress.setNumber} de ${progress.setCount}'
        : 'Série ${progress.setNumber}';
    final target = progress.target;
    final reps = target == null
        ? '${progress.accepted} ${progress.accepted == 1 ? 'repetição' : 'repetições'}'
        : '${progress.accepted} / $target repetições';
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: target == null
          ? '$set. $reps'
          : '$set. ${progress.accepted} de $target repetições',
      child:
          Text('$set · $reps', style: Theme.of(context).textTheme.titleLarge),
    );
  }

  List<Widget> _countingDetails(Size? previewSize) => [
        if (widget.progress case final progress?)
          _workoutProgress(progress)
        else
          Text(
            '$_reps ${_reps == 1 ? 'flexão nesta câmara' : 'flexões nesta câmara'}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
        if (previewSize != null)
          Text(
            'Pré-visualização: ${previewSize.width.round()} × ${previewSize.height.round()}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        if (_cadenceEnabled)
          Text(
            _cadenceBeat == null
                ? 'Ritmo: à espera da posição inicial'
                : 'Ritmo sugerido: ${_cadenceBeat!.label(widget.suggestedDescentSeconds)}',
            style: Theme.of(context).textTheme.titleSmall,
          ),
        if (_measureCadence && _streamHealth == _StreamHealth.receiving)
          Text(
            _cadenceEstimateLabel(_lastEstimate),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        if (!_streamHealth.canRestart &&
            _streamHealth != _StreamHealth.waiting) ...[
          if (_movementNotice case final notice?)
            _MovementNotice(feedback: notice),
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
          if (_movementNotice == null)
            Text(_lastResult.message,
                style: const TextStyle(color: AppColors.text)),
          if (_movementNotice == null && _lastResult.confidence <= 0)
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
        ],
      ];

  PushUpFeedback? get _movementNotice {
    final live = _lastResult.feedback;
    if (live != null && !live.isMovementOutcome) return live;
    return _recentMovementFeedback;
  }

  static String _lensName(CameraLensDirection? lens) => switch (lens) {
        CameraLensDirection.front => 'frontal',
        CameraLensDirection.back => 'traseira',
        CameraLensDirection.external => 'externa',
        null => 'não disponível',
      };

  static String _orientationName(DeviceOrientation? orientation) =>
      switch (orientation) {
        DeviceOrientation.portraitUp => 'vertical',
        DeviceOrientation.portraitDown => 'vertical invertida',
        DeviceOrientation.landscapeLeft => 'horizontal à esquerda',
        DeviceOrientation.landscapeRight => 'horizontal à direita',
        null => 'por detetar',
      };

  static String _dimensions(Size? size) => size == null ||
          !size.width.isFinite ||
          !size.height.isFinite ||
          size.width <= 0 ||
          size.height <= 0
      ? 'por detetar'
      : '${size.width.round()} × ${size.height.round()}';

  Widget _diagnosticButton() => TextButton.icon(
        onPressed: _showDiagnostic,
        icon: const Icon(Icons.receipt_long_outlined),
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
        label: const Text('Ver diagnóstico'),
      );

  Future<void> _showDiagnostic() async {
    final camera = _controller;
    final ready = camera?.value.isInitialized == true;
    // Fixed fields only: never include camera.description.name, plugin
    // exceptions, device identifiers, landmarks or workout state.
    final report = [
      'Flexões Pro | Diagnóstico da câmara v1',
      'Estado: ${ready ? _streamHealth.label : _status.label}',
      'Lente: ${_lensName(ready ? camera?.description.lensDirection : null)}',
      'Orientação: ${_orientationName(_lastOrientation)}',
      'Pré-visualização: ${_dimensions(ready ? camera?.value.previewSize : null)}',
      'Imagem para análise: ${_dimensions(_streamSize)}',
      'Perfil pedido: ${_quality.label}',
      if (ready) 'Perfil ativo: ${_activeQuality.label}',
      'Formato recebido: ${_streamFormat?.name.toUpperCase() ?? 'por detetar'}',
      if (_hasFrameInterval)
        'Último intervalo: $_lastArrivals recebidas · $_lastAnalysed analisadas'
      else
        'Último intervalo: ainda sem amostra',
      'Os contadores não medem a fluidez da pré-visualização.',
    ].join('\n');

    final copy = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: const Text('Diagnóstico da câmara'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Apenas dados técnicos. Não inclui imagens, '
                'informação do treino nem identificação do aparelho.'),
            const SizedBox(height: 12),
            Text(report),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Fechar'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, true),
            icon: const Icon(Icons.copy_outlined),
            style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
            label: const Text('Copiar relatório'),
          ),
        ],
      ),
    );
    if (!mounted || copy != true) return;
    var message = 'Relatório copiado. Nada foi enviado pela app.';
    try {
      await Clipboard.setData(ClipboardData(text: report));
    } on PlatformException {
      message = 'Não foi possível copiar o relatório.';
    } on MissingPluginException {
      message = 'A área de transferência não está disponível.';
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  List<Widget> _framingDetails(CameraDescription camera, Size? previewSize) {
    final brightness = switch (_light) {
      CameraImageLight.dim => 'Imagem escura. Experimenta mais luz de frente.',
      CameraImageLight.sufficient => 'A imagem não parece escura.',
      null => 'Luz: a aguardar imagem utilizável.',
    };
    final advice = _framingAdvice.current;
    final position = switch (advice) {
      PoseFramingAdvice.ready =>
        'Ombro, cotovelo, pulso e anca visíveis. Tronco próximo da horizontal.',
      PoseFramingAdvice.adjustSide =>
        'Fica de lado e coloca o tronco próximo da horizontal.',
      PoseFramingAdvice.nearEdge =>
        'Braço ou anca junto à margem. Recentra-te ou afasta um pouco o telemóvel.',
      PoseFramingAdvice.small when _analysis == _CameraAnalysis.light =>
        'Pareces longe. Aproxima o telemóvel ou experimenta Análise em detalhe.',
      PoseFramingAdvice.small =>
        'Pareces longe. Aproxima o telemóvel sem cortar o braço nem a anca.',
      PoseFramingAdvice.incomplete =>
        'Ainda não vejo bem o ombro, cotovelo, pulso e anca do mesmo lado.',
      PoseFramingAdvice.noBody =>
        'Ainda não vejo o teu corpo. Entra no enquadramento e fica de lado.',
      null => 'Fica de lado por um instante enquanto verifico o enquadramento.',
    };
    return [
      Text('Teste sem contar nem gravar imagem',
          style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 4),
      Text(brightness),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              advice == PoseFramingAdvice.ready
                  ? Icons.check_circle_outline
                  : Icons.center_focus_weak,
              color: advice == PoseFramingAdvice.ready
                  ? AppColors.mint
                  : AppColors.violet,
              size: 20,
            ),
            const SizedBox(width: 8),
            Expanded(child: Semantics(liveRegion: true, child: Text(position))),
          ],
        ),
      ),
      Text(
          'Lente ${_lensName(camera.lensDirection)} · orientação ${_orientationName(_lastOrientation)}'),
      Text('Pré-visualização: ${_dimensions(previewSize)}'),
      Text('Imagem para análise: ${_dimensions(_streamSize)}'),
      Text(
          'Último intervalo: $_lastArrivals recebidas · $_lastAnalysed analisadas'),
      const Text('A chegada de imagens não mede a fluidez da pré-visualização.',
          style: TextStyle(fontSize: 12)),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: _diagnosticButton(),
      ),
      if (!_introFraming)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: _toggleFramingLab,
            child: const Text('Voltar à contagem'),
          ),
        ),
    ];
  }
}

/// The explanation never changes the accepted count, and the next action
/// remains readable without relying on colour.
class _MovementNotice extends StatelessWidget {
  const _MovementNotice({required this.feedback});

  final PushUpFeedback feedback;

  @override
  Widget build(BuildContext context) {
    final (title, hint) = switch (feedback) {
      PushUpFeedback.trackingUnclear => (
          'Enquadramento incerto',
          'Mostra ombro, cotovelo, pulso e anca do mesmo lado.',
        ),
      PushUpFeedback.trackingInterrupted => (
          'Perdi o enquadramento durante a flexão',
          'Volta à posição inicial com o braço e a anca visíveis.',
        ),
      PushUpFeedback.alignmentUnclear => (
          'Posição lateral pouco clara',
          'Fica de lado e deixa o tronco próximo da horizontal no ecrã.',
        ),
      PushUpFeedback.depthNotSeen => (
          'Posição mais baixa não detetada',
          'A câmara não viu a parte baixa da flexão. Tenta outra vez com controlo.',
        ),
      PushUpFeedback.tooQuick => (
          'Sequência detetada demasiado depressa',
          'Desce e sobe com controlo.',
        ),
      PushUpFeedback.tooCloseTogether => (
          'Intervalo curto entre flexões',
          'Estabiliza no topo antes de começar a próxima.',
        ),
    };
    return Semantics(
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: AppColors.violet.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 2),
            Text(hint),
          ],
        ),
      ),
    );
  }
}
