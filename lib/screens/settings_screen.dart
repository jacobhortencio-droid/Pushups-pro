import 'package:flutter/material.dart';
import '../models/workout_models.dart';

class SettingsScreen extends StatelessWidget {
  final AppSettings settings;
  final VoidCallback onChanged;
  final VoidCallback onClearHistory;

  const SettingsScreen({
    super.key,
    required this.settings,
    required this.onChanged,
    required this.onClearHistory,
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
          value: settings.countingMode,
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
          'A câmera conta pela sequência de postura e nunca exige que o queixo toque no chão. Se a permissão falhar, use o botão manual.',
          style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<BodyPartTarget>(
          value: settings.bodyPart,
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
        Text('Tempo de Pausa Padrão: ${settings.restSeconds} s',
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
          value: settings.soundMode,
          decoration: const InputDecoration(
              labelText: 'Feedback Sonoro', border: OutlineInputBorder()),
          items: SoundMode.values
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
        OutlinedButton.icon(
          onPressed: () {
            showDialog<void>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Apagar histórico?'),
                content: const Text(
                    'Remove todas as sessões e marcações do Desafio de Natal.'),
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
