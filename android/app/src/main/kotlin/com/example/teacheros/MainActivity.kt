package com.example.teacheros

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import com.example.teacheros.omr.OmrMethodChannelHandler
import com.example.teacheros.modelasset.ModelAssetChannelHandler

class MainActivity : FlutterActivity() {

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            OmrMethodChannelHandler.CHANNEL_NAME,
        ).setMethodCallHandler(OmrMethodChannelHandler(applicationContext))

        val modelAssetHandler = ModelAssetChannelHandler(applicationContext)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            ModelAssetChannelHandler.METHOD_CHANNEL_NAME,
        ).setMethodCallHandler(modelAssetHandler)
        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            ModelAssetChannelHandler.EVENT_CHANNEL_NAME,
        ).setStreamHandler(modelAssetHandler)
    }
}
