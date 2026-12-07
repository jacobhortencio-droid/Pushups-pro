import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/rendering.dart' show CustomPainter;

import '../theme/app_theme.dart';

enum ProgressCardMetric {
  repetitions('Flexões', AppColors.mint),
  workouts('Treinos', AppColors.violet),
  activeDays('Dias ativos', AppColors.amber),
  peak('Flexões no melhor dia', AppColors.mintStrong);

  const ProgressCardMetric(this.label, this.accent);
  final String label;
  final Color accent;
}

/// Only aggregates enter the renderer. It never receives a WorkoutRecord,
/// date, account, routine name or device information.
typedef ProgressCardEntry = ({ProgressCardMetric metric, int value});

class ProgressShareCardPainter extends CustomPainter {
  static const width = 1080;
  static const height = 1350;

  ProgressShareCardPainter(
    this.days,
    Iterable<ProgressCardEntry> entries, {
    this.fontFamily,
  }) : entries = List.unmodifiable(entries);

  final int days;
  final List<ProgressCardEntry> entries;
  final String? fontFamily;

  static String formatValue(int number) {
    final digits = number.toString();
    return digits.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ');
  }

  String get accessibleLabel => [
        'Cartão de evolução, últimos $days dias',
        for (final item in entries)
          '${item.metric.label}: ${formatValue(item.value)}',
      ].join('. ');

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / width, size.height / height);
    const sheet = Rect.fromLTWH(0, 0, 1080, 1350);
    canvas.clipRect(sheet);
    canvas.drawRect(
      sheet,
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(36, 60),
          const Offset(960, 1220),
          const [Color(0xff29213d), Color(0xff13131c), Color(0xff101013)],
          const [0, .5, 1],
        ),
    );

    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = const Color(0xff514169);
    // Non-data ornament: never inadvertently reveals an unselected metric.
    for (var i = 0; i < 8; i++) {
      canvas.drawCircle(Offset(1020, 160 - i * 18.0), 95 + i * 38.0, line);
    }
    canvas.drawRect(
      const Rect.fromLTWH(76, 78, 32, 10),
      Paint()..color = AppColors.mint,
    );
    _text(canvas, 'FLEXÕES PRO', 128, 64, 440,
        fontSize: 34, color: AppColors.mint, weight: FontWeight.w900);
    _text(canvas, 'Evolução', 70, 175, 940,
        fontSize: 142, color: AppColors.text, weight: FontWeight.w900);

    final period = RRect.fromRectAndRadius(
        const Rect.fromLTWH(77, 374, 420, 72), const Radius.circular(36));
    canvas.drawRRect(period, Paint()..color = const Color(0xff39304e));
    _text(canvas, 'ÚLTIMOS $days DIAS', 105, 390, 360,
        fontSize: 35, color: AppColors.violet, weight: FontWeight.w800);

    if (entries.isEmpty) {
      _text(canvas, 'Escolhe os teus indicadores', 80, 660, 910,
          fontSize: 57, color: AppColors.muted, weight: FontWeight.w700);
    } else {
      final rows = entries.length;
      final tilesStart = rows <= 2 ? 555.0 : 502.0;
      final step = rows <= 2 ? 247.0 : 176.0;
      final tileHeight = step - 14;
      for (final (i, entry) in entries.indexed) {
        final top = tilesStart + step * i;
        final box = RRect.fromRectAndRadius(
          Rect.fromLTWH(77, top, 926, tileHeight),
          const Radius.circular(32),
        );
        canvas.drawRRect(box, Paint()..color = const Color(0xff211e2a));
        canvas.drawRRect(
          box,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = const Color(0xff494052),
        );
        final accent = entry.metric.accent;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(99, top + 30, 6, tileHeight - 60),
              const Radius.circular(3)),
          Paint()..color = accent,
        );
        _text(canvas, formatValue(entry.value), 130, top + 10, 780,
            fontSize: rows <= 2 ? 110 : 82,
            color: accent,
            weight: FontWeight.w900);
        _text(
            canvas, entry.metric.label, 134, top + (rows <= 2 ? 148 : 106), 770,
            fontSize: rows <= 2 ? 43 : 36,
            color: AppColors.text,
            weight: FontWeight.w700);
      }
    }

    canvas.drawLine(
      const Offset(77, 1242),
      const Offset(1003, 1242),
      line,
    );
    _text(canvas, 'TREINO A TREINO', 78, 1270, 830,
        fontSize: 27, color: AppColors.muted, weight: FontWeight.w800);
    canvas.restore();
  }

  void _text(
    Canvas canvas,
    String text,
    double left,
    double top,
    double width, {
    required double fontSize,
    required Color color,
    required FontWeight weight,
  }) {
    final painter = TextPainter(
      text: TextSpan(
          text: text,
          style: TextStyle(
            color: color,
            fontSize: fontSize,
            fontFamily: fontFamily,
            fontWeight: weight,
            height: 1,
          )),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
      maxLines: 1,
    )..layout();
    final factor = painter.width > width ? width / painter.width : 1.0;
    canvas.save();
    canvas.translate(left, top);
    canvas.scale(factor);
    painter.paint(canvas, Offset.zero);
    canvas.restore();
    painter.dispose();
  }

  Future<Uint8List> renderPng() async {
    if (entries.isEmpty) throw StateError('No metrics selected');
    final recorder = ui.PictureRecorder();
    paint(Canvas(recorder), const Size(width * 1.0, height * 1.0));
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(width, height);
      try {
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        if (png == null) throw StateError('PNG encoding failed');
        return png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant ProgressShareCardPainter oldDelegate) =>
      days != oldDelegate.days ||
      fontFamily != oldDelegate.fontFamily ||
      entries.length != oldDelegate.entries.length ||
      entries.indexed.any((entry) => entry.$2 != oldDelegate.entries[entry.$1]);
}
