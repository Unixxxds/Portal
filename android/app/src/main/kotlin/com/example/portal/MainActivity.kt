package com.example.portal

import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterActivity() {
    private var deepLinkChannel: MethodChannel? = null
    private var initialLink: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        initialLink = intent?.dataString
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        deepLinkChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "portal/deeplink")
        deepLinkChannel?.setMethodCallHandler { call, result ->
            if (call.method == "getInitialLink") {
                result.success(initialLink)
                initialLink = null
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "portal/app_icon")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setAppIcon" -> {
                        val iconKey = call.argument<String>("icon") ?: "default"
                        try {
                            applyAppIcon(iconKey)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("ICON_ERROR", e.message, null)
                        }
                    }
                    "getAppIcon" -> {
                        result.success(currentAppIcon())
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun aliasMap(): Map<String, String> = mapOf(
        "default" to "$packageName.MainActivityDefault",
        "white" to "$packageName.MainActivityWhite",
        "winter" to "$packageName.MainActivityWinter",
        "minecraft" to "$packageName.MainActivityMinecraft"
    )

    private fun currentAppIcon(): String {
        val pm = packageManager
        for ((key, className) in aliasMap()) {
            val state = pm.getComponentEnabledSetting(ComponentName(this, className))
            if (state == PackageManager.COMPONENT_ENABLED_STATE_ENABLED) {
                return key
            }
        }
        return "default"
    }

    private fun applyAppIcon(iconKey: String) {
        val pm = packageManager
        val map = aliasMap()
        val targetKey = if (map.containsKey(iconKey)) iconKey else "default"
        for ((key, className) in map) {
            val newState = if (key == targetKey) {
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED
            } else {
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED
            }
            pm.setComponentEnabledSetting(
                ComponentName(this, className),
                newState,
                PackageManager.DONT_KILL_APP
            )
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val data = intent.dataString
        if (!data.isNullOrEmpty()) {
            deepLinkChannel?.invokeMethod("onLink", data)
        }
    }
}
