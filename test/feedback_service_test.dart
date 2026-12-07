import 'dart:async';

import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/services/feedback_service.dart';
import 'package:flexoes_pro/screens/settings_screen.dart';
import 'package:flexoes_pro/services/preference_backup.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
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
  test('voice opt-in uses fixed cues and falls back without double sound',
      () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final played = <MethodCall>[];
    final fallback = <String>[];
    var available = true;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    messenger.setMockMethodCallHandler(FeedbackService.voiceChannel,
        (call) async {
      played.add(call);
      if (call.arguments['kind'] == 'ready') {
        throw PlatformException(code: 'tts_failed');
      }
      return available;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemSound.play') {
        fallback.add(call.arguments as String);
      }
      return null;
    });
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(FeedbackService.voiceChannel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });
    final feedback = FeedbackService();
    final settings =
        AppSettings(vibrate: false, soundMode: SoundMode.offlineVoice);
    await feedback.onRepCounted(7, settings);
    await feedback.previewVoice();
    expect(fallback, isEmpty);
    available = false;
    await feedback.onRepCounted(8, settings);
    await feedback.onRestFinished(settings);
    await feedback.onCameraReady(settings);
    expect(played.map((call) => call.method), List.filled(5, 'play'));
    expect(played.map((call) => call.arguments), [
      {'kind': 'rep', 'number': 7},
      {'kind': 'sample'},
      {'kind': 'rep', 'number': 8},
      {'kind': 'rest'},
      {'kind': 'ready'},
    ]);
    expect(fallback, [
      'SystemSoundType.click',
      'SystemSoundType.alert',
      'SystemSoundType.alert',
    ]);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await feedback.onRepCounted(9, settings);
    expect(played, hasLength(5));
    expect(fallback.last, 'SystemSoundType.click');
  });

  test('device-local opt-in survives local restart but is not portable v2', () {
    final settings = AppSettings(soundMode: SoundMode.offlineVoice);
    expect(AppSettings.fromJson(settings.toJson()).soundMode,
        SoundMode.offlineVoice);
    final backup = PreferenceBackup.capture(settings, const []);
    expect(backup.settings.soundMode, SoundMode.beep);
    expect(settings.soundMode, SoundMode.offlineVoice);
    expect(
        AppSettings.fromJson({'soundMode': 'voice'}).soundMode, SoundMode.beep);
  });
  testWidgets('Silencioso cancela amostra pendente e descarta som de reserva',
      (tester) async {
    final request = Completer<bool>();
    final played = <String>[];
    final fallback = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    messenger.setMockMethodCallHandler(FeedbackService.voiceChannel,
        (call) async {
      played.add(call.method);
      return call.method == 'play' ? request.future : null;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemSound.play') fallback.add(call);
      return null;
    });
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(FeedbackService.voiceChannel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });

    final settings = AppSettings(soundMode: SoundMode.offlineVoice);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: StatefulBuilder(
      builder: (context, update) => SettingsScreen(
        settings: settings,
        onChanged: () => update(() {}),
        onClearHistory: () {},
      ),
    ))));
    final preview = find.widgetWithText(TextButton, 'Ouvir amostra de voz');
    await tester.scrollUntilVisible(preview, 160);
    await tester.ensureVisible(preview);
    await tester.pumpAndSettle();
    await tester.tap(preview);
    await tester.pump();
    expect(played, ['play']);

    final dropdown = find.byType(DropdownButtonFormField<SoundMode>);
    await tester.ensureVisible(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Silencioso').hitTestable().last);
    await tester.pumpAndSettle();
    expect(settings.soundMode, SoundMode.mute);
    expect(played, ['play', 'stop']);
    // Material's dropdown can play its own click while being used.
    expect(fallback.map((call) => call.arguments),
        everyElement('SystemSoundType.click'));
    fallback.clear();
    request.complete(false);
    await tester.pumpAndSettle();
    expect(fallback, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('voice is opt-in in Settings with a preview at 320 dp and 200%',
      (tester) async {
    final played = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(FeedbackService.voiceChannel,
        (call) async {
      played.add(call);
      return true;
    });
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(() {
      messenger.setMockMethodCallHandler(FeedbackService.voiceChannel, null);
      debugDefaultTargetPlatformOverride = null;
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });

    final settings = AppSettings();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: StatefulBuilder(
      builder: (context, update) => SettingsScreen(
        settings: settings,
        onChanged: () => update(() {}),
        onClearHistory: () {},
      ),
    ))));
    final dropdown = find.byType(DropdownButtonFormField<SoundMode>);
    await tester.scrollUntilVisible(dropdown, 160);
    await tester.ensureVisible(dropdown);
    await tester.pumpAndSettle();
    expect(played, isEmpty);
    expect(find.text('Ouvir amostra de voz'), findsNothing);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Voz em português').hitTestable().last);
    await tester.pumpAndSettle();
    expect(settings.soundMode, SoundMode.offlineVoice);
    expect(played, isEmpty);
    final preview = find.widgetWithText(TextButton, 'Ouvir amostra de voz');
    await tester.scrollUntilVisible(preview, 160);
    await tester.ensureVisible(preview);
    await tester.pumpAndSettle();
    await tester.tap(preview);
    await tester.pumpAndSettle();
    expect(played.single.arguments, {'kind': 'sample'});
    expect(tester.takeException(), isNull);
  });
}
