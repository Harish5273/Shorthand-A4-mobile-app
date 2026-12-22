import 'dart:io';

import 'package:flutter/material.dart';

import '../app/app_theme.dart';
import '../models/practice_page.dart';
import '../models/symbol_box.dart';
import 'sample_shorthand_painter.dart';

/// Pure white A4 sheet canvas (`210:297` exact aspect ratio) featuring:
/// - Realistic Studio Desk soft drop shadows.
/// - Cleaned shorthand bitmap OR procedural sample Pitman page.
/// - Smooth 120ms ease-out animated amber highlight cursor (`#FFC107` @ 30%
///   with crisp 1.5px border and rounded corners).
/// - Tap-to-Resync hit testing that works accurately at any zoom/pan level.
class A4SheetCanvas extends StatelessWidget {
  const A4SheetCanvas({
    super.key,
    required this.page,
    required this.currentIndex,
    required this.width,
    required this.onSymbolTapped,
    this.onBackgroundTapped,
    this.showBoxGuides = false,
    this.showCursorBox = false,
    this.showYellowHighlighter = true,
    this.activeRowBand,
    this.rulerNormY = 0.08,
    this.onRulerDragged,
  });

  final PracticePage page;
  final int currentIndex;
  final double width;
  final ValueChanged<int> onSymbolTapped;
  final VoidCallback? onBackgroundTapped;
  final bool showBoxGuides;

  /// Disabled by default so unverified pixel-guessed boxes never highlight
  /// the wrong shorthand outline or blank space during practice.
  final bool showCursorBox;

  /// Displays a translucent glowing yellow highlighter strip on the current
  /// shorthand line (snapped to verified row bands when available, or as a
  /// smooth draggable reading ruler on scanned photos).
  final bool showYellowHighlighter;
  final Rect? activeRowBand;
  final double rulerNormY;
  final ValueChanged<double>? onRulerDragged;

