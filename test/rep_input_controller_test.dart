import 'package:flexoes_pro/core/workout/rep_input_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final epoch = DateTime.utc(2026, 12, 7);
  DateTime at(int ms) => epoch.add(Duration(milliseconds: ms));

  for (final source in RepInputSource.values) {
    final other = RepInputSource.values.firstWhere((value) => value != source);
    test('transição ${source.name}: rejeita 299 ms e aceita 300 ms', () {
      final input = RepInputController();
      expect(input.tryAccept(source, at(0), cooldownMs: 600), isTrue);
      expect(input.tryAccept(other, at(299), cooldownMs: 600), isFalse);
      expect(input.tryAccept(other, at(300), cooldownMs: 600), isTrue);
    });
  }

  test('o intervalo manual não altera o ritmo aceite pelo detetor', () {
    final input = RepInputController();
    const tap = RepInputSource.manual;
    const pose = RepInputSource.camera;
    expect(input.tryAccept(tap, at(0), cooldownMs: 2800), isTrue);
    expect(input.tryAccept(pose, at(300), cooldownMs: 2800), isTrue);
    expect(input.tryAccept(pose, at(600), cooldownMs: 2800), isTrue);
    expect(input.tryAccept(tap, at(900), cooldownMs: 2800), isFalse);
    expect(input.tryAccept(tap, at(1200), cooldownMs: 1200), isTrue);
  });

  test('reiniciar liberta os bloqueios de toque e de mudança de origem', () {
    final input = RepInputController();
    const tap = RepInputSource.manual;
    const pose = RepInputSource.camera;
    expect(input.tryAccept(tap, at(0), cooldownMs: 600), isTrue);
    expect(input.tryAccept(pose, at(5), cooldownMs: 600), isFalse);
    input.reset();
    expect(input.tryAccept(pose, at(5), cooldownMs: 600), isTrue);
    input.reset();
    expect(input.tryAccept(tap, at(10), cooldownMs: 600), isTrue);
  });
}
