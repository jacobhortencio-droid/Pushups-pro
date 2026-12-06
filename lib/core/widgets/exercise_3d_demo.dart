import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_3d_controller/flutter_3d_controller.dart';

import '../theme/app_theme.dart';

enum _ViewerState { closed, loading, ready, failed }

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
    this.loadTimeout = const Duration(seconds: 12),
  });

  final ExerciseViewportBuilder? viewportBuilder;
  final Duration loadTimeout;

  @override
  State<Exercise3DDemo> createState() => _Exercise3DDemoState();
}

class _Exercise3DDemoState extends State<Exercise3DDemo> {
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
      _controller = Flutter3DController();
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
  void dispose() {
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
                'Arrasta para mudar de ângulo. A demonstração só se move quando pedires.',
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
              FilledButton.tonalIcon(
                onPressed: () {
                  // Use the articulated clip in the GLB, not the mesh clip.
                  _controller!
                      .playAnimation(animationName: 'Human.rig', loopCount: 1);
                },
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Ver uma repetição'),
              ),
              IconButton(
                onPressed: () => _controller!.pauseAnimation(),
                tooltip: 'Pausar a demonstração 3D',
                style: IconButton.styleFrom(
                  minimumSize: const Size.square(48),
                ),
                icon: const Icon(Icons.pause_rounded),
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
