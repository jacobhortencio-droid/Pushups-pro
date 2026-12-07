import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_3d_controller/flutter_3d_controller.dart';

import '../theme/app_theme.dart';

enum _ViewerState { closed, loading, ready, failed }

enum _GuideView {
  // The rig lies along Z in the packaged glTF. A positive 90° yaw shows
  // its length in profile; the diagonal keeps both hand supports visible.
  side(90, 82, 105),
  diagonal(55, 65, 110);

  const _GuideView(this.theta, this.phi, this.radius);

  final double theta;
  final double phi;
  final double radius;

  void apply(Flutter3DController controller) =>
      controller.setCameraOrbit(theta, phi, radius);
}

/// The viewport is injectable so guide behaviour can be tested without WebView.
typedef ExerciseViewportBuilder = Widget Function(
  BuildContext context,
  Flutter3DController controller,
  VoidCallback onLoad,
  VoidCallback onError,
);

class Exercise3DDemo extends StatefulWidget {
  const Exercise3DDemo({
    super.key,
    this.viewportBuilder,
    this.controllerFactory,
    this.loadTimeout = const Duration(seconds: 12),
  });

  final ExerciseViewportBuilder? viewportBuilder;
  @visibleForTesting
  final Flutter3DController Function()? controllerFactory;
  final Duration loadTimeout;

  @override
  State<Exercise3DDemo> createState() => _Exercise3DDemoState();
}

class _Exercise3DDemoState extends State<Exercise3DDemo>
    with WidgetsBindingObserver {
  _ViewerState _state = _ViewerState.closed;
  Flutter3DController? _controller;
  Timer? _timeout;
  bool _timedOut = false;
  int _generation = 0;

  bool get _supported =>
      widget.viewportBuilder != null ||
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  void _open() {
    final generation = ++_generation;
    _timeout?.cancel();
    setState(() {
      _controller = widget.controllerFactory?.call() ?? Flutter3DController();
      _state = _ViewerState.loading;
      _timedOut = false;
    });
    _timeout =
        Timer(widget.loadTimeout, () => _fail(generation, timedOut: true));
  }

  void _loaded(int generation) {
    if (!mounted ||
        generation != _generation ||
        _state != _ViewerState.loading) {
      return;
    }
    _timeout?.cancel();
    setState(() => _state = _ViewerState.ready);
    _command(_GuideView.side.apply);
  }

  void _command(void Function(Flutter3DController) apply) {
    final controller = _controller;
    if (_state != _ViewerState.ready || controller == null) return;
    final generation = _generation;
    try {
      apply(controller);
    } on Exception {
      // The WebView can become unavailable between load and the next action.
      _fail(generation);
    }
  }

  void _fail(int generation, {bool timedOut = false}) {
    if (!mounted ||
        generation != _generation ||
        (_state != _ViewerState.loading && _state != _ViewerState.ready)) {
      return;
    }
    _timeout?.cancel();
    ++_generation;
    setState(() {
      _controller = null;
      _state = _ViewerState.failed;
      _timedOut = timedOut;
    });
  }

  void _close() {
    _timeout?.cancel();
    ++_generation;
    setState(() {
      _controller = null;
      _state = _ViewerState.closed;
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Pause on the first transition away from the foreground. Returning does
    // not start playback; the next repetition always needs a user action.
    if (state == AppLifecycleState.inactive) {
      _command((controller) => controller.pauseAnimation());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timeout?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_supported) {
      return const _ViewerNote(
        icon: Icons.view_in_ar_outlined,
        text:
            'O 3D está disponível no Android. Podes praticar com as três etapas acima.',
      );
    }
    final generation = _generation;
    final active =
        _state == _ViewerState.loading || _state == _ViewerState.ready;
    final ready = _state == _ViewerState.ready;
    final viewportBuilder = widget.viewportBuilder ?? _buildViewport;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (active)
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: SizedBox(
              height: 220,
              child: ColoredBox(
                color: AppColors.ink,
                child: ExcludeSemantics(
                  child: KeyedSubtree(
                    key: ValueKey(generation),
                    child: viewportBuilder(
                      context,
                      _controller!,
                      () => _loaded(generation),
                      () => _fail(generation),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (active) const SizedBox(height: 10),
        if (_state == _ViewerState.loading)
          const _ViewerNote(
            icon: Icons.hourglass_top_rounded,
            text:
                'A preparar o modelo incluído na app. Não é preciso descarregar o modelo.',
          ),
        if (ready)
          const _ViewerNote(
            icon: Icons.swipe_outlined,
            text:
                'De lado, segue ombros e anca. Na diagonal, observa o apoio das duas mãos. Também podes arrastar o modelo.',
          ),
        if (_state == _ViewerState.failed)
          _ViewerNote(
            icon: Icons.info_outline,
            text: _timedOut
                ? 'O 3D demorou a abrir. Continua com a ilustração acima ou tenta novamente.'
                : 'Não foi possível abrir o 3D. A ilustração e as instruções continuam disponíveis acima.',
          ),
        if (_state == _ViewerState.closed)
          const _ViewerNote(
            icon: Icons.view_in_ar_outlined,
            text:
                'Queres ver a repetição inteira? O modelo 3D já vem incluído na app.',
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (_state == _ViewerState.closed || _state == _ViewerState.failed)
              OutlinedButton.icon(
                onPressed: _open,
                icon: const Icon(Icons.view_in_ar_outlined),
                label: Text(
                  _state == _ViewerState.failed
                      ? 'Tentar 3D novamente'
                      : 'Abrir demonstração 3D',
                ),
              ),
            if (ready) ...[
              OutlinedButton.icon(
                onPressed: () => _command(_GuideView.side.apply),
                icon: const Icon(Icons.straighten_rounded),
                label: const Text('Vista lateral'),
              ),
              OutlinedButton.icon(
                onPressed: () => _command(_GuideView.diagonal.apply),
                icon: const Icon(Icons.view_in_ar_outlined),
                label: const Text('Vista diagonal'),
              ),
              FilledButton.tonalIcon(
                onPressed: () => _command(
                  // Use the articulated clip in the GLB, not the mesh clip.
                  (controller) => controller.playAnimation(
                    animationName: 'Human.rig',
                    loopCount: 1,
                  ),
                ),
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Ver uma repetição'),
              ),
              IconButton(
                onPressed: () =>
                    _command((controller) => controller.pauseAnimation()),
                tooltip: 'Pausar a demonstração 3D',
                style: IconButton.styleFrom(
                  minimumSize: const Size.square(48),
                ),
                icon: const Icon(Icons.pause_rounded),
              ),
              TextButton.icon(
                onPressed: () =>
                    _command((controller) => controller.stopAnimation()),
                icon: const Icon(Icons.restart_alt_rounded),
                label: const Text('Voltar à posição inicial'),
              ),
            ],
            if (active)
              TextButton.icon(
                onPressed: _close,
                icon: const Icon(Icons.close_rounded),
                label: const Text('Fechar 3D'),
              ),
          ],
        ),
      ],
    );
  }

  static Widget _buildViewport(
    BuildContext context,
    Flutter3DController controller,
    VoidCallback onLoad,
    VoidCallback onError,
  ) =>
      Flutter3DViewer(
        src: 'assets/models/push_up.glb',
        controller: controller,
        activeGestureInterceptor: false,
        enableTouch: true,
        progressBarColor: AppColors.mint,
        onLoad: (_) => onLoad(),
        onError: (_) => onError(),
      );
}

class _ViewerNote extends StatelessWidget {
  const _ViewerNote({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: AppColors.violet),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      );
}
