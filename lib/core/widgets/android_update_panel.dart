import 'package:flutter/material.dart';

import '../../services/android_update_check.dart';

class AndroidUpdatePanel extends StatefulWidget {
  const AndroidUpdatePanel({super.key, required this.check});

  final Future<AndroidUpdateResult> Function() check;

  @override
  State<AndroidUpdatePanel> createState() => _AndroidUpdatePanelState();
}

class _AndroidUpdatePanelState extends State<AndroidUpdatePanel> {
  bool _busy = false;
  String? _notice;

  Future<void> _check() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _notice = 'A verificar atualização…';
    });
    String notice;
    try {
      final result = await widget.check();
      notice = switch (result.status) {
        AndroidUpdateStatus.unconfigured =>
          'Esta instalação não pertence ao canal de atualizações.',
        AndroidUpdateStatus.noRelease =>
          'Ainda não há versão publicada no canal.',
        AndroidUpdateStatus.current => 'Já tens a versão mais recente.',
        AndroidUpdateStatus.available =>
          'Versão ${result.release!.versionName} disponível. A instalação ainda não está ativa nesta versão.',
      };
    } on Exception {
      notice = 'Não foi possível verificar agora. Tenta novamente.';
    }
    if (!mounted) return;
    setState(() {
      _notice = notice;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Atualizações', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : _check,
            icon: const Icon(Icons.system_update_alt),
            label: const Text('Verificar atualização'),
          ),
          if (_notice != null)
            Semantics(liveRegion: true, child: Text(_notice!)),
          const Divider(height: 32),
        ],
      );
}
