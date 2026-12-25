import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import '../models/symbol_box.dart';

/// Pure-Dart, 100% offline Pitman shorthand outline bounding-box detector.
///
/// Hardened for real smartphone photos of Pitman Shorthand textbooks:
/// 1. Converts grayscale ink buffer into a binary ink mask.
/// 2. Detects and removes horizontal ruled notebook lines (including slightly
///    tilted or broken segments) while preserving crossing shorthand strokes.
/// 3. Extracts 8-connected components with adaptive speckle filtering and
///    auto-rejection of book-spine shadows / notebook rings along page edges.
/// 4. Merges detached vowel dots/dashes and very close outline fragments.
/// 5. Clusters boxes into reading rows and sorts row-by-row, left-to-right.
/// 6. Reconciles detected box count with OCR token count (`alignBoxesToTokens`)
///    so the moving amber cursor stays locked row-by-row.
class SymbolDetectionService {
  const SymbolDetectionService();

  /// Detects symbol boxes on a cleaned grayscale image buffer where dark
  /// pixels represent ink (`luma < threshold`).
  List<SymbolBox> detectBoxesFromGrayscale({
    required Uint8List luma,
    required int width,
    required int height,
    int inkThreshold = 165,
  }) {
    if (width <= 8 || height <= 8 || luma.length != width * height) {
      return const [];
    }

    // 1. Build mutable binary ink mask (1 = ink, 0 = white paper).
    final mask = Uint8List(width * height);
    for (int i = 0; i < luma.length; i++) {
      mask[i] = luma[i] < inkThreshold ? 1 : 0;
    }

    // 2. Remove horizontal ruled lines without erasing crossing strokes.
    removeHorizontalRuledLines(mask, width, height);

    // 3. Extract 8-connected components with real-photo noise & border filtering.
    var rawBoxes = _extractComponents(mask, width, height);
    if (rawBoxes.isEmpty) return const [];

    // Cap extreme noise storms so merging stays instantaneous on mobile CPUs.
    if (rawBoxes.length > 360) {
      rawBoxes.sort((a, b) => b.area.compareTo(a.area));
      rawBoxes = rawBoxes.sublist(0, 360);
    }

    // 4. Merge small detached vowel dots/dashes into REAL parent strokes only
    //    (never merge dot+dot into a fake blank-line box!).
    final merged = _mergeNearbyComponents(rawBoxes, width, height);
    if (merged.isEmpty) return const [];

    // 4b. Drop any remaining plain flat lines, isolated baseline dots, or
    //     near-empty whitespace boxes using actual ink pixels from [mask].
    final cleaned = _filterRealShorthandOutlines(merged, mask, width, height);
    if (cleaned.isEmpty) return const [];

    // 5. Sort row-by-row, left-to-right.
    final sorted = sortRowByRow(cleaned);

    // 6. Convert to normalized [0..1] coordinates with tiny visual breathing pad.
    final padX = math.max(1.5, width * 0.004);
    final padY = math.max(1.5, height * 0.003);

    return sorted.map((b) {
      final left = ((b.minX - padX) / width).clamp(0.0, 1.0);
      final top = ((b.minY - padY) / height).clamp(0.0, 1.0);
      final right = ((b.maxX + padX) / width).clamp(0.0, 1.0);
      final bottom = ((b.maxY + padY) / height).clamp(0.0, 1.0);
      return SymbolBox(
        left: left,
        top: top,
        width: math.max(0.010, right - left),
        height: math.max(0.010, bottom - top),
        rowIndex: b.rowIndex,
        orderIndex: b.orderIndex,
      );
    }).toList();
  }

