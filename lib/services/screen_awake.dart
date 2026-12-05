import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum ScreenAwakeScope { workout, camera }

/// Holds a window flag, not a system-wide wake lock. Each holder releases only
/// its own scope so leaving the camera does not disable a visible manual workout.
abstract final class ScreenAwake {
  static const channel = MethodChannel('flexoes_pro/screen_awake');

  static Future<void> set(ScreenAwakeScope scope, bool enabled) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await channel.invokeMethod<void>('set', {
        'scope': scope.name,
        'enabled': enabled,
      });
    } on MissingPluginException {
      // Widget tests and older hosts may not register the Android bridge.
    } on PlatformException catch (error) {
      debugPrint('Flexões Pro: ecrã ligado indisponível (${error.code})');
    }
  }
}
