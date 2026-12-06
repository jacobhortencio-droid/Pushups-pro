import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

/// Compact, bundled WebP. Rendering never makes a network request.
class TrainingEditorialPhoto extends StatefulWidget {
  final BoxFit fit;
  final Alignment alignment;
  final Color background;
  const TrainingEditorialPhoto({
    super.key,
    this.fit = BoxFit.cover,
    this.alignment = const Alignment(0.20, -0.58),
    this.background = AppColors.field,
  });

  @override
  State<TrainingEditorialPhoto> createState() => _TrainingEditorialPhotoState();
}

class _TrainingEditorialPhotoState extends State<TrainingEditorialPhoto> {
  static final Future<Uint8List> _art = rootBundle
      .loadString('assets/artwork/flex-hero.webp.b64')
      .then((data) => base64Decode(data.trim()));

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: widget.background),
        FutureBuilder<Uint8List>(
          future: _art,
          builder: (context, snapshot) {
            final bytes = snapshot.data;
            if (bytes == null) return const SizedBox.expand();
            return Image.memory(
              bytes,
              cacheWidth: 700,
              fit: widget.fit,
              alignment: widget.alignment,
              excludeFromSemantics: true,
              errorBuilder: (_, __, ___) => const SizedBox.expand(),
            );
          },
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.center,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, Color(0x880F0E18)],
            ),
          ),
        ),
      ],
    ),
  );
}
