import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../models/word_token.dart';
import 'text_cleaning_service.dart';

class OcrResult {
  const OcrResult({
    required this.rawText,
    required this.cleanedText,
    required this.tokens,
  });

  final String rawText;
  final String cleanedText;
  final List<WordToken> tokens;
}

/// 100% offline on-device OCR service backed by Google ML Kit Text Recognition.
class OcrService {
  OcrService({TextCleaningService? cleaningService})
      : _cleaningService = cleaningService ?? const TextCleaningService();

  final TextCleaningService _cleaningService;
  TextRecognizer? _recognizer;

  TextRecognizer get _instance =>
      _recognizer ??= TextRecognizer(script: TextRecognitionScript.latin);

  /// Extracts English printed key text from [imagePath], sorts lines adaptively
  /// using median line height (handles high-res & tilted phone photos without
  /// scrambling word order), strips dictation markers, and groups Pitman
  /// hyphenated phrases as single tokens.
  Future<OcrResult> recognizeAndClean(String imagePath) async {
    final inputImage = InputImage.fromFilePath(imagePath);
    final recognized = await _instance.processImage(inputImage);

    final lines = <TextLine>[];
    for (final block in recognized.blocks) {
      for (final line in block.lines) {
        if (line.text.trim().isNotEmpty) {
          lines.add(line);
        }
      }
    }

    if (lines.isNotEmpty) {
      // Adaptive row threshold based on median line height so 2400px photos
      // and slightly tilted textbook pages stay in proper reading order.
      final heights = lines.map((l) => l.boundingBox.height.abs()).toList()
        ..sort();
      final medianH = heights[heights.length ~/ 2];
      final rowTolerance = (medianH * 0.58).clamp(12.0, 90.0);

      lines.sort((a, b) {
        final cyA = a.boundingBox.top + a.boundingBox.height * 0.5;
        final cyB = b.boundingBox.top + b.boundingBox.height * 0.5;
        final dy = cyA - cyB;
        if (dy.abs() > rowTolerance) return dy.compareTo(0);
        return a.boundingBox.left.compareTo(b.boundingBox.left);
      });
    }

    final rawText = lines.isNotEmpty
        ? lines.map((l) => l.text.trim()).join('\n')
        : recognized.text;

    final cleanedText = _cleaningService.cleanRawText(rawText);
    final tokens = _cleaningService.cleanAndTokenize(rawText);

    return OcrResult(
      rawText: rawText,
      cleanedText: cleanedText,
      tokens: tokens,
    );
  }

  Future<void> dispose() async {
    await _recognizer?.close();
    _recognizer = null;
  }
}
