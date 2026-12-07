import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/workout_models.dart';

class FeedbackService {
  @visibleForTesting
  static const voiceChannel = MethodChannel('flexoes_pro/workout_voice');

  static bool get canUseOfflineVoice =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> onRepCounted(int repNumber, AppSettings settings) async {
    if (settings.vibrate) {
      await HapticFeedback.mediumImpact();
    }
    await _play(settings, SystemSoundType.click, 'rep', number: repNumber);
  }

  Future<void> onRestFinished(AppSettings settings) =>
      _startSignal(settings, 'rest');

  Future<void> onCameraReady(AppSettings settings) =>
      _startSignal(settings, 'ready');

  Future<void> previewVoice() => _playSoundForMode(
      SoundMode.offlineVoice, SystemSoundType.alert, 'sample');

  Future<void> _startSignal(AppSettings settings, String kind) async {
    if (settings.vibrate) {
      await HapticFeedback.heavyImpact();
    }
    await _play(settings, SystemSoundType.alert, kind);
  }

  Future<void> _play(
          AppSettings settings, SystemSoundType fallback, String kind,
          {int? number}) =>
      _playSoundForMode(settings.soundMode, fallback, kind, number: number);

  Future<void> _playSoundForMode(
    SoundMode mode,
    SystemSoundType fallback,
    String kind, {
    int? number,
  }) async {
    if (mode == SoundMode.mute) return;
    if (mode == SoundMode.offlineVoice && canUseOfflineVoice) {
      try {
        final handled = await voiceChannel.invokeMethod<bool>('play', {
          'kind': kind,
          if (number != null) 'number': number,
        });
        if (handled == true) return;
      } on PlatformException {
        // Use the existing sound instead of interrupting the workout.
      } on MissingPluginException {
        // Older Android builds do not expose this channel.
      }
    }
    await SystemSound.play(fallback);
  }
}
