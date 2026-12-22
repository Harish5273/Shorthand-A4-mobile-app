import 'package:flutter_test/flutter_test.dart';
import 'package:shorthand_a4_reader/services/text_cleaning_service.dart';

void main() {
  const service = TextCleaningService();

  group('TextCleaningService', () {
    test('strips dictation slash markers and numbered markers', () {
      const raw = '(1) Dear Sir, we received / your letter // today (2) /// thanks [3]';
      final tokens = service.cleanAndTokenize(raw);
      final displays = tokens.map((t) => t.displayText).toList();

      expect(
        displays,
        equals(['Dear', 'Sir', 'we', 'received', 'your', 'letter', 'today', 'thanks']),
      );
    });

    test('keeps Pitman hyphenated phrases as 1 token and replaces hyphens with spaces for TTS', () {
      const raw = '(1) This has-been-the rule / in-which there-will-be no doubt //';
      final tokens = service.cleanAndTokenize(raw);

      expect(tokens.length, equals(7));
      expect(tokens[1].displayText, equals('has-been-the'));
      expect(tokens[1].spokenText, equals('has been the'));
      expect(tokens[1].isPhrase, isTrue);

      expect(tokens[3].displayText, equals('in-which'));
      expect(tokens[3].spokenText, equals('in which'));
      expect(tokens[3].isPhrase, isTrue);

      expect(tokens[4].displayText, equals('there-will-be'));
      expect(tokens[4].spokenText, equals('there will be'));
      expect(tokens[4].isPhrase, isTrue);

      expect(tokens[0].isPhrase, isFalse);
    });

    test('normalizes OCR spaces around hyphens inside Pitman phrases', () {
      const raw = 'we - have - received of-the letter';
      final tokens = service.cleanAndTokenize(raw);

      expect(tokens.map((t) => t.displayText), equals([
        'we-have-received',
        'of-the',
        'letter',
      ]));
      expect(tokens.first.spokenText, equals('we have received'));
    });

    test('buildUtterancePlan maps TTS character offsets back to phrase token index', () {
      final tokens = service.cleanAndTokenize('We has-been-the letter');
      final plan = service.buildUtterancePlan(tokens, startIndex: 0);

      expect(plan.spokenText, equals('We has been the letter'));

      // "We" -> index 0
      expect(plan.tokenIndexForOffset(0), equals(0));
      // "has" / "been" / "the" all resolve back to single shorthand token index 1
      expect(plan.tokenIndexForOffset(3), equals(1));
      expect(plan.tokenIndexForOffset(7), equals(1));
      expect(plan.tokenIndexForOffset(12), equals(1));
      // "letter" -> index 2
      expect(plan.tokenIndexForOffset(16), equals(2));
    });

    test('handles empty and marker-only text gracefully', () {
      expect(service.cleanAndTokenize('   / // /// (1) (2)  '), isEmpty);
      final plan = service.buildUtterancePlan(const []);
      expect(plan.isEmpty, isTrue);
      expect(plan.tokenIndexForOffset(5), isNull);
    });

    test('attaches offline Tamil translations for Pitman phrases and words', () {
      final tokens = service.cleanAndTokenize('we-have-received your letter');
      expect(tokens[0].tamilText, equals('நாங்கள் பெற்றுள்ளோம்'));
      expect(tokens[1].tamilText, equals('உங்கள்'));
      expect(tokens[2].tamilText, equals('கடிதம்'));
    });

    test('cleans real Sri Meenaksi Pathipagam Eng Inter page patterns', () {
      const raw = '''
Sri Meenaksi Pathipagam, Madurai (97918 39598)   27   Eng Inter
that-the-Government should start thinking (2)
I-am-// afraid Sir, I-do-/ not-think
this point-///of-view in-this-
regard should-///be given.
''';
      final tokens = service.cleanAndTokenize(raw);
      final displays = tokens.map((t) => t.displayText).toList();

      expect(displays, contains('that-the-Government'));
      expect(displays, contains('I-am'));
      expect(displays, contains('afraid'));
      expect(displays, contains('point-of-view'));
      expect(displays, contains('in-this-regard'));
      expect(displays, contains('should-be'));
      expect(displays.join(' ').toLowerCase(), isNot(contains('meenaksi')));
      expect(displays.join(' ').toLowerCase(), isNot(contains('pathipagam')));
      expect(displays, isNot(contains('27')));
    });
  });
}
