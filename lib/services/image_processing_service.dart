import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import '../models/symbol_box.dart';
import 'symbol_detection_service.dart';

/// Output produced by the isolated image processing worker.
class ProcessedPageArtifacts {
  const ProcessedPageArtifacts({
    required this.a4PngBytes,
    required this.thumbnailPngBytes,
    required this.rightCropPngBytes,
    required this.rawRightCropJpgBytes,
    required this.detectedBoxes,
    required this.skewAngleDegrees,
  });

  final Uint8List a4PngBytes;
  final Uint8List thumbnailPngBytes;
  final Uint8List rightCropPngBytes;
  final Uint8List rawRightCropJpgBytes;
  final List<SymbolBox> detectedBoxes;
  final double skewAngleDegrees;
}

/// Detected normalized 4-edge book frame and vertical Shorthand/Key gutter.
class AutoFrameResult {
  const AutoFrameResult({
    required this.cropTop,
    required this.cropBottom,
    required this.cropLeft,
    required this.cropRight,
    required this.splitRatio,
    required this.confident,
  });

  final double cropTop;
  final double cropBottom;
  final double cropLeft;
  final double cropRight;
  final double splitRatio;
  final bool confident;
}

/// On-device, 100% offline image cropping, auto page/gutter detection,
/// yellow-highlighter removal, deskewing, adaptive paper cleaning, A4 symbol
/// sheet rendering, and outline bounding-box detection.
class ImageProcessingService {
  const ImageProcessingService();

  /// Exact A4 aspect ratio (210mm x 297mm) at ~150 DPI for crisp zoomable ink.
  static const int a4Width = 1240;
  static const int a4Height = 1754;
  static const double a4AspectRatio = 210 / 297;

  static const int thumbWidth = 320;
  static const int thumbHeight = 453;

  /// Automatically finds:
  /// 1. The bright white textbook page inside dark desk/background clutter.
  /// 2. The bottom edge below any top printed publisher header + rule line.
  /// 3. The cleanest vertical white gutter separating Shorthand symbols (left)
  ///    from Printed English text (right).
  Future<AutoFrameResult> autoDetectBookFrame({
    required String sourcePath,
    int quarterTurns = 0,
  }) async {
    final bytes = await File(sourcePath).readAsBytes();
    final turns = ((quarterTurns % 4) + 4) % 4;
    return Isolate.run(() => _autoDetectFrameIsolate(bytes, turns));
  }

  /// Generates a fast cleaned preview of the cropped left shorthand half for
  /// the Split & Clean screen's "Auto-Clean Paper" toggle.
  Future<Uint8List> generateCleanedPreview({
    required String sourcePath,
    required double splitRatio,
    double cropTop = 0.0,
    double cropBottom = 1.0,
    double cropLeft = 0.0,
    double cropRight = 1.0,
    int quarterTurns = 0,
  }) async {
    final bytes = await File(sourcePath).readAsBytes();
    return Isolate.run(
      () => _buildPreviewIsolate(
        rawBytes: bytes,
        splitRatio: splitRatio.clamp(0.15, 0.85),
        cropTop: cropTop.clamp(0.0, 0.70),
        cropBottom: cropBottom.clamp(0.30, 1.0),
        cropLeft: cropLeft.clamp(0.0, 0.45),
        cropRight: cropRight.clamp(0.55, 1.0),
        quarterTurns: ((quarterTurns % 4) + 4) % 4,
      ),
    );
  }

