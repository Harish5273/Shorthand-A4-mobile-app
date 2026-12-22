import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_theme.dart';
import '../models/practice_page.dart';
import '../services/storage_service.dart';
import '../services/symbol_detection_service.dart';
import '../services/text_cleaning_service.dart';
import '../services/tts_service.dart';
import '../widgets/a4_sheet_canvas.dart';
import '../widgets/floating_playback_dock.dart';
import '../widgets/peek_word_overlay.dart';
import '../widgets/voice_selector_sheet.dart';

/// Main distraction-free A4 Practice Reader Screen:
/// - Pure white A4 sheet (exact `210:297` ratio) floating over the Studio Desk.
/// - Pinch-to-zoom & pan inside [InteractiveViewer].
/// - Smooth 120ms animated amber highlight cursor synced with offline TTS.
/// - Automatic pan/scroll keeping the active shorthand outline comfortably in view.
/// - Tap-to-Resync jumps cursor & dictation immediately to any outline.
/// - Focus Mode toggles top app bar on tapping open sheet margins/background.
/// - Floating glassmorphic Bottom Playback Dock with Hold-to-Peek English word.
class ReaderScreen extends StatefulWidget {
  const ReaderScreen({
    super.key,
    required this.page,
    required this.storageService,
    required this.ttsService,
    this.initialShowGuides = false,
  });

  final PracticePage page;
  final StorageService storageService;
  final TtsService ttsService;
  final bool initialShowGuides;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen>
    with SingleTickerProviderStateMixin {
  final TransformationController _transformController =
      TransformationController();
  late final AnimationController _panAnimController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  Animation<Matrix4>? _panAnimation;

  late PracticePage _page = widget.page;
  late int _currentIndex;
  bool _isPlaying = false;
  bool _showAppBar = true;
  bool _isPeeking = false;
  late bool _showBoxGuides = widget.initialShowGuides;
  PeekLanguageMode _peekLanguageMode = PeekLanguageMode.both;

  // Cached viewport & A4 sheet layout sizes for smooth auto-panning.
  Size _viewportSize = Size.zero;
  double _sheetWidth = 360;
  double _sheetHeight = 360 / A4SheetCanvas.aspectRatio;
  EdgeInsets _sheetPadding = const EdgeInsets.fromLTRB(16, 76, 16, 196);

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.page.wordCount == 0
        ? 0
        : widget.page.lastWordIndex.clamp(0, widget.page.wordCount - 1);

    _panAnimController.addListener(() {
      final anim = _panAnimation;
      if (anim != null) {
        _transformController.value = anim.value;
      }
    });

    final tts = widget.ttsService;
    tts.loadTokens(_page.tokens, initialIndex: _currentIndex);
    tts.onWordIndexChanged = _handleWordIndexChanged;
    tts.onPlaybackStateChanged = _handlePlaybackStateChanged;
    tts.onCompleted = _handlePlaybackCompleted;
  }

  @override
  void dispose() {
    widget.ttsService.onWordIndexChanged = null;
    widget.ttsService.onPlaybackStateChanged = null;
    widget.ttsService.onCompleted = null;
    widget.ttsService.pause();
    if (!_page.isSample) {
      widget.storageService.updateLastWordIndex(_page.id, _currentIndex);
    }
    _panAnimController.dispose();
    _transformController.dispose();
    super.dispose();
  }

  void _handleWordIndexChanged(int index) {
    if (!mounted) return;
    setState(() => _currentIndex = index);
    _ensureActiveSymbolVisible(index);
  }

  void _handlePlaybackStateChanged() {
    if (!mounted) return;
    setState(() => _isPlaying = widget.ttsService.isPlaying);
  }

