package com.example.flexoes_pro

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ContentResolver
import android.content.Intent
import android.net.Uri
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.CharBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.CodingErrorAction
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger

/** Opens only the document selected by the user; never retains URI grants. */
internal class TrainingBackupBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    private class Pending(
        val requestCode: Int,
        val isExport: Boolean,
        val reply: MethodChannel.Result,
        var bytes: ByteBuffer? = null,
        var pickerOpen: Boolean = false,
        var exportTitle: String = "Flexoes-Pro-historico.json",
        var exportMime: String = "application/json",
    )

    private class BackupException(val code: String) : IOException()

    private val channel = MethodChannel(messenger, "flexoes_pro/training_backup")
    private val io = Executors.newSingleThreadExecutor()
    private var pending: Pending? = null // Mutated on the Android main thread only.
    private var closed = false

    init {
        channel.setMethodCallHandler(::onMethod)
    }

    private fun onMethod(call: MethodCall, result: MethodChannel.Result) {
        if (call.method !in setOf("export", "exportProgressCard", "import")) {
            result.notImplemented()
            return
        }
        if (closed || activity.isFinishing || activity.isDestroyed) {
            result.error("activity_closed", "Backup operation unavailable", null)
            return
        }
        if (pending != null) {
            result.error("busy", "Another backup operation is active", null)
            return
        }
        val request = Pending(
            nextRequest.getAndUpdate { if (it == 0x46ff) 0x4600 else it + 1 },
            call.method != "import",
            result,
        )
        if (!request.isExport) {
            pending = request
            openPicker(request)
            return
        }
        val args = call.arguments as? Map<*, *>
        if (call.method == "exportProgressCard") {
            val png = args?.get("png") as? ByteArray
            if (png == null || !ProgressCardPng.isExpected(png)) {
                result.error("invalid_card", "Progress card PNG is invalid", null)
                return
            }
            request.exportTitle = "Flexoes-Pro-evolucao.png"
            request.exportMime = "image/png"
            request.bytes = ByteBuffer.wrap(png).also { buffer ->
                (buffer as java.nio.Buffer).position(png.size)
            }
            pending = request
            openPicker(request)
            return
        }
        val content = args?.get("content") as? String
        if (args?.get("kind") == "preferences") {
            request.exportTitle = "Flexoes-Pro-definicoes-e-rotinas.json"
        }
        if (content.isNullOrEmpty()) {
            result.error("invalid_backup", "Backup content is missing", null)
            return
        }
        if (content.length > MAX_BYTES) {
            result.error("file_too_large", "Backup exceeds the size limit", null)
            return
        }
        pending = request
        runIo(request, { encode(content) }) { bytes ->
            request.bytes = bytes
            openPicker(request)
        }
    }

    @Suppress("DEPRECATION") // FlutterActivity is not an ActivityResultRegistryOwner.
    private fun openPicker(request: Pending) {
        if (activity.isFinishing || activity.isDestroyed) {
            fail(request, "activity_closed")
            return
        }
        val intent = Intent(if (request.isExport) Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            // Providers can label an existing backup as text or octet-stream.
            type = if (request.isExport) request.exportMime else "*/*"
            if (request.isExport) putExtra(Intent.EXTRA_TITLE, request.exportTitle)
        }
        try {
            request.pickerOpen = true
            activity.startActivityForResult(intent, request.requestCode)
        } catch (_: ActivityNotFoundException) {
            fail(request, "picker_unavailable")
        } catch (_: SecurityException) {
            fail(request, "picker_unavailable")
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        val request = pending ?: return false
        if (request.requestCode != requestCode || !request.pickerOpen) return false
        request.pickerOpen = false
        if (resultCode == Activity.RESULT_CANCELED) {
            succeed(request, if (request.isExport) false else null)
            return true
        }
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null || uri.scheme != ContentResolver.SCHEME_CONTENT) {
            fail(request, "backup_io")
            return true
        }
        val bytes = request.bytes
        if (request.isExport) {
            if (bytes == null) {
                fail(request, "invalid_backup")
            } else {
                runIo(request, { write(uri, bytes) }) { succeed(request, true) }
            }
        } else {
            runIo(request, { read(uri) }) { succeed(request, it) }
        }
        return true
    }

    private fun encode(content: String): ByteBuffer {
        val encoder = Charsets.UTF_8.newEncoder()
            .onMalformedInput(CodingErrorAction.REPORT)
            .onUnmappableCharacter(CodingErrorAction.REPORT)
        val output = ByteBuffer.allocate(minOf(MAX_BYTES + 1, content.length * 3))
        val status = encoder.encode(CharBuffer.wrap(content), output, true)
        if (status.isOverflow) throw BackupException("file_too_large")
        if (status.isError) status.throwException()
        val flush = encoder.flush(output)
        if (flush.isOverflow || output.position() > MAX_BYTES) throw BackupException("file_too_large")
        if (flush.isError) flush.throwException()
        return output
    }

    private fun write(uri: Uri, bytes: ByteBuffer) {
        val output = activity.contentResolver.openOutputStream(uri, "wt") ?: throw IOException()
        output.use { it.write(bytes.array(), 0, bytes.position()) }
    }

    private fun read(uri: Uri): String {
        val input = activity.contentResolver.openInputStream(uri) ?: throw IOException()
        return input.use { stream ->
            val output = ByteArrayOutputStream()
            val buffer = ByteArray(8192)
            while (true) {
                if (Thread.currentThread().isInterrupted) throw IOException()
                val count = stream.read(buffer, 0, minOf(buffer.size, MAX_BYTES - output.size() + 1))
                if (count < 0) break
                if (count == 0) throw IOException()
                if (count > MAX_BYTES - output.size()) throw BackupException("file_too_large")
                output.write(buffer, 0, count)
            }
            if (output.size() == 0) throw BackupException("invalid_backup")
            Charsets.UTF_8.newDecoder()
                .onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT)
                .decode(ByteBuffer.wrap(output.toByteArray()))
                .toString()
        }
    }

    private fun <T> runIo(request: Pending, work: () -> T, done: (T) -> Unit) {
        io.execute {
            val value: T
            try {
                value = work()
            } catch (failure: Exception) {
                val code = when (failure) {
                    is BackupException -> failure.code
                    is CharacterCodingException -> "invalid_backup"
                    else -> "backup_io"
                }
                activity.runOnUiThread { fail(request, code) }
                return@execute
            }
            activity.runOnUiThread { if (!closed && pending === request) done(value) }
        }
    }

    private fun succeed(request: Pending, value: Any?) {
        if (pending !== request) return
        pending = null
        request.reply.success(value)
    }

    private fun fail(request: Pending, code: String) {
        if (pending !== request) return
        pending = null
        request.reply.error(code, "Backup operation could not finish", null)
    }

    fun close() {
        if (closed) return
        closed = true
        channel.setMethodCallHandler(null)
        pending?.let { fail(it, "activity_closed") }
        io.shutdownNow()
    }

    companion object {
        private const val MAX_BYTES = 4 * 1024 * 1024
        private val nextRequest = AtomicInteger(0x4600)
    }
}
