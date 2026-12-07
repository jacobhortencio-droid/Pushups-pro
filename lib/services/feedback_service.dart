import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/workout_models.dart';

class FeedbackService {
  @visibleForTesting
  static const voiceChannel = MethodChannel('flexoes_pro/workout_voice');

  static bool get canUseOfflineVoice =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static int _voiceRevision = 0;

  static void stopVoice() {
    _voiceRevision++;
    if (canUseOfflineVoice) unawaited(_stopNativeVoice());
  }

  static Future<void> _stopNativeVoice() async {
    try {
      await voiceChannel.invokeMethod<void>('stop');
    } on PlatformException {
      // The local epoch already suppresses a stale Dart fallback.
    } on MissingPluginException {
      // Older app builds have no native voice to stop.
    }
  }

  Future<void> onRepCounted(int repNumber, AppSettings settings) async {
    final revision = _voiceRevision;
    if (settings.vibrate) {
      await HapticFeedback.mediumImpact();
    }
    if (revision != _voiceRevision) return;
    await _playSoundForMode(settings.soundMode, SystemSoundType.click, 'rep',
        number: repNumber);
  }

  Future<void> onRestFinished(AppSettings settings) =>
      _startSignal(settings, 'rest');

  Future<void> onCameraReady(AppSettings settings) =>
      _startSignal(settings, 'ready');

  Future<void> previewVoice() => _playSoundForMode(
      SoundMode.offlineVoice, SystemSoundType.alert, 'sample');

  Future<void> _startSignal(AppSettings settings, String kind) async {
    final revision = _voiceRevision;
    if (settings.vibrate) {
      await HapticFeedback.heavyImpact();
    }
    if (revision != _voiceRevision) return;
    await _playSoundForMode(settings.soundMode, SystemSoundType.alert, kind);
  }

  Future<void> _playSoundForMode(
    SoundMode mode,
    SystemSoundType fallback,
    String kind, {
    int? number,
  }) async {
    if (mode == SoundMode.mute) return;
    if (mode == SoundMode.offlineVoice && canUseOfflineVoice) {
      final revision = _voiceRevision;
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
      if (revision != _voiceRevision) return;
    }
    await SystemSound.play(fallback);
  }
}
