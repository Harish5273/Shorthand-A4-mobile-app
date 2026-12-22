import '../models/practice_page.dart';
import '../models/symbol_box.dart';
import 'text_cleaning_service.dart';

/// Builds a rich, immediately testable Pitman Shorthand sample practice page
/// so users can experience the pure white A4 canvas, smooth amber word-by-word
/// cursor, Pitman phrase grouping, tap-to-resync, hold-to-peek, and TTS voice
/// playback right after launching the app.
class SamplePageService {
  const SamplePageService();

  static const String samplePageId = 'sample_pitman_exercise_12';

  /// Authentic Pitman dictation text including markers (`/`, `//`, `///`, `(1)`)
  /// and classic hyphenated Pitman phrases (`in-which`, `has-been-the`,
  /// `there-will-be`, `we-have-received`, `of-the`, `for-the`, `you-will-be`).
  static const String _sampleRawKeyText = '''
(1) Dear Sir, we-have-received your letter of-the fifth /
in-which you ask for our latest terms //
It-is-the wish of-the directors / that every order shall be
dispatched promptly (2) and-there-is no doubt /
that this has-been-the rule of-the house for many years //
There-will-be a meeting of-the committee tomorrow /
to-the end that we may review your proposal (3)
and-we-shall let you know our decision without delay ///
You-will-be glad to hear that-the quality of-the paper /
has been praised by all who-have-seen it //
Please accept our thanks for-the steady interest /
which you-have shown in-our work during the past year (4)
and we trust there-will-be many further orders to come ///
We remain, yours faithfully, for-the company.
''';

  static const List<int> _tokensPerRow = [7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7];

  PracticePage buildSamplePage() {
    const cleaner = TextCleaningService();
    final tokens = cleaner.cleanAndTokenize(_sampleRawKeyText);
    final boxes = _buildSampleBoxes(tokens.length);

    return PracticePage(
      id: samplePageId,
      title: 'Sample · Commercial Letter (Ex. 12)',
      createdAt: DateTime.now(),
      tokens: tokens,
      boxes: boxes,
      isSample: true,
      rawOcrText: _sampleRawKeyText.trim(),
      lastWordIndex: 0,
      skewAngleDegrees: 0.0,
      autoCleaned: true,
    );
  }

  /// Generates clean, deterministic normalized `[0..1]` boxes matching the exact
  /// positions drawn by `SampleShorthandPainter` on the A4 sheet.
  List<SymbolBox> _buildSampleBoxes(int totalTokens) {
    final boxes = <SymbolBox>[];
    const marginLeft = 0.085;
    const marginRight = 0.085;
    const topStart = 0.145;
    const rowStep = 0.064;
    const boxHeight = 0.044;
    final usableW = 1.0 - marginLeft - marginRight;

    int tokenIdx = 0;
    int row = 0;

    while (tokenIdx < totalTokens) {
      final targetInRow = row < _tokensPerRow.length ? _tokensPerRow[row] : 7;
      final remaining = totalTokens - tokenIdx;
      final countInRow = remaining < targetInRow ? remaining : targetInRow;

      // Slightly vary widths across the row like real Pitman outlines (phrases
      // are wider than short grammalogues), then normalize to fill the row neatly.
      final weights = <double>[];
      double totalWeight = 0;
      for (int c = 0; c < countInRow; c++) {
        final seed = ((row * 31 + c * 17) % 11) / 10.0;
        final w = 0.72 + seed * 0.56;
        weights.add(w);
        totalWeight += w;
      }

      const gapNorm = 0.022;
      final rowUsableW = usableW - gapNorm * (countInRow - 1);
      double cursorX = marginLeft;
      final rowTop = topStart + row * rowStep;

      for (int c = 0; c < countInRow; c++) {
        final boxW = (weights[c] / totalWeight) * rowUsableW;
        // Single short rows shouldn't stretch excessively wide.
        final cappedW = countInRow < 4 ? boxW.clamp(0.065, 0.125) : boxW;
        boxes.add(
          SymbolBox(
            left: cursorX,
            top: rowTop,
            width: cappedW,
            height: boxHeight,
            rowIndex: row,
            orderIndex: tokenIdx,
          ),
        );
        cursorX += cappedW + gapNorm;
        tokenIdx++;
      }

      row++;
    }

    return boxes;
  }
}
