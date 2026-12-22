import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/practice_page.dart';
import '../models/tts_voice_option.dart';

/// Persists practice sheets, A4 images, thumbnails, theme preference, and
/// selected TTS voice/WPM 100% locally on the device.
class StorageService {
  static const _pagesIndexKey = 'saved_practice_pages_v1';
  static const _themeDarkKey = 'studio_desk_dark_mode_v1';
  static const _preferredWpmKey = 'preferred_wpm_v1';
  static const _preferredVoiceKey = 'preferred_voice_v1';
  static const _preferredGenderKey = 'preferred_voice_gender_v1';

  Future<Directory> _pagesDirectory() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'practice_pages'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Writes the cleaned A4 PNG and thumbnail PNG for a newly processed page,
  /// returning their persistent file paths.
  Future<({String a4Path, String thumbnailPath})> savePageImages({
    required String pageId,
    required Uint8List a4PngBytes,
    required Uint8List thumbnailPngBytes,
  }) async {
    final dir = await _pagesDirectory();
    final a4Path = p.join(dir.path, '${pageId}_a4.png');
    final thumbPath = p.join(dir.path, '${pageId}_thumb.png');

    await File(a4Path).writeAsBytes(a4PngBytes, flush: true);
    await File(thumbPath).writeAsBytes(thumbnailPngBytes, flush: true);

    return (a4Path: a4Path, thumbnailPath: thumbPath);
  }

  /// Loads all saved practice pages sorted newest-first.
  Future<List<PracticePage>> loadPages() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_pagesIndexKey);
    if (raw == null || raw.isEmpty) return const [];

    try {
      final list = jsonDecode(raw) as List<dynamic>;
      final pages = list
          .map((e) => PracticePage.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      pages.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return pages;
    } catch (_) {
      return const [];
    }
  }

  /// Inserts or updates [page] in local storage.
  Future<void> upsertPage(PracticePage page) async {
    if (page.isSample) return;
    final current = List<PracticePage>.from(await loadPages());
    final idx = current.indexWhere((p) => p.id == page.id);
    if (idx >= 0) {
      current[idx] = page;
    } else {
      current.insert(0, page);
    }
    await _persistPages(current);
  }

  /// Saves the user's last-read word index for a saved page.
  Future<void> updateLastWordIndex(String pageId, int wordIndex) async {
    final current = List<PracticePage>.from(await loadPages());
    final idx = current.indexWhere((p) => p.id == pageId);
    if (idx < 0) return;
    current[idx] = current[idx].copyWith(lastWordIndex: wordIndex);
    await _persistPages(current);
  }

  /// Removes a saved page and deletes its local A4 & thumbnail image files.
  Future<void> deletePage(String pageId) async {
    final current = List<PracticePage>.from(await loadPages());
    final idx = current.indexWhere((p) => p.id == pageId);
    if (idx < 0) return;
    final removed = current.removeAt(idx);
    await _persistPages(current);

    for (final path in [removed.a4ImagePath, removed.thumbnailPath]) {
      if (path != null && path.isNotEmpty) {
        final file = File(path);
        if (await file.exists()) {
          await file.delete();
        }
      }
    }
  }

  Future<void> _persistPages(List<PracticePage> pages) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(pages.map((p) => p.toJson()).toList());
    await prefs.setString(_pagesIndexKey, encoded);
  }

  Future<bool> loadIsDarkMode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_themeDarkKey) ?? true;
  }

  Future<void> saveIsDarkMode(bool isDark) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_themeDarkKey, isDark);
  }

  Future<int> loadPreferredWpm() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getInt(_preferredWpmKey) ?? 30).clamp(5, 140);
  }

  Future<void> savePreferredWpm(int wpm) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_preferredWpmKey, wpm.clamp(5, 140));
  }

  Future<String> loadPreferredVoiceGender() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_preferredGenderKey) ?? 'any';
  }

  Future<void> savePreferredVoiceGender(String gender) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_preferredGenderKey, gender);
  }

  Future<TtsVoiceOption?> loadPreferredVoice() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_preferredVoiceKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      return TtsVoiceOption.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> savePreferredVoice(TtsVoiceOption voice) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_preferredVoiceKey, jsonEncode(voice.toJson()));
  }
}
