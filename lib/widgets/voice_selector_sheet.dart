import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_theme.dart';
import '../models/tts_voice_option.dart';

/// Modal bottom sheet allowing users to pick among locally installed offline
/// TTS voices (defaulting to `en-IN`) with quick **All / Female / Male** filters.
class VoiceSelectorSheet extends StatefulWidget {
  const VoiceSelectorSheet({
    super.key,
    required this.voices,
    required this.selectedVoice,
    required this.preferredGender,
    required this.onSelected,
    required this.onGenderChanged,
    this.onPreview,
  });

  final List<TtsVoiceOption> voices;
  final TtsVoiceOption? selectedVoice;
  final String preferredGender;
  final ValueChanged<TtsVoiceOption> onSelected;
  final ValueChanged<String> onGenderChanged;
  final VoidCallback? onPreview;

  @override
  State<VoiceSelectorSheet> createState() => _VoiceSelectorSheetState();
}

class _VoiceSelectorSheetState extends State<VoiceSelectorSheet> {
  late String _filter = widget.preferredGender;

  List<TtsVoiceOption> get _filteredVoices {
    if (_filter == 'female') {
      return widget.voices.where((v) => v.isFemale).toList();
    }
    if (_filter == 'male') {
      return widget.voices.where((v) => v.isMale).toList();
    }
    return widget.voices;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final filtered = _filteredVoices;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.outline,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                const Icon(
                  Icons.record_voice_over_rounded,
                  color: AppTheme.amberCursor,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'English (India) · Voice',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                if (widget.onPreview != null)
                  TextButton.icon(
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      widget.onPreview!();
                    },
                    icon: const Icon(Icons.volume_up_rounded,
                        size: 16, color: AppTheme.amberCursor),
                    label: const Text(
                      'Test',
                      style: TextStyle(
                        color: AppTheme.amberCursor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Choose Male or Female voice (defaults to en-IN). All voices run locally on device.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            if (!widget.voices.any((v) => v.isIndianEnglish))
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: AppTheme.amberCursor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppTheme.amberCursor.withValues(alpha: 0.55),
                  ),
                ),
                child: Text(
                  'Tip for authentic Indian accent: install "English (India)" '
                  'in Phone Settings → Text-to-Speech → Install voice data.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: isDark
                            ? AppTheme.amberCursor
                            : AppTheme.amberLightInk,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),

            // Quick Gender filter chips
            Row(
              children: [
                _GenderChip(
                  label: 'All',
                  icon: Icons.people_outline_rounded,
                  selected: _filter == 'any',
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _filter = 'any');
                    widget.onGenderChanged('any');
                  },
                ),
                const SizedBox(width: 8),
                _GenderChip(
                  label: 'Female',
                  icon: Icons.female_rounded,
                  selected: _filter == 'female',
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _filter = 'female');
                    widget.onGenderChanged('female');
                  },
                ),
                const SizedBox(width: 8),
                _GenderChip(
                  label: 'Male',
                  icon: Icons.male_rounded,
                  selected: _filter == 'male',
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _filter = 'male');
                    widget.onGenderChanged('male');
                  },
                ),
              ],
            ),
            const SizedBox(height: 14),

            if (filtered.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _filter == 'female'
                          ? 'Using Female pitch tuning (en-IN)'
                          : _filter == 'male'
                              ? 'Using Male pitch tuning (en-IN)'
                              : 'Using device default en-IN voice',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'No separate $_filter voice pack was reported by your device, so natural pitch tuning is applied automatically. You can also download extra voices in System Settings → Text-to-Speech.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              )
            else
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.42,
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final voice = filtered[index];
                    final isSelected = voice == widget.selectedVoice;
                    return InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        widget.onSelected(voice);
                        Navigator.of(context).pop();
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? AppTheme.amberCursor.withValues(alpha: 0.16)
                              : Theme.of(context)
                                  .colorScheme
                                  .surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isSelected
                                ? AppTheme.amberCursor
                                : Colors.transparent,
                            width: 1.4,
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          voice.friendlyName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleMedium,
                                        ),
                                      ),
                                      if (voice.isFemale || voice.isMale) ...[
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: (voice.isFemale
                                                    ? Colors.pinkAccent
                                                    : Colors.lightBlueAccent)
                                                .withValues(alpha: 0.18),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            voice.isFemale ? 'Female' : 'Male',
                                            style: Theme.of(context)
                                                .textTheme
                                                .labelSmall
                                                ?.copyWith(
                                                  fontSize: 9.5,
                                                  color: voice.isFemale
                                                      ? (isDark
                                                          ? Colors.pink[200]
                                                          : Colors.pink[700])
                                                      : (isDark
                                                          ? Colors
                                                              .lightBlue[200]
                                                          : Colors
                                                              .lightBlue[800]),
                                                ),
                                          ),
                                        ),
                                      ],
                                      if (voice.isIndianEnglish) ...[
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: AppTheme.amberCursor
                                                .withValues(alpha: 0.24),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            'en-IN',
                                            style: Theme.of(context)
                                                .textTheme
                                                .labelSmall
                                                ?.copyWith(
                                                  color: isDark
                                                      ? AppTheme.amberCursor
                                                      : AppTheme.amberLightInk,
                                                  fontSize: 9.5,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    voice.regionLabel,
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              isSelected
                                  ? Icons.check_circle_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              color: isSelected
                                  ? (isDark
                                      ? AppTheme.amberCursor
                                      : AppTheme.amberDeep)
                                  : Theme.of(context).colorScheme.outline,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _GenderChip extends StatelessWidget {
  const _GenderChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? AppTheme.amberCursor.withValues(alpha: 0.22)
                : Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? AppTheme.amberCursor : Colors.transparent,
              width: 1.2,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected
                    ? (isDark ? AppTheme.amberCursor : AppTheme.amberLightInk)
                    : null,
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: selected
                          ? (isDark
                              ? AppTheme.amberCursor
                              : AppTheme.amberLightInk)
                          : null,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
