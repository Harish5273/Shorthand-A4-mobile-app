import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_theme.dart';
import '../models/practice_page.dart';
import '../models/symbol_box.dart';
import '../services/symbol_detection_service.dart';
import '../services/storage_service.dart';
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
/// - Clean A4 sheet view with zero guessed box overlays or wrong jumps.
/// - Focus Mode toggles top app bar on tapping the sheet/background.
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

  late PracticePage _page = _matchBoxesToWords(widget.page);

  /// Scanned pages often detect more or fewer outlines than OCR words, which
  /// makes the cursor drift. Reconcile the two counts before reading.
  PracticePage _matchBoxesToWords(PracticePage page) {
    if (page.isSample || page.boxes.isEmpty || page.wordCount == 0) return page;
    if (page.boxes.length == page.wordCount) return page;
    return page.copyWith(
      boxes: const SymbolDetectionService()
          .alignBoxesToTokens(page.boxes, page.wordCount),
    );
  }
  late int _currentIndex;
  bool _isPlaying = false;
  bool _showAppBar = true;
  bool _isPeeking = false;
  late bool _showBoxGuides = widget.initialShowGuides;
  bool _showYellowHighlighter = true;
  bool _syncMode = false;
  int _lastTappedSyncIndex = -1;
  double _stampWidth = 0.030;
  List<SymbolBox> _syncedMarks = const [];
  double _rulerNormY = 0.08;
  int _activeRowIndex = 0;
  late final List<Rect> _rowBands = _buildRowBands(_page);
  PeekLanguageMode _peekLanguageMode = PeekLanguageMode.both;

  // Cached A4 sheet layout sizes.
  double _sheetWidth = 360;
  EdgeInsets _sheetPadding = const EdgeInsets.fromLTRB(16, 76, 16, 196);

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.page.wordCount == 0
        ? 0
        : widget.page.lastWordIndex.clamp(0, widget.page.wordCount - 1);
    _syncedMarks = List<SymbolBox>.from(widget.page.syncedMarks);
    _syncRowFromWord(_currentIndex);
    _loadPersistedSyncMarks();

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

  Future<void> _loadPersistedSyncMarks() async {
    final loaded = await widget.storageService.loadPageSyncMarks(_page.id);
    if (!mounted || loaded.isEmpty) return;
    setState(() {
      _syncedMarks = loaded;
      _page = _page.copyWith(syncedMarks: loaded);
    });
  }

  SymbolBox? _exactMarkForIndex(int index) {
    for (final m in _syncedMarks) {
      if (m.orderIndex == index) return m;
    }
    return null;
  }

  Future<void> _toggleSyncMode() async {
    HapticFeedback.selectionClick();
    final next = !_syncMode;
    if (next) {
      await widget.ttsService.pause();
    }
    if (!mounted) return;
    setState(() {
      _syncMode = next;
      _showAppBar = true;
      if (!next && _syncedMarks.isNotEmpty) {
        final first = _syncedMarks
            .map((m) => m.orderIndex)
            .reduce((a, b) => a < b ? a : b);
        _currentIndex = first.clamp(0, (_page.wordCount - 1).clamp(0, 99999));
        widget.ttsService.jumpToIndex(_currentIndex, resumeIfPlaying: false);
      }
    });
  }

  Future<void> _handleSyncTap(Offset norm) async {
    if (_page.wordCount == 0) return;
    HapticFeedback.lightImpact();

    const h = 0.025;
    final w = _stampWidth;
    final left = (norm.dx - w * 0.5).clamp(0.0, 1.0 - w);
    final top = (norm.dy - h * 0.5).clamp(0.0, 1.0 - h);

    final updated = List<SymbolBox>.from(_syncedMarks)
      ..removeWhere((m) => m.orderIndex == _currentIndex)
      ..add(
        SymbolBox(
          left: left,
          top: top,
          width: w,
          height: h,
          orderIndex: _currentIndex,
        ),
      );

    final nextIdx = (_currentIndex + 1).clamp(0, _page.wordCount - 1);
    setState(() {
      _syncedMarks = updated;
      _page = _page.copyWith(syncedMarks: updated);
      _lastTappedSyncIndex = _currentIndex;
      _currentIndex = nextIdx;
      _syncRowFromWord(nextIdx);
    });

    await widget.storageService.savePageSyncMarks(_page.id, updated);
    await widget.ttsService.jumpToIndex(nextIdx, resumeIfPlaying: false);
    final nextToken = _page.tokenForIndex(nextIdx);
    if (nextToken != null) {
      await widget.ttsService.speakSingleWord(nextToken.spokenText);
    }
  }

  Future<void> _undoSyncMark() async {
    if (_page.wordCount == 0) return;
    HapticFeedback.selectionClick();
    final prevIdx = (_currentIndex - 1).clamp(0, _page.wordCount - 1);
    final updated = List<SymbolBox>.from(_syncedMarks)
      ..removeWhere((m) => m.orderIndex == prevIdx);
    setState(() {
      _syncedMarks = updated;
      _page = _page.copyWith(syncedMarks: updated);
      _lastTappedSyncIndex = prevIdx > 0 ? prevIdx - 1 : -1;
      _currentIndex = prevIdx;
      _syncRowFromWord(prevIdx);
    });
    await widget.storageService.savePageSyncMarks(_page.id, updated);
    await widget.ttsService.jumpToIndex(prevIdx, resumeIfPlaying: false);
  }

  Future<void> _clearSyncMarks() async {
    HapticFeedback.mediumImpact();
    setState(() {
      _syncedMarks = const [];
      _page = _page.copyWith(syncedMarks: const []);
      _lastTappedSyncIndex = -1;
      _currentIndex = 0;
      _syncRowFromWord(0);
    });
    await widget.storageService.savePageSyncMarks(_page.id, const []);
    await widget.ttsService.jumpToIndex(0, resumeIfPlaying: false);
  }

  /// Collapses verified pixel-locked boxes (e.g. Eng Inter Page 27) into
  /// clean full-column horizontal row bands so the yellow highlighter glides
  /// line-by-line with zero wrong word splits or blank-space boxes.
  List<Rect> _buildRowBands(PracticePage page) {
    if (page.boxes.isEmpty) return const [];
    final grouped = <int, List<Rect>>{};
    for (final b in page.boxes) {
      grouped.putIfAbsent(b.rowIndex, () => <Rect>[]).add(
            Rect.fromLTWH(b.left, b.top, b.width, b.height),
          );
    }
    final keys = grouped.keys.toList()..sort();
    final bands = <Rect>[];
    for (final r in keys) {
      final rects = grouped[r]!;
      double minL = 1.0, minT = 1.0, maxB = 0.0;
      for (final rc in rects) {
        if (rc.left < minL) minL = rc.left;
        if (rc.top < minT) minT = rc.top;
        if (rc.bottom > maxB) maxB = rc.bottom;
      }
      final isLeftCol = minL < 0.50;
      final left = (minL - 0.008).clamp(0.0, 1.0);
      final right = isLeftCol ? 0.472 : 0.962;
      final top = (minT - 0.002).clamp(0.0, 1.0);
      final bottom = (maxB + 0.002).clamp(top + 0.01, 1.0);
      bands.add(Rect.fromLTRB(left, top, right, bottom));
    }
    return bands;
  }

  void _syncRowFromWord(int wordIndex) {
    if (_rowBands.isEmpty || _page.wordCount == 0) return;
    _activeRowIndex = ((wordIndex / _page.wordCount) * _rowBands.length)
        .floor()
        .clamp(0, _rowBands.length - 1);
  }

  void _handleWordIndexChanged(int index) {
    if (!mounted) return;
    setState(() {
      _currentIndex = index;
      _syncRowFromWord(index);
    });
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

  /// Opens the offline OCR key editor so the user can fix misread words.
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
                    child: const Text('Save Key'),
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

    final updated = _page.copyWith(
      rawOcrText: updatedRaw,
      tokens: newTokens,
      boxes: widget.page.boxes,
      lastWordIndex: 0,
    );
    if (!updated.isSample) {
      await widget.storageService.upsertPage(updated);
    }
    widget.ttsService.loadTokens(updated.tokens, initialIndex: 0);
    if (mounted) {
      setState(() {
        _page = _matchBoxesToWords(updated);
        _currentIndex = 0;
      });
    }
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
                final horizontalMargin =
                    constraints.maxWidth > 700 ? 48.0 : 14.0;
                final maxSheetW =
                    (constraints.maxWidth - horizontalMargin * 2).clamp(240.0, 860.0);
                _sheetWidth = maxSheetW;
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
                        showCursorBox: _showYellowHighlighter,
                        showYellowHighlighter: _showYellowHighlighter,
                        activeRowBand: _rowBands.isEmpty
                            ? null
                            : _rowBands[_activeRowIndex.clamp(
                                0,
                                _rowBands.length - 1,
                              )],
                        rulerNormY: _rulerNormY,
                        onRulerDragged: (nextY) {
                          setState(() => _rulerNormY = nextY);
                        },
                        syncMode: _syncMode,
                        syncedMarks: _syncedMarks,
                        activeExactMark: _exactMarkForIndex(
                          _syncMode && _lastTappedSyncIndex >= 0
                              ? _lastTappedSyncIndex
                              : _currentIndex,
                        ),
                        onSyncTap: _handleSyncTap,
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
                                _syncedMarks.isEmpty
                                    ? 'Tap ◎ to lock exact word-by-word sync'
                                    : '${_syncedMarks.length} / ${_page.wordCount} exact words synced',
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
                        IconButton(
                          tooltip: _syncMode
                              ? 'Finish Tap-to-Sync'
                              : 'Tap-to-Sync exact words',
                          onPressed: _toggleSyncMode,
                          icon: Icon(
                            Icons.touch_app_rounded,
                            size: 21,
                            color: _syncMode ? const Color(0xFF3B82F6) : null,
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
                              ? 'Hide all symbol boxes'
                              : 'Show all symbol boxes',
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            setState(() => _showBoxGuides = !_showBoxGuides);
                          },
                          icon: Icon(
                            _showBoxGuides
                                ? Icons.grid_view_rounded
                                : Icons.grid_view_outlined,
                            size: 20,
                            color: _showBoxGuides
                                ? const Color(0xFF60A5FA)
                                : null,
                          ),
                        ),
                        IconButton(
                          tooltip: _showYellowHighlighter
                              ? 'Hide blue cursor box'
                              : 'Show blue cursor box',
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            setState(() => _showYellowHighlighter =
                                !_showYellowHighlighter);
                          },
                          icon: Icon(
                            _showYellowHighlighter
                                ? Icons.highlight_rounded
                                : Icons.highlight_outlined,
                            size: 21,
                            color: _showYellowHighlighter
                                ? const Color(0xFF3B82F6)
                                : null,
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

          // 2b. Floating Tap-to-Sync guided calibration bar.
          if (_syncMode)
            Positioned(
              left: 12,
              right: 12,
              top: MediaQuery.paddingOf(context).top + 66,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF171B22).withValues(alpha: 0.96),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: const Color(0xFF3B82F6).withValues(alpha: 0.72),
                        width: 1.4,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.45),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 7,
                                runSpacing: 4,
                                children: [
                                  Text(
                                    'WORD ${_page.wordCount == 0 ? 0 : _currentIndex + 1}/${_page.wordCount} · TAP SYMBOL:',
                                    style: const TextStyle(
                                      color: Color(0xFF3B82F6),
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.6,
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF3B82F6)
                                          .withValues(alpha: 0.22),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: const Color(0xFF3B82F6)
                                            .withValues(alpha: 0.6),
                                      ),
                                    ),
                                    child: Text(
                                      activeToken?.displayText ?? '—',
                                      style: const TextStyle(
                                        color: Color(0xFFFFF59D),
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  if ((activeToken?.tamilText ?? '').isNotEmpty)
                                    Text(
                                      activeToken!.tamilText!,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          alignment: WrapAlignment.spaceBetween,
                          children: [
                            for (final preset in const [
                              ('S', 0.018),
                              ('M', 0.030),
                              ('L', 0.048),
                              ('Phrase', 0.068),
                            ])
                              GestureDetector(
                                onTap: () =>
                                    setState(() => _stampWidth = preset.$2),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: (_stampWidth - preset.$2).abs() <
                                            0.001
                                        ? const Color(0xFF3B82F6)
                                            .withValues(alpha: 0.24)
                                        : Colors.white.withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(9),
                                    border: Border.all(
                                      color: (_stampWidth - preset.$2).abs() <
                                              0.001
                                          ? const Color(0xFF3B82F6)
                                          : Colors.white24,
                                    ),
                                  ),
                                  child: Text(
                                    preset.$1,
                                    style: TextStyle(
                                      color: (_stampWidth - preset.$2).abs() <
                                              0.001
                                          ? const Color(0xFFFFF176)
                                          : Colors.white70,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            TextButton(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                foregroundColor: Colors.white70,
                              ),
                              onPressed: _undoSyncMark,
                              child: const Text('Undo',
                                  style: TextStyle(fontSize: 11.5)),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                foregroundColor: Colors.white70,
                              ),
                              onPressed: () {
                                if (_page.wordCount == 0) return;
                                final nextIdx = (_currentIndex + 1)
                                    .clamp(0, _page.wordCount - 1);
                                setState(() {
                                  _currentIndex = nextIdx;
                                  _syncRowFromWord(nextIdx);
                                });
                              },
                              child: const Text('Skip',
                                  style: TextStyle(fontSize: 11.5)),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                foregroundColor: const Color(0xFFFCA5A5),
                              ),
                              onPressed: _clearSyncMarks,
                              child: const Text('Clear',
                                  style: TextStyle(fontSize: 11.5)),
                            ),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                backgroundColor: AppTheme.visibleGreen,
                                foregroundColor: const Color(0xFF041D11),
                              ),
                              onPressed: _toggleSyncMode,
                              child: const Text(
                                'Done',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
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

          // 4 & 5. Bottom dock + Hold-to-Peek stacked cleanly in a single Column
          // so Peek ALWAYS floats visibly above the dock on every phone screen.
          Positioned(
            left: 14,
            right: 14,
            bottom: MediaQuery.paddingOf(context).bottom + 14,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 10, left: 6, right: 6),
                  child: PeekWordOverlay(
                    visible: _isPeeking,
                    token: activeToken,
                    languageMode: _peekLanguageMode,
                  ),
                ),
                FloatingPlaybackDock(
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
              ],
            ),
          ),
        ],
      ),
    );
  }
}
