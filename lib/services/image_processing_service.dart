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
    required this.detectedBoxes,
    required this.skewAngleDegrees,
  });

  final Uint8List a4PngBytes;
  final Uint8List thumbnailPngBytes;
  final Uint8List rightCropPngBytes;
  final List<SymbolBox> detectedBoxes;
  final double skewAngleDegrees;
}

/// On-device, 100% offline image cleaning, deskewing, A4 sheet composition,
/// and shorthand outline box detection service.
///
/// Runs heavy pixel operations inside [Isolate.run] so the UI stays at 60/120fps.
class ImageProcessingService {
  const ImageProcessingService();

  /// Exact A4 aspect ratio (210mm x 297mm) at ~150 DPI for crisp zoomable ink.
  static const int a4Width = 1240;
  static const int a4Height = 1754;
  static const double a4AspectRatio = 210 / 297;

  /// Thumbnail resolution keeping exact A4 ratio.
  static const int thumbWidth = 320;
  static const int thumbHeight = 453;

  /// Generates a fast cleaned preview of the left half for the split screen
  /// "Auto-Clean Paper" toggle.
  Future<Uint8List> generateCleanedPreview({
    required String sourcePath,
    required double splitRatio,
  }) async {
    final bytes = await File(sourcePath).readAsBytes();
    final safeRatio = splitRatio.clamp(0.15, 0.85);
    return Isolate.run(() => _buildPreviewIsolate(bytes, safeRatio));
  }

  /// Processes a captured textbook photo:
  /// - Splits left half (Shorthand) and right half (English Key).
  /// - Deskews + adaptive-cleans the left half onto a pure white A4 sheet.
  /// - Runs horizontal-line removal + bounding box detection on the left half.
  /// - Encodes a right-half PNG for offline OCR (caller deletes temp file after OCR).
  Future<ProcessedPageArtifacts> processPage({
    required String sourcePath,
    required double splitRatio,
    required bool autoClean,
  }) async {
    final rawBytes = await File(sourcePath).readAsBytes();
    final safeRatio = splitRatio.clamp(0.15, 0.85);

    return Isolate.run(
      () => _processFullPageIsolate(
        rawBytes: rawBytes,
        splitRatio: safeRatio,
        autoClean: autoClean,
      ),
    );
  }

  /// Writes the temporary right-half PNG to [tempDir] for ML Kit OCR.
  Future<File> writeTempRightCrop(Uint8List pngBytes, Directory tempDir) async {
    final file = File(
      p.join(
        tempDir.path,
        'ocr_key_${DateTime.now().microsecondsSinceEpoch}.png',
      ),
    );
    await file.writeAsBytes(pngBytes, flush: true);
    return file;
  }
}

Uint8List _buildPreviewIsolate(Uint8List rawBytes, double splitRatio) {
  final decoded = img.decodeImage(rawBytes);
  if (decoded == null) {
    throw StateError('Could not decode the selected image.');
  }
  final oriented = img.bakeOrientation(decoded);
  final splitX = (oriented.width * splitRatio).round().clamp(1, oriented.width - 1);
  var left = img.copyCrop(
    oriented,
    x: 0,
    y: 0,
    width: splitX,
    height: oriented.height,
  );

  // Downscale for snappy preview feedback.
  if (left.width > 720) {
    left = img.copyResize(left, width: 720, interpolation: img.Interpolation.average);
  }

  final cleaned = _adaptiveCleanPaper(left);
  return Uint8List.fromList(img.encodePng(cleaned.image));
}