  /// Processes a textbook photo:
  /// 1. Applies EXIF orientation + optional 90° rotation.
  /// 2. Crops to the user's 4-edge book frame (`cropTop/Bottom/Left/Right`) so
  ///    desks, headers, bottles & page margins NEVER enter the A4 sheet or OCR.
  /// 3. Splits at `splitRatio` into left shorthand symbols & right English key.
  /// 4. Removes yellow/fluorescent highlighter ink while keeping black shorthand
  ///    strokes razor-sharp on pure `#FFFFFF` A4 canvas (`210:297`).
  /// 5. Detects outline boxes on the cleaned left half.
  /// 6. Illumination-flattens the right half for accurate offline ML Kit OCR.
  Future<ProcessedPageArtifacts> processPage({
    required String sourcePath,
    required double splitRatio,
    required bool autoClean,
    double cropTop = 0.0,
    double cropBottom = 1.0,
    double cropLeft = 0.0,
    double cropRight = 1.0,
    int quarterTurns = 0,
  }) async {
    final rawBytes = await File(sourcePath).readAsBytes();
    return Isolate.run(
      () => _processFullPageIsolate(
        rawBytes: rawBytes,
        splitRatio: splitRatio.clamp(0.15, 0.85),
        autoClean: autoClean,
        cropTop: cropTop.clamp(0.0, 0.70),
        cropBottom: cropBottom.clamp(0.30, 1.0),
        cropLeft: cropLeft.clamp(0.0, 0.45),
        cropRight: cropRight.clamp(0.55, 1.0),
        quarterTurns: ((quarterTurns % 4) + 4) % 4,
      ),
    );
  }

  Future<File> writeTempRightCrop(
    Uint8List bytes,
    Directory tempDir, {
    String extension = 'png',
  }) async {
    final file = File(
      p.join(
        tempDir.path,
        'ocr_key_${DateTime.now().microsecondsSinceEpoch}.$extension',
      ),
    );
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }
}

img.Image _orientAndRotate(Uint8List rawBytes, int quarterTurns) {
  final decoded = img.decodeImage(rawBytes);
  if (decoded == null) {
    throw StateError('Could not decode the selected image.');
  }
  var oriented = img.bakeOrientation(decoded);
  if (quarterTurns != 0) {
    oriented = img.copyRotate(
      oriented,
      angle: quarterTurns * 90,
      interpolation: img.Interpolation.nearest,
    );
  }
  return oriented;
}

img.Image _cropNormalized(
  img.Image src, {
  required double left,
  required double top,
  required double right,
  required double bottom,
}) {
  final x0 = (src.width * left).round().clamp(0, src.width - 2);
  final y0 = (src.height * top).round().clamp(0, src.height - 2);
  final x1 = (src.width * right).round().clamp(x0 + 1, src.width);
  final y1 = (src.height * bottom).round().clamp(y0 + 1, src.height);
  return img.copyCrop(src, x: x0, y: y0, width: x1 - x0, height: y1 - y0);
}