  /// Removes horizontal ruled AND dotted notebook/textbook baselines in-place
  /// from [mask] (`1` = ink).
  ///
  /// Uses three passes tuned for real hand-held Pitman textbook photos:
  /// - Full-row solid-line density pass (`>= 38%` width).
  /// - Dotted-baseline pass (`>= 12` short dots spanning `>= 50%` width).
  /// - Broken/tilted horizontal run pass (`>= 18%` width).
  /// Preserves pixels with vertical stroke continuity above & below the rule,
  /// so plain empty lines vanish completely while real outlines stay intact.
  void removeHorizontalRuledLines(Uint8List mask, int width, int height) {
    final rowDensityThreshold = (width * 0.38).round();
    final minRunLength = math.max(18, (width * 0.18).round());
    final checkSpan = math.max(2, math.min(6, height ~/ 110));
    final maxDotWidth = math.max(6, (width * 0.018).round());

    final rowsToClean = List<bool>.filled(height, false);
    for (int y = 0; y < height; y++) {
      int dark = 0;
      int shortDots = 0;
      int firstInkX = -1;
      int lastInkX = -1;
      final rowOffset = y * width;

      int x = 0;
      while (x < width) {
        if (mask[rowOffset + x] == 0) {
          x++;
          continue;
        }
        final runStart = x;
        while (x < width && mask[rowOffset + x] == 1) {
          x++;
        }
        final runLen = x - runStart;
        dark += runLen;
        if (firstInkX < 0) firstInkX = runStart;
        lastInkX = x - 1;
        if (runLen <= maxDotWidth) shortDots++;
      }

      final spanW = firstInkX >= 0 ? (lastInkX - firstInkX + 1) : 0;
      final isSolidRule = dark >= rowDensityThreshold;
      final isDottedRule = shortDots >= 12 && spanW >= width * 0.50;
      if (isSolidRule || isDottedRule) {
        rowsToClean[y] = true;
      }
    }

    for (int y = 0; y < height; y++) {
      if (!rowsToClean[y]) continue;
      final rowOffset = y * width;
      for (int x = 0; x < width; x++) {
        if (mask[rowOffset + x] == 0) continue;
        if (!_hasVerticalStrokeContinuity(mask, width, height, x, y, checkSpan)) {
          mask[rowOffset + x] = 0;
        }
      }
    }

    for (int y = 0; y < height; y++) {
      final rowOffset = y * width;
      int x = 0;
      while (x < width) {
        if (mask[rowOffset + x] == 0) {
          x++;
          continue;
        }
        final runStart = x;
        while (x < width && mask[rowOffset + x] == 1) {
          x++;
        }
        final runLen = x - runStart;
        if (runLen >= minRunLength) {
          for (int rx = runStart; rx < x; rx++) {
            if (!_hasVerticalStrokeContinuity(
                mask, width, height, rx, y, checkSpan)) {
              mask[rowOffset + rx] = 0;
            }
          }
        }
      }
    }
  }

  bool _hasVerticalStrokeContinuity(
    Uint8List mask,
    int width,
    int height,
    int x,
    int y,
    int span,
  ) {
    bool aboveInk = false;
    bool belowInk = false;

    for (int d = 1; d <= span; d++) {
      final ay = y - d;
      if (ay >= 0) {
        final offset = ay * width;
        for (int dx = -1; dx <= 1; dx++) {
          final nx = x + dx;
          if (nx >= 0 && nx < width && mask[offset + nx] == 1) {
            aboveInk = true;
            break;
          }
        }
      }
      final by = y + d;
      if (by < height) {
        final offset = by * width;
        for (int dx = -1; dx <= 1; dx++) {
          final nx = x + dx;
          if (nx >= 0 && nx < width && mask[offset + nx] == 1) {
            belowInk = true;
            break;
          }
        }
      }
      if (aboveInk && belowInk) return true;
    }
    return false;
  }

