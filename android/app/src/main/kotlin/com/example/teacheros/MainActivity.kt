// android/app/src/main/kotlin/com/example/teacheros/MainActivity.kt
//
// MERGE NOTE: This is a reference/example file. If you already have a
// MainActivity.kt with customizations (other plugins, other channels),
// don't overwrite it -- just add the two marked blocks below into your
// existing file instead of replacing the whole thing.

package com.example.teacheros

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.example.teacheros.omr.OmrMethodChannelHandler

class MainActivity : FlutterActivity() {

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // ── ADD THIS BLOCK ──────────────────────────────────────────────
        // OmrMethodChannelHandler now takes a Context (passed through to
        // OmrBubbleScanner so it can load bubble_classifier.tflite from
        // assets for the CNN tie-breaker -- see BubbleCnnClassifier.kt).
        // applicationContext, not `this`, so the handler never holds a
        // reference to the Activity itself.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            OmrMethodChannelHandler.CHANNEL_NAME,
        ).setMethodCallHandler(OmrMethodChannelHandler(applicationContext))
        // ────────────────────────────────────────────────────────────────
    }
}