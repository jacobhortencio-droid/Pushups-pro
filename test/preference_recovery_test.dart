import 'dart:convert';

import 'package:flexoes_pro/main.dart';
import 'package:flexoes_pro/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const bundle = 'flexoes_pro_preferences_bundle_v2';
const original = 'flexoes_pro_preferences_recovery_original';
const legacy = 'flexoes_pro_settings_v1';
const training = 'flexoes_pro_training_state_v2';
const corrupt = '{"version":2,"settings":{';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
      'reading leaves the original untouched; recovery restores only preferences',
      () async {
    SharedPreferences.setMockInitialValues({
      bundle: corrupt,
      legacy: '{"restSeconds":80}',
      training: '{"unrelated":"unchanged"}',
    });
    final storage = StorageService();
    final prefs = await SharedPreferences.getInstance();
    await expectLater(storage.loadPreferenceSnapshot(),
        throwsA(isA<PreferenceRecoveryRequired>()));
    expect(prefs.getString(bundle), corrupt);
    expect(prefs.getString(original), isNull);
    final failure = await storage
        .loadPreferenceSnapshot()
        .then<PreferenceRecoveryRequired?>((_) => null,
            onError: (Object error) => error as PreferenceRecoveryRequired);
    expect(await storage.recoverPreferences(failure!.digest), isTrue);
    expect((await storage.loadPreferenceSnapshot()).settings.restSeconds, 80);
    expect(prefs.getString(original), corrupt);
    expect(prefs.getString(training), '{"unrelated":"unchanged"}');
    expect(await storage.recoverPreferences(failure.digest), isFalse);
  });

  test('newer versions are not offered destructive rollback', () async {
    final future = jsonEncode({'version': 3, 'settings': {}, 'routines': []});
    SharedPreferences.setMockInitialValues({bundle: future});
    final storage = StorageService();
    await expectLater(storage.loadPreferenceSnapshot(), throwsFormatException);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(bundle), future);
    expect(prefs.getString(original), isNull);
  });

  test(
      'refuses outdated confirmation and does not overwrite an older quarantine',
      () async {
    SharedPreferences.setMockInitialValues(
        {bundle: corrupt, original: 'older'});
    final service = StorageService();
    final error = await service
        .loadPreferenceSnapshot()
        .then<PreferenceRecoveryRequired?>((_) => null,
            onError: (Object error) => error as PreferenceRecoveryRequired);
    expect(await service.recoverPreferences(error!.digest), isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(original), 'older');
    await prefs.setString(bundle, 'changed');
    expect(await service.recoverPreferences(error.digest), isFalse);
    expect(prefs.getString(bundle), 'changed');
  });

  testWidgets('boot asks for consent before recovering, and cancel is safe',
      (tester) async {
    SharedPreferences.setMockInitialValues({bundle: corrupt});
    await tester.pumpWidget(const FlexoesProApp());
    await tester.pumpAndSettle();
    final recovery = find.text('Recuperar preferências');
    expect(recovery, findsOneWidget);
    await tester.tap(recovery);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(bundle), corrupt);
    expect(prefs.getString(original), isNull);
    await tester.tap(recovery);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Recuperar'));
    await tester.pumpAndSettle();
    expect(find.text('Hoje'), findsOneWidget);
    expect(prefs.getString(original), corrupt);
  });
}
