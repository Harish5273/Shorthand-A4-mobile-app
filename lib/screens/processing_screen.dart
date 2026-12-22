import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../app/app_theme.dart';
import '../app/routes.dart';
import '../models/practice_page.dart';
import '../models/symbol_box.dart';
import '../models/word_token.dart';
import '../services/image_processing_service.dart';
import '../services/ocr_service.dart';
import '../services/storage_service.dart';
import '../services/symbol_detection_service.dart';
import '../services/text_cleaning_service.dart';
import '../services/tts_service.dart';
import '../widgets/skeleton_shimmer.dart';
import 'reader_screen.dart';

/// Displays an A4 skeleton shimmer while running the 100% offline processing
/// pipeline, then shows a quick scan summary & optional OCR key editor so
/// users can fix any misread English text before starting practice.
class ProcessingScreen extends StatefulWidget {
  const ProcessingScreen({
    super.key,
    required this.sourceImagePath,
    required this.splitRatio,
    required this.autoClean,
    required this.storageService,
    required this.ttsService,
    this.cropTop = 0.0,
    this.cropBottom = 1.0,
    this.cropLeft = 0.0,
    this.cropRight = 1.0,
    this.quarterTurns = 0,
  });

  final String sourceImagePath;
  final double splitRatio;
  final bool autoClean;
  final double cropTop;
  final double cropBottom;
  final double cropLeft;
  final double cropRight;
  final int quarterTurns;
  final StorageService storageService;
  final TtsService ttsService;

  @override
  State<ProcessingScreen> createState() => _ProcessingScreenState();
}

class _ProcessingScreenState extends State<ProcessingScreen> {
  final ImageProcessingService _imageService = const ImageProcessingService();
  final OcrService _ocrService = OcrService();
  final SymbolDetectionService _detectionService =
      const SymbolDetectionService();
  final TextCleaningService _cleaningService = const TextCleaningService();

  int _activeStep = 0;
  String? _errorMessage;
  String? _ocrWarning;

  PracticePage? _readyPage;
  List<SymbolBox> _rawDetectedBoxes = const [];
  int _rawDetectedCount = 0;
  late final TextEditingController _ocrEditController = TextEditingController();

  static const _steps = [
    'Deskewing & cleaning paper to pure white A4',
    'Removing ruled lines & detecting outlines',
    'Running offline OCR & Pitman phrase mapping',
    'Aligning boxes & saving A4 sheet locally',
  ];

  @override
  void initState() {
    super.initState();
    _runPipeline();
  }

  @override
  void dispose() {
    _ocrService.dispose();
    _ocrEditController.dispose();
    super.dispose();
  }