  List<_PixelBox> _extractComponents(Uint8List mask, int width, int height) {
    final visited = Uint8List(width * height);
    final boxes = <_PixelBox>[];
    final queue = ListQueue<int>();

    // Adaptive minimum speckle area scales sensibly with photo resolution.
    final minArea = ((width * height) ~/ 55000).clamp(6, 110);
    final maxBoxW = (width * 0.65).round();
    final maxBoxH = (height * 0.25).round();
    final edgeBandX = (width * 0.03).round();
    final edgeBandY = (height * 0.025).round();

    for (int y = 0; y < height; y++) {
      final rowOffset = y * width;
      for (int x = 0; x < width; x++) {
        final idx = rowOffset + x;
        if (mask[idx] == 0 || visited[idx] == 1) continue;

        visited[idx] = 1;
        queue.add(idx);

        int minX = x, maxX = x, minY = y, maxY = y;
        int area = 0;

        while (queue.isNotEmpty) {
          final cur = queue.removeFirst();
          final cy = cur ~/ width;
          final cx = cur - cy * width;
          area++;

          if (cx < minX) minX = cx;
          if (cx > maxX) maxX = cx;
          if (cy < minY) minY = cy;
          if (cy > maxY) maxY = cy;

          for (int dy = -1; dy <= 1; dy++) {
            final ny = cy + dy;
            if (ny < 0 || ny >= height) continue;
            final nRow = ny * width;
            for (int dx = -1; dx <= 1; dx++) {
              if (dx == 0 && dy == 0) continue;
              final nx = cx + dx;
              if (nx < 0 || nx >= width) continue;
              final nIdx = nRow + nx;
              if (mask[nIdx] == 1 && visited[nIdx] == 0) {
                visited[nIdx] = 1;
                queue.add(nIdx);
              }
            }
          }
        }

        final bw = maxX - minX + 1;
        final bh = maxY - minY + 1;

        if (area < minArea) continue;
        if (bw > maxBoxW && bh > maxBoxH) continue;
        // Reject plain flat horizontal rules (solid, thick, or broken segments).
        if (bh <= 3 && bw > width * 0.16) continue;
        if (bh <= math.max(5, (height * 0.008).round()) && bw > bh * 4.5) {
          continue;
        }
        if (bw <= 3 && bh > height * 0.18) continue; // vertical page margin line

        // Reject dark book-spine shadows / notebook rings hugging page edges.
        final touchesSideEdge = minX <= edgeBandX || maxX >= width - edgeBandX;
        final touchesTopBotEdge = minY <= edgeBandY || maxY >= height - edgeBandY;
        if (touchesSideEdge && bh > height * 0.14) continue;
        if (touchesTopBotEdge && bw > width * 0.30) continue;

        boxes.add(_PixelBox(
          minX: minX.toDouble(),
          minY: minY.toDouble(),
          maxX: maxX.toDouble(),
          maxY: maxY.toDouble(),
          area: area,
        ));
      }
    }

    return boxes;
  }

  /// Merges detached Pitman vowel dots, dashes, and close fragments into
  /// their parent outline.
  List<_PixelBox> _mergeNearbyComponents(
    List<_PixelBox> boxes,
    int width,
    int height,
  ) {
    if (boxes.length <= 1) return boxes;

    final heights = boxes.map((b) => b.height).toList()..sort();
    final medianH = heights[heights.length ~/ 2];
    final smallThreshold = math.max(8.0, medianH * 0.60);
    final gapX = math.max(4.0, width * 0.013);
    final gapY = math.max(4.0, math.min(height * 0.016, medianH * 0.72));

    final working = List<_PixelBox>.from(boxes)
      ..sort((a, b) => a.minY.compareTo(b.minY));

    bool mergedAny = true;
    int passes = 0;

    while (mergedAny && passes < 12) {
      mergedAny = false;
      passes++;
      for (int i = 0; i < working.length; i++) {
        final a = working[i];
        final aIsSmall =
            a.width < smallThreshold && a.height < smallThreshold;

        for (int j = i + 1; j < working.length; j++) {
          final b = working[j];
          // Early exit because list is sorted by minY.
          if (b.minY - a.maxY > gapY * 1.8) break;

          final bIsSmall =
              b.width < smallThreshold && b.height < smallThreshold;

          // Never glue two isolated tiny dots together into a fake blank-line box.
          if (aIsSmall && bIsSmall) continue;

          final allowGapX = (aIsSmall || bIsSmall) ? gapX * 1.45 : gapX * 0.5;
          final allowGapY = (aIsSmall || bIsSmall) ? gapY * 1.35 : gapY * 0.4;

          if (_boxesWithinGap(a, b, allowGapX, allowGapY)) {
            working[i] = a.merge(b);
            working.removeAt(j);
            mergedAny = true;
            j--;
          }
        }
      }
    }

    return working;
  }

