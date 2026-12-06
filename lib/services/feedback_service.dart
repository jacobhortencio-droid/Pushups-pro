import 'package:flutter/services.dart';

import '../models/workout_models.dart';

/// Feedback tátil e sons do sistema, sem síntese de voz.
/// Preferências antigas com valor `voice` mantêm o som do sistema.
class FeedbackService {
  Future<void> onRepCounted(int repNumber, AppSettings settings) async {
    if (settings.vibrate) {
      await HapticFeedback.mediumImpact();
    }
    if (settings.soundMode != SoundMode.mute) {
      await SystemSound.play(SystemSoundType.click);
    }
  }

  Future<void> onRestFinished(AppSettings settings) => _startSignal(settings);

  Future<void> onCameraReady(AppSettings settings) => _startSignal(settings);

  Future<void> _startSignal(AppSettings settings) async {
    if (settings.vibrate) {
      await HapticFeedback.heavyImpact();
    }
    if (settings.soundMode != SoundMode.mute) {
      await SystemSound.play(SystemSoundType.alert);
    }
  }
}
