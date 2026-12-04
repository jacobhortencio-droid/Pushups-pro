import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/theme/app_theme.dart';
import '../core/widgets/exercise_3d_demo.dart';
import '../core/widgets/liquid_glass_card.dart';

class GuideScreen extends StatefulWidget {
  const GuideScreen({super.key});

  @override
  State<GuideScreen> createState() => _GuideScreenState();
}

class _GuideScreenState extends State<GuideScreen> {
  int _waterMl = 0;
  bool _showAdvancedFasting = false;

  @override
  void initState() {
    super.initState();
    _loadWater();
  }

  Future<void> _loadWater() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() => _waterMl = prefs.getInt('guide_water_ml') ?? 0);
  }

  static const _variations = [
    (
      'Clássica',
      'Peito, tríceps e core',
      'Mãos sob os ombros; corpo em linha; cotovelos a cerca de 45°.'
    ),
    (
      'Diamante',
      'Tríceps e peito interno',
      'Polegares e indicadores formam um triângulo. Desça com controlo.'
    ),
    (
      'Aberta',
      'Peito e deltoide anterior',
      'Mãos mais afastadas que os ombros, sem deixar o cotovelo abrir totalmente.'
    ),
    (
      'Inclinada',
      'Peito e ombros',
      'Mãos numa superfície elevada. Ideal para regressar ao treino com técnica.'
    ),
    (
      'Declinada',
      'Peito superior e ombros',
      'Pés elevados apenas quando a linha do corpo estiver estável.'
    ),
    (
      'Pike',
      'Ombros e tríceps',
      'Anca alta, cabeça entre as mãos e movimento vertical controlado.'
    ),
  ];

  void _addWater(int amount) {
    final next = (_waterMl + amount).clamp(0, 5000).toInt();
    setState(() => _waterMl = next);
    SharedPreferences.getInstance()
        .then((prefs) => prefs.setInt('guide_water_ml', next));
  }

  @override
  Widget build(BuildContext context) {
    final waterProgress = (_waterMl / 2200).clamp(0.0, 1.0);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Text('Guia de execução',
            style: Theme.of(context)
                .textTheme
                .headlineSmall
                ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.5)),
        const SizedBox(height: 4),
        const Text('Treina melhor quando cada repetição tem intenção.',
            style: TextStyle(color: AppColors.muted)),
        const SizedBox(height: 16),
        const Exercise3DDemo(),
        const SizedBox(height: 14),
        LiquidGlassCard(
          tint: AppColors.surfaceRaised.withOpacity(0.82),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('A repetição perfeita',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              const Text(
                  'Usa esta sequência como referência antes de aumentar a carga.',
                  style: TextStyle(color: AppColors.muted, fontSize: 13)),
              const SizedBox(height: 16),
              SizedBox(
                  height: 190,
                  child: CustomPaint(
                      painter: _PushUpPainter(),
                      child: const SizedBox.expand())),
              const SizedBox(height: 8),
              const _CueRow(
                  icon: Icons.looks_one,
                  title: 'Posição',
                  text:
                      'Mãos firmes, punhos neutros e ombros afastados das orelhas.'),
              const _CueRow(
                  icon: Icons.looks_two,
                  title: 'Descida',
                  text:
                      'Inspira e desce até o peito se aproximar do chão, sem colapsar a lombar.'),
              const _CueRow(
                  icon: Icons.looks_3,
                  title: 'Subida',
                  text:
                      'Expira, empurra o chão e mantém o corpo como uma linha única.'),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _SectionTitle(
            title: 'Variações para evoluir',
            subtitle: 'Escolhe a variante pelo objetivo, não pelo ego.'),
        const SizedBox(height: 8),
        ..._variations.map((item) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: LiquidGlassCard(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                            color: AppColors.mint.withOpacity(0.14),
                            borderRadius: BorderRadius.circular(14)),
                        child: const Icon(Icons.fitness_center,
                            color: AppColors.mint)),
                    const SizedBox(width: 12),
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          Text(item.$1,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w800)),
                          Text(item.$2,
                              style: const TextStyle(
                                  color: AppColors.mint, fontSize: 12)),
                          const SizedBox(height: 2),
                          Text(item.$3,
                              style: const TextStyle(
                                  color: AppColors.muted, fontSize: 12))
                        ])),
                  ],
                ),
              ),
            )),
        const SizedBox(height: 8),
        _SectionTitle(
            title: 'Hidratação ao longo do dia',
            subtitle:
                'Meta inicial orientativa: 2,2 L. Ajusta ao calor, suor e indicação clínica.'),
        const SizedBox(height: 8),
        LiquidGlassCard(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              const Text('Hoje', style: TextStyle(fontWeight: FontWeight.w800)),
              Text('$_waterMl / 2200 ml',
                  style: const TextStyle(
                      color: AppColors.mint, fontWeight: FontWeight.w800))
            ]),
            const SizedBox(height: 12),
            ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                    value: waterProgress,
                    minHeight: 10,
                    backgroundColor: Colors.white10,
                    valueColor: const AlwaysStoppedAnimation(AppColors.mint))),
            const SizedBox(height: 10),
            const _HydrationAnimation(),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              FilledButton.tonal(
                  onPressed: () => _addWater(250),
                  child: const Text('+250 ml')),
              FilledButton.tonal(
                  onPressed: () => _addWater(500),
                  child: const Text('+500 ml')),
              TextButton(
                  onPressed: () {
                    setState(() => _waterMl = 0);
                    SharedPreferences.getInstance()
                        .then((prefs) => prefs.setInt('guide_water_ml', 0));
                  },
                  child: const Text('Reiniciar'))
            ]),
            const SizedBox(height: 8),
            const Text(
                'Sugestão: bebe 250–400 ml ao acordar, pequenos copos entre refeições e água antes/depois do treino. Não forces água em excesso.',
                style: TextStyle(color: AppColors.muted, fontSize: 12)),
          ]),
        ),
        const SizedBox(height: 14),
        _SectionTitle(
            title: 'Nutrição e jejum',
            subtitle:
                'Orientação geral, não substitui nutricionista ou médico.'),
        const SizedBox(height: 8),
        LiquidGlassCard(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const _NutritionRow(
                icon: Icons.restaurant,
                title: 'Antes do treino',
                text:
                    'Se tiver fome, escolhe algo simples com hidratos e proteína: banana com iogurte, aveia ou pão com ovo.'),
            const _NutritionRow(
                icon: Icons.refresh,
                title: 'Depois do treino',
                text:
                    'Nas próximas horas, combina proteína, hidratos, vegetais e água. A consistência vale mais que suplementos.'),
            const _NutritionRow(
                icon: Icons.schedule,
                title: 'Jejum',
                text:
                    'Para adultos saudáveis, começa por uma janela noturna confortável de 12 horas, sem treinar intensamente em jejum prolongado.'),
            SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Mostrar opções avançadas de jejum'),
                subtitle: const Text(
                    'Nunca usar em menores, gravidez, diabetes, histórico de distúrbios alimentares ou orientação clínica contrária.'),
                value: _showAdvancedFasting,
                onChanged: (value) =>
                    setState(() => _showAdvancedFasting = value)),
            if (_showAdvancedFasting)
              const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                      'Opção conservadora: 12–14 horas noturnas, 2 a 3 vezes por semana, mantendo hidratação e interrompendo se houver tontura, fraqueza ou compulsão alimentar.',
                      style: TextStyle(
                          color: AppColors.amber, fontSize: 12, height: 1.35))),
          ]),
        ),
      ],
    );
  }
}