  /// Drops leftover plain flat lines, isolated dotted-baseline specks, and
  /// empty-space boxes by verifying real stroke ink pixels inside each box.
  List<_PixelBox> _filterRealShorthandOutlines(
    List<_PixelBox> boxes,
    Uint8List mask,
    int width,
    int height,
  ) {
    if (boxes.isEmpty) return const [];

    // Use 70th-percentile height so small vowel dots don't shrink the reference.
    final heights = boxes.map((b) => b.height).toList()..sort();
    final refH = heights[((heights.length - 1) * 0.7).round()];
    final minRealArea = ((width * height) ~/ 42000).clamp(8, 130);
    final flatMaxH = math.max(5.0, height * 0.008);

    final kept = <_PixelBox>[];
    for (final b in boxes) {
      // Drop flat plain horizontal lines / underscores with no shorthand stroke.
      if (b.height <= flatMaxH && b.width > b.height * 3.5) continue;

      // Drop tiny isolated dots/dust left behind from dotted baselines.
      if (b.height < refH * 0.28 && b.area < minRealArea * 2) continue;

      // Count actual ink pixels inside the box to guarantee zero empty-space boxes.
      final x0 = b.minX.floor().clamp(0, width - 1);
      final x1 = b.maxX.ceil().clamp(0, width - 1);
      final y0 = b.minY.floor().clamp(0, height - 1);
      final y1 = b.maxY.ceil().clamp(0, height - 1);
      int inkCount = 0;
      for (int y = y0; y <= y1; y++) {
        final off = y * width;
        for (int x = x0; x <= x1; x++) {
          inkCount += mask[off + x];
        }
      }
      if (inkCount < minRealArea) continue;

      kept.add(b);
    }

    return kept;
  }

  bool _boxesWithinGap(
    _PixelBox a,
    _PixelBox b,
    double maxGapX,
    double maxGapY,
  ) {
    final dx = math.max(0.0, math.max(a.minX - b.maxX, b.minX - a.maxX));
    final dy = math.max(0.0, math.max(a.minY - b.maxY, b.minY - a.maxY));
    return dx <= maxGapX && dy <= maxGapY;
  }

  /// Groups pixel bounding boxes into reading rows and sorts row-by-row,
  /// left-to-right.
  List<_PixelBox> sortRowByRow(List<_PixelBox> boxes) {
    if (boxes.isEmpty) return const [];

    final heights = boxes.map((b) => b.height).toList()..sort();
    final medianH = heights[heights.length ~/ 2];
    final rowTolerance = math.max(10.0, medianH * 0.72);

    final byCenterY = List<_PixelBox>.from(boxes)
      ..sort((a, b) => a.centerY.compareTo(b.centerY));

    final rows = <List<_PixelBox>>[];
    for (final box in byCenterY) {
      if (rows.isEmpty) {
        rows.add([box]);
        continue;
      }
      final currentRow = rows.last;
      final avgCenterY = currentRow
              .map((b) => b.centerY)
              .reduce((sum, v) => sum + v) /
          currentRow.length;

      if ((box.centerY - avgCenterY).abs() <= rowTolerance) {
        currentRow.add(box);
      } else {
        rows.add([box]);
      }
    }

    final result = <_PixelBox>[];
    int orderIdx = 0;
    for (int r = 0; r < rows.length; r++) {
      rows[r].sort((a, b) => a.minX.compareTo(b.minX));
      for (final box in rows[r]) {
        result.add(box.withOrder(rowIndex: r, orderIndex: orderIdx));
        orderIdx++;
      }
    }
    return result;
  }

  /// Reconciles detected outline [boxes] so their count matches [targetCount]
  /// (OCR token count) while preserving row-by-row reading order:
  /// - Too many boxes → merges the closest adjacent pair on the same row.
  /// - Too few boxes → splits the widest box into two halves on its row.
  List<SymbolBox> alignBoxesToTokens(
    List<SymbolBox> boxes,
    int targetCount,
  ) {
    if (targetCount <= 0) return boxes;
    if (boxes.isEmpty) return buildFallbackGrid(targetCount);
    if (boxes.length == targetCount) return boxes;

    final working = List<SymbolBox>.from(boxes);

    // 1. Merge closest same-row neighbors when detector over-segmented strokes.
    while (working.length > targetCount && working.length > 1) {
      int bestIdx = 0;
      double bestScore = double.infinity;

      for (int i = 0; i < working.length - 1; i++) {
        final a = working[i];
        final b = working[i + 1];
        final sameRowPenalty = a.rowIndex == b.rowIndex ? 0.0 : 10.0;
        final gap = math.max(0.0, b.left - a.right);
        final combinedW = math.max(a.right, b.right) - math.min(a.left, b.left);
        final score = sameRowPenalty + gap * 1.4 + combinedW * 0.25;
        if (score < bestScore) {
          bestScore = score;
          bestIdx = i;
        }
      }

      final a = working[bestIdx];
      final b = working[bestIdx + 1];
      final left = math.min(a.left, b.left);
      final top = math.min(a.top, b.top);
      final right = math.max(a.right, b.right);
      final bottom = math.max(a.bottom, b.bottom);

      working[bestIdx] = SymbolBox(
        left: left,
        top: top,
        width: right - left,
        height: bottom - top,
        rowIndex: a.rowIndex,
        orderIndex: bestIdx,
      );
      working.removeAt(bestIdx + 1);
    }

    // 2. Split widest box when strokes touched or slightly merged together.
    while (working.length < targetCount) {
      int widestIdx = 0;
      double widestW = -1;
      for (int i = 0; i < working.length; i++) {
        if (working[i].width > widestW) {
          widestW = working[i].width;
          widestIdx = i;
        }
      }
      final w = working[widestIdx];
      final halfW = w.width * 0.5;
      working[widestIdx] = SymbolBox(
        left: w.left,
        top: w.top,
        width: math.max(0.010, halfW - 0.002),
        height: w.height,
        rowIndex: w.rowIndex,
        orderIndex: widestIdx,
      );
      working.insert(
        widestIdx + 1,
        SymbolBox(
          left: w.left + halfW + 0.002,
          top: w.top,
          width: math.max(0.010, halfW - 0.002),
          height: w.height,
          rowIndex: w.rowIndex,
          orderIndex: widestIdx + 1,
        ),
      );
    }

    return List<SymbolBox>.generate(
      working.length,
      (i) => working[i].copyWith(orderIndex: i),
    );
  }

