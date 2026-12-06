import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'training_editorial_photo.dart';

/// Local, non-interactive editorial art. Motion is a short response to the
/// first reveal or a newly recorded workout, not an always-on animation.
class DashboardEnergyArtwork extends StatefulWidget {
  final int repsToday;

  const DashboardEnergyArtwork({super.key, required this.repsToday});

  @override
  State<DashboardEnergyArtwork> createState() => _DashboardEnergyArtworkState();
}

class _DashboardEnergyArtworkState extends State<DashboardEnergyArtwork>
    with SingleTickerProviderStateMixin {
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
    value: 1,
  );
  bool? _motionDisabled;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disabled = MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    final wasDisabled = _motionDisabled;
    _motionDisabled = disabled;
    if (disabled) {
      _reveal.value = 1;
    } else if (wasDisabled == null) {
      _reveal.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(covariant DashboardEnergyArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_motionDisabled == false && widget.repsToday > oldWidget.repsToday) {
      _reveal.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _reveal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        // The overlay repeats the real count already announced in hero copy.
        // It never receives focus and never changes text layout as it moves.
        child: RepaintBoundary(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              // Source aspect ratio is 700:875, fitted by height and right-aligned.
              // Place the fade over the actual photo boundary at each screen width.
              final photoStart = width > 0
                  ? math.max(0.31, 1 - (constraints.maxHeight * 0.8 / width))
                  : 0.31;
              return Stack(
                fit: StackFit.expand,
                children: [
                  const ColoredBox(color: Color(0xFF19161E)),
                  Positioned.fill(
                    left: width * 0.31,
                    child: const TrainingEditorialPhoto(
                      key: ValueKey('dashboard-editorial-photo'),
                      fit: BoxFit.fitHeight,
                      alignment: Alignment.centerRight,
                      background: Color(0xFF131116),
                    ),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: const [
                          Color(0xFF211C2C),
                          Color(0xFF211C2C),
                          Color(0x99211C2C),
                          Color(0x00211C2C),
                        ],
                        stops: [
                          0,
                          photoStart,
                          math.min(1, photoStart + 0.06),
                          math.min(1, photoStart + 0.18),
                        ],
                      ),
                    ),
                  ),
                  AnimatedBuilder(
                    animation: _reveal,
                    // Keep the photo and static copy out of the animation.
                    builder: (context, _) => CustomPaint(
                      key: const ValueKey('dashboard-energy-traces'),
                      painter: _EnergyTraces(
                        reveal: Curves.easeOutCubic.transform(_reveal.value),
                        active: widget.repsToday > 0,
                      ),
                    ),
                  ),
                  Positioned(
                    left: 21,
                    bottom: 18,
                    width: width * 0.46,
                    child: _EnergyStamp(repsToday: widget.repsToday),
                  ),
                  const Positioned(
                      top: 16, right: 17, child: _ViewfinderCorner()),
                ],
              );
            },
          ),
        ),
      );
}

class _EnergyStamp extends StatelessWidget {
  final int repsToday;

  const _EnergyStamp({required this.repsToday});

  @override
  Widget build(BuildContext context) {
    final stat = repsToday > 0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            SizedBox(
              width: 14,
              height: 2,
              child: ColoredBox(color: AppColors.mint),
            ),
            SizedBox(width: 6),
            Flexible(
              child: Text(
                'FLEXÕES / PRO',
                overflow: TextOverflow.ellipsis,
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  color: AppColors.mint,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.55,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        if (stat) ...[
          SizedBox(
            height: 39,
            child: FittedBox(
              alignment: Alignment.centerLeft,
              fit: BoxFit.scaleDown,
              child: Text(
                '$repsToday',
                textScaler: TextScaler.noScaling,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 41,
                  height: 1,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -1.8,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          const Text(
            'FLEXÕES HOJE',
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              color: AppColors.mint,
              fontSize: 10,
              letterSpacing: 1.2,
              fontWeight: FontWeight.w800,
            ),
          ),
        ] else
          const Text(
            'FORÇA EM\nMOVIMENTO',
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              color: Colors.white,
              fontSize: 20,
              height: 0.95,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.65,
            ),
          ),
      ],
    );
  }
}

class _ViewfinderCorner extends StatelessWidget {
  const _ViewfinderCorner();

  @override
  Widget build(BuildContext context) => const SizedBox(
        width: 16,
        height: 16,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: AppColors.mint),
              right: BorderSide(color: AppColors.mint),
            ),
          ),
        ),
      );
}

class _EnergyTraces extends CustomPainter {
  final double reveal;
  final bool active;

  const _EnergyTraces({required this.reveal, required this.active});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w < 1 || h < 1) return;
    final stroke = Paint()
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    final center = Offset(w * .72, h * .82);

    // Perspective guides ground the athlete on an implied training floor.
    stroke.color = AppColors.violet.withValues(alpha: .16);
    for (var i = -2; i <= 2; i++) {
      canvas.drawLine(center, Offset(w * (.72 + .19 * i), h), stroke);
    }
    final outline = Rect.fromCenter(
      center: center,
      width: w * .43,
      height: h * .16,
    );
    stroke
      ..strokeWidth = 1.3
      ..color = AppColors.mint.withValues(alpha: (active ? .88 : .52) * reveal);
    canvas.drawArc(
      outline,
      math.pi * .08,
      math.pi * (1.60 * reveal),
      false,
      stroke,
    );

    final light = Paint()
      ..shader = LinearGradient(
        colors: [
          AppColors.mint.withValues(alpha: 0),
          AppColors.mint.withValues(alpha: .28 * reveal),
          AppColors.mint.withValues(alpha: 0),
        ],
      ).createShader(Rect.fromLTWH(0, h - 1, w, 1));
    canvas.drawRect(Rect.fromLTWH(0, h - 1, w, 1), light);

    stroke
      ..strokeWidth = 1.2
      ..color = AppColors.mint.withValues(alpha: .68 * reveal);
    for (var i = 0; i < 3; i++) {
      final x = 20 + 7.0 * i;
      canvas.drawLine(Offset(x, 26), Offset(x + 5, 16), stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _EnergyTraces oldDelegate) =>
      oldDelegate.reveal != reveal || oldDelegate.active != active;
}
