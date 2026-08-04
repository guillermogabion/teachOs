# ML Kit text recognition: pubspec.yaml only pulls in
# google_mlkit_text_recognition (base + Latin script) — none of the
# separate Chinese/Devanagari/Japanese/Korean script packages are
# dependencies. TextRecognizer.initialize() references those
# recognizer classes unconditionally regardless of which script
# packages are actually present, so R8 can't resolve them during
# shrinking. They're genuinely absent, not misconfigured — safe to
# silence rather than pull in ~4 more native script models you don't
# use for English/Filipino OCR.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**