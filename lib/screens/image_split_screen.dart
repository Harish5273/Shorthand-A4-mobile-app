import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_theme.dart';
import '../app/routes.dart';
import '../services/image_processing_service.dart';
import '../services/storage_service.dart';
import '../services/tts_service.dart';
import '../widgets/split_divider_handle.dart';
import 'processing_screen.dart';

/// Full-screen dark editor built for real Pitman Shorthand textbook photos
/// (e.g. Sri Meenaksi Pathipagam Eng Inter / Senior pages):
/// - Drag **Top / Bottom / Left / Right** edge handles to slice off wooden
///   tables, bottles, page shadows, and printed publisher headers.
/// - Drag the glowing **vertical split bar** to separate Shorthand Symbols
///   (Left — Visible on A4) from Printed English Key (Right — Hidden).
/// - Quick **`36%` Book** preset (typical Tamil Nadu shorthand column ratio)
///   and **`50%`** preset + **Rotate 90°** + live **Auto-Clean Paper** toggle.
class ImageSplitScreen extends StatefulWidget {
  const ImageSplitScreen({
    super.key,
    required this.sourceImagePath,
    required this.storageService,
    required this.ttsService,
  });

  final String sourceImagePath;
  final StorageService storageService;
  final TtsService ttsService;

  @override
  State<ImageSplitScreen> createState() => _ImageSplitScreenState();
}

class _ImageSplitScreenState extends State<ImageSplitScreen> {
  final ImageProcessingService _imageService = const ImageProcessingService();

  // 4-edge normalized crop bounds (user slices off desk, headers & bottom clutter).
  double _cropTop = 0.04;
  double _cropBottom = 0.96;
  double _cropLeft = 0.02;
  double _cropRight = 0.98;

  // Vertical divider inside the cropped page (`_cropLeft` .. `_cropRight`).
  // Defaults to 0.37 because Tamil Nadu Pitman books give ~35–38% width to symbols.
  double _splitRatio = 0.37;

  bool _isDragging = false;
  bool _autoCleanPaper = true;
  bool _autoDetected = false;
  int _quarterTurns = 0;

  double? _baseImageAspectRatio;
  Uint8List? _cleanedPreviewBytes;
  bool _loadingPreview = false;
  Timer? _previewDebounce;

  double get _effectiveAspectRatio {
    final base = _baseImageAspectRatio ?? 0.48;
    return _quarterTurns.isOdd ? (1.0 / base) : base;
  }

  @override
  void initState() {
    super.initState();
    _loadImageMetrics();
    _runAutoDetect();
  }

  Future<void> _runAutoDetect() async {
    try {
      final result = await _imageService.autoDetectBookFrame(
        sourcePath: widget.sourceImagePath,
        quarterTurns: _quarterTurns,
      );
      if (!mounted) return;
      setState(() {
        _cropTop = result.cropTop;
        _cropBottom = result.cropBottom;
        _cropLeft = result.cropLeft;
        _cropRight = result.cropRight;
        _splitRatio = result.splitRatio;
        _autoDetected = result.confident;
      });
      _schedulePreviewUpdate(immediate: true);
    } catch (_) {
      if (!mounted) return;
      _schedulePreviewUpdate(immediate: true);
    }
  }

  @override
  void dispose() {
    _previewDebounce?.cancel();
    super.dispose();
  }