  static const double aspectRatio = 210 / 297;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final height = width / aspectRatio;
    final activeBox = page.boxForIndex(currentIndex);

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: AppTheme.paperWhite,
        borderRadius: BorderRadius.circular(4),
        boxShadow: isDark
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.48),
                  blurRadius: 34,
                  spreadRadius: 2,
                  offset: const Offset(0, 14),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ]
            : [
                BoxShadow(
                  color: const Color(0xFF1E293B).withValues(alpha: 0.16),
                  blurRadius: 32,
                  spreadRadius: 1,
                  offset: const Offset(0, 14),
                ),
                BoxShadow(
                  color: const Color(0xFF1E293B).withValues(alpha: 0.08),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) => _handleTap(details.localPosition, Size(width, height)),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 1. Pure white A4 shorthand image or procedural sample sheet.
              _buildSheetArtwork(),

              // 2. Clean Yellow Line Highlighter (snaps to real row bands when
              //    available; otherwise acts as a smooth draggable reading ruler).
              if (showYellowHighlighter && activeRowBand != null)
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 150),
                  curve: Curves.easeOut,
                  left: activeRowBand!.left * width,
                  top: activeRowBand!.top * height,
                  width: activeRowBand!.width * width,
                  height: activeRowBand!.height * height,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFEA00).withValues(alpha: 0.36),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: const Color(0xFFF59E0B).withValues(alpha: 0.90),
                          width: 1.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFFFFEA00)
                                .withValues(alpha: 0.42),
                            blurRadius: 12,
                            spreadRadius: 0.5,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              if (showYellowHighlighter && activeRowBand == null)
                Positioned(
                  left: width * 0.03,
                  right: width * 0.03,
                  top: (rulerNormY * height - height * 0.017)
                      .clamp(4.0, height - height * 0.034 - 4.0),
                  height: (height * 0.034).clamp(18.0, 42.0),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onVerticalDragUpdate: (details) {
                      final next = (rulerNormY + (details.delta.dy / height))
                          .clamp(0.03, 0.96);
                      onRulerDragged?.call(next);
                    },
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFEA00).withValues(alpha: 0.32),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: const Color(0xFFF59E0B).withValues(alpha: 0.85),
                          width: 1.4,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFFFFEA00)
                                .withValues(alpha: 0.34),
                            blurRadius: 10,
                          ),
                        ],
                      ),
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Container(
                          margin: const EdgeInsets.only(right: 6),
                          width: 14,
                          height: 4,
                          decoration: BoxDecoration(
                            color: const Color(0xFFB45309).withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

              // 3. Optional subtle symbol detection box guides.
              if (showBoxGuides)
                CustomPaint(
                  painter: _BoxGuidesPainter(
                    boxes: page.boxes,
                    activeIndex: currentIndex,
                  ),
                ),

              // 3. Optional yellow highlighter cursor (off by default — zero wrong boxes).
              if (showCursorBox && activeBox != null)
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 120),
                  curve: Curves.easeOut,
                  left: (activeBox.left * width) - 4,
                  top: (activeBox.top * height) - 3,
                  width: (activeBox.width * width) + 8,
                  height: (activeBox.height * height) + 6,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFEA00).withValues(alpha: 0.42),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: const Color(0xFFF59E0B),
                          width: 1.6,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFFFFEA00)
                                .withValues(alpha: 0.35),
                            blurRadius: 10,
                            spreadRadius: 0.5,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSheetArtwork() {
    final assetPath = page.assetImagePath;
    if (assetPath != null && assetPath.isNotEmpty) {
      return Image.asset(
        assetPath,
        fit: BoxFit.fill,
        filterQuality: FilterQuality.high,
        gaplessPlayback: true,
      );
    }

    final path = page.a4ImagePath;
    if (!page.isSample && path != null && File(path).existsSync()) {
      return Image.file(
        File(path),
        fit: BoxFit.fill,
        filterQuality: FilterQuality.high,
        gaplessPlayback: true,
      );
    }

    return CustomPaint(
      painter: SampleShorthandPainter(
        boxes: page.boxes,
        tokens: page.tokens,
      ),
    );
  }

  void _handleTap(Offset localPosition, Size size) {
    // In Clean A4 mode (no verified boxes shown), tapping toggles Focus Mode
    // instead of jumping TTS to an inaccurate pixel-guessed box.
    if ((!showBoxGuides && !showCursorBox) || page.boxes.isEmpty) {
      onBackgroundTapped?.call();
      return;
    }

    final norm = Offset(
      (localPosition.dx / size.width).clamp(0.0, 1.0),
      (localPosition.dy / size.height).clamp(0.0, 1.0),
    );

    // First check exact box hit with comfortable finger padding.
    for (int i = 0; i < page.boxes.length; i++) {
      if (page.boxes[i].containsNormalized(
        norm,
        paddingX: 0.012,
        paddingY: 0.008,
      )) {
        final target = page.tokens.isEmpty
            ? i
            : i.clamp(0, page.tokens.length - 1);
        onSymbolTapped(target);
        return;
      }
    }

    // If tap lands in empty margin/header, toggle focus mode top bar.
    double bestDist = double.infinity;
    int bestIdx = 0;
    for (int i = 0; i < page.boxes.length; i++) {
      final d = page.boxes[i].weightedDistanceSquaredTo(norm);
      if (d < bestDist) {
        bestDist = d;
        bestIdx = i;
      }
    }

    // Only snap if reasonably close to an outline row; otherwise toggle focus mode.
    if (bestDist <= 0.0045) {
      final target = page.tokens.isEmpty
          ? bestIdx
          : bestIdx.clamp(0, page.tokens.length - 1);
      onSymbolTapped(target);
    } else {
      onBackgroundTapped?.call();
    }
  }
}

class _BoxGuidesPainter extends CustomPainter {
  const _BoxGuidesPainter({
    required this.boxes,
    required this.activeIndex,
  });

  final List<SymbolBox> boxes;
  final int activeIndex;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF3B82F6).withValues(alpha: 0.28)
      ..strokeWidth = 0.8
      ..style = PaintingStyle.stroke;

    for (int i = 0; i < boxes.length; i++) {
      if (i == activeIndex) continue;
      final r = RRect.fromRectAndRadius(
        boxes[i].toRect(size),
        const Radius.circular(4),
      );
      canvas.drawRRect(r, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _BoxGuidesPainter oldDelegate) =>
      oldDelegate.boxes != boxes || oldDelegate.activeIndex != activeIndex;
}
