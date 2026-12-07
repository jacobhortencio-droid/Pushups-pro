package com.example.flexoes_pro

import java.util.Locale

/** Platform-independent selection; neither install nor ask for a network voice. */
internal object OfflineVoicePolicy {
    data class Candidate<T>(
        val voice: T,
        val locale: Locale,
        val network: Boolean,
        val installed: Boolean,
        val quality: Int,
        val latency: Int,
        val stableName: String,
    )

    fun <T> choose(voices: Iterable<Candidate<T>>, device: Locale): T? {
        val preference = listOfNotNull(
            device.country.takeIf { device.language == "pt" && it.isNotEmpty() },
            "AO", "PT", "BR",
        ).distinct()
        return voices.asSequence()
            .filter { it.locale.language == "pt" && !it.network && it.installed }
            .minWithOrNull(compareBy<Candidate<T>> {
                preference.indexOf(it.locale.country).takeIf { rank -> rank >= 0 }
                    ?: preference.size
            }.thenByDescending { it.quality }.thenBy { it.latency }.thenBy { it.stableName })
            ?.voice
    }
}