AutoFrameResult _autoDetectFrameIsolate(Uint8List rawBytes, int quarterTurns) {
  final oriented = _orientAndRotate(rawBytes, quarterTurns);
  final sampleW = math.min(320, oriented.width);
  final small = img.copyResize(
    oriented,
    width: sampleW,
    interpolation: img.Interpolation.average,
  );
  final w = small.width;
  final h = small.height;

  // Grayscale brightness buffer (highlighter-safe).
  final gray = Uint8List(w * h);
  int maxLuma = 0;
  for (int y = 0; y < h; y++) {
    final off = y * w;
    for (int x = 0; x < w; x++) {
      final px = small.getPixel(x, y);
      final g = _highlighterSafeLuma(px.r, px.g, px.b);
      gray[off + x] = g;
      if (g > maxLuma) maxLuma = g;
    }
  }

  // Shadow-safe paper brightness threshold (~34% of max brightness so shadowed
  // left shorthand columns are NEVER dropped by the desk crop!).
  final paperThresh = math.max(62, (maxLuma * 0.34).round());

  // 1. Find top & bottom rows that contain significant paper width (>= 50%).
  int topRow = 0;
  for (int y = 0; y < h; y++) {
    int bright = 0;
    final off = y * w;
    for (int x = 0; x < w; x++) {
      if (gray[off + x] >= paperThresh) bright++;
    }
    if (bright >= w * 0.50) {
      topRow = y;
      break;
    }
  }

  int botRow = h - 1;
  for (int y = h - 1; y > topRow + 10; y--) {
    int bright = 0;
    final off = y * w;
    for (int x = 0; x < w; x++) {
      if (gray[off + x] >= paperThresh) bright++;
    }
    if (bright >= w * 0.50) {
      botRow = y;
      break;
    }
  }

  // 2. Find left & right columns containing paper height (>= 50%).
  final pageH = math.max(1, botRow - topRow + 1);
  int leftCol = 0;
  for (int x = 0; x < w; x++) {
    int bright = 0;
    for (int y = topRow; y <= botRow; y++) {
      if (gray[y * w + x] >= paperThresh) bright++;
    }
    if (bright >= pageH * 0.50) {
      leftCol = x;
      break;
    }
  }

  int rightCol = w - 1;
  for (int x = w - 1; x > leftCol + 10; x--) {
    int bright = 0;
    for (int y = topRow; y <= botRow; y++) {
      if (gray[y * w + x] >= paperThresh) bright++;
    }
    if (bright >= pageH * 0.50) {
      rightCol = x;
      break;
    }
  }

  final pageW = math.max(1, rightCol - leftCol + 1);

  // Build integral image to get a shadow-free ink map for header & gutter search.
  final iw = w + 1;
  final integral = Int64List(iw * (h + 1));
  for (int y = 0; y < h; y++) {
    int rowSum = 0;
    final off = y * w;
    final ci = (y + 1) * iw;
    final pi = y * iw;
    for (int x = 0; x < w; x++) {
      rowSum += gray[off + x];
      integral[ci + x + 1] = integral[pi + x + 1] + rowSum;
    }
  }

  final ink = Uint8List(w * h);
  final rad = math.max(8, math.min(18, math.min(w, h) ~/ 26));
  for (int y = topRow; y <= botRow; y++) {
    final y0 = math.max(topRow, y - rad);
    final y1 = math.min(botRow, y + rad);
    final off = y * w;
    final it = y0 * iw;
    final ib = (y1 + 1) * iw;
    for (int x = leftCol; x <= rightCol; x++) {
      final x0 = math.max(leftCol, x - rad);
      final x1 = math.min(rightCol, x + rad);
      final area = (x1 - x0 + 1) * (y1 - y0 + 1);
      final lm = (integral[ib + x1 + 1] -
              integral[it + x1 + 1] -
              integral[ib + x0] +
              integral[it + x0]) /
          area;
      ink[off + x] = (lm > 1.0 && (gray[off + x] / lm) < 0.78) ? 1 : 0;
    }
  }

  // 3. Skip printed horizontal header rule in top 11% (stops right below rule).
  int contentTopRow = topRow + (pageH * 0.015).round();
  final headerScanEnd = math.min(botRow, topRow + (pageH * 0.11).round());
  for (int y = topRow + 3; y < headerScanEnd; y++) {
    int dark = 0;
    final off = y * w;
    for (int x = leftCol + 4; x < rightCol - 4; x++) {
      dark += ink[off + x];
    }
    if (dark >= pageW * 0.42) {
      contentTopRow = y + math.max(3, (pageH * 0.008).round());
    }
  }

  // 4. Find the cleanest vertical empty white gutter (25%..55% of page width).
  final searchX0 = leftCol + (pageW * 0.25).round();
  final searchX1 = leftCol + (pageW * 0.55).round();
  final colInk = List<double>.filled(w, 0);
  final scanY0 = math.min(botRow, contentTopRow + (pageH * 0.02).round());
  final scanY1 = math.max(scanY0 + 1, botRow - (pageH * 0.04).round());
  final scanH = math.max(1, scanY1 - scanY0 + 1);

  for (int x = searchX0; x <= searchX1; x++) {
    int dark = 0;
    for (int y = scanY0; y <= scanY1; y++) {
      dark += ink[y * w + x];
    }
    colInk[x] = dark / scanH;
  }

  int bestSplitX = leftCol + (pageW * 0.36).round();
  double bestDensity = double.infinity;
  for (int x = searchX0 + 3; x <= searchX1 - 3; x++) {
    final avg = (colInk[x - 3] +
            colInk[x - 2] +
            colInk[x - 1] +
            colInk[x] +
            colInk[x + 1] +
            colInk[x + 2] +
            colInk[x + 3]) /
        7.0;
    if (avg < bestDensity) {
      bestDensity = avg;
      bestSplitX = x;
    }
  }

  // Slight inward trim to drop tiny dark page borders & bottom shadows cleanly.
  final cropTop = (contentTopRow / h).clamp(0.0, 0.65);
  final cropBottom = ((botRow - pageH * 0.02) / h).clamp(cropTop + 0.20, 1.0);
  final cropLeft = ((leftCol + pageW * 0.008) / w).clamp(0.0, 0.40);
  final cropRight = ((rightCol - pageW * 0.015) / w).clamp(cropLeft + 0.35, 1.0);
  final splitRatio = (bestSplitX / w).clamp(cropLeft + 0.14, cropRight - 0.16);

  return AutoFrameResult(
    cropTop: cropTop,
    cropBottom: cropBottom,
    cropLeft: cropLeft,
    cropRight: cropRight,
    splitRatio: splitRatio,
    confident: (botRow - topRow) >= h * 0.35 && bestDensity < 0.14,
  );
}

