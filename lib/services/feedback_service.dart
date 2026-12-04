import 'package:flutter/services.dart';
import '../models/workout_models.dart';

/// Feedback local e offline da Fase 0.
///
/// A síntese de voz fica reservada para a fase de áudio, evitando que a
/// primeira build dependa do NDK/jni nativo e preservando o fallback sonoro.
class FeedbackService {
  Future<void> onRepCounted(int repNumber, AppSettings settings) async {
    if (settings.vibrate) {
      await HapticFeedback.mediumImpact();
    }
    if (settings.soundMode == SoundMode.beep ||
        settings.soundMode == SoundMode.voice) {
      await SystemSound.play(SystemSoundType.click);
    }
  }

  Future<void> onRestFinished(AppSettings settings) async {
    if (settings.vibrate) {
      await HapticFeedback.heavyImpact();
    }
    if (settings.soundMode == SoundMode.beep ||
        settings.soundMode == SoundMode.voice) {
      await SystemSound.play(SystemSoundType.alert);
    }
  }
}