class _HydrationAnimation extends StatefulWidget {
  const _HydrationAnimation();

  @override
  State<_HydrationAnimation> createState() => _HydrationAnimationState();
}

class _HydrationAnimationState extends State<_HydrationAnimation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2200))
    ..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 116,
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) => CustomPaint(
              painter: _HydrationPainter(progress: _controller.value),
              child: child,
            ),
            child: const SizedBox.expand(),
          ),
        ),
      );
}

class _HydrationPainter extends CustomPainter {
  final double progress;
  const _HydrationPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.54);
    final pulse = 1 + math.sin(progress * math.pi * 2) * 0.025;
    final water = Paint()
      ..color = AppColors.mint.withOpacity(0.14)
      ..style = PaintingStyle.fill;
    final glass = Paint()
      ..color = AppColors.mint.withOpacity(0.72)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;
    final skin = Paint()
      ..color = AppColors.amber
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    final shirt = Paint()
      ..color = Colors.white.withOpacity(0.86)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    final line = Paint()
      ..color = AppColors.mint.withOpacity(0.20)
      ..strokeWidth = 2;

    canvas.drawLine(Offset(size.width * 0.12, size.height * 0.88),
        Offset(size.width * 0.88, size.height * 0.88), line);
    final bottle = Rect.fromCenter(
        center: center.translate(size.width * 0.20, size.height * 0.04),
        width: 34 * pulse,
        height: 62 * pulse);
    canvas.drawRRect(
        RRect.fromRectAndRadius(bottle, const Radius.circular(10)), glass);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(bottle.left + 4, bottle.top + bottle.height * 0.42,
                bottle.width - 8, bottle.height * 0.48),
            const Radius.circular(7)),
        water);
    canvas.drawLine(Offset(bottle.center.dx - 7, bottle.top - 5),
        Offset(bottle.center.dx + 7, bottle.top - 5), glass);

    final head = center.translate(-size.width * 0.18, -size.height * 0.25);
    canvas.drawCircle(head, 15 * pulse, skin);
    final shoulder = head.translate(size.width * 0.02, 27);
    final elbow = shoulder.translate(size.width * 0.13, 27);
    final hand = elbow.translate(
        size.width * 0.10, -18 + math.sin(progress * math.pi * 2) * 3);
    canvas.drawLine(shoulder, elbow, shirt);
    canvas.drawLine(elbow, hand, skin);
    canvas.drawLine(
        shoulder, shoulder.translate(-size.width * 0.10, 38), shirt);
    canvas.drawLine(shoulder.translate(-size.width * 0.10, 38),
        Offset(size.width * 0.26, size.height * 0.84), shirt);
    canvas.drawLine(shoulder, shoulder.translate(size.width * 0.10, 40), shirt);
    canvas.drawLine(shoulder.translate(size.width * 0.10, 40),
        Offset(size.width * 0.57, size.height * 0.84), shirt);
    final sip = Offset.lerp(hand, bottle.topLeft + Offset(4, 8),
        0.28 + math.sin(progress * math.pi * 2) * 0.04)!;
    canvas.drawLine(hand, sip, skin);
    canvas.drawCircle(Offset(size.width * 0.34, size.height * 0.27), 3.5,
        Paint()..color = AppColors.mint);
    canvas.drawCircle(Offset(size.width * 0.39, size.height * 0.21), 2.5,
        Paint()..color = AppColors.mint.withOpacity(0.65));
    final label = TextPainter(
        text: const TextSpan(
            text: 'pausa • hidrata • continua',
            style: TextStyle(
                color: AppColors.mint,
                fontSize: 11,
                fontWeight: FontWeight.w700)),
        textDirection: TextDirection.ltr)
      ..layout();
    label.paint(canvas, Offset(size.width * 0.08, 5));
  }

  @override
  bool shouldRepaint(covariant _HydrationPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class _SectionTitle extends StatelessWidget {
  final String title;
  final String subtitle;
  const _SectionTitle({required this.title, required this.subtitle});
  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        const SizedBox(height: 3),
        Text(subtitle,
            style: const TextStyle(color: AppColors.muted, fontSize: 12))
      ]);
}

