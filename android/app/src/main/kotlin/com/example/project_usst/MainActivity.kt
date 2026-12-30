package com.example.project_usst

import android.content.Intent
import android.os.Bundle
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        if (isStaleWidgetLaunch(intent, isRecreated = savedInstanceState != null)) {
            setIntent(Intent(Intent.ACTION_MAIN))
        }
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        if (isStaleWidgetLaunch(intent, isRecreated = false)) {
            val mainIntent = Intent(Intent.ACTION_MAIN)
            setIntent(mainIntent)
            super.onNewIntent(mainIntent)
            return
        }
        setIntent(intent)
        super.onNewIntent(intent)
    }

    private fun isStaleWidgetLaunch(launchIntent: Intent?, isRecreated: Boolean): Boolean {
        if (launchIntent?.action != HomeWidgetLaunchIntent.HOME_WIDGET_LAUNCH_ACTION) return false
        val fromHistory = (launchIntent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0
        return isRecreated || fromHistory
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        PdfTrimHandler.register(flutterEngine.dartExecutor.binaryMessenger, applicationContext)
        DownloadExportHandler.register(flutterEngine.dartExecutor.binaryMessenger, applicationContext)
        CalendarExportHandler.register(flutterEngine.dartExecutor.binaryMessenger, this)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (CalendarExportHandler.onRequestPermissionsResult(requestCode, grantResults)) {
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }
}
