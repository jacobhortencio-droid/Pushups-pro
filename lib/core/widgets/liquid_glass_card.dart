import 'dart:ui';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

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
    final content = ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: tint ?? AppColors.surface.withOpacity(0.78),
            borderRadius: borderRadius,
            border: Border.all(color: Colors.white.withOpacity(0.10)),
            boxShadow: [
              BoxShadow(
                  color: AppColors.mintStrong.withOpacity(0.08),
                  blurRadius: 28,
                  offset: const Offset(0, 12)),
            ],
          ),
          child: child,
        ),
      ),
    );
    return onTap == null
        ? content
        : Semantics(
            button: true,
            child: InkWell(
                onTap: onTap, borderRadius: borderRadius, child: content));
  }
}
