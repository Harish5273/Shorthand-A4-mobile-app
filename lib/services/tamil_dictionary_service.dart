/// 100% offline English → Tamil (தமிழ்) dictionary tuned for Pitman
/// Shorthand commercial, correspondence, and dictation passages.
///
/// Works instantaneously with zero network access. Covers every word & phrase
/// in the built-in sample exercise plus common shorthand grammalogues and
/// office/dictation vocabulary.
class TamilDictionaryService {
  const TamilDictionaryService();

  /// Translates an English word or hyphenated Pitman phrase (e.g.
  /// `we-have-received`, `of-the`, `letter`) into Tamil script.
  ///
  /// Returns `null` if no offline entry exists yet for an uncommon word/name.
  String? translate(String displayText) {
    final normalized = displayText.trim().toLowerCase();
    if (normalized.isEmpty) return null;

    // 1. Exact phrase or word match.
    final exact = _entries[normalized];
    if (exact != null) return exact;

    // 2. Try space-separated variant for hyphenated phrases.
    final spaced = normalized.replaceAll('-', ' ');
    final spacedMatch = _entries[spaced];
    if (spacedMatch != null) return spacedMatch;

    // 3. Fallback word-by-word lookup for multi-word Pitman phrases.
    if (normalized.contains('-')) {
      final parts = normalized.split('-').where((p) => p.isNotEmpty).toList();
      final mapped = <String>[];
      for (final part in parts) {
        final t = _entries[part];
        if (t != null) mapped.add(t);
      }
      if (mapped.isNotEmpty) {
        return mapped.join(' ');
      }
    }

    // 4. Simple plural / suffix stripping fallback.
    if (normalized.length > 4 && normalized.endsWith('s')) {
      final singular = _entries[normalized.substring(0, normalized.length - 1)];
      if (singular != null) return singular;
    }

    return null;
  }