Uint8List _buildPreviewIsolate({
  required Uint8List rawBytes,
  required double splitRatio,
  required double cropTop,
  required double cropBottom,
  required double cropLeft,
  required double cropRight,
  required int quarterTurns,
}) {
  final oriented = _orientAndRotate(rawBytes, quarterTurns);
  final safeSplit = splitRatio.clamp(cropLeft + 0.05, cropRight - 0.05);
  var left = _cropNormalized(
    oriented,
    left: cropLeft,
    top: cropTop,
    right: safeSplit,
    bottom: cropBottom,
  );

  if (left.width > 720) {
    left = img.copyResize(
      left,
      width: 720,
      interpolation: img.Interpolation.average,
    );
  }

  final cleaned = _adaptiveCleanPaper(left);
  return Uint8List.fromList(img.encodePng(cleaned.image));
}

ProcessedPageArtifacts _processFullPageIsolate({
  required Uint8List rawBytes,
  required double splitRatio,
  required bool autoClean,
  required double cropTop,
  required double cropBottom,
  required double cropLeft,
  required double cropRight,
  required int quarterTurns,
}) {
  final oriented = _orientAndRotate(rawBytes, quarterTurns);

  // Cap overly huge 50MP photos while keeping plenty of crisp ink detail.
  final working = oriented.width > 2400
      ? img.copyResize(
          oriented,
          width: 2400,
          interpolation: img.Interpolation.average,
        )
      : oriented;

  final safeSplit = splitRatio.clamp(cropLeft + 0.05, cropRight - 0.05);

  // Crop strictly inside the user's 4-edge frame so ONLY shorthand symbols
  // enter the left half and ONLY printed English text enters the right half.
  final leftHalf = _cropNormalized(
    working,
    left: cropLeft,
    top: cropTop,
    right: safeSplit,
    bottom: cropBottom,
  );

  final rightHalf = _cropNormalized(
    working,
    left: safeSplit,
    top: cropTop,
    right: cropRight,
    bottom: cropBottom,
  );

  // 1. Estimate skew & deskew left shorthand half when Auto-Clean is enabled.
  double skewAngle = 0.0;
  img.Image preparedLeft = leftHalf;
  if (autoClean) {
    skewAngle = _estimateSkewAngleDegrees(leftHalf);
    if (skewAngle.abs() >= 0.5) {
      preparedLeft = img.copyRotate(
        leftHalf,
        angle: -skewAngle,
        interpolation: img.Interpolation.linear,
      );
      _fillCornerBlackWithWhite(preparedLeft);
    }
  }

  // 2. Adaptive paper cleaning with fluorescent yellow-highlighter suppression
  //    so ONLY crisp black shorthand symbols remain on pure white `#FFFFFF`.
  final _CleanedGrayscale cleanedResult = autoClean
      ? _adaptiveCleanPaper(preparedLeft)
      : _toGrayscaleBuffer(preparedLeft);

  // 3. Detect individual shorthand outline boxes on the cleaned left half.
  const detector = SymbolDetectionService();
  final rawBoxes = detector.detectBoxesFromGrayscale(
    luma: cleanedResult.luma,
    width: cleanedResult.image.width,
    height: cleanedResult.image.height,
    inkThreshold: autoClean ? 176 : 150,
  );

  // 4. Composite left shorthand symbols cleanly onto a pure white A4 sheet
  //    (exact 210:297 ratio) so symbols ALWAYS fill the sheet large & clear.
  //    If the cropped column is tall & narrow (e.g. a real textbook strip),
  //    split at the cleanest blank horizontal gap between rows and arrange the
  //    two halves side-by-side with zero cut strokes and full A4 readability!
  final a4Canvas = img.Image(
    width: ImageProcessingService.a4Width,
    height: ImageProcessingService.a4Height,
  );
  img.fill(a4Canvas, color: img.ColorRgb8(255, 255, 255));

  const marginX = 44;
  const marginY = 52;
  final srcW = cleanedResult.image.width;
  final srcH = cleanedResult.image.height;
  final srcRatio = srcW / srcH;

  final List<SymbolBox> projectedBoxes;

  if (srcRatio < 0.50 && srcH >= 200) {
    // Find cleanest horizontal row gap near vertical center (no cut lines).
    final midY = srcH ~/ 2;
    final scanStart = math.max(10, midY - (srcH ~/ 12));
    final scanEnd = math.min(srcH - 10, midY + (srcH ~/ 12));
    int splitY = midY;
    int minInk = srcW + 1;
    for (int y = scanStart; y <= scanEnd; y++) {
      int dark = 0;
      final rowOff = y * srcW;
      for (int x = 4; x < srcW - 4; x++) {
        if (cleanedResult.luma[rowOff + x] < 170) dark++;
      }
      if (dark < minInk) {
        minInk = dark;
        splitY = y;
      }
    }

    final topHalf = img.copyCrop(
      cleanedResult.image,
      x: 0,
      y: 0,
      width: srcW,
      height: splitY,
    );
    final bottomHalf = img.copyCrop(
      cleanedResult.image,
      x: 0,
      y: splitY,
      width: srcW,
      height: srcH - splitY,
    );

    const colGap = 36;
    final colW = (ImageProcessingService.a4Width - marginX * 2 - colGap) ~/ 2;
    final maxColH = ImageProcessingService.a4Height - marginY * 2;
    final maxHalfH = math.max(topHalf.height, bottomHalf.height);

    final scale = math.min(colW / srcW, maxColH / maxHalfH);
    final drawW = (srcW * scale).round();
    final drawH1 = (topHalf.height * scale).round();
    final drawH2 = (bottomHalf.height * scale).round();

    final col1X = marginX + (colW - drawW) ~/ 2;
    final col2X =
        marginX + colW + colGap + (colW - drawW) ~/ 2;
    const colY = marginY;

    final resized1 = img.copyResize(
      topHalf,
      width: drawW,
      height: drawH1,
      interpolation: img.Interpolation.cubic,
    );
    final resized2 = img.copyResize(
      bottomHalf,
      width: drawW,
      height: drawH2,
      interpolation: img.Interpolation.cubic,
    );

    img.compositeImage(a4Canvas, resized1, dstX: col1X, dstY: colY);
    img.compositeImage(a4Canvas, resized2, dstX: col2X, dstY: colY);

    // Subtle crisp vertical divider between the two A4 columns.
    final divX = ImageProcessingService.a4Width ~/ 2;
    for (int y = marginY; y < ImageProcessingService.a4Height - marginY; y++) {
      a4Canvas.setPixelRgb(divX, y, 222, 228, 236);
    }

    // Project boxes accurately into column 1 (top half) or column 2 (bottom half).
    final splitNormY = splitY / srcH;
    final h1Norm = splitNormY;
    final h2Norm = 1.0 - splitNormY;
    projectedBoxes = <SymbolBox>[];
    for (final box in rawBoxes) {
      if (box.centerY < splitNormY) {
        projectedBoxes.add(
          SymbolBox(
            left: (col1X + box.left * drawW) / ImageProcessingService.a4Width,
            top: (colY + (box.top / h1Norm) * drawH1) /
                ImageProcessingService.a4Height,
            width: (box.width * drawW) / ImageProcessingService.a4Width,
            height: ((box.height / h1Norm) * drawH1) /
                ImageProcessingService.a4Height,
            rowIndex: box.rowIndex,
            orderIndex: projectedBoxes.length,
          ),
        );
      } else {
        projectedBoxes.add(
          SymbolBox(
            left: (col2X + box.left * drawW) / ImageProcessingService.a4Width,
            top: (colY + ((box.top - splitNormY) / h2Norm) * drawH2) /
                ImageProcessingService.a4Height,
            width: (box.width * drawW) / ImageProcessingService.a4Width,
            height: ((box.height / h2Norm) * drawH2) /
                ImageProcessingService.a4Height,
            rowIndex: box.rowIndex,
            orderIndex: projectedBoxes.length,
          ),
        );
      }
    }
  } else {
    final maxContentW = ImageProcessingService.a4Width - marginX * 2;
    final maxContentH = ImageProcessingService.a4Height - marginY * 2;
    int destW = maxContentW;
    int destH = (destW / srcRatio).round();
    if (destH > maxContentH) {
      destH = maxContentH;
      destW = (destH * srcRatio).round();
    }

    final destX = ((ImageProcessingService.a4Width - destW) / 2).round();
    final destY = ((ImageProcessingService.a4Height - destH) / 2).round();

    final resizedLeft = img.copyResize(
      cleanedResult.image,
      width: destW,
      height: destH,
      interpolation: img.Interpolation.cubic,
    );

    img.compositeImage(a4Canvas, resizedLeft, dstX: destX, dstY: destY);

    projectedBoxes = detector.projectToA4Canvas(
      cropNormalizedBoxes: rawBoxes,
      destLeftNorm: destX / ImageProcessingService.a4Width,
      destTopNorm: destY / ImageProcessingService.a4Height,
      destWidthNorm: destW / ImageProcessingService.a4Width,
      destHeightNorm: destH / ImageProcessingService.a4Height,
    );
  }

  // 6. Generate crisp A4 thumbnail.
  final thumb = img.copyResize(
    a4Canvas,
    width: ImageProcessingService.thumbWidth,
    height: ImageProcessingService.thumbHeight,
    interpolation: img.Interpolation.average,
  );

  // 7. Keep BOTH raw color JPEG and shadow-flattened PNG for reliable ML Kit OCR.
  final ocrReadyRight = _illuminationFlattenForOcr(rightHalf);

  return ProcessedPageArtifacts(
    a4PngBytes: Uint8List.fromList(img.encodePng(a4Canvas)),
    thumbnailPngBytes: Uint8List.fromList(img.encodePng(thumb)),
    rightCropPngBytes: Uint8List.fromList(img.encodePng(ocrReadyRight)),
    rawRightCropJpgBytes: Uint8List.fromList(img.encodeJpg(rightHalf, quality: 92)),
    detectedBoxes: projectedBoxes,
    skewAngleDegrees: skewAngle,
  );
}

