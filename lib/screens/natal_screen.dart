import 'package:flutter/material.dart';
import '../models/workout_models.dart';

class NatalScreen extends StatelessWidget {
  final Map<String, bool> natalDone;
  final bool doubleSession;
  final ValueChanged<bool> onToggleDouble;
  final void Function(String key, bool value) onToggleDone;
  final void Function(NatalDayPlan plan, String slot) onStartDay;

  const NatalScreen({
    super.key,
    required this.natalDone,
    required this.doubleSession,
    required this.onToggleDouble,
    required this.onToggleDone,
    required this.onStartDay,
  });

  @override
  Widget build(BuildContext context) {
    final totalSlots =
        doubleSession ? kNatalPlan.length * 2 : kNatalPlan.length;
    int doneCount = 0;
    for (final item in kNatalPlan) {
      if (natalDone['${item.day}_manha'] == true) doneCount++;
      if (doubleSession && natalDone['${item.day}_tarde'] == true) doneCount++;
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFF1E293B)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Desafio de Natal (03/12 a 25/12)',
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: Colors.white)),
              const SizedBox(height: 4),
              Text('Progresso: $doneCount / $totalSlots sessões concluídas',
                  style: const TextStyle(
                      color: Color(0xFF34D399), fontWeight: FontWeight.w600)),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('2 sessões por dia (07:00 e 18:00)',
                    style: TextStyle(fontSize: 14)),
                value: doubleSession,
                onChanged: onToggleDouble,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        ...kNatalPlan.map((item) {
          final mKey = '${item.day}_manha';
          final tKey = '${item.day}_tarde';
          final dailyTotal = doubleSession ? item.total * 2 : item.total;

          return Card(
            color: const Color(0xFF0F172A),
            margin: const EdgeInsets.only(bottom: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: Color(0xFF1E293B)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(item.label,
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15)),
                      Text('$dailyTotal flexões/dia',
                          style: const TextStyle(
                              color: Color(0xFF34D399),
                              fontWeight: FontWeight.bold,
                              fontSize: 13)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Séries: ${item.sets.join(' + ')}${item.note.isNotEmpty ? ' · ${item.note}' : ''}',
                    style:
                        const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _SlotTile(
                          label: doubleSession
                              ? '07:00 (${item.total})'
                              : 'Sessão (${item.total})',
                          checked: natalDone[mKey] ?? false,
                          onCheck: (v) => onToggleDone(mKey, v),
                          onStart: () => onStartDay(item, 'manha'),
                        ),
                      ),
                      if (doubleSession) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: _SlotTile(
                            label: '18:00 (${item.total})',
                            checked: natalDone[tKey] ?? false,
                            onCheck: (v) => onToggleDone(tKey, v),
                            onStart: () => onStartDay(item, 'tarde'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}

class _SlotTile extends StatelessWidget {
  final String label;
  final bool checked;
  final ValueChanged<bool> onCheck;
  final VoidCallback onStart;

  const _SlotTile({
    required this.label,
    required this.checked,
    required this.onCheck,
    required this.onStart,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF090D16),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF1E293B)),
      ),
      child: Row(
        children: [
          Checkbox(
            value: checked,
            onChanged: (v) => onCheck(v ?? false),
            visualDensity: VisualDensity.compact,
          ),
          Expanded(
              child: Text(label,
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600))),
          TextButton(
            onPressed: onStart,
            style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: Size.zero),
            child: const Text('Treinar',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }
}
