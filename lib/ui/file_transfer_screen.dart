import 'package:flutter/material.dart' hide Text;

import '../services/adb_service.dart';
import '../services/i18n.dart';
import 'i18n_text.dart';
import 'media_browser.dart';
import 'tv_apps_screen.dart';

/// Transfert de fichiers : on coche fichiers, vidéos, images ou musiques
/// puis on les envoie sur la TV (Téléchargements › Fremote).
Future<void> openFileTransfer(BuildContext context) async {
  final picked = await openMediaBrowser(
    context,
    title: tr('Transfert de fichiers'),
    action: 'Envoyer',
    tabs: const {BrowserTab.files, BrowserTab.videos, BrowserTab.images, BrowserTab.music},
    initial: BrowserTab.videos,
  );
  if (picked == null || picked.isEmpty || !context.mounted) return;
  final adb = AdbService.instance;
  if (!adb.connected && !await adb.connect()) {
    if (!context.mounted) return;
    await Navigator.push(
        context, MaterialPageRoute<void>(builder: (_) => const TvAppsScreen()));
    if (!adb.connected || !context.mounted) return;
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _SendDialog(files: picked),
  );
}

class _SendDialog extends StatefulWidget {
  const _SendDialog({required this.files});
  final List<PickedMedia> files;

  @override
  State<_SendDialog> createState() => _SendDialogState();
}

class _SendDialogState extends State<_SendDialog> {
  int _index = 0;
  double _progress = 0;
  String? _result;
  bool _ok = false;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    try {
      await AdbService.instance.sendFiles(
        [for (final f in widget.files) (file: f.file, name: f.name)],
        onProgress: (i, p) {
          if (mounted) {
            setState(() {
              _index = i;
              _progress = p;
            });
          }
        },
      );
      _ok = true;
      _result = trf('{n} fichier(s) envoyé(s) dans Téléchargements › Fremote sur la TV ✅',
          {'n': '${widget.files.length}'});
    } catch (e) {
      _result = '${tr('Échec')} : $e';
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final running = _result == null;
    return AlertDialog(
      title: const Text('Transfert de fichiers'),
      content: running
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${_index + 1}/${widget.files.length} · ${widget.files[_index].name}',
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 12),
                LinearProgressIndicator(value: _progress),
                const SizedBox(height: 6),
                Text('${(_progress * 100).round()} %'),
              ],
            )
          : Text(_result!),
      actions: [
        if (!running)
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(_ok ? 'Super' : 'Fermer'),
          ),
      ],
    );
  }
}