  Future<void> _runPipeline() async {
    setState(() {
      _activeStep = 0;
      _errorMessage = null;
      _ocrWarning = null;
      _readyPage = null;
    });

    File? tempRightFile;
    File? tempRawRightFile;
    try {
      // Step 1 & 2: Process left half + detect shorthand symbol boxes in isolate.
      final artifacts = await _imageService.processPage(
        sourcePath: widget.sourceImagePath,
        splitRatio: widget.splitRatio,
        autoClean: widget.autoClean,
        cropTop: widget.cropTop,
        cropBottom: widget.cropBottom,
        cropLeft: widget.cropLeft,
        cropRight: widget.cropRight,
        quarterTurns: widget.quarterTurns,
      );

      if (!mounted) return;
      setState(() => _activeStep = 2);

      // Step 3: Run offline ML Kit OCR on the shadow-flattened right crop, and
      // automatically retry on the raw color JPEG if the first pass fails or
      // returns empty text (handles uneven lighting, color fonts & bright glare).
      final tempDir = await getTemporaryDirectory();
      tempRightFile = await _imageService.writeTempRightCrop(
        artifacts.rightCropPngBytes,
        tempDir,
        extension: 'png',
      );
      tempRawRightFile = await _imageService.writeTempRightCrop(
        artifacts.rawRightCropJpgBytes,
        tempDir,
        extension: 'jpg',
      );

      List<WordToken> tokens = const [];
      String rawOcrText = '';
      String? ocrWarn;
      try {
        final ocr = await _ocrService.recognizeAndClean(tempRightFile.path);
        tokens = ocr.tokens;
        rawOcrText = ocr.rawText;
      } catch (firstErr) {
        debugPrint('OCR pass 1 failed: $firstErr');
      }

      if (tokens.isEmpty) {
        try {
          final fallbackOcr =
              await _ocrService.recognizeAndClean(tempRawRightFile.path);
          tokens = fallbackOcr.tokens;
          rawOcrText = fallbackOcr.rawText;
        } catch (secondErr) {
          ocrWarn = 'Offline OCR could not read text ($secondErr). '
              'Tap Edit Key below to paste or type the English text.';
        }
      }

      if (tokens.isEmpty && ocrWarn == null) {
        ocrWarn =
            'No printed English text detected on the right half. Try adjusting the split bar or tap Edit Key to type it.';
      }

      if (!mounted) return;
      setState(() => _activeStep = 3);

      // Store raw detected boxes for live re-alignment if user edits OCR text.
      _rawDetectedBoxes = artifacts.detectedBoxes;
      _rawDetectedCount = artifacts.detectedBoxes.length;

      // Gracefully handle empty OCR or zero detected boxes.
      if (tokens.isEmpty && _rawDetectedBoxes.isNotEmpty) {
        tokens = List<WordToken>.generate(
          _rawDetectedBoxes.length,
          (i) => WordToken(
            index: i,
            displayText: 'Outline ${i + 1}',
            spokenText: 'outline ${i + 1}',
          ),
        );
      }

      if (tokens.isEmpty && _rawDetectedBoxes.isEmpty) {
        throw StateError(
          'Could not detect outlines or English text. Try rotating the photo, '
          'improving lighting, and dragging the divider between the two halves.',
        );
      }

      // Align detected boxes 1:1 with OCR tokens row-by-row.
      final alignedBoxes = _detectionService.alignBoxesToTokens(
        _rawDetectedBoxes,
        tokens.length,
      );

      // Save A4 image, thumbnail & metadata locally.
      final pageId = const Uuid().v4();
      final paths = await widget.storageService.savePageImages(
        pageId: pageId,
        a4PngBytes: artifacts.a4PngBytes,
        thumbnailPngBytes: artifacts.thumbnailPngBytes,
      );

      final now = DateTime.now();
      final page = PracticePage(
        id: pageId,
        title: _buildDefaultTitle(now),
        createdAt: now,
        tokens: tokens,
        boxes: alignedBoxes,
        isSample: false,
        a4ImagePath: paths.a4Path,
        thumbnailPath: paths.thumbnailPath,
        rawOcrText: rawOcrText,
        lastWordIndex: 0,
        skewAngleDegrees: artifacts.skewAngleDegrees,
        autoCleaned: widget.autoClean,
      );

      await widget.storageService.upsertPage(page);

      if (!mounted) return;
      _ocrEditController.text = rawOcrText;
      setState(() {
        _readyPage = page;
        _ocrWarning = ocrWarn;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceFirst('Bad state: ', '');
      });
    } finally {
      for (final f in [tempRightFile, tempRawRightFile]) {
        if (f != null && await f.exists()) {
          try {
            await f.delete();
          } catch (_) {}
        }
      }
    }
  }

