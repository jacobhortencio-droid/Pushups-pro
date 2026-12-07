import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'local_guide_viewport.dart';

enum _ViewerState { closed, loading, ready, failed }

enum _GuideView { side, diagonal }

typedef _Orbit = ({double theta, double phi, double radius});

enum _GuideModel {
  classic(
    'Clássica',
    'assets/models/push_up.glb',
    'Human.rig',
    side: (theta: 90, phi: 82, radius: 105),
    diagonal: (theta: 55, phi: 65, radius: 110),
    cue:
        'De lado, segue ombros e anca. Na diagonal, observa o apoio das duas mãos.',
  ),
  incline(
    'Apoio elevado',
    'assets/models/push_up_incline.glb',
    'InclinePushUp',
    side: (theta: 0, phi: 82, radius: 106),
    diagonal: (theta: 30, phi: 65, radius: 112),
    cue:
        'Mantém as mãos no apoio e os pés no chão. De lado, vê como os ombros e a anca descem juntos.',
  ),
  wall(
    'Na parede',
    'assets/models/push_up_wall.glb',
    'WallPushUp',
    side: (theta: 0, phi: 86, radius: 107),
    diagonal: (theta: -30, phi: 73, radius: 115),
    cue:
        'Mantém as palmas na parede e os pés no chão. Repara como o corpo se aproxima da parede em bloco.',
  ),
  knees(
    'Nos joelhos',
    'assets/models/push_up_knees.glb',
    'KneePushUp',
    side: (theta: 0, phi: 82, radius: 108),
    diagonal: (theta: 30, phi: 65, radius: 112),
    cue:
        'Apoia os joelhos no tapete. Vê como os ombros e a anca descem juntos sem deslocar mãos nem joelhos.',
  );

  const _GuideModel(this.label, this.asset, this.clip,
      {required this.side, required this.diagonal, required this.cue});
  final String label;
  final String asset;
  final String clip;
  final _Orbit side;
  final _Orbit diagonal;
  final String cue;

  void orbit(Guide3DController controller, _GuideView view) {
    final target = view == _GuideView.side ? side : diagonal;
    controller.setCameraOrbit(target.theta, target.phi, target.radius);
  }
}

/// The viewport is injectable so guide behaviour can be tested without WebView.
typedef ExerciseViewportBuilder = Widget Function(
  BuildContext context,
  Guide3DController controller,
  String modelAsset,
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
  final Guide3DController Function()? controllerFactory;
  final Duration loadTimeout;

  @override
  State<Exercise3DDemo> createState() => _Exercise3DDemoState();
}

class _Exercise3DDemoState extends State<Exercise3DDemo>
    with WidgetsBindingObserver {
  _ViewerState _state = _ViewerState.closed;
  _GuideModel _model = _GuideModel.classic;
  Guide3DController? _controller;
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
      _controller = widget.controllerFactory?.call() ?? Guide3DController();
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
    _showView(_GuideView.side);
  }

  void _showView(_GuideView view) =>
      _command((controller) => _model.orbit(controller, view));

  void _command(void Function(Guide3DController) apply) {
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

  void _close({_GuideModel? nextModel}) {
    _timeout?.cancel();
    ++_generation;
    setState(() {
      _controller = null;
      _state = _ViewerState.closed;
      if (nextModel != null) _model = nextModel;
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
            'O 3D está disponível no Android. As etapas e posições continuam disponíveis no Guia.',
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
        Semantics(
          header: true,
          child: Text('Demonstrações 3D',
              style: Theme.of(context).textTheme.titleMedium),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final model in _GuideModel.values)
              ChoiceChip(
                label: Text(model.label),
                selected: model == _model,
                onSelected: (selected) {
                  if (selected && model != _model) _close(nextModel: model);
                },
              ),
          ],
        ),
        const SizedBox(height: 8),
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
                      _model.asset,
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
          _ViewerNote(
            icon: Icons.swipe_outlined,
            text: '${_model.cue} Também podes arrastar o modelo.',
          ),
        if (_state == _ViewerState.failed)
          _ViewerNote(
            icon: Icons.info_outline,
            text: _timedOut
                ? 'O 3D demorou a abrir. Usa as instruções do movimento no Guia ou tenta novamente.'
                : 'Não foi possível abrir o 3D. A ilustração e as instruções continuam disponíveis no Guia.',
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
                onPressed: () => _showView(_GuideView.side),
                icon: const Icon(Icons.straighten_rounded),
                label: const Text('Vista lateral'),
              ),
              OutlinedButton.icon(
                onPressed: () => _showView(_GuideView.diagonal),
                icon: const Icon(Icons.view_in_ar_outlined),
                label: const Text('Vista diagonal'),
              ),
              FilledButton.tonalIcon(
                onPressed: () => _command(
                  (controller) => controller.playAnimation(
                    animationName: _model.clip,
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
    Guide3DController controller,
    String modelAsset,
    VoidCallback onLoad,
    VoidCallback onError,
  ) =>
      LocalGuideViewport(
        modelAsset: modelAsset,
        controller: controller,
        onLoad: onLoad,
        onError: onError,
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
