import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Text;

import '../services/adb_service.dart';
import '../services/media_server.dart';
import 'tv_apps_screen.dart';
import 'i18n_text.dart';

/// Choisit un APK sur le téléphone, l'envoie à la TV et lance l'installation.
Future<void> pickAndInstallApk(BuildContext context) async {
  final adb = AdbService.instance;
  if (!adb.connected) {
    // L'écran des apps guide la connexion ADB (activation + autorisation).
    await Navigator.push(
        context, MaterialPageRoute<void>(builder: (_) => const TvAppsScreen()));
    if (!adb.connected) return;
  }
  final picked = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: const ['apk'],
  );
  if (picked == null || !context.mounted) return;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _InstallDialog(file: picked),
  );
}

class _InstallDialog extends StatefulWidget {
  const _InstallDialog({required this.file});
  final PlatformFile file;

  @override
  State<_InstallDialog> createState() => _InstallDialogState();
}

class _InstallDialogState extends State<_InstallDialog> {
  final adb = AdbService.instance;
  String? _result;
  bool _ok = false;
  bool _running = true;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    try {
      final local = await localCopy(widget.file);
      final out = await adb.installApk(local);
      _ok = out.contains('Success');
      _result = _ok ? '${widget.file.name} est installée sur la TV ✅' : 'Échec : $out';
    } catch (e) {
      _result = 'Échec : $e';
    }
    if (mounted) setState(() => _running = false);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: adb,
      builder: (context, _) => AlertDialog(
        title: Text(widget.file.name, maxLines: 2, overflow: TextOverflow.ellipsis),
        content: _running
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LinearProgressIndicator(value: adb.installProgress),
                  const SizedBox(height: 12),
                  Text(adb.installStep ?? 'Préparation…'),
                  if (adb.installProgress != null)
                    Text('${(adb.installProgress! * 100).round()} %'),
                ],
              )
            : Text(_result ?? ''),
        actions: [
          if (!_running)
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: Text(_ok ? 'Super' : 'Fermer'),
            ),
        ],
      ),
    );
  }
}
