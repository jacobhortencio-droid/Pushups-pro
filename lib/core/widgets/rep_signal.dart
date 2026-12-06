import 'dart:math' as math;
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

/// Visual acknowledgement of a counted rep. It reacts only to increases, so
/// loading a session, undoing and switching the interface to the next series
/// do not celebrate something the athlete did not do.
class RepSignal extends StatefulWidget {
  final int count;
  final Color accent;

  const RepSignal({super.key, required this.count, required this.accent});

  @override
  State<RepSignal> createState() => _RepSignalState();
}

class _RepSignalState extends State<RepSignal>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
    value: 1,
  );

  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    if (_reduceMotion) _pulse.value = 1;
  }

  @override
  void didUpdateWidget(RepSignal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_reduceMotion || widget.count < oldWidget.count) {
      _pulse.value = 1;
    } else if (widget.count > oldWidget.count) {
      _pulse.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Semantics are provided by the surrounding control and not repeated for
    // every frame. The visible count changes immediately, never on a delay.
    final number = FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        '${widget.count}',
        style: TextStyle(
          color: widget.accent,
          fontSize: 72,
          height: 1,
          fontWeight: FontWeight.w900,
          letterSpacing: -3.5,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
    return ExcludeSemantics(
      child: SizedBox(
        height: 108,
        width: double.infinity,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _EnergyRails(accent: widget.accent, pulse: _pulse),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40),
              child: Center(
                child: AnimatedBuilder(
                  animation: _pulse,
                  child: number,
                  builder: (context, child) {
                    final beat = math.sin(_pulse.value * math.pi);
                    return Transform.scale(
                        scale: 1 + 0.065 * beat, child: child);
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EnergyRails extends CustomPainter {
  final Color accent;
  final Animation<double> pulse;

  _EnergyRails({required this.accent, required this.pulse})
      : super(repaint: pulse);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 136 || size.height < 30) return;
    final beat = math.sin(pulse.value * math.pi);
    final height = size.height;
    final center = height / 2;
    for (final isLeft in [true, false]) {
      canvas.save();
      if (!isLeft) {
        canvas.translate(size.width, 0);
        canvas.scale(-1, 1);
      }
      for (var i = 0; i < 3; i++) {
        final x = 7.0 + i * 8 + beat * (4 - i);
        final extent = 13.0 + 7 * i + 7 * beat;
        final path = Path()
          ..moveTo(x, center - extent)
          ..lineTo(x + 7, center - extent + 8)
          ..lineTo(x + 7, center + extent - 8)
          ..lineTo(x, center + extent);
        final opacity = (0.15 + i * 0.055 + 0.40 * beat).clamp(0.0, 1.0);
        canvas.drawPath(
            path,
            Paint()
              ..color = accent.withValues(alpha: opacity)
              ..style = PaintingStyle.stroke
              ..strokeCap = StrokeCap.round
              ..strokeWidth = 2);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_EnergyRails oldDelegate) =>
      oldDelegate.accent != accent || oldDelegate.pulse != pulse;
}
