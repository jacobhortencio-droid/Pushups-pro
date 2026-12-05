import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A frosted-looking surface without a per-card backdrop blur pass.
class LiquidGlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final BorderRadius borderRadius;
  final Color? tint;
  final VoidCallback? onTap;

  const LiquidGlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.borderRadius = const BorderRadius.all(Radius.circular(22)),
    this.tint,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final background = tint == null
        ? AppColors.surfaceRaised
        : Color.alphaBlend(tint!, AppColors.surfaceRaised);
    final decoration = BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [background, AppColors.surface],
      ),
      borderRadius: borderRadius,
      border: Border.all(color: AppColors.line),
    );
    final content = Padding(padding: padding, child: child);
    if (onTap == null) {
      return DecoratedBox(decoration: decoration, child: content);
    }
    return Material(
      color: Colors.transparent,
      borderRadius: borderRadius,
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: decoration,
        child: InkWell(
          onTap: onTap,
          borderRadius: borderRadius,
          child: content,
        ),
      ),
    );
  }
}
