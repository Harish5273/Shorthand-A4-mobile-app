/// Represents one logical shorthand unit mapped to a single outline box.
///
/// Pitman phrasing such as `has-been-the` is preserved as one [WordToken]
/// with [displayText] = `"has-been-the"` and [spokenText] = `"has been the"`
/// so TTS pronounces it smoothly while the highlight cursor stays locked to
/// the single shorthand outline.
class WordToken {
  const WordToken({
    required this.index,
    required this.displayText,
    required this.spokenText,
    this.tamilText,
  });

  final int index;
  final String displayText;
  final String spokenText;

  /// Offline Tamil (தமிழ்) translation for dual-language Hold-to-Peek.
  final String? tamilText;

  bool get isPhrase => displayText.contains('-');

  Map<String, dynamic> toJson() => {
        'index': index,
        'displayText': displayText,
        'spokenText': spokenText,
        if (tamilText != null) 'tamilText': tamilText,
      };

  factory WordToken.fromJson(Map<String, dynamic> json) {
    return WordToken(
      index: (json['index'] as num).toInt(),
      displayText: json['displayText'] as String,
      spokenText: json['spokenText'] as String,
      tamilText: json['tamilText'] as String?,
    );
  }

  @override
  String toString() => 'WordToken(#$index: "$displayText" -> "$spokenText")';
}