class _CueRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String text;
  const _CueRow({required this.icon, required this.title, required this.text});
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(top: 9),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: AppColors.mint, size: 18),
        const SizedBox(width: 8),
        Expanded(
            child: RichText(
                text: TextSpan(
                    style: const TextStyle(
                        color: Colors.white, fontSize: 12, height: 1.3),
                    children: [
              TextSpan(
                  text: '$title: ',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              TextSpan(
                  text: text, style: const TextStyle(color: AppColors.muted))
            ])))
      ]));
}

class _NutritionRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String text;
  const _NutritionRow(
      {required this.icon, required this.title, required this.text});
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(bottom: 13),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: AppColors.amber, size: 20),
        const SizedBox(width: 10),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text(text,
              style: const TextStyle(
                  color: AppColors.muted, fontSize: 12, height: 1.3))
        ]))
      ]));
}

class _PushUpPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = AppColors.mint
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final joint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    final baseY = size.height * 0.68;
    final shoulder = Offset(size.width * 0.42, baseY - 34);
    final hip = Offset(size.width * 0.63, baseY - 20);
    final knee = Offset(size.width * 0.78, baseY - 7);
    final hand = Offset(size.width * 0.25, baseY + 10);
    final foot = Offset(size.width * 0.9, baseY + 10);
    canvas.drawLine(hand, shoulder, line);
    canvas.drawLine(shoulder, hip, line);
    canvas.drawLine(hip, knee, line);
    canvas.drawLine(knee, foot, line);
    canvas.drawLine(
        shoulder.translate(0, 2), Offset(size.width * 0.37, baseY + 12), line);
    for (final point in [shoulder, hip, knee, hand, foot])
      canvas.drawCircle(point, 7, joint);
    final floor = Paint()
      ..color = AppColors.mint.withOpacity(0.22)
      ..strokeWidth = 3;
    canvas.drawLine(Offset(size.width * 0.16, baseY + 18),
        Offset(size.width * 0.94, baseY + 18), floor);
    final label = TextPainter(
        text: const TextSpan(
            text: 'corpo em linha única',
            style: TextStyle(
                color: AppColors.mint,
                fontSize: 12,
                fontWeight: FontWeight.w700)),
        textDirection: TextDirection.ltr)
      ..layout();
    label.paint(canvas, Offset(size.width * 0.28, 12));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
