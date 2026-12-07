import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/widgets/progress_share_card.dart';
import '../services/training_backup_files.dart';

class ProgressCardDialog extends StatefulWidget {
  ProgressCardDialog({
    super.key,
    required this.days,
    required Map<ProgressCardMetric, int> totals,
    this.renderForTesting,
  }) : totals = Map.unmodifiable(totals);

  final int days;
  final Map<ProgressCardMetric, int> totals;
  @visibleForTesting
  final Future<Uint8List> Function(ProgressShareCardPainter)? renderForTesting;

  @override
  State<ProgressCardDialog> createState() => _ProgressCardDialogState();
}

class _ProgressCardDialogState extends State<ProgressCardDialog> {
  final _selected = <ProgressCardMetric>{};
  bool _saving = false;
  String? _notice;

  ProgressShareCardPainter _painter(BuildContext context) =>
      ProgressShareCardPainter(
          widget.days,
          [
            for (final metric in ProgressCardMetric.values)
              if (_selected.contains(metric))
                (metric: metric, value: widget.totals[metric] ?? 0),
          ],
          fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily);

  Future<void> _save(ProgressShareCardPainter painter) async {
    if (_saving || !TrainingBackupFiles.supported || painter.entries.isEmpty) {
      return;
    }
    setState(() {
      _saving = true;
      _notice = null;
    });
    String? message;
    try {
      final image =
          await (widget.renderForTesting?.call(painter) ?? painter.renderPng());
      if (!mounted) return;
      final saved = await TrainingBackupFiles.saveProgressCard(image);
      message = saved ? 'Imagem guardada. Nada foi enviado pela app.' : null;
    } on PlatformException {
      message = 'Não foi possível guardar a imagem. Tenta outro local.';
    } on MissingPluginException {
      message = 'O seletor de ficheiros não está disponível.';
    } on StateError {
      message = 'Não foi possível criar a imagem.';
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _notice = message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final painter = _painter(context);
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        scrollable: true,
        title: const Text('Cartão de evolução'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Escolhe o que mostrar. O cartão não inclui nomes, '
                  'datas exatas nem o histórico de cada treino.'),
              const SizedBox(height: 10),
              for (final metric in ProgressCardMetric.values)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(metric.label),
                  value: _selected.contains(metric),
                  onChanged: _saving
                      ? null
                      : (chosen) => setState(() {
                            if (chosen == true) {
                              _selected.add(metric);
                            } else {
                              _selected.remove(metric);
                            }
                            _notice = null;
                          }),
                ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Semantics(
                  image: true,
                  label: painter.accessibleLabel,
                  child: AspectRatio(
                    aspectRatio: ProgressShareCardPainter.width /
                        ProgressShareCardPainter.height,
                    child: CustomPaint(painter: painter),
                  ),
                ),
              ),
              if (_notice case final message?) ...[
                const SizedBox(height: 10),
                Semantics(liveRegion: true, child: Text(message)),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: const Text('Fechar'),
          ),
          FilledButton.icon(
            onPressed: _saving || painter.entries.isEmpty
                ? null
                : () => _save(painter),
            icon: Icon(_saving ? Icons.hourglass_top : Icons.save_alt),
            label: Text(_saving ? 'A guardar…' : 'Guardar PNG'),
          ),
        ],
      ),
    );
  }
}
