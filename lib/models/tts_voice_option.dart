/// Represents a locally installed TTS voice exposed by `flutter_tts`.
class TtsVoiceOption {
  const TtsVoiceOption({
    required this.name,
    required this.locale,
    this.identifier,
    this.quality,
    this.gender,
  });

  final String name;
  final String locale;
  final String? identifier;
  final String? quality;
  final String? gender;

  bool get isIndianEnglish =>
      locale.toLowerCase().replaceAll('_', '-').startsWith('en-in');

  static final RegExp _femaleHints = RegExp(
    r'\b(female|woman|girl|heera|aditi|raveena|veena|sangeeta|lekha|priya|neerja|ananya|kavya|kajal|samantha|karen|moira|tessa|victoria|zira|aria|jenny|sonia|libby|serena|martha|fiona|kate|ava|allison|susan|emma|amy|joanna|kimberly|kendra|ivy|salli|nicole|catherine|hazel|elsa|ena-local|en-in-x-enc|en-in-x-ena|ene-local|end-local)\b',
    caseSensitive: false,
  );

  static final RegExp _maleHints = RegExp(
    r'\b(male|man|boy|rishi|ravi|prabhat|madhav|arjun|daniel|oliver|george|david|mark|alex|fred|tom|gordon|lee|james|ryan|brian|matthew|justin|joey|russell|enb-local|en-in-x-end)\b',
    caseSensitive: false,
  );

  /// Best-effort voice gender derived from platform metadata or known
  /// Android/iOS voice names (`'female'`, `'male'`, or `'unknown'`).
  String get inferredGender {
    final g = (gender ?? '').trim().toLowerCase();
    if (g.contains('female') || g == 'f' || g == 'woman') return 'female';
    if (g.contains('male') || g == 'm' || g == 'man') return 'male';

    final combined = '$name ${identifier ?? ''}'.toLowerCase();
    if (_femaleHints.hasMatch(combined)) return 'female';
    if (_maleHints.hasMatch(combined)) return 'male';
    return 'unknown';
  }

  bool get isFemale => inferredGender == 'female';
  bool get isMale => inferredGender == 'male';

  String get normalizedLocale => locale.replaceAll('_', '-');

  String get regionLabel {
    final loc = normalizedLocale.toLowerCase();
    if (loc.startsWith('en-in')) return 'English (India) · en-IN';
    if (loc.startsWith('en-gb')) return 'English (UK) · en-GB';
    if (loc.startsWith('en-us')) return 'English (US) · en-US';
    if (loc.startsWith('en-au')) return 'English (Australia) · en-AU';
    if (loc.startsWith('en-')) return 'English ($normalizedLocale)';
    return normalizedLocale;
  }

  String get friendlyName {
    final cleaned = name
        .replaceAll(RegExp(r'[-_]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return normalizedLocale;
    return cleaned;
  }

  Map<String, String> toVoiceMap() => {
        'name': name,
        'locale': locale,
      };

  Map<String, dynamic> toJson() => {
        'name': name,
        'locale': locale,
        if (identifier != null) 'identifier': identifier,
        if (quality != null) 'quality': quality,
        if (gender != null) 'gender': gender,
      };

  factory TtsVoiceOption.fromJson(Map<String, dynamic> json) {
    return TtsVoiceOption(
      name: json['name'] as String,
      locale: json['locale'] as String,
      identifier: json['identifier'] as String?,
      quality: json['quality'] as String?,
      gender: json['gender'] as String?,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TtsVoiceOption &&
        other.name == name &&
        other.locale == locale;
  }

  @override
  int get hashCode => Object.hash(name, locale);
}
