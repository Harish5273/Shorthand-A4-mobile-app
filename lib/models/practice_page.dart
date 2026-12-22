import 'symbol_box.dart';
import 'word_token.dart';

/// A saved Pitman Shorthand A4 practice page stored 100% locally.
class PracticePage {
  const PracticePage({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.tokens,
    required this.boxes,
    this.syncedMarks = const [],
    this.isSample = false,
    this.a4ImagePath,
    this.assetImagePath,
    this.thumbnailPath,
    this.rawOcrText = '',
    this.lastWordIndex = 0,
    this.skewAngleDegrees = 0.0,
    this.autoCleaned = true,
  });

  final String id;
  final String title;
  final DateTime createdAt;
  final List<WordToken> tokens;
  final List<SymbolBox> boxes;

  /// Exact user-tapped word-by-word highlight marks (`orderIndex` = token index).
  /// Empty until the user performs one-time Tap-to-Sync on this page.
  final List<SymbolBox> syncedMarks;
  final bool isSample;
  final String? a4ImagePath;
  final String? assetImagePath;
  final String? thumbnailPath;
  final String rawOcrText;
  final int lastWordIndex;
  final double skewAngleDegrees;
  final bool autoCleaned;

  int get wordCount => tokens.length;

  /// Safe symbol box corresponding to [index], clamping gracefully if
  /// OCR token count and detected box count differ slightly.
  SymbolBox? boxForIndex(int index) {
    if (boxes.isEmpty) return null;
    final safeIdx = index.clamp(0, boxes.length - 1);
    return boxes[safeIdx];
  }

  /// Exact user-synced highlight box for [index], or `null` if not synced yet.
  SymbolBox? syncedMarkForIndex(int index) {
    for (final m in syncedMarks) {
      if (m.orderIndex == index) return m;
    }
    return null;
  }

  WordToken? tokenForIndex(int index) {
    if (tokens.isEmpty) return null;
    final safeIdx = index.clamp(0, tokens.length - 1);
    return tokens[safeIdx];
  }

  PracticePage copyWith({
    String? id,
    String? title,
    DateTime? createdAt,
    List<WordToken>? tokens,
    List<SymbolBox>? boxes,
    List<SymbolBox>? syncedMarks,
    bool? isSample,
    String? a4ImagePath,
    String? assetImagePath,
    String? thumbnailPath,
    String? rawOcrText,
    int? lastWordIndex,
    double? skewAngleDegrees,
    bool? autoCleaned,
  }) {
    return PracticePage(
      id: id ?? this.id,
      title: title ?? this.title,
      createdAt: createdAt ?? this.createdAt,
      tokens: tokens ?? this.tokens,
      boxes: boxes ?? this.boxes,
      syncedMarks: syncedMarks ?? this.syncedMarks,
      isSample: isSample ?? this.isSample,
      a4ImagePath: a4ImagePath ?? this.a4ImagePath,
      assetImagePath: assetImagePath ?? this.assetImagePath,
      thumbnailPath: thumbnailPath ?? this.thumbnailPath,
      rawOcrText: rawOcrText ?? this.rawOcrText,
      lastWordIndex: lastWordIndex ?? this.lastWordIndex,
      skewAngleDegrees: skewAngleDegrees ?? this.skewAngleDegrees,
      autoCleaned: autoCleaned ?? this.autoCleaned,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'createdAt': createdAt.toIso8601String(),
        'tokens': tokens.map((t) => t.toJson()).toList(),
        'boxes': boxes.map((b) => b.toJson()).toList(),
        'syncedMarks': syncedMarks.map((b) => b.toJson()).toList(),
        'isSample': isSample,
        'a4ImagePath': a4ImagePath,
        'assetImagePath': assetImagePath,
        'thumbnailPath': thumbnailPath,
        'rawOcrText': rawOcrText,
        'lastWordIndex': lastWordIndex,
        'skewAngleDegrees': skewAngleDegrees,
        'autoCleaned': autoCleaned,
      };

  factory PracticePage.fromJson(Map<String, dynamic> json) {
    return PracticePage(
      id: json['id'] as String,
      title: json['title'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
      tokens: (json['tokens'] as List<dynamic>)
          .map((e) => WordToken.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      boxes: (json['boxes'] as List<dynamic>)
          .map((e) => SymbolBox.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      syncedMarks: ((json['syncedMarks'] as List<dynamic>?) ?? const [])
          .map((e) => SymbolBox.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      isSample: (json['isSample'] as bool?) ?? false,
      a4ImagePath: json['a4ImagePath'] as String?,
      assetImagePath: json['assetImagePath'] as String?,
      thumbnailPath: json['thumbnailPath'] as String?,
      rawOcrText: (json['rawOcrText'] as String?) ?? '',
      lastWordIndex: (json['lastWordIndex'] as num?)?.toInt() ?? 0,
      skewAngleDegrees: (json['skewAngleDegrees'] as num?)?.toDouble() ?? 0.0,
      autoCleaned: (json['autoCleaned'] as bool?) ?? true,
    );
  }
}