class _CleanedGrayscale {
  const _CleanedGrayscale({required this.image, required this.luma});
  final img.Image image;
  final Uint8List luma;
}

/// Detects fluorescent yellow/lime highlighter ink while leaving dark black
/// shorthand strokes untouched.
bool _isYellowHighlighter(num r, num g, num b) {
  return r > 105 && g > 110 && (g - b) > 28 && (r - b) > 22;
}

/// Converts bright fluorescent highlighter ink (yellow / lime / pink marker
/// strokes) to paper luminance while preserving dark black ink underneath.
int _highlighterSafeLuma(num r, num g, num b) {
  final isYellowOrLime = _isYellowHighlighter(r, g, b);
  final isPinkHighlight = r > 170 && g < 155 && b > 100 && (r - g) > 45;
  if (isYellowOrLime || isPinkHighlight) {
    return 246;
  }
  return (0.299 * r + 0.587 * g + 0.114 * b).round().clamp(0, 255);
}

_CleanedGrayscale _toGrayscaleBuffer(img.Image src) {
  final w = src.width;
  final h = src.height;
  final out = img.Image(width: w, height: h);
  final luma = Uint8List(w * h);

  for (int y = 0; y < h; y++) {
    final rowOffset = y * w;
    for (int x = 0; x < w; x++) {
      final px = src.getPixel(x, y);
      final g = _highlighterSafeLuma(px.r, px.g, px.b);
      luma[rowOffset + x] = g;
      out.setPixelRgb(x, y, g, g, g);
    }
  }
  return _CleanedGrayscale(image: out, luma: luma);
}

