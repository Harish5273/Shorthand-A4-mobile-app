# Shorthand A4 Reader

A **100% offline**, cross-platform Flutter app (Android & iOS) for **Pitman Shorthand** dictation and reading practice — built with a distraction-free **Studio Desk** aesthetic (`#1E2228` dark / `#E8ECF0` light) framing a crisp pure white **A4 sheet** (`210 × 297` exact aspect ratio).

## Features

- **Image Capture, Upload & Interactive Split**
  - Capture Pitman textbook pages via camera or import from gallery (`image_picker`).
  - Full-screen dark split editor with a glowing draggable vertical divider separating **Shorthand (Visible)** on the left from **English Key (Hidden)** on the right.
  - One-tap **Auto-Clean Paper** toggle with live preview.
- **On-Device A4 Sheet Processing (Left Half Only)**
  - Runs inside a background Dart isolate (`Isolate.run`) using pure-Dart `package:image`.
  - Horizontal projection-profile **deskewing** (`-5°` to `+5°`).
  - Integral-image **shadow removal & soft adaptive thresholding** preserving Pitman thick/thin stroke contrast on pure `#FFFFFF`.
  - Renders on an exact **210:297 A4 canvas** inside a zoomable, pannable `InteractiveViewer`.
- **Offline OCR & Pitman Text Cleaning (Right Half)**
  - Runs on-device OCR via `google_mlkit_text_recognition`.
  - Strips dictation bars (`/`, `//`, `///`) and numbered markers (`(1)`, `(2)`, `[3]`).
  - Keeps **hyphenated Pitman phrases** (`has-been-the`, `in-which`, `there-will-be`) grouped as **1 token → 1 shorthand outline**, replacing hyphens with spaces only for the TTS engine.
  - Deletes the temporary right-half English crop immediately after OCR.
- **Symbol Bounding Box Detection (On-Device)**
  - Removes horizontal ruled notebook lines first while preserving crossing shorthand strokes (vertical continuity check).
  - Extracts 8-connected components, merges detached vowel dots/dashes, and sorts boxes **row-by-row, left-to-right**.
- **Voice Reading, Animated Cursor & Tap-to-Resync**
  - Uses `flutter_tts` defaulting to **`en-IN`**, with an offline Voice Selector modal.
  - Smooth `120ms ease-out` translucent amber cursor (`#FFC107` @ 30% opacity, `1.5px` border) synchronized via `setProgressHandler` (plus WPM fallback timer if a test emulator lacks voice progress callbacks).
  - Automatic pan/scroll keeping the active outline comfortably visible above the dock.
  - **Tap-to-Resync**: tap any shorthand outline to jump cursor and voice immediately to that spot.
- **Studio Desk Reader Controls**
  - **Focus Mode**: tap empty page space to toggle the top app bar.
  - **Floating Bottom Playback Dock**: Play/Pause with haptics, Previous/Next word, speed preset pills (`60`, `80`, `100`, `120` WPM) + fine-tune slider (`40–160` WPM), progress scrubber, and **Hold-to-Peek** eye icon.
- **Built-in Sample Page**
  - Tap **Try Sample Page** on the Home Screen to test the procedural Pitman A4 sheet, phrase grouping, cursor animation, and TTS playback immediately.

## Project Structure

```text
lib/
├── main.dart
├── app/
│   ├── app_theme.dart              # Material 3 Studio Desk dark/light themes
│   └── routes.dart                 # Smooth fade/slide route transitions
├── models/
│   ├── practice_page.dart
│   ├── processing_result.dart
│   ├── symbol_box.dart
│   ├── tts_voice_option.dart
│   └── word_token.dart
├── services/
│   ├── image_processing_service.dart   # Isolate deskew, Bradley-Roth cleaning, A4 render
│   ├── ocr_service.dart                # Offline ML Kit Latin text recognition
│   ├── sample_page_service.dart        # Built-in mock Pitman commercial letter
│   ├── storage_service.dart            # Local JSON + PNG persistence
│   ├── symbol_detection_service.dart   # Ruled-line removal & row-sorted CC boxes
│   ├── text_cleaning_service.dart      # Marker stripping & Pitman phrase mapping
│   └── tts_service.dart                # flutter_tts en-IN + offset sync + fallback
├── screens/
│   ├── home_screen.dart
│   ├── image_split_screen.dart
│   ├── processing_screen.dart
│   └── reader_screen.dart
└── widgets/
    ├── a4_sheet_canvas.dart
    ├── floating_playback_dock.dart
    ├── peek_word_overlay.dart
    ├── recent_page_card.dart
    ├── sample_shorthand_painter.dart
    ├── skeleton_shimmer.dart
    ├── split_divider_handle.dart
    └── voice_selector_sheet.dart
test/
├── text_cleaning_service_test.dart
└── symbol_detection_service_test.dart
```

## Platform Configuration

- **Android** (`android/app/src/main/AndroidManifest.xml`, `android/app/build.gradle`):
  - `minSdk = 21`, `compileSdk = 35`, `targetSdk = 35`
  - Camera & gallery permissions (`CAMERA`, `READ_MEDIA_IMAGES`, `READ_EXTERNAL_STORAGE` `maxSdkVersion="32"`)
  - Android 11+ `<queries>` entry for `android.intent.action.TTS_SERVICE`
  - ML Kit OCR dependency metadata (`com.google.mlkit.vision.DEPENDENCIES = ocr`)
- **iOS** (`ios/Podfile`, `ios/Runner/Info.plist`, `ios/Runner/AppDelegate.swift`):
  - Minimum iOS deployment target `15.0`
  - Camera & Photo Library usage descriptions
  - `AVAudioSession` configured for `.playback` / `.spokenAudio` so dictation plays clearly even when muted

## Getting Started

> Requires Flutter SDK (`>= 3.22`, Dart `>= 3.4 < 4.0`).

```bash
flutter pub get
flutter test
flutter run
```

For iOS, run CocoaPods install on macOS before running if needed:

```bash
cd ios && pod install && cd ..
flutter run
```
"# Shorthand-A4-mobile-app" 
