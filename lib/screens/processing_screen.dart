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
import '../services/tts_service.dart';
import '../widgets/skeleton_shimmer.dart';
import 'reader_screen.dart';

/// Displays an A4 skeleton shimmer while running the 100% offline processing
/// pipeline:
/// 1. Split left/right halves & deskew/adaptive-clean left half to pure A4.
/// 2. Remove horizontal ruled lines & detect shorthand symbol bounding boxes.
/// 3. Run offline ML Kit OCR on the right half, clean markers & group Pitman
///    hyphenated phrases.
/// 4. Permanently discard the temporary right-half image so English stays hidden.
class ProcessingScreen extends StatefulWidget {
  const ProcessingScreen({
    super.key,
    required this.sourceImagePath,
    required this.splitRatio,
    required this.autoClean,
    required this.storageService,
    required this.ttsService,
  });

  final String sourceImagePath;
  final double splitRatio;
  final bool autoClean;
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

  int _activeStep = 0;
  String? _errorMessage;

  static const _steps = [
    'Deskewing & cleaning paper to pure white A4',
    'Removing ruled lines & detecting outlines',
    'Running offline OCR & Pitman phrase mapping',
    'Saving A4 sheet locally (key hidden)',
  ];

  @override
  void initState() {
    super.initState();
    _runPipeline();
  }

  @override
  void dispose() {
    _ocrService.dispose();
    super.dispose();
  }

  Future<void> _runPipeline() async {
    setState(() {
      _activeStep = 0;
      _errorMessage = null;
    });

    File? tempRightFile;
    try {
      // Step 1 & 2: Process left half + detect shorthand symbol boxes in isolate.
      final artifacts = await _imageService.processPage(
        sourcePath: widget.sourceImagePath,
        splitRatio: widget.splitRatio,
        autoClean: widget.autoClean,
      );

      if (!mounted) return;
      setState(() => _activeStep = 2);

      // Step 3: Write temp right crop, run offline ML Kit OCR, then delete it.
      final tempDir = await getTemporaryDirectory();
      tempRightFile = await _imageService.writeTempRightCrop(
        artifacts.rightCropPngBytes,
        tempDir,
      );

      List<WordToken> tokens = const [];
      String rawOcrText = '';
      try {
        final ocr = await _ocrService.recognizeAndClean(tempRightFile.path);
        tokens = ocr.tokens;
        rawOcrText = ocr.rawText;
      } catch (ocrError) {
        debugPrint('Offline OCR error: $ocrError');
      }

      if (!mounted) return;
      setState(() => _activeStep = 3);

      // Gracefully handle empty OCR or zero detected boxes so reader never crashes.
      List<SymbolBox> finalBoxes = artifacts.detectedBoxes;
      if (finalBoxes.isEmpty && tokens.isNotEmpty) {
        finalBoxes = _detectionService.buildFallbackGrid(tokens.length);
      }
      if (tokens.isEmpty && finalBoxes.isNotEmpty) {
        tokens = List<WordToken>.generate(
          finalBoxes.length,
          (i) => WordToken(
            index: i,
            displayText: 'Outline ${i + 1}',
            spokenText: 'outline ${i + 1}',
          ),
        );
      }
      if (tokens.isEmpty && finalBoxes.isEmpty) {
        throw StateError(
          'Could not detect outlines or English text. Try retaking the photo '
          'with brighter lighting and centering the divider.',
        );
      }

      // Step 4: Save A4 image, thumbnail & page metadata locally.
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
        boxes: finalBoxes,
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
      Navigator.of(context).pushReplacement(
        smoothPageRoute(
          ReaderScreen(
            page: page,
            storageService: widget.storageService,
            ttsService: widget.ttsService,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceFirst('Bad state: ', '');
      });
    } finally {
      // Always delete temporary English-key image crop immediately after OCR.
      if (tempRightFile != null && await tempRightFile.exists()) {
        try {
          await tempRightFile.delete();
        } catch (_) {}
      }
    }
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
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: _errorMessage != null
                  ? _buildErrorView(context)
                  : Column(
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
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .outline,
                                            ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    _steps[i],
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(
                                          color: isCurrent
                                              ? (isDark
                                                  ? Colors.white
                                                  : const Color(0xFF111827))
                                              : null,
                                          fontWeight: isCurrent
                                              ? FontWeight.w600
                                              : FontWeight.w400,
                                        ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                      ],
                    ),
            ),
          ),
        ),
      ),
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