  Future<void> _openEditOcrDialog() async {
    final page = _readyPage;
    if (page == null) return;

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
            Text(
              'Review / Edit OCR Key',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              'Remove any extra headers or fix misread words. Keep hyphens for Pitman phrases (e.g. has-been-the).',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _ocrEditController,
              maxLines: 8,
              decoration: InputDecoration(
                filled: true,
                fillColor:
                    Theme.of(context).colorScheme.surfaceContainerHighest,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
                hintText: 'Paste or correct English key text...',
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
                    onPressed: () =>
                        Navigator.of(context).pop(_ocrEditController.text),
                    child: const Text('Save & Re-Align'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    if (updatedRaw == null || !mounted) return;
    final newTokens = _cleaningService.cleanAndTokenize(updatedRaw);
    if (newTokens.isEmpty) return;

    final reAlignedBoxes = _detectionService.alignBoxesToTokens(
      _rawDetectedBoxes,
      newTokens.length,
    );
    final updatedPage = page.copyWith(
      rawOcrText: updatedRaw,
      tokens: newTokens,
      boxes: reAlignedBoxes,
      lastWordIndex: 0,
    );
    await widget.storageService.upsertPage(updatedPage);

    if (!mounted) return;
    setState(() {
      _readyPage = updatedPage;
      _ocrWarning = null;
    });
  }

  void _openReader({bool showGuides = false}) {
    final page = _readyPage;
    if (page == null) return;
    Navigator.of(context).pushReplacement(
      smoothPageRoute(
        ReaderScreen(
          page: page,
          storageService: widget.storageService,
          ttsService: widget.ttsService,
          initialShowGuides: showGuides,
        ),
      ),
    );
  }

  String _buildDefaultTitle(DateTime dt) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return 'Practice · ${dt.day} ${months[dt.month - 1]} $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: _errorMessage != null
                  ? _buildErrorView(context)
                  : (_readyPage != null
                      ? _buildReviewView(context, _readyPage!)
                      : _buildLoadingView(context)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReviewView(BuildContext context, PracticePage page) {
    final diff = (_rawDetectedCount - page.wordCount).abs();
    final isGreatMatch = _ocrWarning == null && diff <= 5 && _rawDetectedCount > 0;
    final a4File = page.a4ImagePath != null ? File(page.a4ImagePath!) : null;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Theme.of(context).colorScheme.outline),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                isGreatMatch
                    ? Icons.check_circle_rounded
                    : Icons.tune_rounded,
                color:
                    isGreatMatch ? AppTheme.visibleGreen : AppTheme.amberCursor,
                size: 24,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Scan Ready',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              Text(
                'Skew ${page.skewAngleDegrees.toStringAsFixed(1)}°',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (a4File != null && a4File.existsSync())
            SizedBox(
              height: 230,
              child: AspectRatio(
                aspectRatio: 210 / 297,
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(6),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.28),
                        blurRadius: 18,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Image.file(a4File, fit: BoxFit.fill),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _StatPill(
                  label: 'Key Words Ready',
                  value: '${page.wordCount}',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _StatPill(
                  label: 'Display Mode',
                  value: 'Clean A4',
                ),
              ),
            ],
          ),
          if (_ocrWarning != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: AppTheme.amberCursor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _ocrWarning!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppTheme.amberCursor,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _openEditOcrDialog,
              icon: const Icon(Icons.edit_note_rounded, size: 19),
              label: const Text('Review / Edit Key Text'),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.amberCursor,
                foregroundColor: const Color(0xFF1A1400),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onPressed: () => _openReader(showGuides: false),
              icon: const Icon(Icons.play_arrow_rounded, size: 22),
              label: const Text(
                'Start A4 Practice',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoadingView(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(
          height: 260,
          child: A4SkeletonSheet(),
        ),
        const SizedBox(height: 28),
        Text(
          'Preparing Your A4 Sheet',
          style: Theme.of(context).textTheme.headlineMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 6),
        Text(
          'Processing 100% offline on this device.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 22),
        ...List.generate(_steps.length, (i) {
          final isDone = i < _activeStep;
          final isCurrent = i == _activeStep;
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  height: 22,
                  child: isDone
                      ? const Icon(
                          Icons.check_circle_rounded,
                          size: 20,
                          color: AppTheme.visibleGreen,
                        )
                      : isCurrent
                          ? const Padding(
                              padding: EdgeInsets.all(2),
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: AppTheme.amberCursor,
                              ),
                            )
                          : Icon(
                              Icons.circle_outlined,
                              size: 18,
                              color: Theme.of(context).colorScheme.outline,
                            ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _steps[i],
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: isCurrent
                              ? (isDark ? Colors.white : const Color(0xFF111827))
                              : null,
                          fontWeight:
                              isCurrent ? FontWeight.w600 : FontWeight.w400,
                        ),
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _buildErrorView(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Theme.of(context).colorScheme.outline),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.error_outline_rounded,
            size: 46,
            color: AppTheme.dangerRed,
          ),
          const SizedBox(height: 14),
          Text(
            'Could not process page',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(
            _errorMessage!,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Back'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.amberCursor,
                    foregroundColor: const Color(0xFF1A1400),
                  ),
                  onPressed: _runPipeline,
                  child: const Text('Retry'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Text(value, style: Theme.of(context).textTheme.titleMedium),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(fontSize: 9.5),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
