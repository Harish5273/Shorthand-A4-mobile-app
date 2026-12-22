import 'practice_page.dart';

/// Holds the output of the offline image + OCR + symbol detection pipeline.
class ProcessingResult {
  const ProcessingResult({
    required this.page,
    required this.detectedBoxCount,
    required this.tokenCount,
    required this.skewAngleDegrees,
    this.warnings = const [],
  });

  final PracticePage page;
  final int detectedBoxCount;
  final int tokenCount;
  final double skewAngleDegrees;
  final List<String> warnings;

  bool get hasCountMismatch =>
      detectedBoxCount > 0 &&
      tokenCount > 0 &&
      (detectedBoxCount - tokenCount).abs() > 3;
}
