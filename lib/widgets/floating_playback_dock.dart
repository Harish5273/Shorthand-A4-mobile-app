import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_theme.dart';
import 'peek_word_overlay.dart';

/// Sleek floating pill playback dock for the A4 Practice Reader screen.
class FloatingPlaybackDock extends StatefulWidget {
  const FloatingPlaybackDock({
    super.key,
    required this.isPlaying,
    required this.currentIndex,
    required this.totalWords,
    required this.wpm,
    required this.isFemaleVoice,
    required this.peekLanguageMode,
    required this.onPlayPause,
    required this.onPrevious,
    required this.onNext,
    required this.onWpmChanged,
    required this.onToggleVoiceGender,
    required this.onCyclePeekLanguage,
    required this.onSeek,
    required this.onPeekChanged,
  });

  final bool isPlaying;
  final int currentIndex;
  final int totalWords;
  final int wpm;
  final bool isFemaleVoice;
  final PeekLanguageMode peekLanguageMode;
  final VoidCallback onPlayPause;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final ValueChanged<int> onWpmChanged;
  final VoidCallback onToggleVoiceGender;
  final VoidCallback onCyclePeekLanguage;
  final ValueChanged<int> onSeek;
  final ValueChanged<bool> onPeekChanged;

  @override
  State<FloatingPlaybackDock> createState() => _FloatingPlaybackDockState();
}

class _FloatingPlaybackDockState extends State<FloatingPlaybackDock> {
  bool _isPeeking = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final total = widget.totalWords;
    final displayIndex = total == 0 ? 0 : (widget.currentIndex + 1).clamp(1, total);
    final progress = total <= 1 ? 0.0 : widget.currentIndex / (total - 1);