ProcessedPageArtifacts _processFullPageIsolate({
  required Uint8List rawBytes,
  required double splitRatio,
  required bool autoClean,
}) {
  final decoded = img.decodeImage(rawBytes);
  if (decoded == null) {
    throw StateError('Could not decode the selected image.');
  }

  // Respect EXIF camera rotation so landscape/portrait photos split accurately.
  final oriented = img.bakeOrientation(decoded);

  // Cap overly huge 50MP photos to keep mobile RAM fast & predictable.
  final working = oriented.width > 2400
      ? img.copyResize(
          oriented,
          width: 2400,
          interpolation: img.Interpolation.average,
        )
      : oriented;

  final splitX = (working.width * splitRatio).round().clamp(1, working.width - 1);

  final leftHalf = img.copyCrop(
    working,
    x: 0,
    y: 0,
    width: splitX,
    height: working.height,
  );

  final rightHalf = img.copyCrop(
    working,
    x: splitX,
    y: 0,
    width: working.width - splitX,
    height: working.height,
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
      // Fill any black rotation corners with white paper.
      _fillCornerBlackWithWhite(preparedLeft);
    }
  }

  // 2. Adaptive paper cleaning (shadow removal + crisp black ink on #FFFFFF).
  final _CleanedGrayscale cleanedResult = autoClean
      ? _adaptiveCleanPaper(preparedLeft)
      : _toGrayscaleBuffer(preparedLeft);

  // 3. Detect individual shorthand outline boxes on the cleaned left half.
  const detector = SymbolDetectionService();
  final rawBoxes = detector.detectBoxesFromGrayscale(
    luma: cleanedResult.luma,
    width: cleanedResult.image.width,
    height: cleanedResult.image.height,
    inkThreshold: autoClean ? 168 : 145,
  );

  // 4. Composite left half onto pure white A4 sheet (exact 210:297 ratio).
  final a4Canvas = img.Image(
    width: ImageProcessingService.a4Width,
    height: ImageProcessingService.a4Height,
  );
  img.fill(a4Canvas, color: img.ColorRgb8(255, 255, 255));

  const marginX = 56;
  const marginY = 64;
  final maxContentW = ImageProcessingService.a4Width - marginX * 2;
  final maxContentH = ImageProcessingService.a4Height - marginY * 2;

  final srcRatio = cleanedResult.image.width / cleanedResult.image.height;
  int destW = maxContentW;
  int destH = (destW / srcRatio).round();
  if (destH > maxContentH) {
    destH = maxContentH;
    destW = (destH * srcRatio).round();
  }

  final destX = ((ImageProcessingService.a4Width - destW) / 2).round();
  final destY = marginY;

  final resizedLeft = img.copyResize(
    cleanedResult.image,
    width: destW,
    height: destH,
    interpolation: img.Interpolation.cubic,
  );

  img.compositeImage(a4Canvas, resizedLeft, dstX: destX, dstY: destY);

  // 5. Project symbol boxes from left-half space onto A4 normalized space.
  final projectedBoxes = detector.projectToA4Canvas(
    cropNormalizedBoxes: rawBoxes,
    destLeftNorm: destX / ImageProcessingService.a4Width,
    destTopNorm: destY / ImageProcessingService.a4Height,
    destWidthNorm: destW / ImageProcessingService.a4Width,
    destHeightNorm: destH / ImageProcessingService.a4Height,
  );

  // 6. Generate crisp A4 thumbnail.
  final thumb = img.copyResize(
    a4Canvas,
    width: ImageProcessingService.thumbWidth,
    height: ImageProcessingService.thumbHeight,
    interpolation: img.Interpolation.average,
  );

  // 7. Slightly contrast-enhance the right half for optimal ML Kit OCR accuracy.
  final enhancedRight = _enhanceForOcr(rightHalf);

  return ProcessedPageArtifacts(
    a4PngBytes: Uint8List.fromList(img.encodePng(a4Canvas)),
    thumbnailPngBytes: Uint8List.fromList(img.encodePng(thumb)),
    rightCropPngBytes: Uint8List.fromList(img.encodePng(enhancedRight)),
    detectedBoxes: projectedBoxes,
    skewAngleDegrees: skewAngle,
  );
}

class _CleanedGrayscale {
  const _CleanedGrayscale({required this.image, required this.luma});
  final img.Image image;
  final Uint8List luma;
}

