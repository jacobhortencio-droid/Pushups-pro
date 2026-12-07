package com.example.flexoes_pro

import android.Manifest
import android.app.Activity
import android.content.ComponentName
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.StatFs
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.Executors

/** Only declared as a provider in the explicit sideload manifest. */
class UpdateFileProvider : FileProvider()

internal class UpdateInstallerBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
    private val resumed: () -> Boolean,
) {
    private val channel = MethodChannel(messenger, "flexoes_pro/update_installer")
    private val worker = Executors.newSingleThreadExecutor()
    private var closed = false
    private var verifying = false
    private val manager get() = activity.packageManager

    init {
        channel.setMethodCallHandler { call, result ->
            if (!resumed() || activity.isFinishing) {
                result.error("update_unavailable", null, null)
                return@setMethodCallHandler
            }
            try {
                when (call.method) {
                    "prepareDownload" -> {
                        val size = (call.arguments as? Int)?.toLong()
                        if (size == null || size !in 1..MAX_APK_BYTES) {
                            result.error("invalid_update_size", null, null)
                        } else {
                            result.success(prepareDownload(size).path)
                        }
                    }
                    "localFixtureDirectory" -> result.success(localFixtureDirectory()?.path)
                    "openInstallSettings" -> result.success(openInstallSettings())
                    "install" -> {
                        val args = call.arguments as? Map<*, *>
                        val offer = Offer.from(args)
                        if (offer == null || verifying) {
                            result.success("rejected")
                        } else if (needsInstallPermission()) {
                            result.success("permissionRequired")
                        } else {
                            verifyAndOpen(offer, result)
                        }
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                result.error("update_unavailable", null, null)
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun localFixtureDirectory(): File? {
        if (!activity.packageName.endsWith(".upgradelab") ||
            manager.getApplicationInfo(activity.packageName, PackageManager.GET_META_DATA)
                .metaData?.getBoolean("com.flexoespro.UPDATE_LAB", false) != true) return null
        val external = activity.getExternalFilesDir(null)?.canonicalFile ?: return null
        val folder = File(external, "update-fixture")
        return folder.takeIf { it.canonicalFile == it }
    }

    private fun cacheRoot(): File {
        val parent = activity.cacheDir.canonicalFile
        val root = File(parent, "flex-android-updates")
        check(root.canonicalFile == root)
        return root
    }

    private fun prepareDownload(size: Long): File {
        val root = cacheRoot()
        check(root.isDirectory || root.mkdir())
        val folders = checkNotNull(root.listFiles()).filter {
            TOKEN.matches(it.name) && it.canonicalFile == it && it.isDirectory
        }
        val expireBefore = System.currentTimeMillis() - 24 * 60 * 60 * 1000L
        for (folder in folders.filter { it.lastModified() in 1L until expireBefore }) {
            // Never recurse or follow aliases, even in the private update cache.
            for (name in listOf(APK, "download.part")) {
                val file = File(folder, name)
                if (file.canonicalFile == file && file.isFile) file.delete()
            }
            folder.delete()
        }
        // Leave room for the installer copy and normal app operation.
        check(StatFs(root.path).availableBytes >= (2 * size + 64 * 1024 * 1024L))
        return root
    }

    private fun needsInstallPermission(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !manager.canRequestPackageInstalls()

    private fun openInstallSettings(): Boolean {
        if (!needsInstallPermission() || !activity.hasWindowFocus()) return false
        val settings = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${activity.packageName}"))
        return openSystemActivity(settings)
    }

    private fun verifyAndOpen(offer: Offer, result: MethodChannel.Result) {
        verifying = true
        worker.execute {
            val file = try {
                verify(offer)
            } catch (_: Exception) {
                null
            }
            activity.runOnUiThread {
                verifying = false
                if (closed || !resumed() || activity.isFinishing || !activity.hasWindowFocus()) {
                    result.success("notOpened")
                } else if (file == null) {
                    result.success("rejected")
                } else {
                    try {
                        if (needsInstallPermission()) {
                            result.success("permissionRequired")
                        } else {
                            val uri = FileProvider.getUriForFile(activity, authority(activity), file)
                            val intent = Intent(Intent.ACTION_VIEW)
                                .setDataAndType(uri, APK_MIME)
                                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            result.success(if (openSystemActivity(intent)) "opened" else "notOpened")
                        }
                    } catch (_: Exception) {
                        result.success("notOpened")
                    }
                }
            }
        }
    }

    private fun openSystemActivity(intent: Intent): Boolean {
        // Never grant an APK URI to an arbitrary third-party intent handler.
        val targets = manager.queryIntentActivities(
            intent, PackageManager.MATCH_SYSTEM_ONLY or PackageManager.MATCH_DEFAULT_ONLY
        ).map { it.activityInfo }.filter {
            (it.applicationInfo.flags and (ApplicationInfo.FLAG_SYSTEM or ApplicationInfo.FLAG_UPDATED_SYSTEM_APP)) != 0
        }
        // Do not open ResolverActivity, whose choices could include non-system apps.
        val target = targets.singleOrNull() ?: manager.resolveActivity(
            intent, PackageManager.MATCH_SYSTEM_ONLY or PackageManager.MATCH_DEFAULT_ONLY
        )?.activityInfo?.let { candidate ->
            targets.firstOrNull { it.packageName == candidate.packageName && it.name == candidate.name }
        } ?: return false
        activity.startActivity(intent.setComponent(ComponentName(target.packageName, target.name)))
        return true
    }

    @Suppress("DEPRECATION")
    private fun verify(offer: Offer): File? {
        val directory = File(cacheRoot(), offer.token)
        val file = File(directory, APK)
        if (directory.canonicalFile != directory || file.canonicalFile != file ||
            !file.isFile || file.length() != offer.size) return null
        if (offer.packageName != activity.packageName) return null

        val modern = Build.VERSION.SDK_INT >= Build.VERSION_CODES.P
        val flags = if (modern) PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
        val installed = manager.getPackageInfo(activity.packageName, flags)
        val installedCode = code(installed, modern)
        if (installedCode <= 0 || offer.code <= installedCode || signer(installed, modern) != offer.signer) return null

        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().buffered().use { source ->
            var total = 0L
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val count = source.read(buffer)
                if (count == -1) break
                total += count.toLong()
                if (total > offer.size) return null
                digest.update(buffer, 0, count)
            }
            if (total != offer.size || hex(digest.digest()) != offer.sha256) return null
        }

        // Some platform releases (including early Android 13) only collect
        // archive certificates when GET_SIGNATURES is present. Request both,
        // but on modern Android trust only apkContentsSigners, never history.
        val archive = manager.getPackageArchiveInfo(
            file.path, flags or PackageManager.GET_SIGNATURES
        ) ?: return null
        val app = archive.applicationInfo ?: return null
        if (archive.packageName != offer.packageName || code(archive, modern) != offer.code ||
            archive.versionName != offer.name || app.minSdkVersion > Build.VERSION.SDK_INT ||
            (app.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0 || signer(archive, modern) != offer.signer) return null
        return file
    }

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
        worker.shutdown()
    }

    private data class Offer(
        val token: String, val packageName: String, val name: String, val code: Long,
        val size: Long, val sha256: String, val signer: String,
    ) {
        companion object {
            fun from(args: Map<*, *>?): Offer? {
                val token = (args?.get("token") as? String)?.takeIf(TOKEN::matches) ?: return null
                val pkg = args["packageName"] as? String ?: return null
                val name = args["versionName"] as? String ?: return null
                val code = (args["versionCode"] as? Int)?.toLong()?.takeIf { it in 1..2_100_000_000L } ?: return null
                val size = (args["sizeBytes"] as? Int)?.toLong()?.takeIf { it in 1..MAX_APK_BYTES } ?: return null
                val digest = (args["sha256"] as? String)?.takeIf(SHA::matches) ?: return null
                val signer = (args["signer"] as? String)?.takeIf(SHA::matches) ?: return null
                return Offer(token, pkg, name, code, size, digest, signer)
            }
        }
    }

    companion object {
        private const val MAX_APK_BYTES = 128 * 1024 * 1024L
        private const val APK = "Flexoes-Pro-Android.apk"
        private const val APK_MIME = "application/vnd.android.package-archive"
        private val SHA = Regex("[a-f0-9]{64}")
        private val TOKEN = Regex("flex-update-[a-zA-Z0-9]{6,24}")
        private fun authority(activity: Activity) = "${activity.packageName}.update_files"

        @Suppress("DEPRECATION")
        fun isConfigured(activity: Activity): Boolean {
            return try {
                (activity.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) == 0 &&
                    activity.packageManager.getPackageInfo(activity.packageName, PackageManager.GET_PERMISSIONS)
                        .requestedPermissions?.contains(Manifest.permission.REQUEST_INSTALL_PACKAGES) == true &&
                    activity.packageManager.resolveContentProvider(authority(activity), 0)?.let {
                        it.packageName == activity.packageName && it.name == UpdateFileProvider::class.java.name &&
                            !it.exported && it.grantUriPermissions
                    } == true
            } catch (_: Exception) {
                false
            }
        }

        @Suppress("DEPRECATION")
        private fun code(info: PackageInfo, modern: Boolean) =
            if (modern) info.longVersionCode else info.versionCode.toLong()

        @Suppress("DEPRECATION")
        private fun signer(info: PackageInfo, modern: Boolean): String? {
            // Do not fall back to a historical/rotated certificate on modern Android.
            val signers = if (modern) info.signingInfo?.apkContentsSigners else info.signatures
            return signers?.singleOrNull()?.toByteArray()?.let {
                hex(MessageDigest.getInstance("SHA-256").digest(it))
            }
        }

        private fun hex(bytes: ByteArray) = bytes.joinToString("") {
            (it.toInt() and 0xff).toString(16).padStart(2, '0')
        }
    }
}
