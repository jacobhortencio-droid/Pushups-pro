import 'package:flutter/material.dart';
import 'package:flutter_3d_controller/flutter_3d_controller.dart';

import '../theme/app_theme.dart';

class Exercise3DDemo extends StatefulWidget {
  const Exercise3DDemo({super.key});

  @override
  State<Exercise3DDemo> createState() => _Exercise3DDemoState();
}

class _Exercise3DDemoState extends State<Exercise3DDemo> {
  final Flutter3DController _controller = Flutter3DController();
  bool _failed = false;
  bool _loaded = false;

  void _playAnimation() {
    if (!_loaded) return;
    _controller.playAnimation();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 238,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: AppColors.ink.withOpacity(0.82),
        border: Border.all(color: AppColors.mint.withOpacity(0.18)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          if (!_failed)
            Flutter3DViewer(
              src: 'assets/models/push_up.glb',
              controller: _controller,
              activeGestureInterceptor: true,
              enableTouch: true,
              progressBarColor: AppColors.mint,
              onLoad: (_) {
                if (!mounted) return;
                setState(() => _loaded = true);
                _playAnimation();
              },
              onError: (_) {
                if (!mounted) return;
                setState(() => _failed = true);
              },
            ),
          if (_failed) const _ThreeDFallback(),
          Positioned(
            left: 14,
            right: 14,
            top: 12,
            child: Row(
              children: [
                const Icon(Icons.view_in_ar, color: AppColors.mint, size: 18),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Demonstração 3D • flexão clássica',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                  ),
                ),
                if (_loaded)
                  IconButton(
                    tooltip: 'Reproduzir animação',
                    onPressed: _playAnimation,
                    icon: const Icon(Icons.replay, size: 18),
                    color: AppColors.mint,
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          ),
          if (!_failed && !_loaded)
            const Positioned(
              bottom: 12,
              left: 0,
              right: 0,
              child: Text(
                'A preparar a demonstração local…',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.muted, fontSize: 11),
              ),
            ),
        ],
      ),
    );
  }
}

class _ThreeDFallback extends StatelessWidget {
  const _ThreeDFallback();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: const [
            Icon(Icons.accessibility_new, color: AppColors.mint, size: 46),
            SizedBox(height: 8),
            Text('Modo leve ativo',
                style: TextStyle(fontWeight: FontWeight.w800)),
            SizedBox(height: 4),
            Text(
              'A demonstração vetorial continua disponível neste dispositivo.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
