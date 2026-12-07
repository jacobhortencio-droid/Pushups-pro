import 'package:flutter/material.dart';

import '../../services/android_update_check.dart';
import '../../services/android_update_manifest.dart';

class AndroidUpdatePanel extends StatefulWidget {
  const AndroidUpdatePanel({
    super.key,
    required this.check,
    this.download,
    this.install,
    this.openInstallSettings,
  }) : assert(
          (download == null &&
                  install == null &&
                  openInstallSettings == null) ||
              (download != null &&
                  install != null &&
                  openInstallSettings != null),
        );

  final Future<AndroidUpdateResult> Function() check;
  final Future<AndroidStagedUpdate> Function(AndroidUpdateManifest)? download;
  final Future<AndroidInstallStatus> Function(AndroidStagedUpdate)? install;
  final Future<bool> Function()? openInstallSettings;

  @override
  State<AndroidUpdatePanel> createState() => _AndroidUpdatePanelState();
}

class _AndroidUpdatePanelState extends State<AndroidUpdatePanel> {
  bool _busy = false;
  bool _needsPermission = false;
  String? _notice;
  AndroidUpdateManifest? _offer;
  AndroidStagedUpdate? _staged;

  Future<void> _run(String progress, Future<String> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _notice = progress;
    });
    String notice;
    try {
      notice = await action();
    } catch (_) {
      notice = 'Não foi possível concluir. Tenta novamente.';
    }
    if (!mounted) return;
    setState(() {
      _notice = notice;
      _busy = false;
    });
  }

  Future<void> _check() => _run('A verificar atualização…', () async {
        _offer = null;
        _staged = null;
        _needsPermission = false;
        final result = await widget.check();
        _offer = result.release;
        return switch (result.status) {
          AndroidUpdateStatus.unconfigured =>
            'Esta instalação não pertence ao canal de atualizações.',
          AndroidUpdateStatus.noRelease =>
            'Ainda não há versão publicada no canal.',
          AndroidUpdateStatus.current => 'Já tens a versão mais recente.',
          AndroidUpdateStatus.available =>
            'Versão ${result.release!.versionName} disponível.${widget.install == null ? ' Este canal só permite consultar.' : ''}',
        };
      });

  Future<void> _download() => _run('A descarregar atualização…', () async {
        final staged = await widget.download!(_offer!);
        _staged = staged;
        return 'Transferência concluída. Toca em «Instalar» para o Android verificar o ficheiro.';
      });

  Future<void> _install() => _run('A verificar o ficheiro…', () async {
        final result = await widget.install!(_staged!);
        _needsPermission = result == AndroidInstallStatus.permissionRequired;
        if (result == AndroidInstallStatus.rejected) _staged = null;
        return switch (result) {
          AndroidInstallStatus.opened =>
            'Instalador aberto. Confirma no Android ou cancela para manter esta versão.',
          AndroidInstallStatus.permissionRequired =>
            'O Android pede autorização para instalar a partir do Flexões Pro. Abre as definições e depois volta aqui.',
          AndroidInstallStatus.rejected =>
            'O ficheiro não passou na verificação neste Android. A aplicação não foi alterada.',
          AndroidInstallStatus.notOpened =>
            'O instalador não abriu. Podes tentar novamente.',
        };
      });

  Future<void> _settings() =>
      _run('A abrir as definições do Android…', () async {
        final opened = await widget.openInstallSettings!();
        if (opened) _needsPermission = false;
        return opened
            ? 'Depois de voltares, toca de novo em «Instalar».'
            : 'Não foi possível abrir as definições do Android.';
      });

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
          if (_offer != null && widget.download != null && _staged == null)
            FilledButton.icon(
              onPressed: _busy ? null : _download,
              icon: const Icon(Icons.download),
              label: const Text('Descarregar atualização'),
            ),
          if (_staged != null)
            FilledButton.icon(
              onPressed: _busy ? null : _install,
              icon: const Icon(Icons.system_update),
              label: const Text('Instalar'),
            ),
          if (_needsPermission)
            OutlinedButton(
              onPressed: _busy ? null : _settings,
              child: const Text('Abrir definições do Android'),
            ),
          const Divider(height: 32),
        ],
      );
}
