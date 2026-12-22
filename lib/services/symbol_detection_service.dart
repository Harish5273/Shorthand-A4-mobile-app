import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import '../models/symbol_box.dart';

/// Pure-Dart, 100% offline Pitman shorthand outline bounding-box detector.
///
/// Pipeline:
/// 1. Converts grayscale ink buffer into a binary ink mask.
/// 2. Detects and removes horizontal ruled notebook lines while preserving
///    crossing shorthand strokes (vertical continuity check).
/// 3. Runs iterative 8-connected component labeling to isolate individual
///    outlines (ignoring tiny dust speckles).
/// 4. Merges detached vowel dots/dashes and close outline fragments belonging
///    to the same symbol.
/// 5. Clusters boxes into reading rows and sorts row-by-row, left-to-right.
/// 6. Projects pixel coordinates onto normalized A4 sheet coordinates `[0..1]`.
class SymbolDetectionService {
  const SymbolDetectionService();

  /// Detects symbol boxes on a cleaned grayscale image buffer where dark
  /// pixels represent ink (`luma < threshold`).
  ///
  /// The returned boxes are in normalized coordinates `[0..1]` relative to
  /// the input image width/height, sorted row-by-row, left-to-right.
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

    // 3. Extract 8-connected components.
    final rawBoxes = _extractComponents(mask, width, height);
    if (rawBoxes.isEmpty) return const [];

    // 4. Merge small detached vowel dots/dashes & very close outline parts.
    final merged = _mergeNearbyComponents(rawBoxes, width, height);
    if (merged.isEmpty) return const [];

    // 5. Sort row-by-row, left-to-right.
    final sorted = sortRowByRow(merged);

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
        width: math.max(0.008, right - left),
        height: math.max(0.008, bottom - top),
        rowIndex: b.rowIndex,
        orderIndex: b.orderIndex,
      );
    }).toList();
  }

  /// Removes horizontal ruled notebook lines in-place from [mask] (`1` = ink).
  ///
  /// Uses two passes:
  /// - Full-row density pass: catches full-width faint or solid ruled lines.
  /// - Long horizontal run pass: catches slightly broken or partially faded
  ///   ruled segments spanning at least 26% of image width.
  ///
  /// In both passes, pixels that have vertical ink continuity above AND below
  /// the line band are preserved so crossing shorthand strokes remain intact.
  void removeHorizontalRuledLines(Uint8List mask, int width, int height) {
    final rowDensityThreshold = (width * 0.50).round();
    final minRunLength = math.max(24, (width * 0.26).round());
    final checkSpan = math.max(2, math.min(5, height ~/ 120));

    final rowsToClean = List<bool>.filled(height, false);
    for (int y = 0; y < height; y++) {
      int dark = 0;
      final rowOffset = y * width;
      for (int x = 0; x < width; x++) {
        dark += mask[rowOffset + x];
      }
      if (dark >= rowDensityThreshold) {
        rowsToClean[y] = true;
      }
    }

    // Clear dense full-width rows while protecting crossing strokes.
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

    // Second pass: erase long thin horizontal runs (handles tilted/broken rules).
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

    final minArea = math.max(6, (width * height) ~/ 180000);
    final maxBoxW = (width * 0.72).round();
    final maxBoxH = (height * 0.35).round();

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

        // Ignore tiny noise dust specks and huge page borders/margins.
        if (area < minArea) continue;
        if (bw > maxBoxW && bh > maxBoxH) continue;
        if (bh <= 2 && bw > width * 0.20) continue; // residual thin line
        if (bw <= 2 && bh > height * 0.25) continue; // vertical page margin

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
  /// their parent outline using union-find-like iterative merging.
  List<_PixelBox> _mergeNearbyComponents(
    List<_PixelBox> boxes,
    int width,
    int height,
  ) {
    if (boxes.length <= 1) return boxes;

    final heights = boxes.map((b) => b.height).toList()..sort();
    final medianH = heights[heights.length ~/ 2];
    final smallThreshold = math.max(8.0, medianH * 0.55);
    final gapX = math.max(4.0, width * 0.011);
    final gapY = math.max(4.0, math.min(height * 0.014, medianH * 0.65));

    // Copy to mutable working list.
    final working = List<_PixelBox>.from(boxes);
    bool mergedAny = true;

    while (mergedAny) {
      mergedAny = false;
      for (int i = 0; i < working.length; i++) {
        final a = working[i];
        final aIsSmall =
            a.width < smallThreshold && a.height < smallThreshold;

        for (int j = i + 1; j < working.length; j++) {
          final b = working[j];
          final bIsSmall =
              b.width < smallThreshold && b.height < smallThreshold;

          final allowGapX = (aIsSmall || bIsSmall) ? gapX * 1.65 : gapX * 0.55;
          final allowGapY = (aIsSmall || bIsSmall) ? gapY * 1.45 : gapY * 0.45;

          if (_boxesWithinGap(a, b, allowGapX, allowGapY)) {
            working[i] = a.merge(b);
            working.removeAt(j);
            mergedAny = true;
            break;
          }
        }
        if (mergedAny) break;
      }
    }

    return working;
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