  Future<void> _loadImageMetrics() async {
    try {
      final bytes = await File(widget.sourceImagePath).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final img = frame.image;
      if (!mounted) return;
      setState(() {
        _baseImageAspectRatio = img.width / img.height;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _baseImageAspectRatio = 0.65);
    }
  }

  void _schedulePreviewUpdate({bool immediate = false}) {
    _previewDebounce?.cancel();
    if (!_autoCleanPaper) {
      setState(() {
        _cleanedPreviewBytes = null;
        _loadingPreview = false;
      });
      return;
    }

    Future<void> run() async {
      if (!mounted) return;
      setState(() => _loadingPreview = true);
      try {
        final preview = await _imageService.generateCleanedPreview(
          sourcePath: widget.sourceImagePath,
          splitRatio: _splitRatio,
          cropTop: _cropTop,
          cropBottom: _cropBottom,
          cropLeft: _cropLeft,
          cropRight: _cropRight,
          quarterTurns: _quarterTurns,
        );
        if (!mounted || !_autoCleanPaper) return;
        setState(() {
          _cleanedPreviewBytes = preview;
          _loadingPreview = false;
        });
      } catch (_) {
        if (!mounted) return;
        setState(() => _loadingPreview = false);
      }
    }

    if (immediate) {
      run();
    } else {
      _previewDebounce = Timer(const Duration(milliseconds: 240), run);
    }
  }

  void _rotate90() {
    HapticFeedback.selectionClick();
    setState(() {
      _quarterTurns = (_quarterTurns + 1) % 4;
      _cleanedPreviewBytes = null;
      _autoDetected = false;
    });
    _runAutoDetect();
  }

  void _applySplitPreset(double insideFraction) {
    HapticFeedback.selectionClick();
    setState(() {
      _splitRatio = _cropLeft + (_cropRight - _cropLeft) * insideFraction;
    });
    _schedulePreviewUpdate();
  }

  void _resetFrame() {
    HapticFeedback.selectionClick();
    setState(() {
      _cropTop = 0.04;
      _cropBottom = 0.96;
      _cropLeft = 0.02;
      _cropRight = 0.98;
      _splitRatio = 0.37;
    });
    _schedulePreviewUpdate();
  }

  void _handleProceed() {
    HapticFeedback.mediumImpact();
    Navigator.of(context).pushReplacement(
      smoothPageRoute(
        ProcessingScreen(
          sourceImagePath: widget.sourceImagePath,
          splitRatio: _splitRatio,
          autoClean: _autoCleanPaper,
          cropTop: _cropTop,
          cropBottom: _cropBottom,
          cropLeft: _cropLeft,
          cropRight: _cropRight,
          quarterTurns: _quarterTurns,
          storageService: widget.storageService,
          ttsService: widget.ttsService,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final safeSpan = (_cropRight - _cropLeft).clamp(0.1, 1.0);
    final pctLeft = (((_splitRatio - _cropLeft) / safeSpan) * 100)
        .round()
        .clamp(5, 95);

    return Theme(
      data: AppTheme.darkTheme(),
      child: Scaffold(
        backgroundColor: const Color(0xFF0F1216),
        appBar: AppBar(
          backgroundColor: const Color(0xFF0F1216),
          leading: IconButton(
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.of(context).pop(),
          ),
          title: const Text('Crop & Split Book'),
          actions: [
            IconButton(
              tooltip: 'Rotate 90°',
              onPressed: _rotate90,
              icon: const Icon(Icons.rotate_right_rounded,
                  color: AppTheme.amberCursor),
            ),
            TextButton(
              onPressed: _resetFrame,
              child: const Text(
                'Reset',
                style: TextStyle(color: AppTheme.amberCursor),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              // Short clear instruction + auto-detection indicator
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (_autoDetected) ...[
                      const Icon(Icons.check_circle_rounded,
                          size: 14, color: AppTheme.visibleGreen),
                      const SizedBox(width: 5),
                    ],
                    Flexible(
                      child: Text(
                        _autoDetected
                            ? 'Page & symbol divider auto-detected. Adjust bars only if needed.'
                            : 'Crop out table & header with Top/Bottom bars. Drag amber bar between Symbols & Key.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: _autoDetected
                                  ? const Color(0xFF86EFAC)
                                  : const Color(0xFF9BA4B5),
                              fontSize: 11.5,
                            ),
                      ),
                    ),
                  ],
                ),
              ),

              // Interactive crop + split canvas
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final ratio = _effectiveAspectRatio;
                      double imgW = constraints.maxWidth;
                      double imgH = imgW / ratio;
                      if (imgH > constraints.maxHeight) {
                        imgH = constraints.maxHeight;
                        imgW = imgH * ratio;
                      }

                      final topPx = imgH * _cropTop;
                      final bottomPx = imgH * _cropBottom;
                      final leftPx = imgW * _cropLeft;
                      final rightPx = imgW * _cropRight;
                      final splitPx = imgW * _splitRatio;
                      final cropW = (rightPx - leftPx).clamp(24.0, imgW);
                      final cropH = (bottomPx - topPx).clamp(24.0, imgH);
                      final leftHalfW = (splitPx - leftPx).clamp(12.0, cropW);

                      return Center(
                        child: SizedBox(
                          width: imgW,
                          height: imgH,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                // Base full photo
                                Positioned.fill(
                                  child: RotatedBox(
                                    quarterTurns: _quarterTurns,
                                    child: Image.file(
                                      File(widget.sourceImagePath),
                                      fit: BoxFit.fill,
                                    ),
                                  ),
                                ),

                                // Live Auto-Clean preview inside the cropped Shorthand box ONLY
                                if (_autoCleanPaper &&
                                    _cleanedPreviewBytes != null)
                                  Positioned(
                                    left: leftPx,
                                    top: topPx,
                                    width: leftHalfW,
                                    height: cropH,
                                    child: Image.memory(
                                      _cleanedPreviewBytes!,
                                      fit: BoxFit.fill,
                                      gaplessPlayback: true,
                                    ),
                                  ),

                                // Dark masks outside the 4-edge crop area (table / headers / bottle)
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  top: 0,
                                  height: topPx,
                                  child: IgnorePointer(
                                    child: Container(
                                        color: Colors.black
                                            .withValues(alpha: 0.72)),
                                  ),
                                ),
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  top: bottomPx,
                                  bottom: 0,
                                  child: IgnorePointer(
                                    child: Container(
                                        color: Colors.black
                                            .withValues(alpha: 0.72)),
                                  ),
                                ),
                                Positioned(
                                  left: 0,
                                  width: leftPx,
                                  top: topPx,
                                  height: cropH,
                                  child: IgnorePointer(
                                    child: Container(
                                        color: Colors.black
                                            .withValues(alpha: 0.72)),
                                  ),
                                ),
                                Positioned(
                                  left: rightPx,
                                  right: 0,
                                  top: topPx,
                                  height: cropH,
                                  child: IgnorePointer(
                                    child: Container(
                                        color: Colors.black
                                            .withValues(alpha: 0.72)),
                                  ),
                                ),

                                // Dimmed overlay over English Key (Right Half inside crop)
                                Positioned(
                                  left: splitPx,
                                  width: (rightPx - splitPx).clamp(0.0, cropW),
                                  top: topPx,
                                  height: cropH,
                                  child: IgnorePointer(
                                    child: Container(
                                      color:
                                          Colors.black.withValues(alpha: 0.52),
                                    ),
                                  ),
                                ),

                                // Crisp green border around Shorthand symbols box
                                Positioned(
                                  left: leftPx,
                                  top: topPx,
                                  width: leftHalfW,
                                  height: cropH,
                                  child: IgnorePointer(
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        border: Border.all(
                                          color: AppTheme.visibleGreen
                                              .withValues(alpha: 0.85),
                                          width: 1.8,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),

                                // Zone badges inside cropped box
                                Positioned(
                                  top: topPx + 6,
                                  left: leftPx + 6,
                                  child: const _ZoneBadge(
                                    label: 'Symbols (A4)',
                                    icon: Icons.visibility_rounded,
                                    color: AppTheme.visibleGreen,
                                  ),
                                ),
                                Positioned(
                                  top: topPx + 6,
                                  right: (imgW - rightPx) + 6,
                                  child: const _ZoneBadge(
                                    label: 'Key (Hidden)',
                                    icon: Icons.visibility_off_rounded,
                                    color: Color(0xFF94A3B8),
                                  ),
                                ),

                                if (_loadingPreview && _autoCleanPaper)
                                  Positioned(
                                    bottom: (imgH - bottomPx) + 6,
                                    left: leftPx + 6,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color:
                                            Colors.black.withValues(alpha: 0.72),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: const Text(
                                        'Cleaning…',
                                        style: TextStyle(
                                          color: AppTheme.amberCursor,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),

                                // Draggable TOP crop bar
                                Positioned(
                                  left: leftPx,
                                  width: cropW,
                                  top: topPx - 14,
                                  height: 28,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onVerticalDragUpdate: (d) {
                                      setState(() {
                                        _cropTop = ((topPx + d.delta.dy) / imgH)
                                            .clamp(0.0, _cropBottom - 0.18);
                                      });
                                    },
                                    onVerticalDragEnd: (_) =>
                                        _schedulePreviewUpdate(),
                                    child: const _HorizontalCropBar(),
                                  ),
                                ),

                                // Draggable BOTTOM crop bar
                                Positioned(
                                  left: leftPx,
                                  width: cropW,
                                  top: bottomPx - 14,
                                  height: 28,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onVerticalDragUpdate: (d) {
                                      setState(() {
                                        _cropBottom =
                                            ((bottomPx + d.delta.dy) / imgH)
                                                .clamp(_cropTop + 0.18, 1.0);
                                      });
                                    },
                                    onVerticalDragEnd: (_) =>
                                        _schedulePreviewUpdate(),
                                    child: const _HorizontalCropBar(),
                                  ),
                                ),

                                // Draggable LEFT crop bar
                                Positioned(
                                  left: leftPx - 12,
                                  width: 24,
                                  top: topPx,
                                  height: cropH,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onHorizontalDragUpdate: (d) {
                                      setState(() {
                                        _cropLeft =
                                            ((leftPx + d.delta.dx) / imgW)
                                                .clamp(0.0, _splitRatio - 0.08);
                                      });
                                    },
                                    onHorizontalDragEnd: (_) =>
                                        _schedulePreviewUpdate(),
                                    child: const _VerticalEdgeBar(),
                                  ),
                                ),

                                // Draggable RIGHT crop bar
                                Positioned(
                                  left: rightPx - 12,
                                  width: 24,
                                  top: topPx,
                                  height: cropH,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onHorizontalDragUpdate: (d) {
                                      setState(() {
                                        _cropRight =
                                            ((rightPx + d.delta.dx) / imgW)
                                                .clamp(_splitRatio + 0.10, 1.0);
                                      });
                                    },
                                    onHorizontalDragEnd: (_) =>
                                        _schedulePreviewUpdate(),
                                    child: const _VerticalEdgeBar(),
                                  ),
                                ),

                                // Glowing vertical Shorthand / Key divider handle
                                Positioned(
                                  left: splitPx - 22,
                                  top: topPx,
                                  height: cropH,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onHorizontalDragStart: (_) {
                                      HapticFeedback.selectionClick();
                                      setState(() => _isDragging = true);
                                    },
                                    onHorizontalDragUpdate: (d) {
                                      setState(() {
                                        _splitRatio =
                                            ((splitPx + d.delta.dx) / imgW)
                                                .clamp(_cropLeft + 0.10,
                                                    _cropRight - 0.12);
                                      });
                                    },
                                    onHorizontalDragEnd: (_) {
                                      setState(() => _isDragging = false);
                                      _schedulePreviewUpdate();
                                    },
                                    onHorizontalDragCancel: () {
                                      setState(() => _isDragging = false);
                                      _schedulePreviewUpdate();
                                    },
                                    child: SplitDividerHandle(
                                      isDragging: _isDragging,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),

              // Bottom controls: Presets + Auto-Clean + Process A4 button
              Container(
                margin: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF1B1F27),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.09),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        // Auto-detect button + quick book ratio presets
                        _PresetChip(
                          label: 'Auto',
                          active: _autoDetected,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            _runAutoDetect();
                          },
                        ),
                        const SizedBox(width: 6),
                        _PresetChip(
                          label: '36% Book',
                          active: (pctLeft - 36).abs() <= 4,
                          onTap: () => _applySplitPreset(0.36),
                        ),
                        const SizedBox(width: 6),
                        _PresetChip(
                          label: '50%',
                          active: (pctLeft - 50).abs() <= 4,
                          onTap: () => _applySplitPreset(0.50),
                        ),
                        const Spacer(),
                        // Auto-Clean toggle chip
                        GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _autoCleanPaper = !_autoCleanPaper);
                            _schedulePreviewUpdate(immediate: true);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 7),
                            decoration: BoxDecoration(
                              color: _autoCleanPaper
                                  ? AppTheme.amberCursor.withValues(alpha: 0.18)
                                  : Colors.white.withValues(alpha: 0.06),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: _autoCleanPaper
                                    ? AppTheme.amberCursor
                                    : Colors.white24,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.auto_fix_high_rounded,
                                  size: 15,
                                  color: _autoCleanPaper
                                      ? AppTheme.amberCursor
                                      : Colors.white70,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  _autoCleanPaper ? 'Clean ON' : 'Clean OFF',
                                  style: TextStyle(
                                    color: _autoCleanPaper
                                        ? AppTheme.amberCursor
                                        : Colors.white70,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 11, vertical: 12),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            '$pctLeft% / ${100 - pctLeft}%',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                              fontFeatures: [ui.FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppTheme.amberCursor,
                              foregroundColor: const Color(0xFF1A1400),
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(15),
                              ),
                            ),
                            onPressed: _handleProceed,
                            icon: const Icon(Icons.auto_awesome_rounded,
                                size: 19),
                            label: const Text(
                              'Clean Symbols → A4',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HorizontalCropBar extends StatelessWidget {
  const _HorizontalCropBar();

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Container(height: 2, color: Colors.white70),
        Container(
          width: 48,
          height: 8,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(6),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.6),
                blurRadius: 6,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _VerticalEdgeBar extends StatelessWidget {
  const _VerticalEdgeBar();

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Container(width: 2, color: Colors.white54),
        Container(
          width: 7,
          height: 36,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(6),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.6),
                blurRadius: 6,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PresetChip extends StatelessWidget {
  const _PresetChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: active
              ? Colors.white.withValues(alpha: 0.16)
              : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active ? Colors.white60 : Colors.white12,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? Colors.white : Colors.white70,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _ZoneBadge extends StatelessWidget {
  const _ZoneBadge({
    required this.label,
    required this.icon,
    required this.color,
  });

  final String label;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF0E1116).withValues(alpha: 0.80),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.6), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11.5, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
