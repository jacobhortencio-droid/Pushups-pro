import 'package:flutter/material.dart';
import '../core/widgets/android_update_panel.dart';
import '../services/android_update_check.dart';
import '../models/workout_models.dart';
import '../services/feedback_service.dart';

class SettingsScreen extends StatelessWidget {
  final AppSettings settings;
  final VoidCallback onChanged;
  final VoidCallback onClearHistory;
  final VoidCallback? onExportHistory;
  final VoidCallback? onImportHistory;
  final VoidCallback? onExportPreferences;
  final bool historyTransferAvailable;
  final bool historyTransferBusy;

  const SettingsScreen({
    super.key,
    required this.settings,
    required this.onChanged,
    required this.onClearHistory,
    this.onExportHistory,
    this.onImportHistory,
    this.onExportPreferences,
    this.historyTransferAvailable = false,
    this.historyTransferBusy = false,
  });

  @override
  Widget build(BuildContext context) {
    final largeText = MediaQuery.textScalerOf(context).scale(16) >= 24;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Contagem & Pausas',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<CountingMode>(
          isExpanded: true,
          isDense: !largeText,
          itemHeight: largeText ? null : kMinInteractiveDimension,
          key: ValueKey(settings.countingMode),
          initialValue: settings.countingMode,
          decoration: const InputDecoration(
            labelText: 'Modo de contagem preferido',
            border: OutlineInputBorder(),
          ),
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
          isExpanded: true,
          isDense: !largeText,
          itemHeight: largeText ? null : kMinInteractiveDimension,
          key: ValueKey(settings.bodyPart),
          initialValue: settings.bodyPart,
          decoration: const InputDecoration(
            labelText: 'Parte do corpo para toque',
            border: OutlineInputBorder(),
          ),
          items: BodyPartTarget.values
              .map(
                (b) => DropdownMenuItem(value: b, child: Text(b.instruction)),
              )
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
          isExpanded: true,
          isDense: !largeText,
          itemHeight: largeText ? null : kMinInteractiveDimension,
          key: ValueKey(settings.soundMode),
          initialValue: settings.soundMode == SoundMode.voice ||
                  (settings.soundMode == SoundMode.offlineVoice &&
                      !FeedbackService.canUseOfflineVoice)
              ? SoundMode.beep
              : settings.soundMode,
          decoration: const InputDecoration(
            labelText: 'Feedback Sonoro',
            border: OutlineInputBorder(),
          ),
          items: SoundMode.values
              .where((mode) =>
                  mode != SoundMode.voice &&
                  (mode != SoundMode.offlineVoice ||
                      FeedbackService.canUseOfflineVoice))
              .map((s) => DropdownMenuItem(value: s, child: Text(s.label)))
              .toList(),
          onChanged: (v) {
            if (v != null) {
              if (settings.soundMode == SoundMode.offlineVoice &&
                  v != SoundMode.offlineVoice) {
                FeedbackService.stopVoice();
              }
              settings.soundMode = v;
              onChanged();
            }
          },
        ),
        if (settings.soundMode == SoundMode.offlineVoice &&
            FeedbackService.canUseOfflineVoice) ...[
          const SizedBox(height: 8),
          const Text('A app usa uma voz portuguesa já instalada. '
              'Se não estiver disponível, toca o som do sistema.'),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: FeedbackService().previewVoice,
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              icon: const Icon(Icons.volume_up_outlined),
              label: const Text('Ouvir amostra de voz'),
            ),
          ),
        ],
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
        if (AndroidUpdateCheck.enabled)
          const AndroidUpdatePanel(
            check: AndroidUpdateCheck.check,
            download: AndroidUpdateCheck.installationEnabled
                ? AndroidUpdateCheck.download
                : null,
            install: AndroidUpdateCheck.installationEnabled
                ? AndroidUpdateCheck.install
                : null,
            openInstallSettings: AndroidUpdateCheck.installationEnabled
                ? AndroidUpdateCheck.openInstallSettings
                : null,
          ),
        if (historyTransferAvailable) ...[
          Text(
            'Cópias e importação',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          const Text(
            'Podes copiar os treinos concluídos ou, em separado, as definições e rotinas personalizadas. A cópia do histórico não inclui as marcações do Desafio de Natal nem a inscrição na Fundação Técnica. Os ficheiros não são cifrados; escolhe um local em que confies.',
          ),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            onPressed: onExportHistory,
            icon: const Icon(Icons.file_download_outlined),
            label: const Text('Exportar histórico'),
          ),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            onPressed: onExportPreferences,
            icon: const Icon(Icons.tune_outlined),
            label: const Text('Exportar definições e rotinas'),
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
              child: const Text('Operação de cópia em curso…'),
            ),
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
