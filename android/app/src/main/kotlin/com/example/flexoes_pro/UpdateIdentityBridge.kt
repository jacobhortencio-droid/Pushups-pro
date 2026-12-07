package com.example.flexoes_pro

import android.content.Context
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest

/** Read-only trust boundary: returns public signing information about this install only. */
internal class UpdateIdentityBridge(
    private val app: Context,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, "flexoes_pro/update_identity")

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "identity") {
                result.notImplemented()
            } else {
                try {
                    result.success(identity())
                } catch (_: Exception) {
                    result.error("update_identity_unavailable", null, null)
                }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun identity(): Map<String, Any?> {
        val modern = Build.VERSION.SDK_INT >= Build.VERSION_CODES.P
        val flags = if (modern) PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
        val info = app.packageManager.getPackageInfo(app.packageName, flags)
        val signers = if (modern) info.signingInfo?.apkContentsSigners else info.signatures
        val signer = signers?.singleOrNull()?.toByteArray()?.let {
            MessageDigest.getInstance("SHA-256").digest(it).joinToString("") { byte ->
                (byte.toInt() and 0xff).toString(16).padStart(2, '0')
            }
        }
        return mapOf(
            "packageName" to app.packageName,
            "versionCode" to if (modern) info.longVersionCode else info.versionCode.toLong(),
            "debuggable" to ((app.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0),
            "sha256" to signer,
        )
    }

    fun close() = channel.setMethodCallHandler(null)
}
