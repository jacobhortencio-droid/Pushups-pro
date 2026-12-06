import 'package:flutter/material.dart';

import '../../models/workout_models.dart';
import '../theme/app_theme.dart';
import 'liquid_glass_card.dart';

enum _Variant {
  wall(
    variant: PushUpVariant.wall,
    focus: 'Apoio vertical',
    icon: Icons.wallpaper_outlined,
    start: 'Apoia as mãos numa parede firme, à altura dos ombros. '
        'Recua os pés e mantém o tronco alinhado.',
    lower: 'Dobra os cotovelos para aproximar o peito da parede, '
        'sem levar só a cabeça para a frente.',
    rise: 'Empurra a parede e volta à posição inicial com controlo.',
  ),
  incline(
    variant: PushUpVariant.incline,
    focus: 'Mãos acima dos pés',
    icon: Icons.stairs_outlined,
    start: 'Põe as mãos numa superfície firme e estável que não deslize. '
        'Estende as pernas e alinha ombros, anca e pés.',
    lower: 'Aproxima o peito da borda do apoio sem deixar a anca cair.',
    rise: 'Empurra o apoio. Sobe com o tronco e as pernas em conjunto.',
  ),
  knees(
    variant: PushUpVariant.knees,
    focus: 'Joelhos no chão',
    icon: Icons.airline_seat_legroom_reduced_outlined,
    start: 'Apoia os joelhos numa superfície confortável. '
        'Põe as mãos sob os ombros e alinha ombros, anca e joelhos.',
    lower: 'Dobra os cotovelos e aproxima o peito do chão '
        'sem sentar a anca sobre os calcanhares.',
    rise: 'Empurra o chão sem perder a linha entre ombros e joelhos.',
  ),
  floor(
    variant: PushUpVariant.floor,
    focus: 'Mãos e pés no chão',
    icon: Icons.fitness_center,
    start: 'Apoia mãos e pontas dos pés. Mantém a anca alinhada com '
        'os ombros e os calcanhares.',
    lower: 'Dobra os cotovelos para aproximar o peito do chão, '
        'sem deixar a anca cair nem abrir os braços em cruz.',
    rise: 'Empurra o chão e volta à posição inicial em bloco.',
  );

  const _Variant({
    required this.variant,
    required this.focus,
    required this.icon,
    required this.start,
    required this.lower,
    required this.rise,
  });

  final PushUpVariant variant;
  final String focus;
  final IconData icon;
  final String start;
  final String lower;
  final String rise;
}

class PushUpVariantGuide extends StatelessWidget {
  const PushUpVariantGuide({super.key});

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    return Column(
      key: const ValueKey('push-up-variant-guide'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('ESCOLHE O APOIO',
            style: styles.labelMedium?.copyWith(
                color: AppColors.mint,
                letterSpacing: 1.2,
                fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Semantics(
          header: true,
          child: Text('Quatro formas de fazer flexões',
              style: styles.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
        ),
        const SizedBox(height: 4),
        Text('Abre uma variante para ver a posição, a descida e a subida.',
            style: styles.bodyMedium?.copyWith(color: AppColors.muted)),
        const SizedBox(height: 10),
        for (final variant in _Variant.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _VariantCard(variant: variant),
          ),
      ],
    );
  }
}

class _VariantCard extends StatelessWidget {
  const _VariantCard({required this.variant});

  final _Variant variant;

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    return LiquidGlassCard(
      padding: EdgeInsets.zero,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: PageStorageKey('push-up-guide-${variant.variant.id}'),
          tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          childrenPadding: const EdgeInsets.fromLTRB(14, 2, 14, 14),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          expansionAnimationStyle: MediaQuery.disableAnimationsOf(context)
              ? AnimationStyle.noAnimation
              : null,
          leading: ExcludeSemantics(
            child: CircleAvatar(
              radius: 18,
              backgroundColor: AppColors.mint.withValues(alpha: 0.12),
              foregroundColor: AppColors.mint,
              child: Icon(variant.icon, size: 20),
            ),
          ),
          title: Text(variant.variant.label,
              style: styles.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
          subtitle: Text(variant.focus,
              style: styles.bodySmall?.copyWith(color: AppColors.muted)),
          children: [
            for (final (title, instruction) in [
              ('1. Posição inicial', variant.start),
              ('2. Descida', variant.lower),
              ('3. Subida', variant.rise),
            ]) ...[
              Text(title,
                  style:
                      styles.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
              Text(instruction, style: styles.bodyMedium),
              const SizedBox(height: 10),
            ],
            Text(
              variant.variant.supportsCamera
                  ? 'Contagem manual ou por câmara no Treino.'
                  : 'Regista as repetições manualmente no Treino. '
                      'A câmara não foi calibrada para esta variante.',
              style: styles.bodyMedium?.copyWith(color: AppColors.mint),
            ),
          ],
        ),
      ),
    );
  }
}
