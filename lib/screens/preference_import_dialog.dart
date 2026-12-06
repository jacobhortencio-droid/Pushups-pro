import 'package:flutter/material.dart';

import '../services/preference_backup.dart';

class PreferenceImportDialog extends StatefulWidget {
  const PreferenceImportDialog({
    super.key,
    required this.preview,
    required this.onApply,
  });

  final PreferenceBackupPreview preview;
  final Future<bool> Function(bool settings, bool routines) onApply;

  @override
  State<PreferenceImportDialog> createState() => _PreferenceImportDialogState();
}

class _PreferenceImportDialogState extends State<PreferenceImportDialog> {
  bool _settings = false;
  bool _routines = false;
  bool _saving = false;
  bool _stale = false;
  String? _error;

  Future<void> _apply() async {
    if (_saving || _stale || (!_settings && !_routines)) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final applied = await widget.onApply(_settings, _routines);
      if (!mounted) return;
      if (applied) {
        Navigator.of(context).pop(true);
      } else {
        setState(() {
          _stale = true;
          _error =
              'Os dados locais mudaram. Fecha e abre de novo a cópia para rever a importação.';
        });
      }
    } on Object {
      if (mounted) {
        setState(() => _error = 'Não foi possível guardar. Tenta novamente.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = widget.preview;
    final locked = _saving || _stale;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        scrollable: true,
        title: const Text('Prévia: definições e rotinas'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Nada é alterado até confirmares. Esta cópia não inclui histórico, treino em curso, XP nem progresso nos planos.',
            ),
            const SizedBox(height: 12),
            if (preview.settingsChanges.isNotEmpty) ...[
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Aplicar definições da cópia'),
                value: _settings,
                onChanged: locked
                    ? null
                    : (value) => setState(() => _settings = value ?? false),
              ),
              for (final change in preview.settingsChanges)
                Text('${change.label}: ${change.local} → ${change.imported}'),
            ] else
              const Text('As definições são iguais.'),
            const SizedBox(height: 12),
            if (preview.additions.isNotEmpty)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Adicionar rotinas novas (${preview.additions.length})',
                ),
                value: _routines,
                onChanged: locked
                    ? null
                    : (value) => setState(() => _routines = value ?? false),
              ),
            Text(
              '${preview.additions.length} novas · ${preview.skipped} iguais · ${preview.conflicts.length} em conflito.',
            ),
            if (preview.conflicts.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text(
                'Em caso de conflito, a rotina deste aparelho é mantida.',
              ),
              for (final conflict in preview.conflicts.take(5))
                Text(
                  'Local: ${conflict.local.name} • Cópia: ${conflict.imported.name}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              if (preview.conflicts.length > 5)
                Text('Mais ${preview.conflicts.length - 5} conflitos.'),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Semantics(liveRegion: true, child: Text(_error!)),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(false),
            child: Text(
              _stale ||
                      (preview.additions.isEmpty &&
                          preview.settingsChanges.isEmpty)
                  ? 'Fechar'
                  : 'Cancelar',
            ),
          ),
          FilledButton(
            onPressed: locked || (!_settings && !_routines) ? null : _apply,
            child: Text(_saving ? 'A guardar…' : 'Aplicar seleção'),
          ),
        ],
      ),
    );
  }
}
