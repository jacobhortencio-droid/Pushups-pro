package com.example.flexoes_pro

import android.content.Intent
import android.content.pm.ApplicationInfo
import android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val awakeScopes = mutableSetOf<String>()
    private var awakeChannel: MethodChannel? = null

    private var workoutVoice: WorkoutVoiceBridge? = null
    private var voiceForeground = false
    private var trainingBackup: TrainingBackupBridge? = null
    private var trainingShadow: TrainingShadowBridge? = null
    private var updateIdentity: UpdateIdentityBridge? = null
    private var updateInstaller: UpdateInstallerBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        updateIdentity = UpdateIdentityBridge(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        if (UpdateInstallerBridge.isConfigured(this)) {
            updateInstaller = UpdateInstallerBridge(this, flutterEngine.dartExecutor.binaryMessenger) {
                voiceForeground
            }
        }
        trainingBackup = TrainingBackupBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        workoutVoice = WorkoutVoiceBridge(this, flutterEngine.dartExecutor.binaryMessenger)
            .also { it.setForeground(voiceForeground) }
        if ((applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0) {
            trainingShadow = TrainingShadowBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        }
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

    @Deprecated("Uses Activity results to interoperate with FlutterActivity and the Android file picker")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (trainingBackup?.onActivityResult(requestCode, resultCode, data) != true) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun onResume() {
        super.onResume()
        voiceForeground = true
        workoutVoice?.setForeground(true)
    }

    override fun onPause() {
        voiceForeground = false
        workoutVoice?.setForeground(false)
        super.onPause()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        workoutVoice?.close()
        workoutVoice = null
        trainingBackup?.close()
        trainingBackup = null
        updateInstaller?.close()
        updateInstaller = null
        updateIdentity?.close()
        updateIdentity = null
        trainingShadow?.close()
        trainingShadow = null
        awakeChannel?.setMethodCallHandler(null)
        awakeChannel = null
        awakeScopes.clear()
        window.clearFlags(FLAG_KEEP_SCREEN_ON)
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
