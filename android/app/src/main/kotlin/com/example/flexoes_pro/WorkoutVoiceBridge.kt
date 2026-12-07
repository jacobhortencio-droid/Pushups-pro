package com.example.flexoes_pro

import android.content.Context
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/** Uses only voices the selected Android engine already reports as local. */
internal class WorkoutVoiceBridge(context: Context, messenger: BinaryMessenger) {
    private val applicationContext = context.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, "flexoes_pro/workout_voice")
    private var foreground = false
    private var closed = false
    private var generation = 0
    private var engine: TextToSpeech? = null
    private var installedVoice: Voice? = null
    private var initTimeout: Runnable? = null
    private var retryAt = 0L
    private var serial = 0L
    private var pending: Pending? = null
    private var preview: Pair<String, MethodChannel.Result>? = null

    private data class Pending(
        val id: String,
        val timeout: Runnable,
        val result: MethodChannel.Result,
    )

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method == "stop") {
                finishPreview(true)
                cancelSpeech()
                result.success(null)
                return@setMethodCallHandler
            }
            if (call.method != "play") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val arguments = call.arguments as? Map<*, *>
            val kind = arguments?.get("kind")
            val prompt = when (kind) {
                "rep" -> (arguments["number"] as? Int)
                    ?.takeIf { it in 1..100_000 }?.toString()
                "rest" -> "Descanso terminado."
                "ready" -> "Podes começar."
                "sample" -> "Um, dois, três."
                else -> null
            }
            if (prompt == null) {
                result.error("invalid_argument", "Unknown training cue", null)
                return@setMethodCallHandler
            }
            play(prompt, result, waitForEngine = kind == "sample")
        }
    }

    fun setForeground(value: Boolean) {
        foreground = value
        if (!value) {
            finishPreview(true)
            cancelSpeech()
        }
    }

    private fun play(
        prompt: String, result: MethodChannel.Result, waitForEngine: Boolean = false,
    ) {
        if (closed || !foreground) {
            // Suppress (do not fall through to a delayed beep).
            result.success(true)
            return
        }
        val active = engine
        val selected = installedVoice
        if (active == null || selected == null) {
            val canStart = active == null && SystemClock.elapsedRealtime() >= retryAt
            // Preview can wait; a live repetition never waits for engine initialisation.
            if (waitForEngine && (active != null || canStart)) {
                finishPreview(true)
                preview = prompt to result
            } else {
                result.success(false)
            }
            if (canStart) startEngine()
            return
        }

        settle(true) // A fresh cue supersedes the previous unfinished request.
        val id = "flex-voice-${++serial}"
        val timeout = Runnable {
            if (pending?.id == id) {
                try {
                    active.stop()
                } catch (_: RuntimeException) {
                    // A disconnected engine must not suppress the fallback.
                }
                settle(false)
                releaseEngine()
            }
        }
        pending = Pending(id, timeout, result)
        try {
            if (active.voice != selected ||
                active.speak(prompt, TextToSpeech.QUEUE_FLUSH, Bundle(), id) !=
                    TextToSpeech.SUCCESS
            ) {
                settle(false)
                releaseEngine()
                return
            }
        } catch (_: RuntimeException) {
            settle(false)
            releaseEngine()
            return
        }
        main.postDelayed(timeout, 850L)
    }

    private fun startEngine() {
        val token = ++generation
        try {
            engine = TextToSpeech(applicationContext) { status ->
                // Post even when an engine initialises synchronously.
                main.post {
                    if (closed || token != generation) return@post
                    val active = engine ?: return@post
                    initTimeout?.let(main::removeCallbacks)
                    initTimeout = null
                    try {
                        val wanted = if (status == TextToSpeech.SUCCESS) {
                            chooseVoice(active.voices.orEmpty(), Locale.getDefault())
                        } else {
                            null
                        }
                        if (wanted == null ||
                            active.setVoice(wanted) != TextToSpeech.SUCCESS ||
                            active.voice != wanted ||
                            active.setOnUtteranceProgressListener(progress()) != TextToSpeech.SUCCESS
                        ) {
                            releaseEngine()
                        } else {
                            installedVoice = wanted
                            val request = preview
                            preview = null
                            if (request != null) play(request.first, request.second)
                        }
                    } catch (_: RuntimeException) {
                        releaseEngine()
                    }
                }
            }
            val timeout = Runnable {
                if (token == generation && installedVoice == null) releaseEngine()
            }
            initTimeout = timeout
            main.postDelayed(timeout, 2500L)
        } catch (_: RuntimeException) {
            releaseEngine()
        }
    }

    private fun progress() = object : UtteranceProgressListener() {
        override fun onStart(utteranceId: String) {
            main.post { if (pending?.id == utteranceId) settle(true) }
        }

        override fun onDone(utteranceId: String) {
            main.post { if (pending?.id == utteranceId) settle(true) }
        }

        @Deprecated("Required by the Android listener")
        override fun onError(utteranceId: String) {
            failed(utteranceId)
        }

        override fun onError(utteranceId: String, errorCode: Int) {
            failed(utteranceId)
        }

        private fun failed(utteranceId: String) {
            main.post { if (pending?.id == utteranceId) settle(false) }
        }
    }

    private fun settle(handled: Boolean) {
        val current = pending ?: return
        pending = null
        main.removeCallbacks(current.timeout)
        current.result.success(handled)
    }

    private fun cancelSpeech() {
        settle(true)
        try {
            engine?.stop()
        } catch (_: RuntimeException) {
            // Engine can disappear while the app moves to the background.
        }
    }

    private fun finishPreview(handled: Boolean) {
        val current = preview ?: return
        preview = null
        current.second.success(handled)
    }

    private fun releaseEngine() {
        finishPreview(false)
        ++generation
        initTimeout?.let(main::removeCallbacks)
        initTimeout = null
        installedVoice = null
        val previous = engine
        engine = null
        retryAt = SystemClock.elapsedRealtime() + 30_000L
        try {
            previous?.shutdown()
        } catch (_: RuntimeException) {
            // Do not keep a detached engine or retry it on each repetition.
        }
    }

    fun close() {
        closed = true
        foreground = false
        channel.setMethodCallHandler(null)
        finishPreview(true)
        cancelSpeech()
        releaseEngine()
        main.removeCallbacksAndMessages(null)
    }

    private fun chooseVoice(voices: Set<Voice>, locale: Locale): Voice? =
        OfflineVoicePolicy.choose(voices.map { voice ->
            OfflineVoicePolicy.Candidate(
                voice = voice,
                locale = voice.locale,
                network = voice.isNetworkConnectionRequired,
                installed = TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED !in voice.features.orEmpty(),
                quality = voice.quality,
                latency = voice.latency,
                stableName = voice.name,
            )
        }, locale)
}
