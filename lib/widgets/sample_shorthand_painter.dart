import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/symbol_box.dart';
import '../models/word_token.dart';

/// Procedurally renders an authentic-looking Pitman Shorthand A4 practice page
/// (pure white paper, faint ruled notebook lines, classic Pitman geometric
/// strokes with thick/thin contrast, hooks, circles, and vowel dots/dashes)
/// aligned pixel-perfectly to [boxes].
class SampleShorthandPainter extends CustomPainter {
  const SampleShorthandPainter({
    required this.boxes,
    required this.tokens,
    this.isThumbnail = false,
  });

  final List<SymbolBox> boxes;
  final List<WordToken> tokens;
  final bool isThumbnail;

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = Colors.white;
    canvas.drawRect(Offset.zero & size, bgPaint);

    final scale = size.width / 420.0;

    // 1. Subtle notebook header.
    if (!isThumbnail) {
      final headerPaint = Paint()
        ..color = const Color(0xFFCFD8E3)
        ..strokeWidth = 1.0 * scale;
      final headerY = size.height * 0.105;
      canvas.drawLine(
        Offset(size.width * 0.08, headerY),
        Offset(size.width * 0.92, headerY),
        headerPaint,
      );

      _drawText(
        canvas,
        'PITMAN SHORTHAND  ·  EXERCISE 12',
        Offset(size.width * 0.082, size.height * 0.064),
        fontSize: 10.5 * scale,
        weight: FontWeight.w700,
        letterSpacing: 1.4 * scale,
        color: const Color(0xFF475569),
      );
      _drawText(
        canvas,
        'A4  210 × 297 mm',
        Offset(size.width * 0.72, size.height * 0.066),
        fontSize: 8.5 * scale,
        weight: FontWeight.w600,
        letterSpacing: 0.6 * scale,
        color: const Color(0xFF94A3B8),
      );
    }

    // 2. Subtle Pitman left margin rule & horizontal baseline rules per row.
    final marginPaint = Paint()
      ..color = const Color(0xFFF1C6C6).withValues(alpha: 0.65)
      ..strokeWidth = (isThumbnail ? 0.6 : 0.9) * scale;
    canvas.drawLine(
      Offset(size.width * 0.068, size.height * 0.118),
      Offset(size.width * 0.068, size.height * 0.955),
      marginPaint,
    );

    final linePaint = Paint()
      ..color = const Color(0xFFDDE5EF)
      ..strokeWidth = (isThumbnail ? 0.45 : 0.85) * scale;

    final drawnRows = <int>{};
    for (final box in boxes) {
      if (drawnRows.add(box.rowIndex)) {
        final baselineY = (box.top + box.height * 0.66) * size.height;
        canvas.drawLine(
          Offset(size.width * 0.068, baselineY),
          Offset(size.width * 0.93, baselineY),
          linePaint,
        );
      }
    }

    // 3. Draw realistic Pitman outlines inside each normalized box.
    for (int i = 0; i < boxes.length; i++) {
      final box = boxes[i];
      final rect = box.toRect(size);
      final token = i < tokens.length ? tokens[i] : null;
      final isPhrase = token?.isPhrase ?? false;
      final seed = _hashToken(token?.displayText ?? 'outline_$i', i);

      _drawPitmanOutline(
        canvas: canvas,
        rect: rect,
        seed: seed,
        isPhrase: isPhrase,
        scale: scale,
      );
    }

