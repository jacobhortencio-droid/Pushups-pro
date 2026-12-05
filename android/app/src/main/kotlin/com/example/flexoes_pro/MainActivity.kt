package com.example.flexoes_pro

import android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val awakeScopes = mutableSetOf<String>()
    private var awakeChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        awakeChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger, "flexoes_pro/screen_awake"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method != "set") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val scope = call.argument<String>("scope")
                val enabled = call.argument<Boolean>("enabled")
                if (scope == null || (scope != "workout" && scope != "camera") || enabled == null) {
                    result.error("invalid_argument", "Invalid screen-awake request", null)
                    return@setMethodCallHandler
                }
                if (enabled) awakeScopes.add(scope) else awakeScopes.remove(scope)
                if (awakeScopes.isEmpty()) {
                    window.clearFlags(FLAG_KEEP_SCREEN_ON)
                } else {
                    window.addFlags(FLAG_KEEP_SCREEN_ON)
                }
                result.success(null)
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        awakeChannel?.setMethodCallHandler(null)
        awakeChannel = null
        awakeScopes.clear()
        window.clearFlags(FLAG_KEEP_SCREEN_ON)
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
