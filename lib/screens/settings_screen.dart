import 'package:flutter/material.dart';
import '../models/workout_models.dart';

class SettingsScreen extends StatelessWidget {
  final AppSettings settings;
  final VoidCallback onChanged;
  final VoidCallback onClearHistory;
  final VoidCallback? onExportHistory;
  final VoidCallback? onImportHistory;
  final bool historyTransferAvailable;
  final bool historyTransferBusy;

  const SettingsScreen({
    super.key,
    required this.settings,
    required this.onChanged,
    required this.onClearHistory,
    this.onExportHistory,
    this.onImportHistory,
    this.historyTransferAvailable = false,
    this.historyTransferBusy = false,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Contagem & Pausas',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 14),
        DropdownButtonFormField<CountingMode>(
          initialValue: settings.countingMode,
          decoration: const InputDecoration(
              labelText: 'Modo de contagem preferido',
              border: OutlineInputBorder()),
          items: CountingMode.values
              .map((m) => DropdownMenuItem(value: m, child: Text(m.label)))
              .toList(),
          onChanged: (v) {
            if (v != null) {
              settings.countingMode = v;
              onChanged();
            }
          },
        ),
        const SizedBox(height: 8),
        const Text(
          'O modo preferido aparece em destaque no ecrã de treino. A câmara só liga quando tocas no botão; podes sempre contar manualmente.',
          style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<BodyPartTarget>(
          initialValue: settings.bodyPart,
          decoration: const InputDecoration(
              labelText: 'Parte do corpo para toque',
              border: OutlineInputBorder()),
          items: BodyPartTarget.values
              .map(
                  (b) => DropdownMenuItem(value: b, child: Text(b.instruction)))
              .toList(),
          onChanged: (v) {
            if (v != null) {
              settings.bodyPart = v;
              onChanged();
            }
          },
        ),
        const SizedBox(height: 16),
        Text('Anti-Duplo-Toque (Cooldown): ${settings.cooldownMs} ms',
            style: const TextStyle(fontWeight: FontWeight.w600)),
        Slider(
          value: settings.cooldownMs.toDouble(),
          min: 300,
          max: 1500,
          divisions: 24,
          label: '${settings.cooldownMs} ms',
          onChanged: (v) {
            settings.cooldownMs = v.round();
            onChanged();
          },
        ),
        const SizedBox(height: 8),
        Text('Pausa do treino livre: ${settings.restSeconds} s',
            style: const TextStyle(fontWeight: FontWeight.w600)),
        Slider(
          value: settings.restSeconds.toDouble(),
          min: 15,
          max: 180,
          divisions: 33,
          label: '${settings.restSeconds} s',
          onChanged: (v) {
            settings.restSeconds = v.round();
            onChanged();
          },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<SoundMode>(
          initialValue: settings.soundMode == SoundMode.voice
              ? SoundMode.beep
              : settings.soundMode,
          decoration: const InputDecoration(
              labelText: 'Feedback Sonoro', border: OutlineInputBorder()),
          items: SoundMode.values
              .where((mode) => mode != SoundMode.voice)
              .map((s) => DropdownMenuItem(value: s, child: Text(s.label)))
              .toList(),
          onChanged: (v) {
            if (v != null) {
              settings.soundMode = v;
              onChanged();
            }
          },
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          title: const Text('Vibração ao registar flexão'),
          value: settings.vibrate,
          onChanged: (v) {
            settings.vibrate = v;
            onChanged();
          },
        ),
        SwitchListTile(
          title: const Text('Manter o ecrã ligado no treino manual'),
          subtitle:
              const Text('Na contagem por câmara, o ecrã fica sempre ligado.'),
          value: settings.keepScreenOn,
          onChanged: (v) {
            settings.keepScreenOn = v;
            onChanged();
          },
        ),
        const Divider(height: 32),
        if (historyTransferAvailable) ...[
          Text('Cópia do histórico',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          const Text(
            'Guarda apenas os treinos concluídos. A app não envia o ficheiro; guarda-o num local em que confies, pois não é cifrado.',
          ),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            onPressed: onExportHistory,
            icon: const Icon(Icons.file_download_outlined),
            label: const Text('Exportar histórico'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: onImportHistory,
            icon: const Icon(Icons.file_upload_outlined),
            label: const Text('Importar JSON ou CSV antigo'),
          ),
          if (historyTransferBusy)
            Semantics(
                liveRegion: true,
                child: const Text('Operação de histórico em curso…')),
          const Divider(height: 32),
        ],
        OutlinedButton.icon(
          onPressed: () {
            showDialog<void>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Apagar histórico?'),
                content: const Text(
                    'Apaga as sessões, o treino em curso, as marcações do Desafio de Natal e a inscrição no plano Fundação Técnica. O XP, a sequência e as conquistas já obtidos são mantidos.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Cancelar')),
                  FilledButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      onClearHistory();
                    },
                    child: const Text('Apagar'),
                  ),
                ],
              ),
            );
          },
          icon: const Icon(Icons.delete_forever, color: Color(0xFFF87171)),
          label: const Text('Limpar Histórico',
              style: TextStyle(color: Color(0xFFF87171))),
        ),
      ],
    );
  }
}