/// Shadow-removing adaptive paper cleaner using an integral-image local mean
/// tuned specifically for Pitman Shorthand symbols:
/// - Suppresses yellow/pink highlighters and grey paper noise completely.
/// - Renders ONLY crisp black shorthand symbols on pure white `#FFFFFF`.
_CleanedGrayscale _adaptiveCleanPaper(img.Image src) {
  final w = src.width;
  final h = src.height;
  final gray = Uint8List(w * h);

  for (int y = 0; y < h; y++) {
    final rowOffset = y * w;
    for (int x = 0; x < w; x++) {
      final px = src.getPixel(x, y);
      gray[rowOffset + x] = _highlighterSafeLuma(px.r, px.g, px.b);
    }
  }

  final iw = w + 1;
  final integral = Int64List(iw * (h + 1));
  for (int y = 0; y < h; y++) {
    int rowSum = 0;
    final srcRow = y * w;
    final curIntRow = (y + 1) * iw;
    final prevIntRow = y * iw;
    for (int x = 0; x < w; x++) {
      rowSum += gray[srcRow + x];
      integral[curIntRow + x + 1] = integral[prevIntRow + x + 1] + rowSum;
    }
  }

  final radius = math.max(14, math.min(48, math.min(w, h) ~/ 20));
  final out = img.Image(width: w, height: h);
  final cleanedLuma = Uint8List(w * h);

  for (int y = 0; y < h; y++) {
    final y0 = math.max(0, y - radius);
    final y1 = math.min(h - 1, y + radius);
    final rowOffset = y * w;
    final intTop = y0 * iw;
    final intBot = (y1 + 1) * iw;

    for (int x = 0; x < w; x++) {
      final x0 = math.max(0, x - radius);
      final x1 = math.min(w - 1, x + radius);

      final area = (x1 - x0 + 1) * (y1 - y0 + 1);
      final sum = integral[intBot + x1 + 1] -
          integral[intTop + x1 + 1] -
          integral[intBot + x0] +
          integral[intTop + x0];
      final localMean = sum / area;

      final px = src.getPixel(x, y);
      final isYellow = _isYellowHighlighter(px.r, px.g, px.b);
      final rawLuma =
          (0.299 * px.r + 0.587 * px.g + 0.114 * px.b).round().clamp(0, 255);
      final val = gray[rowOffset + x];
      final ratio = localMean > 1.0 ? (val / localMean) : 1.0;

      // Preserve user's yellow highlighter marks cleanly behind jet-black
      // shorthand strokes on pure white `#FFFFFF` A4 paper!
      if (isYellow && !(ratio <= 0.78 && rawLuma < 155)) {
        cleanedLuma[rowOffset + x] = 255;
        out.setPixelRgb(x, y, 255, 238, 64);
      } else {
        int outVal;
        if (ratio >= 0.89 || val > 235) {
          outVal = 255;
        } else if (ratio <= 0.72) {
          outVal = 8;
        } else {
          final t = (ratio - 0.72) / (0.89 - 0.72);
          outVal = (8 + t * t * 247).round().clamp(0, 255);
        }
        cleanedLuma[rowOffset + x] = outVal;
        out.setPixelRgb(x, y, outVal, outVal, outVal);
      }
    }
  }

  return _CleanedGrayscale(image: out, luma: cleanedLuma);
}

