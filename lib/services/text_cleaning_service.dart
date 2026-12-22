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

/// Offline text cleaner tuned specifically for real Pitman Shorthand printed
/// keys (including Sri Meenaksi Pathipagam / Tamil Nadu Board Eng Inter &
/// Senior textbook layouts).
///
/// Handles:
/// - Dictation markers embedded inside or next to phrases:
///   `point-///of-view` → `point-of-view`
///   `should-///be` → `should-be`
///   `I-do-/ not-think` → `I-do-not-think`
///   `of-// the` → `of-the`
///   `in-(3)` → `in`
/// - Line-break hyphenated phrases: `in-this-\nregard` → `in-this-regard`
/// - Stripping textbook publisher headers / phone numbers / page numbers
/// - Keeping hyphenated Pitman phrases grouped as **1 token** while replacing
///   hyphens with spaces only in [WordToken.spokenText] for natural TTS.
class TextCleaningService {
  const TextCleaningService({
    TamilDictionaryService? tamilDictionary,
  }) : _tamilDictionary = tamilDictionary ?? const TamilDictionaryService();

  final TamilDictionaryService _tamilDictionary;

  // Distinguish markers inside hyphenated phrases (no space after slashes:
  // "point-///of-view" -> "point-of-view") from end-of-phrase markers followed
  // by whitespace ("I-am-// afraid" -> "I-am afraid").
  static final RegExp _hyphenSlashSpace = RegExp(r'-/{1,}\s+');
  static final RegExp _hyphenSlashTight = RegExp(r'-/{1,}-?');
  static final RegExp _slashMarkers = RegExp(r'/{1,}');
  static final RegExp _parenNumberMarkers =
      RegExp(r'[\(\[\{]\s*\d+\s*[\)\]\}]');
  static final RegExp _phoneNumberLine =
      RegExp(r'^.*\(?\d{4,6}\s*\d{4,6}\)?.*$', multiLine: true);
  static final RegExp _publisherHeaderLine = RegExp(
    r'^.*(?:pathipagam|meenaksi|eng\s+inter|eng\s+senior|eng\s+junior|shorthand\s+key).*$',
    caseSensitive: false,
    multiLine: true,
  );
  static final RegExp _isolatedPageNumber = RegExp(
    r'^\s*(?:page|ex\.?|exercise)?\s*\d{1,4}\s*$',
    caseSensitive: false,
    multiLine: true,
  );
  static final RegExp _straySymbols = RegExp(r'[|\\~^`_*•●▪■◆◇►◄§¶†‡]+');
  static final RegExp _hyphenAcrossGap =
      RegExp(r'(?<=[A-Za-z])\s*-\s*(?=[A-Za-z])');
  static final RegExp _multiHyphen = RegExp(r'-{2,}');
  static final RegExp _multiWhitespace = RegExp(r'\s+');
  static final RegExp _edgePunctuation = RegExp(
    r'''^[\s"'“”‘’.,;:!?()\[\]{}\-–—]+|[\s"'“”‘’.,;:!?()\[\]{}\-–—]+$''',
  );
  static final RegExp _hasLetterOrDigit = RegExp(r'[A-Za-z0-9]');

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

  String cleanRawText(String rawText) {
    if (rawText.trim().isEmpty) return '';

    var text = rawText
        .replaceAll('\u00A0', ' ')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll('—', '-')
        .replaceAll('–', '-');

    // Remove publisher header lines (e.g. "Sri Meenaksi Pathipagam, Madurai (97918 39598) 27 Eng Inter").
    text = text.replaceAll(_publisherHeaderLine, '\n');
    text = text.replaceAll(_phoneNumberLine, '\n');
    text = text.replaceAll(_isolatedPageNumber, '\n');

    // Remove numbered timing markers like (1), (2), (3), [4] first.
    text = text.replaceAll(_parenNumberMarkers, ' ');

    // Preserve word boundary when a slash marker follows a trailing hyphen
    // before whitespace (e.g. "I-am-// afraid" -> "I-am afraid",
    // "to-the / tenants" -> "to-the tenants").
    text = text.replaceAll(_hyphenSlashSpace, ' ');

    // Collapse slash markers embedded tightly inside a hyphenated phrase
    // (e.g. "point-///of-view" -> "point-of-view", "should-///be" -> "should-be").
    text = text.replaceAll(_hyphenSlashTight, '-');

    // Remove all remaining standalone slash markers /, //, ///.
    text = text.replaceAll(_slashMarkers, ' ');

    // Remove stray OCR symbols.
    text = text.replaceAll(_straySymbols, ' ');

    // Rejoin hyphenated Pitman phrases split across spaces or line breaks
    // (e.g. "in-this-\nregard" -> "in-this-regard", "to- the" -> "to-the").
    text = text.replaceAll(_hyphenAcrossGap, '-');
    text = text.replaceAll(_multiHyphen, '-');

    // Normalize line breaks and whitespace.
    text = text.replaceAll(_multiWhitespace, ' ').trim();

    return text;
  }

  String? _normalizeToken(String raw) {
    var token = raw.trim();
    if (token.isEmpty) return null;

    token = token.replaceAll(_edgePunctuation, '');
    if (token.isEmpty) return null;

    // Skip pure numbers (leftover page or timing marks).
    if (RegExp(r'^\d+$').hasMatch(token)) return null;

    if (!_hasLetterOrDigit.hasMatch(token)) return null;

    return token;
  }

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