  void _handlePlaybackCompleted() {
    if (!mounted) return;
    HapticFeedback.lightImpact();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Finished passage. Tap Play to restart from the top.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  Future<void> _onSymbolTapped(int index) async {
    HapticFeedback.selectionClick();
    await widget.ttsService.jumpToIndex(index, resumeIfPlaying: true);
    if (!_page.isSample) {
      widget.storageService.updateLastWordIndex(_page.id, index);
    }
  }

  void _toggleFocusMode() {
    HapticFeedback.selectionClick();
    setState(() => _showAppBar = !_showAppBar);
  }

  void _resetZoom() {
    HapticFeedback.selectionClick();
    _animateTransformTo(Matrix4.identity());
  }

  void _animateTransformTo(Matrix4 target) {
    _panAnimController.stop();
    _panAnimation = Matrix4Tween(
      begin: _transformController.value.clone(),
      end: target,
    ).animate(
      CurvedAnimation(
        parent: _panAnimController,
        curve: Curves.easeOutCubic,
      ),
    );
    _panAnimController.forward(from: 0);
  }

  /// Automatically pans the `InteractiveViewer` so the active shorthand symbol
  /// stays comfortably visible above the floating bottom dock without altering
  /// the user's current zoom level.
  Future<void> _openEditKeySheet() async {
    await widget.ttsService.pause();
    if (!mounted) return;
    final controller = TextEditingController(
      text: _page.rawOcrText.isNotEmpty
          ? _page.rawOcrText
          : _page.tokens.map((t) => t.displayText).join(' '),
    );
    final updatedRaw = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Edit OCR Key', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Fix misread English words or remove headers. Keep hyphens for Pitman phrases.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              maxLines: 7,
              decoration: InputDecoration(
                filled: true,
                fillColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.amberCursor,
                      foregroundColor: const Color(0xFF1A1400),
                    ),
                    onPressed: () => Navigator.of(context).pop(controller.text),
                    child: const Text('Save & Align'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (updatedRaw == null || !mounted) return;
    final newTokens = const TextCleaningService().cleanAndTokenize(updatedRaw);
    if (newTokens.isEmpty) return;

    final newBoxes = const SymbolDetectionService()
        .alignBoxesToTokens(_page.boxes, newTokens.length);
    final updated = _page.copyWith(
      rawOcrText: updatedRaw,
      tokens: newTokens,
      boxes: newBoxes,
      lastWordIndex: 0,
    );
    if (!updated.isSample) {
      await widget.storageService.upsertPage(updated);
    }
    widget.ttsService.loadTokens(updated.tokens, initialIndex: 0);
    setState(() {
      _page = updated;
      _currentIndex = 0;
    });
  }

  void _ensureActiveSymbolVisible(int index) {
    if (_viewportSize == Size.zero) return;
    final box = _page.boxForIndex(index);
    if (box == null) return;

    final matrix = _transformController.value.clone();
    final scale = matrix.getMaxScaleOnAxis();
    final tx = matrix.storage[12];
    final ty = matrix.storage[13];

    // Symbol rect in child (untransformed InteractiveViewer) coordinates.
    final childLeft = _sheetPadding.left + box.left * _sheetWidth;
    final childTop = _sheetPadding.top + box.top * _sheetHeight;
    final childW = box.width * _sheetWidth;
    final childH = box.height * _sheetHeight;

    // Transformed screen coordinates inside the viewport.
    final screenLeft = childLeft * scale + tx;
    final screenRight = (childLeft + childW) * scale + tx;
    final screenTop = childTop * scale + ty;
    final screenBottom = (childTop + childH) * scale + ty;

    // Comfortable viewing band avoiding top bar & bottom playback dock.
    final safeTop = _showAppBar ? 92.0 : 40.0;
    final safeBottom = _viewportSize.height - 210.0;
    const safeLeft = 24.0;
    final safeRight = _viewportSize.width - 24.0;

    double deltaX = 0;
    double deltaY = 0;

    if (screenTop < safeTop) {
      deltaY = safeTop - screenTop + 26;
    } else if (screenBottom > safeBottom) {
      deltaY = safeBottom - screenBottom - 26;
    }

    if (screenLeft < safeLeft) {
      deltaX = safeLeft - screenLeft + 18;
    } else if (screenRight > safeRight) {
      deltaX = safeRight - screenRight - 18;
    }

    if (deltaX.abs() < 4 && deltaY.abs() < 4) return;

    final target = matrix.clone();
    target.storage[12] += deltaX;
    target.storage[13] += deltaY;
    _animateTransformTo(target);
  }

  void _openVoiceSelector() {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => VoiceSelectorSheet(
        voices: widget.ttsService.availableVoices,
        selectedVoice: widget.ttsService.selectedVoice,
        preferredGender: widget.ttsService.preferredGender,
        onPreview: () => widget.ttsService.speakPreview(),
        onSelected: (voice) async {
          await widget.ttsService.setVoice(voice);
          await widget.storageService.savePreferredVoice(voice);
          await widget.storageService
              .savePreferredVoiceGender(widget.ttsService.preferredGender);
          if (mounted) setState(() {});
        },
        onGenderChanged: (gender) async {
          await widget.ttsService.setGenderPreference(gender);
          await widget.storageService.savePreferredVoiceGender(gender);
          if (widget.ttsService.selectedVoice != null) {
            await widget.storageService
                .savePreferredVoice(widget.ttsService.selectedVoice!);
          }
          if (mounted) setState(() {});
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeToken = _page.tokenForIndex(_currentIndex);

    return Scaffold(
      backgroundColor: isDark ? AppTheme.darkDesk : AppTheme.lightDesk,
      body: Stack(
        children: [
          // 1. Edge-to-edge zoomable & pannable pure white A4 sheet on Studio Desk.
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, constraints) {
                _viewportSize = Size(constraints.maxWidth, constraints.maxHeight);
                final horizontalMargin =
                    constraints.maxWidth > 700 ? 48.0 : 14.0;
                final maxSheetW =
                    (constraints.maxWidth - horizontalMargin * 2).clamp(240.0, 860.0);
                _sheetWidth = maxSheetW;
                _sheetHeight = _sheetWidth / A4SheetCanvas.aspectRatio;
                _sheetPadding = EdgeInsets.fromLTRB(
                  (constraints.maxWidth - _sheetWidth) * 0.5,
                  MediaQuery.paddingOf(context).top + 74,
                  (constraints.maxWidth - _sheetWidth) * 0.5,
                  MediaQuery.paddingOf(context).bottom + 216,
                );

                return GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: _toggleFocusMode,
                  child: InteractiveViewer(
                    transformationController: _transformController,
                    constrained: false,
                    minScale: 0.85,
                    maxScale: 4.0,
                    boundaryMargin: const EdgeInsets.all(140),
                    panAxis: PanAxis.free,
                    child: Padding(
                      padding: _sheetPadding,
                      child: A4SheetCanvas(
                        page: _page,
                        currentIndex: _currentIndex,
                        width: _sheetWidth,
                        showBoxGuides: _showBoxGuides,
                        showCursorBox: false,
                        onSymbolTapped: _onSymbolTapped,
                        onBackgroundTapped: _toggleFocusMode,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

          // 2. Focus-mode collapsible top app bar.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: AnimatedSlide(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              offset: _showAppBar ? Offset.zero : const Offset(0, -1.2),
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 180),
                opacity: _showAppBar ? 1.0 : 0.0,
                child: IgnorePointer(
                  ignoring: !_showAppBar,
                  child: Container(
                    padding: EdgeInsets.fromLTRB(
                      8,
                      MediaQuery.paddingOf(context).top + 6,
                      8,
                      10,
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          (isDark ? AppTheme.darkDesk : AppTheme.lightDesk)
                              .withValues(alpha: 0.96),
                          (isDark ? AppTheme.darkDesk : AppTheme.lightDesk)
                              .withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                    child: Row(
                      children: [
                        IconButton.filledTonal(
                          tooltip: 'Back',
                          style: IconButton.styleFrom(
                            backgroundColor: isDark
                                ? const Color(0xFF282E38)
                                : Colors.white.withValues(alpha: 0.9),
                          ),
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.arrow_back_rounded, size: 20),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                widget.page.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              Text(
                                'Clean A4 symbols · English key hidden',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                        if (!_page.isSample)
                          IconButton(
                            tooltip: 'Edit OCR key',
                            onPressed: _openEditKeySheet,
                            icon: const Icon(Icons.edit_note_rounded, size: 22),
                          ),
                        IconButton(
                          tooltip: _showBoxGuides
                              ? 'Hide outline guides'
                              : 'Show outline guides',
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            setState(() => _showBoxGuides = !_showBoxGuides);
                          },
                          icon: Icon(
                            _showBoxGuides
                                ? Icons.grid_view_rounded
                                : Icons.grid_view_outlined,
                            size: 20,
                            color: _showBoxGuides ? AppTheme.amberCursor : null,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Reset zoom',
                          onPressed: _resetZoom,
                          icon: const Icon(Icons.fit_screen_rounded, size: 20),
                        ),
                        IconButton(
                          tooltip: 'Voice selector',
                          onPressed: _openVoiceSelector,
                          icon: const Icon(
                            Icons.record_voice_over_outlined,
                            size: 20,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),

          // 3. Subtle focus-mode indicator chip when top bar is hidden.
          if (!_showAppBar)
            Positioned(
              top: MediaQuery.paddingOf(context).top + 10,
              right: 14,
              child: GestureDetector(
                onTap: _toggleFocusMode,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: (isDark ? Colors.black : Colors.white)
                        .withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.unfold_more_rounded,
                        size: 14,
                        color: isDark ? Colors.white70 : Colors.black87,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Show bar',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: isDark ? Colors.white70 : Colors.black87,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // 4. Floating "Peek Word" overlay revealed only while eye button is held.
          Positioned(
            left: 20,
            right: 20,
            bottom: MediaQuery.paddingOf(context).bottom + 158,
            child: Center(
              child: PeekWordOverlay(
                visible: _isPeeking,
                token: activeToken,
                languageMode: _peekLanguageMode,
              ),
            ),
          ),

          // 5. Floating Bottom Playback Dock.
          Positioned(
            left: 14,
            right: 14,
            bottom: MediaQuery.paddingOf(context).bottom + 14,
            child: Center(
              child: FloatingPlaybackDock(
                isPlaying: _isPlaying,
                currentIndex: _currentIndex,
                totalWords: _page.wordCount,
                wpm: widget.ttsService.wpm,
                isFemaleVoice: widget.ttsService.isFemaleVoiceMode,
                peekLanguageMode: _peekLanguageMode,
                onPlayPause: () => widget.ttsService.togglePlayPause(),
                onPrevious: () => widget.ttsService.stepPrevious(),
                onNext: () => widget.ttsService.stepNext(),
                onWpmChanged: (newWpm) async {
                  await widget.ttsService.setWpm(newWpm);
                  await widget.storageService.savePreferredWpm(newWpm);
                  if (mounted) setState(() {});
                },
                onToggleVoiceGender: () async {
                  final next =
                      widget.ttsService.isFemaleVoiceMode ? 'male' : 'female';
                  await widget.ttsService.setGenderPreference(next);
                  await widget.storageService.savePreferredVoiceGender(next);
                  if (widget.ttsService.selectedVoice != null) {
                    await widget.storageService
                        .savePreferredVoice(widget.ttsService.selectedVoice!);
                  }
                  if (mounted) setState(() {});
                },
                onCyclePeekLanguage: () {
                  setState(() {
                    _peekLanguageMode = switch (_peekLanguageMode) {
                      PeekLanguageMode.both => PeekLanguageMode.english,
                      PeekLanguageMode.english => PeekLanguageMode.tamil,
                      PeekLanguageMode.tamil => PeekLanguageMode.both,
                    };
                  });
                },
                onSeek: (targetIdx) => _onSymbolTapped(targetIdx),
                onPeekChanged: (peeking) {
                  setState(() => _isPeeking = peeking);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
