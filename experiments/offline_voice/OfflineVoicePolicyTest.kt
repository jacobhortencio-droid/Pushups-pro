package com.example.flexoes_pro

import java.util.Locale

private fun voice(
    name: String, tag: String, network: Boolean = false, installed: Boolean = true,
    quality: Int = 400, latency: Int = 200,
) = OfflineVoicePolicy.Candidate(
    name, Locale.forLanguageTag(tag), network, installed, quality, latency, name,
)

fun main() {
    val ao = voice("ao", "pt-AO")
    val pt = voice("pt", "pt-PT")
    val br = voice("br", "pt-BR")
    val online = voice("online", "pt-AO", network = true, quality = 500)
    val missing = voice("missing", "pt-AO", installed = false, quality = 500)
    val en = voice("en", "en-GB")
    val candidates = listOf(br, pt, ao, online, missing, en)
    check(OfflineVoicePolicy.choose(candidates, Locale.forLanguageTag("pt-AO")) == "ao")
    check(OfflineVoicePolicy.choose(candidates, Locale.forLanguageTag("pt-BR")) == "br")
    check(OfflineVoicePolicy.choose(listOf(br, en, missing, online, pt), Locale.UK) == "pt")
    check(OfflineVoicePolicy.choose(listOf(missing, en, online), Locale.UK) == null)
    val regional = listOf(
        voice("low", "pt-PT", quality = 200, latency = 100),
        voice("slow", "pt-PT", quality = 400, latency = 400),
        voice("fast", "pt-PT", quality = 400, latency = 100),
    )
    check(OfflineVoicePolicy.choose(regional, Locale.UK) == "fast")
    check(OfflineVoicePolicy.choose(emptyList<OfflineVoicePolicy.Candidate<String>>(),
        Locale.UK) == null)
    println("PASS offline Portuguese voices, locale ordering and unavailable fallback")
}
