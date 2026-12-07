import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

enum _FormPhase {
  setup(
    'Base',
    'Cria uma base forte',
    'Coloca as mãos por baixo dos ombros. Contrai ligeiramente o abdómen e mantém a cabeça alinhada com a coluna.',
    'Estabiliza',
    0.0,
    Icons.horizontal_rule_rounded,
  ),
  descend(
    'Descida',
    'Desce com controlo',
    'Inspira. Aproxima o peito do chão enquanto os cotovelos vão para trás e ligeiramente para fora. Não deixes a anca cair.',
    'Inspira',
    1.0,
    Icons.south_rounded,
  ),
  drive(
    'Subida',
    'Empurra o chão',
    'Expira. Empurra com as duas mãos até voltares à posição inicial, sem levantar primeiro os ombros nem a anca.',
    'Expira',
    0.0,
    Icons.north_rounded,
  );

  const _FormPhase(
      this.label, this.title, this.cue, this.breath, this.depth, this.icon);

  final String label;
  final String title;
  final String cue;
  final String breath;
  final double depth;
  final IconData icon;
}

/// A lightweight side view. The phases depict technique, not measurements.
class ExerciseFormStage extends StatefulWidget {
  const ExerciseFormStage({super.key});

  @override
  State<ExerciseFormStage> createState() => _ExerciseFormStageState();
}

class _ExerciseFormStageState extends State<ExerciseFormStage> {
  _FormPhase _phase = _FormPhase.setup;

  @override
  Widget build(BuildContext context) {
    final phase = _phase;
    final reducedMotion = MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: const RadialGradient(
              center: Alignment(0.42, -0.46),
              radius: 1.14,
              colors: [AppColors.field, AppColors.ink],
            ),
            border: Border.all(color: AppColors.line),
          ),
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Icon(phase.icon, size: 17, color: colors.primary),
                  Text(
                    '0${phase.index + 1} / 03 · ${phase.breath}',
                    style: TextStyle(
                        color: colors.primary, fontWeight: FontWeight.w800),
                  ),
                ],
              ),
              SizedBox(
                height: 142,
                width: double.infinity,
                child: ExcludeSemantics(
                  child: RepaintBoundary(
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey(reducedMotion),
                      tween: Tween<double>(end: phase.depth),
                      duration: reducedMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 360),
                      curve: Curves.easeInOutCubic,
                      builder: (context, depth, _) => CustomPaint(
                        key: const ValueKey('exercise-form-illustration'),
                        painter: _FormPainter(depth, phase),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final item in _FormPhase.values)
              ChoiceChip(
                label: Text('${item.index + 1}. ${item.label}'),
                selected: item == phase,
                showCheckmark: false,
                onSelected: (selected) {
                  if (selected) setState(() => _phase = item);
                },
                materialTapTargetSize: MaterialTapTargetSize.padded,
              ),
          ],
        ),
        const SizedBox(height: 10),
        Semantics(
          liveRegion: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(phase.title,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(phase.cue,
                  style:
                      TextStyle(color: colors.onSurfaceVariant, height: 1.4)),
            ],
          ),
        ),
      ],
    );
  }
}

class _FormPainter extends CustomPainter {
  const _FormPainter(this.depth, this.phase);

  final double depth;
  final _FormPhase phase;

  void _stroke(
      Canvas canvas, Offset start, Offset end, double width, Color color) {
    canvas.drawLine(
        start,
        end,
        Paint()
          ..color = color
          ..strokeCap = StrokeCap.round
          ..strokeWidth = width);
  }

  void _chain(Canvas canvas, List<Offset> points, double width, Color color) {
    for (var index = 1; index < points.length; ++index) {
      _stroke(canvas, points[index - 1], points[index], width, color);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    const view = Size(300, 140);
    final fit = applyBoxFit(BoxFit.contain, view, size).destination;
    if (fit.isEmpty) return;
    final rect = Alignment.center.inscribe(fit, Offset.zero & size);
    canvas.save();
    canvas.translate(rect.left, rect.top);
    canvas.scale(fit.width / view.width);

    final grid = Paint()
      ..strokeWidth = 1
      ..color = AppColors.violet.withValues(alpha: 0.23);
    for (var x = 10.0; x <= 290; x += 28) {
      canvas.drawLine(
          Offset(150 + (x - 150) * 0.54, 100), Offset(x, 135), grid);
    }
    for (final y in [101.0, 109.0, 120.0, 134.0]) {
      final span = lerpDouble(88, 147, (y - 100) / 34)!;
      canvas.drawLine(Offset(150 - span, y), Offset(150 + span, y), grid);
    }
    final shadow =
        Rect.fromCenter(center: const Offset(157, 110), width: 236, height: 30);
    canvas.drawOval(
        shadow,
        Paint()
          ..shader = const RadialGradient(
                  colors: [Color(0xCC0A0911), Color(0x000A0911)])
              .createShader(shadow));

    final head =
        Offset.lerp(const Offset(56, 37), const Offset(43, 70), depth)!;
    final shoulder =
        Offset.lerp(const Offset(84, 55), const Offset(76, 82), depth)!;
    final elbow =
        Offset.lerp(const Offset(86, 81), const Offset(101, 85), depth)!;
    const wrist = Offset(90, 109);
    const toes = Offset(260, 109);
    final hip = Offset.lerp(shoulder, toes, 0.42)!;
    final knee = Offset.lerp(shoulder, toes, 0.73)!;
    final ankle = Offset.lerp(shoulder, toes, 0.92)!;
    const far = Offset(5, -6);

    for (var x = 14.0; x < 284; x += 12) {
      _stroke(canvas, Offset(x, 115), Offset(x + 6, 115), 1.4,
          AppColors.violet.withValues(alpha: 0.38));
    }
    _chain(canvas, [shoulder + far, elbow + far, wrist + far], 10,
        AppColors.fieldOutline);
    _chain(canvas, [hip + far, knee + far, ankle + far, toes + far], 12,
        AppColors.fieldOutline);
    _chain(canvas, [hip, knee, ankle], 14, AppColors.mintStrong);
    _stroke(canvas, ankle, toes, 10, AppColors.violet);
    _stroke(canvas, shoulder, hip, 21, AppColors.mint);
    _stroke(canvas, shoulder.translate(1, -3), hip.translate(-4, -3), 3,
        AppColors.text.withValues(alpha: 0.64));
    _stroke(canvas, head.translate(6, 3), shoulder, 9, AppColors.violet);
    canvas.drawCircle(head, 12, Paint()..color = AppColors.violet);
    canvas.drawArc(
        Rect.fromCircle(center: head, radius: 8),
        3.35,
        1.5,
        false,
        Paint()
          ..color = AppColors.text
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round);
    _chain(canvas, [shoulder, elbow, wrist, wrist.translate(-10, 2)], 10,
        AppColors.violet);

    final cue = switch (phase) {
      _FormPhase.setup => wrist,
      _FormPhase.descend => elbow,
      _FormPhase.drive => shoulder,
    };
    canvas.drawCircle(
        cue,
        8,
        Paint()
          ..color = AppColors.mint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FormPainter oldDelegate) =>
      oldDelegate.depth != depth || oldDelegate.phase != phase;
}
