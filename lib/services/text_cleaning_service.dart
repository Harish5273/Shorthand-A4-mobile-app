import '../models/word_token.dart';
import 'tamil_dictionary_service.dart';

/// A character-offset map describing a continuous spoken utterance built from
/// a slice of [WordToken]s starting at [startTokenIndex].
class UtterancePlan {
  const UtterancePlan({
    required this.startTokenIndex,
    required this.spokenText,
    required this.ranges,
  });

  final int startTokenIndex;
  final String spokenText;
  final List<TokenCharRange> ranges;

  bool get isEmpty => ranges.isEmpty || spokenText.trim().isEmpty;

  /// Resolves a TTS character [charOffset] (from `setProgressHandler`) back to
  /// the corresponding global token index using binary search.
  int? tokenIndexForOffset(int charOffset) {
    if (ranges.isEmpty) return null;
    if (charOffset <= ranges.first.start) return ranges.first.tokenIndex;
    if (charOffset >= ranges.last.end) return ranges.last.tokenIndex;

    int lo = 0;
    int hi = ranges.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final r = ranges[mid];
      if (charOffset < r.start) {
        hi = mid - 1;
      } else if (charOffset >= r.end) {
        lo = mid + 1;
      } else {
        return r.tokenIndex;
      }
    }

    // Offset landed inside whitespace between tokens; snap to nearest next token.
    if (lo < ranges.length) {
      return ranges[lo].tokenIndex;
    }
    return ranges.last.tokenIndex;
  }
}

class TokenCharRange {
  const TokenCharRange({
    required this.tokenIndex,
    required this.start,
    required this.end,
  });

  final int tokenIndex;
  final int start;
  final int end;
}

/// Offline text cleaner specifically tuned for Pitman Shorthand printed keys.
///
/// Responsibilities:
/// - Strips dictation pause/bar markers (`/`, `//`, `///`, etc.).
/// - Strips numbered timing/paragraph markers (`(1)`, `(2)`, `[3]`, etc.).
/// - Keeps hyphenated Pitman phrases (`has-been-the`, `in-which`,
///   `there-will-be`) grouped as **1 token** mapped to **1 shorthand outline**.
/// - Replaces hyphens with spaces only in [WordToken.spokenText] for natural
///   TTS pronunciation.
class TextCleaningService {
  const TextCleaningService({
    TamilDictionaryService? tamilDictionary,
  }) : _tamilDictionary = tamilDictionary ?? const TamilDictionaryService();

  final TamilDictionaryService _tamilDictionary;

  static final RegExp _slashMarkers = RegExp(r'/{1,}');
  static final RegExp _parenNumberMarkers =
      RegExp(r'[\(\[\{]\s*\d+\s*[\)\]\}]');
  static final RegExp _isolatedPageNumber =
      RegExp(r'^\s*(?:page|ex\.?|exercise)?\s*\d{1,4}\s*$',
          caseSensitive: false, multiLine: true);
  static final RegExp _straySymbols = RegExp(r'[|\\~^`_*•●▪■◆◇►◄§¶†‡]+');
  static final RegExp _hyphenWithSpaces =
      RegExp(r'(?<=[A-Za-z])\s*[-–—]\s*(?=[A-Za-z])');
  static final RegExp _multiHyphen = RegExp(r'-{2,}');
  static final RegExp _multiWhitespace = RegExp(r'\s+');
  static final RegExp _edgePunctuation =
      RegExp(r'''^[\s"'“”‘’.,;:!?()\[\]{}\-–—]+|[\s"'“”‘’.,;:!?()\[\]{}\-–—]+$''');
  static final RegExp _hasLetterOrDigit = RegExp(r'[A-Za-z0-9]');

  /// Cleans raw OCR output and converts it into Pitman-aware [WordToken]s.
  List<WordToken> cleanAndTokenize(String rawText) {
    final cleaned = cleanRawText(rawText);
    if (cleaned.isEmpty) return const [];

    final parts = cleaned.split(_multiWhitespace);
    final tokens = <WordToken>[];

    for (final rawPart in parts) {
      final normalized = _normalizeToken(rawPart);
      if (normalized == null) continue;

      final spoken = normalized
          .replaceAll('-', ' ')
          .replaceAll(_multiWhitespace, ' ')
          .trim();

      if (spoken.isEmpty) continue;

      tokens.add(
        WordToken(
          index: tokens.length,
          displayText: normalized,
          spokenText: spoken,
          tamilText: _tamilDictionary.translate(normalized),
        ),
      );
    }

    return tokens;
  }

  /// Cleans dictation markers and OCR noise while preserving hyphenated
  /// Pitman phrases and natural sentence boundaries.
  String cleanRawText(String rawText) {
    if (rawText.trim().isEmpty) return '';

    var text = rawText;

    // Normalize Unicode dashes & non-breaking spaces.
    text = text
        .replaceAll('\u00A0', ' ')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll('—', '-')
        .replaceAll('–', '-');

    // Remove numbered markers like (1), (2), [12], {4} and slash markers /, //, ///.
    text = text.replaceAll(_parenNumberMarkers, ' ');
    text = text.replaceAll(_slashMarkers, ' ');

    // Remove isolated page/exercise numbers on their own line.
    text = text.replaceAll(_isolatedPageNumber, ' ');

    // Remove stray OCR glyphs.
    text = text.replaceAll(_straySymbols, ' ');

    // Keep intentional Pitman phrase hyphens tightly joined even if OCR inserted spaces.
    text = text.replaceAll(_hyphenWithSpaces, '-');
    text = text.replaceAll(_multiHyphen, '-');

    // Collapse line breaks and duplicate spaces.
    text = text.replaceAll(_multiWhitespace, ' ').trim();

    return text;
  }

  String? _normalizeToken(String raw) {
    var token = raw.trim();
    if (token.isEmpty) return null;

    // Strip leading/trailing punctuation while keeping internal hyphens & apostrophes.
    token = token.replaceAll(_edgePunctuation, '');
    if (token.isEmpty) return null;

    // Skip pure numbers (e.g. leftover dictation timing marks like "80", "100").
    if (RegExp(r'^\d+$').hasMatch(token)) return null;

    // Skip tokens without any alphanumeric character.
    if (!_hasLetterOrDigit.hasMatch(token)) return null;

    return token;
  }

  /// Builds a continuous TTS utterance starting from [startIndex], recording
  /// the exact character range of each token (with hyphens already turned
  /// into spaces inside `token.spokenText`).
  UtterancePlan buildUtterancePlan(
    List<WordToken> tokens, {
    int startIndex = 0,
  }) {
    if (tokens.isEmpty) {
      return const UtterancePlan(
        startTokenIndex: 0,
        spokenText: '',
        ranges: [],
      );
    }

    final safeStart = startIndex.clamp(0, tokens.length - 1);
    final buffer = StringBuffer();
    final ranges = <TokenCharRange>[];

    for (int i = safeStart; i < tokens.length; i++) {
      final spoken = tokens[i].spokenText.trim();
      if (spoken.isEmpty) continue;

      if (buffer.isNotEmpty) {
        buffer.write(' ');
      }
      final start = buffer.length;
      buffer.write(spoken);
      final end = buffer.length;

      ranges.add(
        TokenCharRange(
          tokenIndex: i,
          start: start,
          end: end,
        ),
      );
    }

    return UtterancePlan(
      startTokenIndex: safeStart,
      spokenText: buffer.toString(),
      ranges: ranges,
    );
  }
}
