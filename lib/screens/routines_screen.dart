import 'package:flutter/material.dart';
import '../models/workout_models.dart';

class RoutinesScreen extends StatelessWidget {
  final List<PushUpRoutine> routines;
  final ValueChanged<PushUpRoutine> onStartRoutine;
  final ValueChanged<PushUpRoutine> onAddRoutine;
  final ValueChanged<String> onDeleteRoutine;

  const RoutinesScreen({
    super.key,
    required this.routines,
    required this.onStartRoutine,
    required this.onAddRoutine,
    required this.onDeleteRoutine,
  });

  void _openCreateDialog(BuildContext context) {
    final nameCtrl = TextEditingController();
    final setsCtrl = TextEditingController(text: '15, 15, 12, 10');
    final restCtrl = TextEditingController(text: '60');

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        title: const Text('Nova Rotina'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Nome da rotina')),
            const SizedBox(height: 10),
            TextField(controller: setsCtrl, decoration: const InputDecoration(labelText: 'Séries (ex: 15, 15, 10)')),
            const SizedBox(height: 10),
            TextField(
              controller: restCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Pausa (segundos)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () {
              final name = nameCtrl.text.trim();
              final sets = setsCtrl.text
                  .split(',')
                  .map((s) => int.tryParse(s.trim()) ?? 0)
                  .where((n) => n > 0)
                  .toList();
              final rest = int.tryParse(restCtrl.text.trim()) ?? 60;
              if (name.isEmpty || sets.isEmpty) return;
              onAddRoutine(PushUpRoutine(
                id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
                name: name,
                sets: sets,
                restSeconds: rest,
                description: 'Rotina personalizada (${sets.length} séries)',
                isCustom: true,
              ));
              Navigator.pop(ctx);
            },
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openCreateDialog(context),
        icon: const Icon(Icons.add),
        label: const Text('Nova Rotina'),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 84),
        itemCount: routines.length,
        itemBuilder: (context, index) {
          final r = routines[index];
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
                    children: [
                      Expanded(child: Text(r.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15))),
                      if (r.isCustom)
                        IconButton(
                          icon: const Icon(Icons.delete_outline, color: Color(0xFFF87171), size: 20),
                          onPressed: () => onDeleteRoutine(r.id),
                        ),
                    ],
                  ),
                  Text(r.description, style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12)),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        r.sets.isEmpty ? 'Modo livre' : '${r.sets.join(' + ')} (${r.totalReps}) · ${r.restSeconds}s pausa',
                        style: const TextStyle(color: Color(0xFFFBBF24), fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      FilledButton.tonal(
                        onPressed: () => onStartRoutine(r),
                        child: const Text('Treinar'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