/// Converts [src] to grayscale luma buffer without thresholding.
_CleanedGrayscale _toGrayscaleBuffer(img.Image src) {
  final w = src.width;
  final h = src.height;
  final out = img.Image(width: w, height: h);
  final luma = Uint8List(w * h);

  for (int y = 0; y < h; y++) {
    final rowOffset = y * w;
    for (int x = 0; x < w; x++) {
      final px = src.getPixel(x, y);
      final g = (0.299 * px.r + 0.587 * px.g + 0.114 * px.b).round().clamp(0, 255);
      luma[rowOffset + x] = g;
      out.setPixelRgb(x, y, g, g, g);
    }
  }
  return _CleanedGrayscale(image: out, luma: luma);
}

/// Shadow-removing adaptive paper cleaner using an integral-image local mean
/// (Bradley-Roth style) with smooth ink anti-aliasing so Pitman thick vs thin
/// strokes remain distinguishable while paper backgrounds become pure `#FFFFFF`.
_CleanedGrayscale _adaptiveCleanPaper(img.Image src) {
  final w = src.width;
  final h = src.height;
  final gray = Uint8List(w * h);

  for (int y = 0; y < h; y++) {
    final rowOffset = y * w;
    for (int x = 0; x < w; x++) {
      final px = src.getPixel(x, y);
      gray[rowOffset + x] =
          (0.299 * px.r + 0.587 * px.g + 0.114 * px.b).round().clamp(0, 255);
    }
  }

  // Build summed-area table (integral image) of size (w+1) x (h+1).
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

  // Local illumination window (~1/14th of shorter side, odd-ish radius).
  final radius = math.max(12, math.min(42, math.min(w, h) ~/ 24));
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

      final val = gray[rowOffset + x];
      // Illumination ratio flattens shadows & grey paper backgrounds.
      final ratio = localMean > 1.0 ? (val / localMean) : 1.0;

      // Soft adaptive threshold curve:
      // - ratio >= 0.87 => pure white paper (255)
      // - ratio <= 0.68 => crisp rich black ink (8)
      // - between => smooth ramp preserving Pitman thick/light stroke contrast
      int outVal;
      if (ratio >= 0.87 || val > 235) {
        outVal = 255;
      } else if (ratio <= 0.68) {
        outVal = 8;
      } else {
        final t = (ratio - 0.68) / (0.87 - 0.68);
        outVal = (8 + t * t * 247).round().clamp(0, 255);
      }

      cleanedLuma[rowOffset + x] = outVal;
      out.setPixelRgb(x, y, outVal, outVal, outVal);
    }
  }

  return _CleanedGrayscale(image: out, luma: cleanedLuma);
}

/// Estimates document skew angle (degrees) via horizontal projection variance
/// on a fast downscaled binary map between `-5.0°` and `+5.0°`.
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
      final g = (0.299 * px.r + 0.587 * px.g + 0.114 * px.b).round();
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

  for (int halfDeg = -10; halfDeg <= 10; halfDeg++) {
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

    // Higher squared row-sum variance means sharper horizontal alignment.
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
    // Flood from left edge until non-black
    for (int x = 0; x < math.min(w, 60); x++) {
      final px = image.getPixel(x, y);
      if (px.r == 0 && px.g == 0 && px.b == 0) {
        image.setPixelRgb(x, y, 255, 255, 255);
      } else {
        break;
      }
    }
    // Flood from right edge until non-black
    for (int x = w - 1; x >= math.max(0, w - 60); x--) {
      final px = image.getPixel(x, y);
      if (px.r == 0 && px.g == 0 && px.b == 0) {
        image.setPixelRgb(x, y, 255, 255, 255);
      } else {
        break;
      }
    }
  }
}

img.Image _enhanceForOcr(img.Image rightHalf) {
  final w = rightHalf.width;
  final h = rightHalf.height;
  final out = img.Image(width: w, height: h);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final px = rightHalf.getPixel(x, y);
      final g = (0.299 * px.r + 0.587 * px.g + 0.114 * px.b).round();
      // Mild contrast stretch for printed English key readability.
      final stretched = (((g - 128) * 1.32) + 136).round().clamp(0, 255);
      out.setPixelRgb(x, y, stretched, stretched, stretched);
    }
  }
  return out;
}
