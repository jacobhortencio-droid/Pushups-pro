import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flexoes_pro/services/sqlite_migration_shadow.dart';
import 'package:flexoes_pro/services/sqlite_migration_source.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const history = SqliteMigrationSource.history;
const natal = SqliteMigrationSource.natal;

Map<String, Object?> _receipt(MethodCall call, String status) {
  final request = call.arguments as Map;
  return {
    'status': status,
    'sourceVersion': request['sourceVersion'],
    'fingerprint': request['fingerprint'],
    'valueCount': (request['original'] as Map).length,
  };
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  const channel = SqliteMigrationShadow.channel;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('sem origem, dados inválidos ou plataforma errada não abre base',
      () async {
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (_) async {
      calls++;
      return null;
    });
    expect(await SqliteMigrationShadow.stageCurrent(),
        ShadowStageOutcome.noSource);
    SharedPreferences.setMockInitialValues({history: '[null]'});
    await expectLater(
      SqliteMigrationShadow.stageCurrent(),
      throwsA(isA<MigrationSourceException>()),
    );
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await expectLater(SqliteMigrationShadow.stageCurrent(), throwsStateError);
    expect(calls, 0);
  });

  test('transporte guarda bytes exatos, permite repetição e não altera origem',
      () async {
    final source = {history: '[ ]\n', natal: '{"manhã":false}'};
    SharedPreferences.setMockInitialValues({
      ...source,
      'flexoes_pro_preferences_bundle_v2': 'privado',
    });
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'stage');
      final request = call.arguments as Map;
      final original = (request['original'] as Map).cast<String, Uint8List>();
      expect(request['sourceVersion'], 1);
      expect(
        request['fingerprint'],
        '6ebc1ca4f91ad7f57ca29fca556ef896fbda93509ed4af681eebdd041eff74d2',
      );
      expect(original.map((key, bytes) => MapEntry(key, utf8.decode(bytes))),
          source);
      return _receipt(call, ++calls == 1 ? 'created' : 'reused');
    });
    expect(
        await SqliteMigrationShadow.stageCurrent(), ShadowStageOutcome.created);
    expect(
        await SqliteMigrationShadow.stageCurrent(), ShadowStageOutcome.reused);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(history), source[history]);
    expect(prefs.getString(natal), source[natal]);
    expect(prefs.getString('flexoes_pro_preferences_bundle_v2'), 'privado');
  });

  test('mudança durante escrita invalida recibo e não desfaz trabalho novo',
      () async {
    SharedPreferences.setMockInitialValues({history: '[]'});
    messenger.setMockMethodCallHandler(channel, (call) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(history, '[ ]');
      return _receipt(call, 'created');
    });
    await expectLater(
      SqliteMigrationShadow.stageCurrent(),
      throwsA(isA<MigrationSourceException>().having(
        (e) => e.reason,
        'reason',
        MigrationSourceFailure.sourceChanged,
      )),
    );
    expect((await SharedPreferences.getInstance()).getString(history), '[ ]');
  });

  test('conflito, recibo incorreto e concorrência terminam sem falso sucesso',
      () async {
    SharedPreferences.setMockInitialValues({history: '[]'});
    messenger.setMockMethodCallHandler(channel, (_) async {
      throw PlatformException(code: 'shadow_conflict');
    });
    await expectLater(
      SqliteMigrationShadow.stageCurrent(),
      throwsA(isA<PlatformException>()
          .having((e) => e.code, 'code', 'shadow_conflict')),
    );

    messenger.setMockMethodCallHandler(channel, (call) async {
      return {..._receipt(call, 'created'), 'valueCount': 2};
    });
    await expectLater(
        SqliteMigrationShadow.stageCurrent(), throwsFormatException);

    final gate = Completer<void>();
    final entered = Completer<void>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      entered.complete();
      await gate.future;
      return _receipt(call, 'reused');
    });
    final running = SqliteMigrationShadow.stageCurrent();
    await entered.future;
    try {
      await expectLater(SqliteMigrationShadow.stageCurrent(), throwsStateError);
    } finally {
      gate.complete();
    }
    expect(await running, ShadowStageOutcome.reused);
  });
}