  /// Projects normalized boxes from a cropped left-half image into normalized
  /// A4 sheet coordinates given the content destination rect (`0..1` of A4).
  List<SymbolBox> projectToA4Canvas({
    required List<SymbolBox> cropNormalizedBoxes,
    required double destLeftNorm,
    required double destTopNorm,
    required double destWidthNorm,
    required double destHeightNorm,
  }) {
    return cropNormalizedBoxes.map((box) {
      return SymbolBox(
        left: destLeftNorm + box.left * destWidthNorm,
        top: destTopNorm + box.top * destHeightNorm,
        width: box.width * destWidthNorm,
        height: box.height * destHeightNorm,
        rowIndex: box.rowIndex,
        orderIndex: box.orderIndex,
      );
    }).toList();
  }

  /// Creates an evenly spaced fallback grid of symbol boxes on the A4 sheet if
  /// an image produced zero detectable ink blobs (e.g. very faint photo).
  List<SymbolBox> buildFallbackGrid(int tokenCount) {
    if (tokenCount <= 0) return const [];
    final cols = tokenCount <= 16 ? 4 : (tokenCount <= 48 ? 6 : 7);
    final rows = (tokenCount / cols).ceil();
    const marginX = 0.08;
    const marginY = 0.08;
    final usableW = 1.0 - marginX * 2;
    final usableH = math.min(0.84, rows * 0.068);
    final cellW = usableW / cols;
    final cellH = usableH / rows;

    return List<SymbolBox>.generate(tokenCount, (i) {
      final r = i ~/ cols;
      final c = i % cols;
      return SymbolBox(
        left: marginX + c * cellW + cellW * 0.08,
        top: marginY + r * cellH + cellH * 0.16,
        width: cellW * 0.84,
        height: math.min(0.052, cellH * 0.68),
        rowIndex: r,
        orderIndex: i,
      );
    });
  }
}

class _PixelBox {
  const _PixelBox({
    required this.minX,
    required this.minY,
    required this.maxX,
    required this.maxY,
    required this.area,
    this.rowIndex = 0,
    this.orderIndex = 0,
  });

  final double minX;
  final double minY;
  final double maxX;
  final double maxY;
  final int area;
  final int rowIndex;
  final int orderIndex;

  double get width => maxX - minX + 1;
  double get height => maxY - minY + 1;
  double get centerY => (minY + maxY) * 0.5;

  _PixelBox merge(_PixelBox other) {
    return _PixelBox(
      minX: math.min(minX, other.minX),
      minY: math.min(minY, other.minY),
      maxX: math.max(maxX, other.maxX),
      maxY: math.max(maxY, other.maxY),
      area: area + other.area,
      rowIndex: rowIndex,
      orderIndex: orderIndex,
    );
  }

  _PixelBox withOrder({required int rowIndex, required int orderIndex}) {
    return _PixelBox(
      minX: minX,
      minY: minY,
      maxX: maxX,
      maxY: maxY,
      area: area,
      rowIndex: rowIndex,
      orderIndex: orderIndex,
    );
  }
}
