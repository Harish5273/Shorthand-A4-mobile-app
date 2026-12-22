# Prevent R8 release minification failures for unused optional ML Kit OCR scripts.
# Shorthand A4 Reader uses only the bundled Latin script recognizer.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
