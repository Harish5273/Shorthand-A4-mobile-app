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

  /// Extracts English printed key text from [imagePath], sorts lines in natural
  /// top-to-bottom reading order, strips dictation markers, and groups Pitman
  /// hyphenated phrases as single tokens.
  Future<OcrResult> recognizeAndClean(String imagePath) async {
    final inputImage = InputImage.fromFilePath(imagePath);
    final recognized = await _instance.processImage(inputImage);

    // Collect all lines and sort top-to-bottom, left-to-right to avoid column scrambling.
    final lines = <TextLine>[];
    for (final block in recognized.blocks) {
      lines.addAll(block.lines);
    }

    lines.sort((a, b) {
      final dy = a.boundingBox.top - b.boundingBox.top;
      if (dy.abs() > 14) return dy.compareTo(0);
      return a.boundingBox.left.compareTo(b.boundingBox.left);
    });

    final rawText = lines.isNotEmpty
        ? lines.map((l) => l.text).join('\n')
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
