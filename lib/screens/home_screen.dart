import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../app/app_theme.dart';
import '../app/routes.dart';
import '../models/practice_page.dart';
import '../services/sample_page_service.dart';
import '../services/storage_service.dart';
import '../services/tts_service.dart';
import '../widgets/recent_page_card.dart';
import '../widgets/voice_selector_sheet.dart';
import 'image_split_screen.dart';
import 'reader_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.storageService,
    required this.ttsService,
    required this.isDarkMode,
    required this.onToggleTheme,
  });

  final StorageService storageService;
  final TtsService ttsService;
  final bool isDarkMode;
  final VoidCallback onToggleTheme;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ImagePicker _picker = ImagePicker();
  final SamplePageService _sampleService = const SamplePageService();

  late final PracticePage _samplePage = _sampleService.buildSamplePage();
  List<PracticePage> _recentPages = const [];
  bool _loadingPages = true;

  @override
  void initState() {
    super.initState();
    _loadRecentPages();
  }

  Future<void> _loadRecentPages() async {
    final pages = await widget.storageService.loadPages();
    if (!mounted) return;
    setState(() {
      _recentPages = pages;
      _loadingPages = false;
    });
  }

  Future<void> _pickImage(ImageSource source) async {
    HapticFeedback.lightImpact();
    try {
      final XFile? file = await _picker.pickImage(
        source: source,
        maxWidth: 2400,
        maxHeight: 2400,
        imageQuality: 95,
      );
      if (file == null || !mounted) return;

      await Navigator.of(context).push(
        smoothPageRoute(
          ImageSplitScreen(
            sourceImagePath: file.path,
            storageService: widget.storageService,
            ttsService: widget.ttsService,
          ),
        ),
      );
      await _loadRecentPages();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            source == ImageSource.camera
                ? 'Could not open camera. Please check camera permission.'
                : 'Could not open gallery. Please check photo permission.',
          ),
        ),
      );
    }
  }

  Future<void> _openPage(PracticePage page) async {
    HapticFeedback.selectionClick();
    await Navigator.of(context).push(
      smoothPageRoute(
        ReaderScreen(
          page: page,
          storageService: widget.storageService,
          ttsService: widget.ttsService,
        ),
      ),
    );
    await _loadRecentPages();
  }

  Future<void> _confirmDeletePage(PracticePage page) async {
    HapticFeedback.lightImpact();
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove practice page?'),
        content: Text('Delete "${page.title}" from this device?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.dangerRed,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (shouldDelete == true) {
      await widget.storageService.deletePage(page.id);
      await _loadRecentPages();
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
    final allCards = [_samplePage, ..._recentPages];

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: CustomScrollView(
              physics: const BouncingScrollPhysics(),
              slivers: [
                // 1. Studio Desk header
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(22, 18, 16, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                      color: AppTheme.amberCursor,
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '100% OFFLINE · PITMAN STUDIO',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(letterSpacing: 1.1),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Shorthand A4 Reader',
                                style:
                                    Theme.of(context).textTheme.headlineLarge,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Dictation voice',
                          onPressed: _openVoiceSelector,
                          icon: const Icon(Icons.record_voice_over_outlined),
                        ),
                        IconButton(
                          tooltip: widget.isDarkMode
                              ? 'Switch to light desk'
                              : 'Switch to dark desk',
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            widget.onToggleTheme();
                          },
                          icon: Icon(
                            widget.isDarkMode
                                ? Icons.light_mode_outlined
                                : Icons.dark_mode_outlined,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // 2. Primary "Scan / Upload Page" action card
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
                    child: Container(
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surface,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: Theme.of(context).colorScheme.outline,
                          width: 1,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black
                                .withValues(alpha: isDark ? 0.28 : 0.06),
                            blurRadius: 24,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 46,
                                height: 46,
                                decoration: BoxDecoration(
                                  color: AppTheme.amberCursor
                                      .withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: AppTheme.amberCursor
                                        .withValues(alpha: 0.45),
                                  ),
                                ),
                                child: Icon(
                                  Icons.document_scanner_rounded,
                                  color: isDark
                                      ? AppTheme.amberCursor
                                      : AppTheme.amberLightInk,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Scan / Upload Page',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleLarge,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Split shorthand outlines from the English key & render a crisp A4 sheet.',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 20),
                          Row(
                            children: [
                              Expanded(
                                child: FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: AppTheme.amberCursor,
                                    foregroundColor: const Color(0xFF1A1400),
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 14),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                  ),
                                  onPressed: () =>
                                      _pickImage(ImageSource.camera),
                                  icon: const Icon(Icons.camera_alt_rounded,
                                      size: 20),
                                  label: const Text('Camera'),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 14),
                                    side: BorderSide(
                                      color:
                                          Theme.of(context).colorScheme.outline,
                                      width: 1.2,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                  ),
                                  onPressed: () =>
                                      _pickImage(ImageSource.gallery),
                                  icon: const Icon(Icons.photo_library_rounded,
                                      size: 20),
                                  label: const Text('Gallery'),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // 3. "Try Sample Page" quick-launch card
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                    child: Material(
                      color: isDark
                          ? const Color(0xFF252A33)
                          : const Color(0xFFFFFFFF),
                      borderRadius: BorderRadius.circular(20),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => _openPage(_samplePage),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 18, vertical: 15),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color:
                                  AppTheme.amberCursor.withValues(alpha: 0.45),
                              width: 1.2,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: AppTheme.amberCursor
                                      .withValues(alpha: 0.16),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.play_arrow_rounded,
                                  color: isDark
                                      ? AppTheme.amberCursor
                                      : AppTheme.amberLightInk,
                                  size: 22,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Try Sample Page',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium,
                                    ),
                                    Text(
                                      '${_samplePage.wordCount} tokens · Pitman phrases & word-by-word cursor',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.arrow_forward_ios_rounded,
                                size: 15,
                                color: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.color,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // 4. Recent Practice Pages horizontal carousel
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
                    child: Row(
                      children: [
                        Text(
                          'Recent Practice Pages',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const Spacer(),
                        Text(
                          '${allCards.length} sheet${allCards.length == 1 ? '' : 's'}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),

                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 238,
                    child: _loadingPages
                        ? const Center(
                            child: CircularProgressIndicator(
                              color: AppTheme.amberCursor,
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            scrollDirection: Axis.horizontal,
                            physics: const BouncingScrollPhysics(),
                            itemCount: allCards.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(width: 12),
                            itemBuilder: (context, index) {
                              final page = allCards[index];
                              return RecentPageCard(
                                page: page,
                                onTap: () => _openPage(page),
                                onDelete: page.isSample
                                    ? null
                                    : () => _confirmDeletePage(page),
                              );
                            },
                          ),
                  ),
                ),

                // 5. Minimal offline privacy note / voice indicator
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(22, 24, 22, 32),
                    child: Row(
                      children: [
                        Icon(
                          Icons.offline_pin_outlined,
                          size: 16,
                          color: Theme.of(context).textTheme.bodySmall?.color,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'OCR, paper cleaning, outline detection & voice '
                            '(${widget.ttsService.selectedVoice?.regionLabel ?? "en-IN"}) '
                            'run entirely on-device.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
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
