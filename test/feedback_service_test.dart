import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/services/feedback_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'valor legado voice toca só os mesmos sons do sistema; mudo não toca',
    () async {
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final feedback = FeedbackService();
      for (final mode in [SoundMode.beep, SoundMode.voice, SoundMode.mute]) {
        final settings = AppSettings(vibrate: false, soundMode: mode);
        await feedback.onRepCounted(1, settings);
        await feedback.onRestFinished(settings);
      }

      expect(
        calls.map((call) => call.method),
        List.filled(4, 'SystemSound.play'),
      );
      expect(calls.map((call) => call.arguments), [
        'SystemSoundType.click',
        'SystemSoundType.alert',
        'SystemSoundType.click',
        'SystemSoundType.alert',
      ]);
    },
  );
}
