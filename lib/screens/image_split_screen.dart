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

/// Full-screen dark editor where the user drags a vertical split bar to
/// accurately separate Left Half (Shorthand — Visible) from Right Half
/// (English Key — Hidden), with a one-tap "Auto-Clean Paper" toggle preview.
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

  double _splitRatio = 0.50;
  bool _isDragging = false;
  bool _crossedCenter = false;
  bool _autoCleanPaper = true;

  double? _imageAspectRatio;
  Uint8List? _cleanedPreviewBytes;
  bool _loadingPreview = false;
  Timer? _previewDebounce;

  @override
  void initState() {
    super.initState();
    _loadImageMetrics();
    _schedulePreviewUpdate(immediate: true);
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
        _imageAspectRatio = img.width / img.height;
      });
    } catch (_) {
      // Fallback to typical textbook landscape aspect ratio.
      if (!mounted) return;
      setState(() => _imageAspectRatio = 1.42);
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
      _previewDebounce = Timer(const Duration(milliseconds: 220), run);
    }
  }

  void _handleProceed() {
    HapticFeedback.mediumImpact();
    Navigator.of(context).pushReplacement(
      smoothPageRoute(
        ProcessingScreen(
          sourceImagePath: widget.sourceImagePath,
          splitRatio: _splitRatio,
          autoClean: _autoCleanPaper,
          storageService: widget.storageService,
          ttsService: widget.ttsService,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pctLeft = (_splitRatio * 100).round();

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
          title: const Text('Split Shorthand & Key'),
          actions: [
            TextButton.icon(
              onPressed: () {
                HapticFeedback.selectionClick();
                setState(() => _splitRatio = 0.50);
                _schedulePreviewUpdate();
              },
              icon: const Icon(Icons.center_focus_strong_rounded,
                  size: 18, color: AppTheme.amberCursor),
              label: const Text(
                'Reset',
                style: TextStyle(color: AppTheme.amberCursor),
              ),
            ),
            const SizedBox(width: 6),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              // Subtle instructional pill
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Text(
                  'Drag the glowing bar to separate shorthand outlines (left) from printed English text (right).',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: const Color(0xFF9BA4B5),
                      ),
                ),
              ),

              // Main split editor canvas
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final ratio = _imageAspectRatio ?? 1.42;
                      double imgW = constraints.maxWidth;
                      double imgH = imgW / ratio;
                      if (imgH > constraints.maxHeight) {
                        imgH = constraints.maxHeight;
                        imgW = imgH * ratio;
                      }
                      final dividerX = imgW * _splitRatio;

                      return Center(
                        child: SizedBox(
                          width: imgW,
                          height: imgH,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                // Base full photo
                                Positioned.fill(
                                  child: Image.file(
                                    File(widget.sourceImagePath),
                                    fit: BoxFit.fill,
                                  ),
                                ),

                                // Live Auto-Clean preview on Left Half only
                                if (_autoCleanPaper &&
                                    _cleanedPreviewBytes != null)
                                  Positioned(
                                    left: 0,
                                    top: 0,
                                    width: dividerX,
                                    height: imgH,
                                    child: Image.memory(
                                      _cleanedPreviewBytes!,
                                      fit: BoxFit.fill,
                                      gaplessPlayback: true,
                                    ),
                                  ),

                                // Subtle green frame highlight on Left Half
                                Positioned(
                                  left: 0,
                                  top: 0,
                                  width: dividerX,
                                  height: imgH,
                                  child: IgnorePointer(
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        border: Border(
                                          left: BorderSide(
                                            color: AppTheme.visibleGreen
                                                .withValues(alpha: 0.7),
                                            width: 2,
                                          ),
                                          top: BorderSide(
                                            color: AppTheme.visibleGreen
                                                .withValues(alpha: 0.7),
                                            width: 2,
                                          ),
                                          bottom: BorderSide(
                                            color: AppTheme.visibleGreen
                                                .withValues(alpha: 0.7),
                                            width: 2,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),

                                // Dimmed frosted overlay on Right Half (Hidden English Key)
                                Positioned(
                                  left: dividerX,
                                  right: 0,
                                  top: 0,
                                  bottom: 0,
                                  child: IgnorePointer(
                                    child: Container(
                                      color:
                                          Colors.black.withValues(alpha: 0.62),
                                    ),
                                  ),
                                ),

                                // Left badge: Shorthand (Visible)
                                Positioned(
                                  top: 10,
                                  left: 10,
                                  child: _ZoneBadge(
                                    label: 'Shorthand (Visible)',
                                    icon: Icons.visibility_rounded,
                                    color: AppTheme.visibleGreen,
                                  ),
                                ),

                                // Right badge: English Key (Hidden)
                                Positioned(
                                  top: 10,
                                  right: 10,
                                  child: _ZoneBadge(
                                    label: 'English Key (Hidden)',
                                    icon: Icons.visibility_off_rounded,
                                    color: const Color(0xFF94A3B8),
                                  ),
                                ),

                                // Preview spinner pill inside left zone
                                if (_loadingPreview && _autoCleanPaper)
                                  Positioned(
                                    bottom: 10,
                                    left: 10,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 9, vertical: 4),
                                      decoration: BoxDecoration(
                                        color:
                                            Colors.black.withValues(alpha: 0.68),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          SizedBox(
                                            width: 10,
                                            height: 10,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 1.6,
                                              color: AppTheme.amberCursor,
                                            ),
                                          ),
                                          SizedBox(width: 6),
                                          Text(
                                            'Cleaning...',
                                            style: TextStyle(
                                              color: Colors.white70,
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),

                                // Draggable vertical glowing divider bar
                                Positioned(
                                  left: dividerX - 22,
                                  top: 0,
                                  bottom: 0,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onHorizontalDragStart: (_) {
                                      HapticFeedback.selectionClick();
                                      setState(() => _isDragging = true);
                                    },
                                    onHorizontalDragUpdate: (details) {
                                      final next = ((dividerX + details.delta.dx) /
                                              imgW)
                                          .clamp(0.18, 0.82);
                                      final nearCenter =
                                          (next - 0.50).abs() < 0.012;
                                      if (nearCenter && !_crossedCenter) {
                                        HapticFeedback.lightImpact();
                                      }
                                      _crossedCenter = nearCenter;
                                      setState(() => _splitRatio = next);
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

              // Bottom control bar: Auto-Clean toggle + Process A4 Sheet button
              Container(
                margin: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF1B1F27),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.09),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(
                                  () => _autoCleanPaper = !_autoCleanPaper);
                              _schedulePreviewUpdate(immediate: true);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: _autoCleanPaper
                                    ? AppTheme.amberCursor
                                        .withValues(alpha: 0.16)
                                    : Colors.white.withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: _autoCleanPaper
                                      ? AppTheme.amberCursor
                                      : Colors.white.withValues(alpha: 0.12),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.auto_fix_high_rounded,
                                    size: 18,
                                    color: _autoCleanPaper
                                        ? AppTheme.amberCursor
                                        : Colors.white70,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Auto-Clean Paper',
                                      style: TextStyle(
                                        color: _autoCleanPaper
                                            ? AppTheme.amberCursor
                                            : Colors.white,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 13.5,
                                      ),
                                    ),
                                  ),
                                  Switch.adaptive(
                                    value: _autoCleanPaper,
                                    activeColor: AppTheme.amberCursor,
                                    onChanged: (v) {
                                      HapticFeedback.selectionClick();
                                      setState(() => _autoCleanPaper = v);
                                      _schedulePreviewUpdate(immediate: true);
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 12),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            '$pctLeft% / ${100 - pctLeft}%',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontWeight: FontWeight.w600,
                              fontSize: 12.5,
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
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            onPressed: _handleProceed,
                            icon: const Icon(Icons.auto_awesome_rounded,
                                size: 20),
                            label: const Text(
                              'Process A4 Sheet',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14.5,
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
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFF0E1116).withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.6), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: Colors.white,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.1,
            ),
          ),
        ],
      ),
    );
  }
}
