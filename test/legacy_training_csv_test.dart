import 'package:flexoes_pro/models/workout_models.dart';
import 'package:flexoes_pro/services/legacy_training_csv.dart';
import 'package:flexoes_pro/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';

const header = 'Data,Rotina,Total Flexoes,Series,Duracao (s),Parte do Corpo';
const simple = '2026-12-01,"Treino",6,"3+3",40,manual';

void main() {
  test('lê a exportação antiga e nova, bem como aspas e nova linha no nome',
      () {
    final raw = '\uFEFF$header\r\n'
        '2024-02-29,"Treino, ""clássico""\r\nCasa",24,"12+12",70,queixo\r\n'
        '"2026-12-01","Segunda",8,"8",0,"manual"';
    final history = LegacyTrainingCsv.decode(raw);
    expect(history, hasLength(2));
    expect(history.first.routineName, 'Treino, "clássico"\nCasa');
    expect(history.first.dateISO, '2024-02-29');
    expect(history.first.setsCompleted, [12, 12]);
    expect(history.first.totalReps, 24);
    expect(history.first.durationSec, 70);
    expect(history.last.bodyPart, 'manual');
    expect(history.last.durationSec, 0);
  });

  test('lê a saída real de StorageService e conserva a proteção da folha', () {
    final exported = StorageService().buildCsv(const [
      WorkoutRecord(
        id: 'local_unknown_to_csv',
        dateISO: '2026-12-01',
        routineName: '=Exemplo, "aspas"',
        setsCompleted: [3, 3],
        totalReps: 6,
        durationSec: 40,
        bodyPart: 'manual',
      ),
    ]);
    final record = LegacyTrainingCsv.decode(exported).single;
    expect(record.routineName, '\'=Exemplo, "aspas"');
    expect(record.totalReps, 6);
    expect(record.setsCompleted, [3, 3]);
  });

  test('distingue treinos idênticos e mantém IDs quando a linha é reimportada',
      () {
    final first = LegacyTrainingCsv.decode('$header\n$simple\n$simple\n');
    final another = simple.replaceFirst('Treino', 'Outro');
    final second =
        LegacyTrainingCsv.decode('$header\r\n$simple\r\n$another\r\n$simple');
    expect(first.first.id, matches(r'^csv_[0-9a-f]{64}$'));
    expect(first.first.id, isNot(first.last.id));
    expect(second.first.id, first.first.id);
    expect(second.last.id, first.last.id);
  });

  test('não corrige silenciosamente a decomposição antiga das séries', () {
    final result = LegacyTrainingCsv.decode(
      '$header\n2026-12-01,"Antigo",12,"6+6+6",40,manual\n'
      '2026-12-01,"Sem discriminação",10,"",20,nariz',
    );
    expect(result.first.totalReps, 12);
    expect(result.first.setsCompleted, [6, 6, 6]);
    expect(result.last.totalReps, 10);
    expect(result.last.setsCompleted, isEmpty);
  });

  test('rejeita formato estranho ou linha inválida sem expor dados privados',
      () {
    const badRows = [
      '2026-02-30,"Treino privado",6,"3+3",40,manual',
      '2026-12-01,"Treino privado"x,6,"3+3",40,manual',
      '2026-12-01,"Treino privado,6,"3+3",40,manual',
      '2026-12-01,"Treino privado",6,"3+0",40,manual',
      '2026-12-01,"Treino privado",6,"3+3",-1,manual',
      '2026-12-01,"Treino privado",6,"3+3",40,olho',
      '2026-12-01,"Treino privado",6,"3+3",40,manual,excesso',
      '2026-12-01,"Treino privado",6,"3+3",40',
      '2026-12-01,"Treino privado","6\n","3+3",40,manual',
    ];
    for (final row in badRows) {
      expect(
        () => LegacyTrainingCsv.decode('$header\n$simple\n$row'),
        throwsA(
          isA<FormatException>()
              .having((e) => e.source, 'origem', isNull)
              .having((e) => e.message, 'mensagem',
                  isNot(contains('Treino privado'))),
        ),
      );
    }
    expect(() => LegacyTrainingCsv.decode('Qualquer,CSV\n$simple'),
        throwsFormatException);
  });

  test('aceita um CSV sem sessões e protege os limites', () {
    expect(LegacyTrainingCsv.decode(header), isEmpty);
    final data = List.filled(LegacyTrainingCsv.maxRows, simple).join('\n');
    expect(LegacyTrainingCsv.decode('$header\n$data'),
        hasLength(LegacyTrainingCsv.maxRows));
    expect(() => LegacyTrainingCsv.decode('$header\n$data\n$simple'),
        throwsFormatException);
    final oversized = List.filled(LegacyTrainingCsv.maxBytes ~/ 2, 'é');
    expect(() => LegacyTrainingCsv.decode('$header\n${oversized.join()}'),
        throwsFormatException);
  });
}
