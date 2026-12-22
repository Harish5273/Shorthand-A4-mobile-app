import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shorthand_a4_reader/services/symbol_detection_service.dart';

void main() {
  const detector = SymbolDetectionService();

  Uint8List createWhiteCanvas(int w, int h) {
    return Uint8List.fromList(List<int>.filled(w * h, 255));
  }

  void drawRect(
    Uint8List buf,
    int imgW,
    int x0,
    int y0,
    int x1,
    int y1, {
    int color = 12,
  }) {
    for (int y = y0; y <= y1; y++) {
      for (int x = x0; x <= x1; x++) {
        buf[y * imgW + x] = color;
      }
    }
  }

  group('SymbolDetectionService', () {
    test('removes horizontal ruled lines and detects 2x3 outlines sorted row-by-row', () {
      const w = 240;
      const h = 180;
      final luma = createWhiteCanvas(w, h);

      // Draw two full-width horizontal ruled lines.
      drawRect(luma, w, 0, 56, w - 1, 56, color: 40);
      drawRect(luma, w, 0, 128, w - 1, 128, color: 40);

      // Row 1: 3 shorthand outlines crossing the first ruled line.
      drawRect(luma, w, 24, 34, 48, 62);
      drawRect(luma, w, 96, 36, 126, 60);
      drawRect(luma, w, 174, 32, 204, 61);

      // Row 2: 3 shorthand outlines crossing the second ruled line.
      drawRect(luma, w, 26, 108, 52, 134);
      drawRect(luma, w, 100, 110, 128, 136);
      drawRect(luma, w, 176, 106, 202, 134);

      final boxes = detector.detectBoxesFromGrayscale(
        luma: luma,
        width: w,
        height: h,
      );

      expect(boxes.length, equals(6));

      // First row strictly left-to-right.
      expect(boxes[0].rowIndex, equals(0));
      expect(boxes[1].rowIndex, equals(0));
      expect(boxes[2].rowIndex, equals(0));
      expect(boxes[0].left, lessThan(boxes[1].left));
      expect(boxes[1].left, lessThan(boxes[2].left));

      // Second row strictly below first row and left-to-right.
      expect(boxes[3].rowIndex, equals(1));
      expect(boxes[4].rowIndex, equals(1));
      expect(boxes[5].rowIndex, equals(1));
      expect(boxes[3].top, greaterThan(boxes[0].bottom));
      expect(boxes[3].left, lessThan(boxes[4].left));
      expect(boxes[4].left, lessThan(boxes[5].left));
    });

    test('buildFallbackGrid returns normalized boxes within [0..1]', () {
      final boxes = detector.buildFallbackGrid(12);
      expect(boxes.length, equals(12));
      for (final box in boxes) {
        expect(box.left, inInclusiveRange(0.0, 1.0));
        expect(box.top, inInclusiveRange(0.0, 1.0));
        expect(box.right, lessThanOrEqualTo(1.0));
        expect(box.bottom, lessThanOrEqualTo(1.0));
      }
    });

    test('alignBoxesToTokens merges extra fragments down to exact token count', () {
      final boxes = detector.buildFallbackGrid(8);
      final aligned = detector.alignBoxesToTokens(boxes, 5);
      expect(aligned.length, equals(5));
      for (int i = 0; i < aligned.length; i++) {
        expect(aligned[i].orderIndex, equals(i));
      }
    });

    test('alignBoxesToTokens splits widest boxes up to exact token count', () {
      final boxes = detector.buildFallbackGrid(4);
      final aligned = detector.alignBoxesToTokens(boxes, 7);
      expect(aligned.length, equals(7));
      for (int i = 0; i < aligned.length; i++) {
        expect(aligned[i].orderIndex, equals(i));
      }
    });
  });
}