    final bgColor = (isDark ? const Color(0xFF191D24) : Colors.white)
        .withValues(alpha: isDark ? 0.88 : 0.92);
    final borderColor = (isDark ? Colors.white : const Color(0xFF0F172A))
        .withValues(alpha: isDark ? 0.10 : 0.09);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: borderColor, width: 1),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.14),
                  blurRadius: 28,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 1. Word progress bar & count label.
                Row(
                  children: [
                    Text(
                      '$displayIndex / $total words',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: isDark
                                ? const Color(0xFFCBD5E1)
                                : const Color(0xFF334155),
                          ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3.5,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 6,
                          ),
                          overlayShape: const RoundSliderOverlayShape(
                            overlayRadius: 12,
                          ),
                          activeTrackColor: AppTheme.amberCursor,
                          inactiveTrackColor: isDark
                              ? Colors.white.withValues(alpha: 0.14)
                              : Colors.black.withValues(alpha: 0.10),
                          thumbColor: isDark
                              ? AppTheme.amberCursor
                              : AppTheme.amberDeep,
                        ),
                        child: Slider(
                          value: progress.clamp(0.0, 1.0),
                          onChanged: total <= 1
                              ? null
                              : (v) {
                                  final target =
                                      (v * (total - 1)).round().clamp(0, total - 1);
                                  widget.onSeek(target);
                                },
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    // Quick Peek language pill (EN+த / EN / த)
                    GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        widget.onCyclePeekLanguage();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 6),
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.08)
                              : Colors.black.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          switch (widget.peekLanguageMode) {
                            PeekLanguageMode.both => 'EN+த',
                            PeekLanguageMode.english => 'EN',
                            PeekLanguageMode.tamil => 'தமிழ்',
                          },
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                                    fontSize: 9.5,
                                    color: isDark
                                        ? AppTheme.amberCursor
                                        : AppTheme.amberLightInk,
                                  ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    // Hold-to-peek English + Tamil word button.
                    Listener(
                      onPointerDown: (_) {
                        HapticFeedback.lightImpact();
                        setState(() => _isPeeking = true);
                        widget.onPeekChanged(true);
                      },
                      onPointerUp: (_) {
                        setState(() => _isPeeking = false);
                        widget.onPeekChanged(false);
                      },
                      onPointerCancel: (_) {
                        setState(() => _isPeeking = false);
                        widget.onPeekChanged(false);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 110),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: _isPeeking
                              ? AppTheme.amberCursor.withValues(alpha: 0.25)
                              : (isDark
                                  ? Colors.white.withValues(alpha: 0.08)
                                  : Colors.black.withValues(alpha: 0.06)),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: _isPeeking
                                ? AppTheme.amberCursor
                                : Colors.transparent,
                            width: 1.2,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _isPeeking
                                  ? Icons.visibility_rounded
                                  : Icons.visibility_outlined,
                              size: 16,
                              color: _isPeeking
                                  ? (isDark
                                      ? AppTheme.amberCursor
                                      : AppTheme.amberLightInk)
                                  : (isDark
                                      ? const Color(0xFFE2E8F0)
                                      : const Color(0xFF334155)),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Peek',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(
                                    color: _isPeeking
                                        ? (isDark
                                            ? AppTheme.amberCursor
                                            : AppTheme.amberLightInk)
                                        : (isDark
                                            ? const Color(0xFFE2E8F0)
                                            : const Color(0xFF334155)),
                                    letterSpacing: 0.2,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 8),

                // 2. Main transport row (clean, no boxed speed reducer field).
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    // Minimal borderless WPM indicator
                    SizedBox(
                      width: 56,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${widget.wpm}',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(
                                  fontFeatures: const [
                                    FontFeature.tabularFigures()
                                  ],
                                  color: isDark
                                      ? AppTheme.amberCursor
                                      : AppTheme.amberLightInk,
                                ),
                          ),
                          Text(
                            'WPM',
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(fontSize: 9),
                          ),
                        ],
                      ),
                    ),

                    // Prev Word
                    _StepIconButton(
                      icon: Icons.skip_previous_rounded,
                      tooltip: 'Previous word',
                      onPressed: widget.currentIndex > 0
                          ? () {
                              HapticFeedback.selectionClick();
                              widget.onPrevious();
                            }
                          : null,
                    ),

                    // Tactile Play / Pause
                    GestureDetector(
                      onTap: () {
                        HapticFeedback.mediumImpact();
                        widget.onPlayPause();
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Color(0xFFFFD54F),
                              AppTheme.amberDeep,
                            ],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color:
                                  AppTheme.amberCursor.withValues(alpha: 0.42),
                              blurRadius: widget.isPlaying ? 20 : 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Icon(
                          widget.isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 32,
                          color: const Color(0xFF1A1400),
                        ),
                      ),
                    ),

                    // Next Word
                    _StepIconButton(
                      icon: Icons.skip_next_rounded,
                      tooltip: 'Next word',
                      onPressed: widget.currentIndex < total - 1
                          ? () {
                              HapticFeedback.selectionClick();
                              widget.onNext();
                            }
                          : null,
                    ),

                    // One-tap Female / Male voice toggle pill
                    GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        widget.onToggleVoiceGender();
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 7),
                        decoration: BoxDecoration(
                          color: widget.isFemaleVoice
                              ? Colors.pinkAccent.withValues(alpha: 0.20)
                              : Colors.lightBlueAccent.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: widget.isFemaleVoice
                                ? Colors.pinkAccent.withValues(alpha: 0.7)
                                : Colors.lightBlueAccent.withValues(alpha: 0.55),
                            width: 1.1,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              widget.isFemaleVoice
                                  ? Icons.female_rounded
                                  : Icons.male_rounded,
                              size: 16,
                              color: widget.isFemaleVoice
                                  ? (isDark
                                      ? Colors.pink[200]
                                      : Colors.pink[700])
                                  : (isDark
                                      ? Colors.lightBlue[200]
                                      : Colors.lightBlue[800]),
                            ),
                            const SizedBox(width: 2),
                            Text(
                              widget.isFemaleVoice ? 'F' : 'M',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(
                                    color: widget.isFemaleVoice
                                        ? (isDark
                                            ? Colors.pink[200]
                                            : Colors.pink[700])
                                        : (isDark
                                            ? Colors.lightBlue[200]
                                            : Colors.lightBlue[800]),
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                // 3. Always-accessible speed slider (5–140 WPM).
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Row(
                    children: [
                      Text('5', style: Theme.of(context).textTheme.labelSmall),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 3,
                            activeTrackColor: AppTheme.amberCursor,
                            thumbColor: AppTheme.amberCursor,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 6,
                            ),
                          ),
                          child: Slider(
                            min: 5,
                            max: 140,
                            divisions: 135,
                            value: widget.wpm.toDouble().clamp(5, 140),
                            label: '${widget.wpm} WPM',
                            onChanged: (v) => widget.onWpmChanged(v.round()),
                          ),
                        ),
                      ),
                      Text('140', style: Theme.of(context).textTheme.labelSmall),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StepIconButton extends StatelessWidget {
  const _StepIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.05),
        fixedSize: const Size(44, 44),
      ),
      icon: Icon(icon, size: 24),
    );
  }
}