/// Shadow-flattening + highlighter-safe normalization for ML Kit OCR.
img.Image _illuminationFlattenForOcr(img.Image rightHalf) {
  final w = rightHalf.width;
  final h = rightHalf.height;
  final gray = Uint8List(w * h);

  for (int y = 0; y < h; y++) {
    final rowOffset = y * w;
    for (int x = 0; x < w; x++) {
      final px = rightHalf.getPixel(x, y);
      gray[rowOffset + x] = _highlighterSafeLuma(px.r, px.g, px.b);
    }
  }

  final iw = w + 1;
  final integral = Int64List(iw * (h + 1));
  for (int y = 0; y < h; y++) {
    int rowSum = 0;
    final srcRow = y * w;
    final curIntRow = (y + 1) * iw;
    final prevIntRow = y * iw;
    for (int x = 0; x < w; x++) {
      rowSum += gray[srcRow + x];
      integral[curIntRow + x + 1] = integral[prevIntRow + x + 1] + rowSum;
    }
  }

  final radius = math.max(16, math.min(54, math.min(w, h) ~/ 18));
  final out = img.Image(width: w, height: h);

  for (int y = 0; y < h; y++) {
    final y0 = math.max(0, y - radius);
    final y1 = math.min(h - 1, y + radius);
    final rowOffset = y * w;
    final intTop = y0 * iw;
    final intBot = (y1 + 1) * iw;

    for (int x = 0; x < w; x++) {
      final x0 = math.max(0, x - radius);
      final x1 = math.min(w - 1, x + radius);
      final area = (x1 - x0 + 1) * (y1 - y0 + 1);
      final sum = integral[intBot + x1 + 1] -
          integral[intTop + x1 + 1] -
          integral[intBot + x0] +
          integral[intTop + x0];
      final localMean = math.max(24.0, sum / area);

      final normalized = ((gray[rowOffset + x] / localMean) * 242.0)
          .round()
          .clamp(0, 255);
      out.setPixelRgb(x, y, normalized, normalized, normalized);
    }
  }

  return out;
}