    // 4. Footer page indicator.
    if (!isThumbnail) {
      _drawText(
        canvas,
        'KEY HIDDEN · TAP ANY OUTLINE TO RESYNC',
        Offset(size.width * 0.255, size.height * 0.955),
        fontSize: 7.5 * scale,
        weight: FontWeight.w600,
        letterSpacing: 1.0 * scale,
        color: const Color(0xFFAEB9C7),
      );
    }
  }

  void _drawPitmanOutline({
    required Canvas canvas,
    required Rect rect,
    required int seed,
    required bool isPhrase,
    required double scale,
  }) {
    final insetX = rect.width * 0.14;
    final insetY = rect.height * 0.18;
    final inner = Rect.fromLTRB(
      rect.left + insetX,
      rect.top + insetY,
      rect.right - insetX,
      rect.bottom - insetY,
    );

    final segmentCount = isPhrase ? (2 + (seed % 2)) : (1 + (seed % 2));
    final rng = math.Random(seed);

    Offset cursor = Offset(
      inner.left + inner.width * (segmentCount == 1 ? 0.20 : 0.06),
      inner.top + inner.height * (0.30 + rng.nextDouble() * 0.45),
    );

    final inkColor = const Color(0xFF101318);
    final thinWidth = math.max(0.8, (isThumbnail ? 1.0 : 1.35) * scale);
    final thickWidth = math.max(1.6, (isThumbnail ? 1.9 : 2.75) * scale);

    for (int s = 0; s < segmentCount; s++) {
      final isHeavy = rng.nextInt(3) == 0;
      final strokePaint = Paint()
        ..color = inkColor
        ..strokeWidth = isHeavy ? thickWidth : thinWidth
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      final tEnd = (s + 1) / segmentCount;
      final nextX = inner.left +
          inner.width * (0.12 + 0.80 * tEnd) +
          (rng.nextDouble() - 0.5) * inner.width * 0.08;
      final nextY = inner.top + inner.height * (0.12 + rng.nextDouble() * 0.78);
      final end = Offset(
        nextX.clamp(inner.left + 2, inner.right - 2),
        nextY.clamp(inner.top + 2, inner.bottom - 2),
      );

      final kind = rng.nextInt(4);
      final path = Path()..moveTo(cursor.dx, cursor.dy);

      if (kind == 0) {
        // Straight Pitman stroke (P/B/T/D/Ch/J/K/G).
        path.lineTo(end.dx, end.dy);
      } else if (kind == 1 || kind == 2) {
        // Curved Pitman arc (F/V/Th/S/Z/Sh/M/N/L/R).
        final mid = (cursor + end) * 0.5;
        final dx = end.dx - cursor.dx;
        final dy = end.dy - cursor.dy;
        final curveDir = rng.nextBool() ? 1.0 : -1.0;
        final ctrl = Offset(
          mid.dx - dy * 0.38 * curveDir,
          mid.dy + dx * 0.38 * curveDir,
        );
        path.quadraticBezierTo(ctrl.dx, ctrl.dy, end.dx, end.dy);
      } else {
        // Hooked consonant outline.
        final hookR = math.min(inner.height * 0.24, 4.2 * scale);
        path.quadraticBezierTo(
          cursor.dx - hookR * 0.7,
          cursor.dy - hookR * 0.9,
          cursor.dx + hookR * 0.8,
          cursor.dy - hookR * 0.5,
        );
        path.lineTo(end.dx, end.dy);
      }

      canvas.drawPath(path, strokePaint);

      // Occasional S-circle at start or end of outline.
      if (s == 0 && rng.nextInt(4) == 0) {
        final circlePaint = Paint()
          ..color = inkColor
          ..strokeWidth = thinWidth * 0.95
          ..style = PaintingStyle.stroke;
        canvas.drawCircle(cursor, math.max(1.2, 2.3 * scale), circlePaint);
      }

      cursor = end;
    }

    // Detached Pitman vowel dot or light dash (classic feature of Pitman script).
    final vowelKind = rng.nextInt(3);
    if (vowelKind == 0) {
      final dotPaint = Paint()
        ..color = inkColor
        ..style = PaintingStyle.fill;
      final dotPos = Offset(
        inner.left + inner.width * (0.25 + rng.nextDouble() * 0.5),
        inner.top + inner.height * (rng.nextBool() ? 0.14 : 0.88),
      );
      canvas.drawCircle(dotPos, math.max(0.8, 1.35 * scale), dotPaint);
    } else if (vowelKind == 1) {
      final dashPaint = Paint()
        ..color = inkColor
        ..strokeWidth = math.max(0.7, 1.2 * scale)
        ..strokeCap = StrokeCap.round;
      final dy = inner.top + inner.height * (rng.nextBool() ? 0.12 : 0.88);
      final dx = inner.left + inner.width * (0.35 + rng.nextDouble() * 0.35);
      canvas.drawLine(
        Offset(dx, dy),
        Offset(dx + 3.2 * scale, dy - 1.4 * scale),
        dashPaint,
      );
    }
  }

  void _drawText(
    Canvas canvas,
    String text,
    Offset offset, {
    required double fontSize,
    required FontWeight weight,
    required double letterSpacing,
    required Color color,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: weight,
          letterSpacing: letterSpacing,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, offset);
  }

  int _hashToken(String value, int index) {
    int h = 17 + index * 37;
    for (final code in value.codeUnits) {
      h = (h * 31 + code) & 0x7FFFFFFF;
    }
    return h;
  }

  @override
  bool shouldRepaint(covariant SampleShorthandPainter oldDelegate) {
    return oldDelegate.boxes != boxes ||
        oldDelegate.tokens != tokens ||
        oldDelegate.isThumbnail != isThumbnail;
  }
}
