# Política de voz local em Kotlin

Ensaio sem Android nem motor de voz, usando Kotlin 2.4.20:

```sh
kotlinc android/app/src/main/kotlin/com/example/flexoes_pro/OfflineVoicePolicy.kt \
  experiments/offline_voice/OfflineVoicePolicyTest.kt -include-runtime -d /tmp/flex-voice-policy.jar
java -jar /tmp/flex-voice-policy.jar
```

Verifica seleção regional e rejeição de vozes online/não instaladas.
Não mede síntese, comportamento do motor escolhido ou áudio em dispositivo.

Referência de plataforma: [Android TextToSpeech](https://developer.android.com/reference/android/speech/tts/TextToSpeech)
e [estado de instalação das vozes](https://developer.android.com/reference/android/speech/tts/TextToSpeech.Engine#KEY_FEATURE_NOT_INSTALLED).