double _estimateSkewAngleDegrees(img.Image src) {
  final sampleW = math.min(360, src.width);
  final small = img.copyResize(
    src,
    width: sampleW,
    interpolation: img.Interpolation.nearest,
  );
  final w = small.width;
  final h = small.height;
  final dark = Uint8List(w * h);

  int sum = 0;
  for (int y = 0; y < h; y++) {
    final rowOffset = y * w;
    for (int x = 0; x < w; x++) {
      final px = small.getPixel(x, y);
      final g = _highlighterSafeLuma(px.r, px.g, px.b);
      dark[rowOffset + x] = g;
      sum += g;
    }
  }
  final mean = sum / (w * h);
  final thresh = (mean * 0.80).clamp(40.0, 200.0);
  for (int i = 0; i < dark.length; i++) {
    dark[i] = dark[i] < thresh ? 1 : 0;
  }

  double bestAngle = 0.0;
  double bestScore = -1.0;

  for (int halfDeg = -14; halfDeg <= 14; halfDeg++) {
    final angleDeg = halfDeg * 0.5;
    final rad = angleDeg * math.pi / 180.0;
    final cosA = math.cos(rad);
    final sinA = math.sin(rad);
    final cx = w * 0.5;
    final cy = h * 0.5;

    final rowCounts = Int32List(h);
    for (int y = 0; y < h; y++) {
      final dy = y - cy;
      final rowOffset = y * w;
      for (int x = 0; x < w; x++) {
        if (dark[rowOffset + x] == 0) continue;
        final dx = x - cx;
        final ry = (sinA * dx + cosA * dy + cy).round();
        if (ry >= 0 && ry < h) {
          rowCounts[ry]++;
        }
      }
    }

    double score = 0.0;
    for (int y = 0; y < h; y++) {
      final c = rowCounts[y].toDouble();
      score += c * c;
    }
    if (score > bestScore) {
      bestScore = score;
      bestAngle = angleDeg;
    }
  }

  return bestAngle;
}

void _fillCornerBlackWithWhite(img.Image image) {
  final w = image.width;
  final h = image.height;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < math.min(w, 80); x++) {
      final px = image.getPixel(x, y);
      if (px.r == 0 && px.g == 0 && px.b == 0) {
        image.setPixelRgb(x, y, 255, 255, 255);
      } else {
        break;
      }
    }
    for (int x = w - 1; x >= math.max(0, w - 80); x--) {
      final px = image.getPixel(x, y);
      if (px.r == 0 && px.g == 0 && px.b == 0) {
        image.setPixelRgb(x, y, 255, 255, 255);
      } else {
        break;
      }
    }
  }
}