  static const Map<String, String> _entries = {
    // === Pitman Phrases (hyphenated tokens) ===
    'we-have-received': 'நாங்கள் பெற்றுள்ளோம்',
    'of-the': 'இன் / உடைய',
    'in-which': 'அதில் / எதில்',
    'it-is-the': 'இதுதான்',
    'and-there-is': 'மேலும் உள்ளது',
    'has-been-the': 'இருந்து வருகிறது',
    'there-will-be': 'இருக்கும்',
    'to-the': 'இதற்கு / க்கு',
    'and-we-shall': 'மேலும் நாங்கள்',
    'you-will-be': 'நீங்கள் இருப்பீர்கள்',
    'that-the': 'அது',
    'who-have-seen': 'பார்த்தவர்கள்',
    'for-the': 'இதற்காக / க்கு',
    'you-have': 'நீங்கள் வைத்துள்ளீர்கள்',
    'in-our': 'எங்களது',
    'in-the': 'இல் / உள்ளே',
    'at-the': 'அங்கே / இல்',
    'on-the': 'மீது',
    'by-the': 'மூலம் / ஆல்',
    'with-the': 'உடன்',
    'from-the': 'இருந்து',
    'will-be': 'இருக்கும்',
    'will-be-able': 'முடியும்',
    'shall-be': 'இருக்கும்',
    'should-be': 'இருக்க வேண்டும்',
    'would-be': 'இருக்கும்',
    'may-be': 'இருக்கலாம்',
    'have-been': 'இருந்துள்ளேன்',
    'has-been': 'இருந்துள்ளது',
    'it-is': 'இது',
    'there-is': 'உள்ளது',
    'we-are': 'நாங்கள் இருக்கிறோம்',
    'we-have': 'நாங்கள் பெற்றுள்ளோம்',
    'i-have': 'நான் பெற்றுள்ளேன்',
    'i-am': 'நான் இருக்கிறேன்',
    'thank-you': 'நன்றி',
    'as-soon-as': 'விரைவில்',
    'in-order': 'வரிசைப்படி / நோக்கத்துடன்',
    'of-course': 'நிச்சயமாக',

    // === Sample Commercial Letter Vocabulary ===
    'dear': 'அன்புள்ள',
    'sir': 'ஐயா',
    'madam': 'அம்மா',
    'your': 'உங்கள்',
    'letter': 'கடிதம்',
    'fifth': 'ஐந்தாம்',
    'you': 'நீங்கள்',
    'ask': 'கேட்கிறீர்கள்',
    'for': 'இதற்காக',
    'our': 'எங்கள்',
    'latest': 'சமீபத்திய',
    'terms': 'விதிமுறைகள்',
    'wish': 'விருப்பம்',
    'directors': 'இயக்குநர்கள்',
    'director': 'இயக்குநர்',
    'that': 'அந்த / என்று',
    'every': 'ஒவ்வொரு',
    'order': 'ஆர்டர் / ஆணை',
    'orders': 'ஆர்டர்கள் / ஆணைகள்',
    'shall': 'வேண்டும்',
    'be': 'இருக்க',
    'dispatched': 'அனுப்பி வைக்கப்பட்டது',
    'dispatch': 'அனுப்பு',
    'promptly': 'உடனடியாக',
    'no': 'இல்லை',
    'doubt': 'சந்தேகம்',
    'this': 'இது',
    'rule': 'விதி',
    'house': 'நிறுவனம் / இல்லம்',
    'many': 'பல',
    'years': 'ஆண்டுகள்',
    'year': 'ஆண்டு',
    'a': 'ஒரு',
    'an': 'ஒரு',
    'the': 'அந்த',
    'meeting': 'கூட்டம்',
    'committee': 'குழு',
    'tomorrow': 'நாளை',
    'end': 'முடிவு / நோக்கம்',
    'we': 'நாங்கள்',
    'may': 'கூடும் / மே',
    'review': 'மதிப்பாய்வு',
    'proposal': 'முன்மொழிவு',
    'let': 'அனுமதி / தெரிவி',
    'know': 'அறிய',
    'decision': 'முடிவு',
    'without': 'இல்லாமல்',
    'delay': 'தாமதம்',
    'glad': 'மகிழ்ச்சி',
    'to': 'க்கு',
    'hear': 'கேட்க',
    'quality': 'தரம்',
    'paper': 'காகிதம்',
    'has': 'உள்ளது',
    'been': 'இருந்து',
    'praised': 'பாராட்டப்பட்டது',
    'by': 'மூலம் / ஆல்',
    'all': 'அனைத்தும் / அனைவரும்',
    'it': 'அது / இது',
    'please': 'தயவுசெய்து',
    'accept': 'ஏற்றுக்கொள்ளவும்',
    'thanks': 'நன்றி',
    'steady': 'நிலையான',
    'interest': 'ஆர்வம் / வட்டி',
    'which': 'எது / எவை',
    'shown': 'காட்டியுள்ள',
    'work': 'பணி / வேலை',
    'during': 'போது / காலத்தில்',
    'past': 'கடந்த',
    'and': 'மற்றும்',
    'trust': 'நம்புகிறோம்',
    'further': 'மேலும்',
    'come': 'வர',
    'remain': 'தொடர்கிறோம்',
    'yours': 'தங்கள்',
    'faithfully': 'உண்மையுள்ள',
    'sincerely': 'மனமார்ந்த',
    'company': 'நிறுவனம்',

    // === Common Pitman Office / Dictation Words ===
    'office': 'அலுவலகம்',
    'business': 'வணிகம்',
    'account': 'கணக்கு',
    'accounts': 'கணக்குகள்',
    'amount': 'தொகை',
    'bank': 'வங்கி',
    'cheque': 'காசோலை',
    'date': 'தேதி',
    'today': 'இன்று',
    'yesterday': 'நேற்று',
    'time': 'நேரம்',
    'money': 'பணம்',
    'price': 'விலை',
    'goods': 'பொருட்கள்',
    'payment': 'கட்டணம்',
    'invoice': 'விலைப்பட்டியல்',
    'report': 'அறிக்கை',
    'government': 'அரசு',
    'member': 'உறுப்பினர்',
    'members': 'உறுப்பினர்கள்',
    'president': 'தலைவர்',
    'secretary': 'செயலாளர்',
    'manager': 'மேலாளர்',
    'department': 'துறை',
    'school': 'பள்ளி',
    'public': 'பொதுமக்கள்',
    'service': 'சேவை',
    'market': 'சந்தை',
    'country': 'நாடு',
    'people': 'மக்கள்',
    'question': 'கேள்வி',
    'answer': 'பதில்',
    'important': 'முக்கியமான',
    'necessary': 'அவசியமான',
    'possible': 'சாத்தியமான',
    'subject': 'பொருள் / தலைப்பு',
    'respect': 'மரியாதை',
    'request': 'கோரிக்கை',
    'inform': 'தெரிவி',
    'information': 'தகவல்',
    'agreement': 'ஒப்பந்தம்',
    'contract': 'ஒப்பந்தம்',
    'copy': 'நகல்',
    'reply': 'பதில்',
    'send': 'அனுப்பு',
    'sent': 'அனுப்பப்பட்டது',
    'received': 'பெறப்பட்டது',
    'receive': 'பெறு',
    'good': 'நல்ல',
    'great': 'பெரிய / சிறந்த',
    'very': 'மிகவும்',
    'much': 'மிக',
    'more': 'மேலும்',
    'most': 'பெரும்பாலான',
    'can': 'முடியும்',
    'could': 'முடிந்தது',
    'will': 'உறுதியாக / இருக்கும்',
    'would': 'இருக்கும்',
    'should': 'வேண்டும்',
    'must': 'கட்டாயம் வேண்டும்',
    'now': 'இப்போது',
    'here': 'இங்கே',
    'there': 'அங்கே',
    'with': 'உடன்',
    'from': 'இருந்து',
    'have': 'வைத்துள்ளோம்',
    'they': 'அவர்கள்',
    'their': 'அவர்களின்',
    'them': 'அவர்களை',
    'ourself': 'நாமே',
    'when': 'எப்போது',
    'where': 'எங்கே',
    'what': 'என்ன',
    'who': 'யார்',
    'why': 'ஏன்',
    'how': 'எப்படி',
    'but': 'ஆனால்',
    'not': 'இல்லை',
    'also': 'மேலும்',
    'only': 'மட்டும்',
    'some': 'சில',
    'such': 'அத்தகைய',
    'first': 'முதல்',
    'second': 'இரண்டாம்',
    'third': 'மூன்றாம்',
    'new': 'புதிய',
    'old': 'பழைய',
    'long': 'நீண்ட',
    'short': 'குறுகிய',
    'large': 'பெரிய',
    'small': 'சிறிய',
    'early': 'விரைவாக',
    'late': 'தாமதமாக',
    'hope': 'நம்பிக்கை',
    'future': 'எதிர்காலம்',
    'present': 'தற்போதைய',
    'purpose': 'நோக்கம்',
    'reason': 'காரணம்',
    'value': 'மதிப்பு',
    'total': 'மொத்தம்',
    'cost': 'செலவு',
    'profit': 'இலாபம்',
    'loss': 'நட்டம்',
    'note': 'குறிப்பு',
    'number': 'எண்',
    'page': 'பக்கம்',
    'name': 'பெயர்',
    'address': 'முகவரி',
    'signature': 'கையொப்பம்',
  };
}
