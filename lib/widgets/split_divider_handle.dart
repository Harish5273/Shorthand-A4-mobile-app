import 'package:flutter/material.dart';

import '../app/app_theme.dart';

/// Glowing vertical split divider with tactile pill handle used on the
/// Image Split & Clean Screen to separate Shorthand (left) from English (right).
class SplitDividerHandle extends StatelessWidget {
  const SplitDividerHandle({
    super.key,
    required this.isDragging,
  });

  final bool isDragging;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 44,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Vertical glowing beam
          AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: isDragging ? 3.5 : 2.5,
            decoration: BoxDecoration(
              color: AppTheme.amberCursor,
              boxShadow: [
                BoxShadow(
                  color: AppTheme.amberCursor.withValues(
                    alpha: isDragging ? 0.85 : 0.55,
                  ),
                  blurRadius: isDragging ? 18 : 10,
                  spreadRadius: isDragging ? 2 : 0.5,
                ),
              ],
            ),
          ),

          // Tactile center drag handle pill
          AnimatedScale(
            scale: isDragging ? 1.12 : 1.0,
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOut,
            child: Container(
              width: 30,
              height: 62,
              decoration: BoxDecoration(
                color: const Color(0xFF15181E),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: AppTheme.amberCursor,
                  width: 2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.amberCursor.withValues(alpha: 0.45),
                    blurRadius: 16,
                    spreadRadius: 1,
                  ),
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.5),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: const Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.drag_indicator_rounded,
                    color: AppTheme.amberCursor,
                    size: 18,
                  ),
                  SizedBox(height: 2),
                  Icon(
                    Icons.swap_horiz_rounded,
                    color: Colors.white70,
                    size: 13,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
