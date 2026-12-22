import 'dart:ui';

import 'package:flutter/material.dart';

import '../app/app_theme.dart';
import '../models/word_token.dart';

/// Language display mode for the Hold-to-Peek overlay.
enum PeekLanguageMode {
  both, // English + Tamil (தமிழ்)
  english, // English only
  tamil, // Tamil (தமிழ்) only
}

/// Floating glassmorphic dual-language (**English + தமிழ்**) reveal pill shown
/// when the user toggles the "Peek" eye button ON (stays visible until tapped again).
class PeekWordOverlay extends StatelessWidget {
  const PeekWordOverlay({
    super.key,
    required this.visible,
    required this.token,
    this.languageMode = PeekLanguageMode.both,
  });

  final bool visible;
  final WordToken? token;
  final PeekLanguageMode languageMode;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasTamil =
        token?.tamilText != null && token!.tamilText!.trim().isNotEmpty;
    final showEnglish = languageMode == PeekLanguageMode.both ||
        languageMode == PeekLanguageMode.english;
    final showTamil = (languageMode == PeekLanguageMode.both ||
            languageMode == PeekLanguageMode.tamil) &&
        hasTamil;

    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: visible && token != null ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: AnimatedScale(
          scale: visible && token != null ? 1.0 : 0.92,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 320),
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                decoration: BoxDecoration(
                  color: (isDark ? const Color(0xFF14181E) : Colors.white)
                      .withValues(alpha: 0.94),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: AppTheme.amberCursor.withValues(alpha: 0.78),
                    width: 1.4,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.28),
                      blurRadius: 22,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      token?.isPhrase == true
                          ? 'PITMAN PHRASE · EN / தமிழ்'
                          : 'CURRENT WORD · EN / தமிழ்',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: isDark
                                ? AppTheme.amberCursor
                                : AppTheme.amberLightInk,
                            letterSpacing: 1.0,
                            fontSize: 9.5,
                          ),
                    ),
                    if (showEnglish) ...[
                      const SizedBox(height: 3),
                      Text(
                        token?.displayText ?? '',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontSize: 21,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                            ),
                      ),
                    ],
                    if (showEnglish && showTamil)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Container(
                          height: 1,
                          width: 96,
                          color: (isDark ? Colors.white : Colors.black)
                              .withValues(alpha: 0.14),
                        ),
                      ),
                    if (showTamil)
                      Text(
                        token!.tamilText!,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontSize:
                                  languageMode == PeekLanguageMode.tamil ? 20 : 16.5,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? const Color(0xFFFFE082)
                                  : const Color(0xFF7A4B00),
                            ),
                      )
                    else if (languageMode == PeekLanguageMode.tamil && !hasTamil)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          'தமிழ் பொருள் இல்லை (${token?.displayText ?? ''})',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
