import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The Android picker only grants access to the user's selected document.
abstract final class TrainingBackupFiles {
  static const channel = MethodChannel('flexoes_pro/training_backup');
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<bool> save(String content) async =>
      await channel.invokeMethod<bool>('export', {'content': content}) ?? false;

  static Future<String?> open() => channel.invokeMethod<String>('import');
}
