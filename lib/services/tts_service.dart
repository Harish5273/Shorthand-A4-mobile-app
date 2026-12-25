import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../models/tts_voice_option.dart';
import '../models/word_token.dart';
import 'text_cleaning_service.dart';

/// Offline TTS controller powered by `flutter_tts`.
///
/// - Defaults to `en-IN` (with graceful fallback to `en-GB`, `en-US`, or any
///   locally installed English voice).
/// - Maps `setProgressHandler` character offsets directly back to Pitman
///   [WordToken] indices so hyphenated phrases (`has-been-the`) keep the cursor
///   anchored on one shorthand outline while the voice speaks `"has been the"`.
/// - Includes a generation guard to eliminate stale callbacks after rapid
///   tap-to-resync, pause, step, or WPM changes.
/// - Includes a silent WPM fallback timer if a device/emulator lacks local
///   TTS progress callbacks so the word-by-word cursor always stays responsive.
class TtsService {
  TtsService({
    TextCleaningService? cleaningService,
  }) : _cleaningService = cleaningService ?? const TextCleaningService();

  final TextCleaningService _cleaningService;
  final FlutterTts _tts = FlutterTts();

  bool _initialized = false;
  bool _isPlaying = false;
  int _wpm = 80;
  int _currentIndex = 0;
  int _utteranceGeneration = 0;
  bool _receivedNativeProgress = false;

  List<WordToken> _tokens = const [];
  UtterancePlan? _activePlan;
  List<TtsVoiceOption> _availableVoices = const [];
  TtsVoiceOption? _selectedVoice;
  String _preferredGender = 'any'; // 'any' | 'female' | 'male'

  Timer? _fallbackTimer;
  Timer? _progressWatchdog;

  VoidCallback? onPlaybackStateChanged;
  ValueChanged<int>? onWordIndexChanged;
  VoidCallback? onCompleted;

  bool get isPlaying => _isPlaying;
  int get wpm => _wpm;
  int get currentIndex => _currentIndex;
  List<TtsVoiceOption> get availableVoices => _availableVoices;
  TtsVoiceOption? get selectedVoice => _selectedVoice;
  String get preferredGender => _preferredGender;
  bool get isFemaleVoiceMode =>
      _preferredGender == 'female' || (_selectedVoice?.isFemale ?? false);

  List<TtsVoiceOption> get femaleVoices =>
      _availableVoices.where((v) => v.isFemale).toList();
  List<TtsVoiceOption> get maleVoices =>
      _availableVoices.where((v) => v.isMale).toList();
  bool get hasIndianEnglishVoice =>
      _availableVoices.any((v) => v.isIndianEnglish);

  Future<void> initialize({
    TtsVoiceOption? preferredVoice,
    int initialWpm = 80,
    String initialGender = 'any',
  }) async {
    if (_initialized) return;
    _initialized = true;
    _wpm = initialWpm.clamp(5, 140);
    _preferredGender = initialGender;

    try {
      await _tts.awaitSpeakCompletion(false);

      if (!kIsWeb && Platform.isIOS) {
        await _tts.setSharedInstance(true);
        await _tts.setIosAudioCategory(
          IosTextToSpeechAudioCategory.playback,
          [
            IosTextToSpeechAudioCategoryOptions.duckOthers,
            IosTextToSpeechAudioCategoryOptions.allowBluetooth,
            IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
          ],
          IosTextToSpeechAudioMode.spokenAudio,
        );
      }

      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      await _applySpeechRate(_wpm);
      await _loadVoicesAndPickDefault(preferredVoice: preferredVoice);

      _tts.setProgressHandler(
        (String text, int startOffset, int endOffset, String word) {
          _handleNativeProgress(startOffset);
        },
      );

      _tts.setCompletionHandler(() {
        if (!_isPlaying) return;
        // In slow token-by-token mode, wait the remaining calm pause before
        // advancing to the next shorthand outline.
        if (_isPlaying) {
          _scheduleNextSlowToken(_utteranceGeneration);
          return;
        }
        // Guard against engines emitting completion right after stop().
        if (_activePlan != null && _receivedNativeProgress) {
          _stopTimers();
          _isPlaying = false;
          if (_tokens.isNotEmpty) {
            _currentIndex = _tokens.length - 1;
            onWordIndexChanged?.call(_currentIndex);
          }
          onPlaybackStateChanged?.call();
          onCompleted?.call();
        }
      });

      _tts.setErrorHandler((dynamic message) {
        debugPrint('TTS error: $message');
        if (_isPlaying && !_receivedNativeProgress) {
          _startFallbackTicker();
        }
      });
    } catch (e) {
      debugPrint('TTS init fallback (no native engine available): $e');
    }
  }

