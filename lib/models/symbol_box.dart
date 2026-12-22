import 'dart:ui';

/// Normalized bounding box (`0.0` to `1.0`) of an individual Pitman shorthand
/// outline positioned on the A4 sheet canvas (210:297 aspect ratio).
class SymbolBox {
  const SymbolBox({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    this.rowIndex = 0,
    this.orderIndex = 0,
  });

  final double left;
  final double top;
  final double width;
  final double height;
  final int rowIndex;
  final int orderIndex;

  double get right => left + width;
  double get bottom => top + height;
  double get centerX => left + width * 0.5;
  double get centerY => top + height * 0.5;

  Rect toRect(Size canvasSize) {
    return Rect.fromLTWH(
      left * canvasSize.width,
      top * canvasSize.height,
      width * canvasSize.width,
      height * canvasSize.height,
    );
  }

  /// Returns true if the normalized point [p] lands inside this box
  /// (expanded by [paddingX] / [paddingY] for comfortable finger tapping).
  bool containsNormalized(
    Offset p, {
    double paddingX = 0.008,
    double paddingY = 0.006,
  }) {
    return p.dx >= left - paddingX &&
        p.dx <= right + paddingX &&
        p.dy >= top - paddingY &&
        p.dy <= bottom + paddingY;
  }

  /// Weighted distance favoring horizontal proximity on the same row.
  double weightedDistanceSquaredTo(Offset p) {
    final dx = p.dx - centerX;
    final dy = (p.dy - centerY) * 1.9;
    return dx * dx + dy * dy;
  }

  SymbolBox copyWith({
    double? left,
    double? top,
    double? width,
    double? height,
    int? rowIndex,
    int? orderIndex,
  }) {
    return SymbolBox(
      left: left ?? this.left,
      top: top ?? this.top,
      width: width ?? this.width,
      height: height ?? this.height,
      rowIndex: rowIndex ?? this.rowIndex,
      orderIndex: orderIndex ?? this.orderIndex,
    );
  }

  Map<String, dynamic> toJson() => {
        'left': left,
        'top': top,
        'width': width,
        'height': height,
        'rowIndex': rowIndex,
        'orderIndex': orderIndex,
      };

  factory SymbolBox.fromJson(Map<String, dynamic> json) {
    return SymbolBox(
      left: (json['left'] as num).toDouble(),
      top: (json['top'] as num).toDouble(),
      width: (json['width'] as num).toDouble(),
      height: (json['height'] as num).toDouble(),
      rowIndex: (json['rowIndex'] as num?)?.toInt() ?? 0,
      orderIndex: (json['orderIndex'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  String toString() =>
      'SymbolBox(row: $rowIndex, idx: $orderIndex, l: ${left.toStringAsFixed(3)}, '
      't: ${top.toStringAsFixed(3)}, w: ${width.toStringAsFixed(3)}, h: ${height.toStringAsFixed(3)})';
}
