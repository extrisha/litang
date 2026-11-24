package com.example.project_usst

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        PdfTrimHandler.register(flutterEngine.dartExecutor.binaryMessenger, applicationContext)
        DownloadExportHandler.register(flutterEngine.dartExecutor.binaryMessenger, applicationContext)
        ScreenControlHandler.register(flutterEngine.dartExecutor.binaryMessenger, this)
    }
}
