package com.example.project_usst

import android.app.Activity
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** 控制出码页的屏幕亮度与防截屏标志（FLAG_SECURE）。 */
object ScreenControlHandler {
    private const val CHANNEL = "litang/screen"

    fun register(messenger: BinaryMessenger, activity: Activity) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "setMaxBrightness" -> {
                    activity.runOnUiThread {
                        val lp = activity.window.attributes
                        lp.screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_FULL
                        activity.window.attributes = lp
                        result.success(null)
                    }
                }
                "resetBrightness" -> {
                    activity.runOnUiThread {
                        val lp = activity.window.attributes
                        lp.screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                        activity.window.attributes = lp
                        result.success(null)
                    }
                }
                "setSecure" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    activity.runOnUiThread {
                        if (enabled) {
                            activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                        result.success(null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
