import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app/app_theme.dart';
import 'screens/home_screen.dart';
import 'services/storage_service.dart';
import 'services/tts_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Keep status bar & navigation bar harmonious with Studio Desk theme.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  final storageService = StorageService();
  final ttsService = TtsService();

  final isDarkMode = await storageService.loadIsDarkMode();
  final preferredWpm = await storageService.loadPreferredWpm();
  final preferredVoice = await storageService.loadPreferredVoice();
  final preferredGender = await storageService.loadPreferredVoiceGender();

  // Initialize TTS asynchronously so app launch is instant.
  ttsService.initialize(
    preferredVoice: preferredVoice,
    initialWpm: preferredWpm,
    initialGender: preferredGender,
  );

  runApp(
    ShorthandA4ReaderApp(
      storageService: storageService,
      ttsService: ttsService,
      initialDarkMode: isDarkMode,
    ),
  );
}

class ShorthandA4ReaderApp extends StatefulWidget {
  const ShorthandA4ReaderApp({
    super.key,
    required this.storageService,
    required this.ttsService,
    required this.initialDarkMode,
  });

  final StorageService storageService;
  final TtsService ttsService;
  final bool initialDarkMode;

  @override
  State<ShorthandA4ReaderApp> createState() => _ShorthandA4ReaderAppState();
}

class _ShorthandA4ReaderAppState extends State<ShorthandA4ReaderApp> {
  late bool _isDarkMode = widget.initialDarkMode;

  void _toggleTheme() {
    setState(() => _isDarkMode = !_isDarkMode);
    widget.storageService.saveIsDarkMode(_isDarkMode);
  }

  @override
  void dispose() {
    widget.ttsService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final overlayStyle = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness:
          _isDarkMode ? Brightness.light : Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness:
          _isDarkMode ? Brightness.light : Brightness.dark,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: MaterialApp(
        title: 'Shorthand A4 Reader',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme(),
        darkTheme: AppTheme.darkTheme(),
        themeMode: _isDarkMode ? ThemeMode.dark : ThemeMode.light,
        home: HomeScreen(
          storageService: widget.storageService,
          ttsService: widget.ttsService,
          isDarkMode: _isDarkMode,
          onToggleTheme: _toggleTheme,
        ),
      ),
    );
  }
}