  Future<void> _loadVoicesAndPickDefault({
    TtsVoiceOption? preferredVoice,
  }) async {
    final loaded = <TtsVoiceOption>[];
    try {
      final rawVoices = await _tts.getVoices;
      if (rawVoices is List) {
        for (final entry in rawVoices) {
          if (entry is Map) {
            final name = entry['name']?.toString().trim() ?? '';
            final locale = entry['locale']?.toString().trim() ?? '';
            if (name.isEmpty || locale.isEmpty) continue;
            final lowerLoc = locale.toLowerCase().replaceAll('_', '-');
            if (!lowerLoc.startsWith('en')) continue;

            loaded.add(
              TtsVoiceOption(
                name: name,
                locale: locale,
                identifier: entry['identifier']?.toString(),
                quality: entry['quality']?.toString(),
                gender: entry['gender']?.toString(),
              ),
            );
          }
        }
      }
    } catch (e) {
      debugPrint('Unable to enumerate voices: $e');
    }

    // Sort with en-IN first, then en-GB, en-US, then others alphabetically.
    loaded.sort((a, b) {
      final scoreA = _localePriority(a.normalizedLocale);
      final scoreB = _localePriority(b.normalizedLocale);
      if (scoreA != scoreB) return scoreA.compareTo(scoreB);
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    // Deduplicate identical name+locale entries.
    final unique = <TtsVoiceOption>[];
    for (final v in loaded) {
      if (!unique.contains(v)) unique.add(v);
    }
    _availableVoices = unique;

    // Pick preferred voice if still installed, otherwise respect preferred
    // gender (female/male) and en-IN priority.
    TtsVoiceOption? chosen;
    if (preferredVoice != null && _availableVoices.contains(preferredVoice)) {
      chosen = preferredVoice;
    } else if (_preferredGender == 'female' && femaleVoices.isNotEmpty) {
      chosen = femaleVoices.first;
    } else if (_preferredGender == 'male' && maleVoices.isNotEmpty) {
      chosen = maleVoices.first;
    } else if (_availableVoices.isNotEmpty) {
      chosen = _availableVoices.first;
    }

    if (chosen != null) {
      await setVoice(chosen);
    } else {
      // Request en-IN language directly even if voice list was empty.
      try {
        await _tts.setLanguage('en-IN');
      } catch (_) {
        try {
          await _tts.setLanguage('en-US');
        } catch (_) {}
      }
      await _applyPitchForGender();
    }
  }

  int _localePriority(String normalizedLocale) {
    final loc = normalizedLocale.toLowerCase();
    if (loc.startsWith('en-in')) return 0;
    if (loc.startsWith('en-gb')) return 1;
    if (loc.startsWith('en-us')) return 2;
    if (loc.startsWith('en-au')) return 3;
    return 4;
  }

  Future<void> _applyPitchForGender() async {
    try {
      // If user explicitly picked Female and no real female-tagged voice is
      // active, gently lift pitch so playback still sounds noticeably higher.
      final useSoftFemalePitch = _preferredGender == 'female' &&
          !(_selectedVoice?.isFemale ?? false);
      final useSoftMalePitch =
          _preferredGender == 'male' && !(_selectedVoice?.isMale ?? false);
      final targetPitch = useSoftFemalePitch
          ? 1.24
          : (useSoftMalePitch ? 0.86 : 1.0);
      await _tts.setPitch(targetPitch);
    } catch (e) {
      debugPrint('Failed setting pitch: $e');
    }
  }

  /// Switches dictation voice preference (`'female'`, `'male'`, or `'any'`),
  /// auto-picking the best matching installed voice (prioritizing `en-IN`).
  Future<void> setGenderPreference(String gender) async {
    _preferredGender = gender;
    TtsVoiceOption? match;
    if (gender == 'female' && femaleVoices.isNotEmpty) {
      match = femaleVoices.first;
    } else if (gender == 'male' && maleVoices.isNotEmpty) {
      match = maleVoices.first;
    }

    if (match != null) {
      await setVoice(match, updateGenderPref: false);
    } else {
      await _applyPitchForGender();
      if (_isPlaying) {
        await _restartSpeakingFrom(_currentIndex);
      }
    }
  }

  Future<void> setVoice(
    TtsVoiceOption voice, {
    bool updateGenderPref = true,
  }) async {
    _selectedVoice = voice;
    if (updateGenderPref && voice.inferredGender != 'unknown') {
      _preferredGender = voice.inferredGender;
    }
    try {
      await _tts.setLanguage(voice.normalizedLocale);
      await _tts.setVoice(voice.toVoiceMap());
    } catch (e) {
      debugPrint('Failed setting voice ${voice.name}: $e');
    }
    await _applyPitchForGender();
    if (_isPlaying) {
      await _restartSpeakingFrom(_currentIndex);
    }
  }

  /// Speaks a short preview phrase using the currently active `en-IN` voice &
  /// pitch so users can test Male vs Female inside the Voice Selector sheet.
  Future<void> speakPreview() async {
    await _applySpeechRate(_wpm);
    await _applyPitchForGender();
    try {
      await _tts.stop();
      await _tts.speak(
        'Dear Sir, we have received your letter of the fifth.',
      );
    } catch (e) {
      debugPrint('Voice preview failed: $e');
    }
  }

  /// Speaks a single word/phrase immediately during Tap-to-Sync calibration.
  Future<void> speakSingleWord(String text) async {
    final cleaned = text.trim();
    if (cleaned.isEmpty) return;
    await _applySpeechRate(_wpm.clamp(45, 110));
    await _applyPitchForGender();
    try {
      await _tts.stop();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      await _tts.speak(cleaned);
    } catch (e) {
      debugPrint('Single word speak failed: $e');
    }
  }

  /// Loads the token list for the currently open practice sheet.
  void loadTokens(List<WordToken> tokens, {int initialIndex = 0}) {
    _tokens = tokens;
    _currentIndex = tokens.isEmpty
        ? 0
        : initialIndex.clamp(0, tokens.length - 1);
  }

  /// Converts dictation WPM (`5..140`) to a calm, clear `flutter_tts` rate.
  ///
  /// For slow dictation (`<= 75 WPM`), the engine also speaks one shorthand
  /// outline/phrase at a time with a timed pause between tokens so words never
  /// rush together.
  double wpmToSpeechRate(int wpm) {
    final normalized = 0.22 + (wpm / 140.0) * 0.44;
    return normalized.clamp(0.18, 0.72);
  }

  Future<void> _applySpeechRate(int wpm) async {
    try {
      await _tts.setSpeechRate(wpmToSpeechRate(wpm));
    } catch (e) {
      debugPrint('Failed setting speech rate: $e');
    }
  }

  Future<void> setWpm(int newWpm) async {
    final clamped = newWpm.clamp(5, 140);
    if (clamped == _wpm) return;
    _wpm = clamped;
    await _applySpeechRate(_wpm);

    if (_isPlaying) {
      await _restartSpeakingFrom(_currentIndex);
    }
  }

  /// Reduces reading speed by [step] WPM (default `-2 WPM` low-frequency step).
  Future<void> decreaseWpm({int step = 2}) => setWpm(_wpm - step);

  /// Increases reading speed by [step] WPM (default `+2 WPM`).
  Future<void> increaseWpm({int step = 2}) => setWpm(_wpm + step);

  Future<void> play() async {
    if (_tokens.isEmpty) return;
    if (_currentIndex >= _tokens.length - 1) {
      _currentIndex = 0;
      onWordIndexChanged?.call(_currentIndex);
    }
    _isPlaying = true;
    onPlaybackStateChanged?.call();
    await _restartSpeakingFrom(_currentIndex);
  }

  Future<void> pause() async {
    _utteranceGeneration++;
    _isPlaying = false;
    _stopTimers();
    try {
      await _tts.stop();
    } catch (_) {}
    onPlaybackStateChanged?.call();
  }

  Future<void> togglePlayPause() async {
    if (_isPlaying) {
      await pause();
    } else {
      await play();
    }
  }

  /// Immediately moves cursor to [index] and, if currently playing, resumes
  /// voice dictation from that exact shorthand outline (Tap-to-Resync).
  Future<void> jumpToIndex(int index, {bool resumeIfPlaying = true}) async {
    if (_tokens.isEmpty) return;
    final safe = index.clamp(0, _tokens.length - 1);
    _currentIndex = safe;
    onWordIndexChanged?.call(_currentIndex);

    if (_isPlaying && resumeIfPlaying) {
      await _restartSpeakingFrom(_currentIndex);
    }
  }

  Future<void> stepNext() => jumpToIndex(_currentIndex + 1);
  Future<void> stepPrevious() => jumpToIndex(_currentIndex - 1);

  Future<void> _restartSpeakingFrom(int startIndex) async {
    _stopTimers();
    final gen = ++_utteranceGeneration;
    _receivedNativeProgress = false;

    if (_tokens.isEmpty) {
      _isPlaying = false;
      onPlaybackStateChanged?.call();
      return;
    }

    // Slow dictation mode (<= 75 WPM): speak ONE shorthand outline/phrase at a
    // time with a calm pause afterwards so words never rush together.
    if (_wpm > 0) { // always word-by-word
      await _speakSingleTokenSlow(startIndex, gen);
      return;
    }

    final plan = _cleaningService.buildUtterancePlan(
      _tokens,
      startIndex: startIndex,
    );
    _activePlan = plan;

    if (plan.isEmpty) {
      _isPlaying = false;
      onPlaybackStateChanged?.call();
      return;
    }

    try {
      await _tts.stop();
      // Bail if user paused or jumped again while stop() awaited.
      if (gen != _utteranceGeneration || !_isPlaying) return;
      await _applySpeechRate(_wpm);
      await _tts.speak(plan.spokenText);
    } catch (e) {
      debugPrint('TTS speak failed, engaging WPM pacing fallback: $e');
      if (gen == _utteranceGeneration && _isPlaying) {
        _startFallbackTicker();
      }
      return;
    }

    // If native TTS does not emit progress events within 1.1s, smoothly pace
    // the cursor at the selected WPM so playback remains visually accurate.
    _progressWatchdog = Timer(const Duration(milliseconds: 1100), () {
      if (gen == _utteranceGeneration && _isPlaying && !_receivedNativeProgress) {
        _startFallbackTicker();
      }
    });
  }

  Future<void> _speakSingleTokenSlow(int index, int gen) async {
    if (gen != _utteranceGeneration || !_isPlaying) return;
    _activePlan = null;
    final safe = index.clamp(0, _tokens.length - 1);
    _currentIndex = safe;
    onWordIndexChanged?.call(_currentIndex);

    final token = _tokens[safe];
    try {
      await _tts.stop();
      await Future<void>.delayed(const Duration(milliseconds: 45));
      if (gen != _utteranceGeneration || !_isPlaying) return;
      await _applySpeechRate(_wpm);
      await _applyPitchForGender();
      await _tts.speak(token.spokenText);
    } catch (e) {
      debugPrint('Slow TTS speak failed, advancing via timer: $e');
      _scheduleNextSlowToken(gen);
      return;
    }

    // Watchdog in case a silent emulator never fires completionHandler.
    final spokenParts = token.spokenText
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .length;
    final targetMs = ((60000 / _wpm) * spokenParts.clamp(1, 5)).round();
    _progressWatchdog = Timer(
      // Fallback only: leave room so speech is never cut off.
      Duration(milliseconds: targetMs.clamp(900, 18000) * 2 + 1500),
      () {
        if (gen == _utteranceGeneration && _isPlaying) {
          _scheduleNextSlowToken(gen, immediate: true);
        }
      },
    );
  }

  void _scheduleNextSlowToken(int gen, {bool immediate = false}) {
    _progressWatchdog?.cancel();
    _fallbackTimer?.cancel();
    if (gen != _utteranceGeneration || !_isPlaying) return;

    if (_currentIndex >= _tokens.length - 1) {
      _isPlaying = false;
      onPlaybackStateChanged?.call();
      onCompleted?.call();
      return;
    }

    final token = _tokens[_currentIndex];
    final spokenParts = token.spokenText
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .length;
    // Calm breathing pause between outlines scaled accurately by WPM.
    final beatMs = ((60000 / _wpm) * spokenParts.clamp(1, 5)).round();
    final pauseMs = immediate ? 80 : (beatMs * 0.58).round().clamp(80, 9000);

    _fallbackTimer = Timer(Duration(milliseconds: pauseMs), () {
      if (gen != _utteranceGeneration || !_isPlaying) return;
      _speakSingleTokenSlow(_currentIndex + 1, gen);
    });
  }

  void _handleNativeProgress(int startOffset) {
    if (!_isPlaying) return;
    final plan = _activePlan;
    if (plan == null) return;

    _receivedNativeProgress = true;
    _fallbackTimer?.cancel();
    _progressWatchdog?.cancel();

    final resolved = plan.tokenIndexForOffset(startOffset);
    if (resolved != null && resolved != _currentIndex) {
      _currentIndex = resolved;
      onWordIndexChanged?.call(resolved);
    }
  }

  void _startFallbackTicker() {
    _fallbackTimer?.cancel();
    if (!_isPlaying || _tokens.isEmpty) return;

    // Schedule each token proportionally to how many spoken words it contains
    // (so a 3-word Pitman phrase like `has-been-the` stays highlighted 3x longer).
    void scheduleNext() {
      if (!_isPlaying || _tokens.isEmpty) return;
      final curToken = _tokens[_currentIndex.clamp(0, _tokens.length - 1)];
      final spokenParts = curToken.spokenText
          .split(RegExp(r'\s+'))
          .where((s) => s.isNotEmpty)
          .length;
      final perWordMs = (60000 / _wpm).round();
      final delayMs = (perWordMs * spokenParts.clamp(1, 5)).clamp(220, 12000);

      _fallbackTimer = Timer(Duration(milliseconds: delayMs), () {
        if (!_isPlaying) return;
        if (_currentIndex < _tokens.length - 1) {
          _currentIndex++;
          onWordIndexChanged?.call(_currentIndex);
          scheduleNext();
        } else {
          _isPlaying = false;
          onPlaybackStateChanged?.call();
          onCompleted?.call();
        }
      });
    }

    scheduleNext();
  }

  void _stopTimers() {
    _fallbackTimer?.cancel();
    _fallbackTimer = null;
    _progressWatchdog?.cancel();
    _progressWatchdog = null;
  }

  Future<void> dispose() async {
    _utteranceGeneration++;
    _isPlaying = false;
    _stopTimers();
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
