import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

/// Compact, bundled WebP. Rendering never makes a network request.
class TrainingEditorialPhoto extends StatefulWidget {
  const TrainingEditorialPhoto({super.key});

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
            const ColoredBox(color: AppColors.field),
            FutureBuilder<Uint8List>(
              future: _art,
              builder: (context, snapshot) {
                final bytes = snapshot.data;
                if (bytes == null) return const SizedBox.expand();
                return Image.memory(
                  bytes,
                  cacheWidth: 700,
                  fit: BoxFit.cover,
                  alignment: const Alignment(0.20, -0.58),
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
