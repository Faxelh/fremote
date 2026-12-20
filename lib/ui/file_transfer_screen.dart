import 'dart:io' as io;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../services/adb_service.dart';
import '../services/media_server.dart';
import 'tv_apps_screen.dart';

/// Transfert de fichiers : envoie fichiers, vidéos, images, musique sur la TV.
class FileTransferScreen extends StatefulWidget {
  const FileTransferScreen({super.key});

  @override
  State<FileTransferScreen> createState() => _FileTransferScreenState();
}

class _FileTransferScreenState extends State<FileTransferScreen> {
  final adb = AdbService.instance;
  final List<PlatformFile> _files = [];
  bool _sending = false;
  int _current = 0;
  double _progress = 0;

  Future<void> _add(FileType type) async {
    final picked = await FilePicker.pickFiles(
      type: type,
      darwinOptions: const DarwinOptions(
        assetRepresentationMode: DarwinAssetRepresentationMode.compatible,
      ),
    );
    if (picked.isEmpty) return;
    setState(() {
      for (final f in picked) {
        if (!_files.any((x) => x.name == f.name)) _files.add(f);
      }
    });
  }

  Future<void> _send() async {
    if (!adb.connected) {
      await Navigator.push(
          context, MaterialPageRoute<void>(builder: (_) => const TvAppsScreen()));
      if (!adb.connected) return;
    }
    setState(() {
      _sending = true;
      _current = 0;
      _progress = 0;
    });
    try {
      final list = <({io.File file, String name})>[];
      for (final f in _files) {
        list.add((file: await localCopy(f), name: f.name));
      }
      await adb.sendFiles(list, onProgress: (i, p) {
        if (mounted) {
          setState(() {
            _current = i;
            _progress = p;
          });
        }
      });
      if (!mounted) return;
      final n = _files.length;
      setState(() => _files.clear());
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('$n fichier(s) envoyé(s) dans Téléchargements › FRemote sur la TV ✅')));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Échec : $e')));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  IconData _icon(String name) {
    final m = mimeFor(name);
    if (m.startsWith('video')) return Icons.movie_outlined;
    if (m.startsWith('audio')) return Icons.music_note;
    if (m.startsWith('image')) return Icons.image_outlined;
    if (name.toLowerCase().endsWith('.apk')) return Icons.android;
    return Icons.insert_drive_file_outlined;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Transfert de fichiers')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Row(
              children: [
                _AddChip(icon: Icons.folder_open, label: 'Fichiers', onTap: () => _add(FileType.any)),
                _AddChip(icon: Icons.movie_outlined, label: 'Vidéos', onTap: () => _add(FileType.video)),
                _AddChip(icon: Icons.image_outlined, label: 'Images', onTap: () => _add(FileType.image)),
                _AddChip(icon: Icons.music_note, label: 'Musique', onTap: () => _add(FileType.audio)),
              ],
            ),
          ),
          Expanded(
            child: _files.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Ajoute des fichiers puis appuie sur Envoyer.\n'
                        'Ils arrivent sur la TV dans Téléchargements › FRemote.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white60),
                      ),
                    ),
                  )
                : ListView.builder(
                    itemCount: _files.length,
                    itemBuilder: (context, i) {
                      final f = _files[i];
                      final sendingThis = _sending && i == _current;
                      return ListTile(
                        leading: Icon(_icon(f.name), color: Colors.pinkAccent),
                        title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: sendingThis
                            ? LinearProgressIndicator(value: _progress)
                            : (f.lengthSync() != null
                                ? Text('${(f.lengthSync()! / 1048576).toStringAsFixed(1)} Mo')
                                : null),
                        trailing: _sending
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.close),
                                onPressed: () => setState(() => _files.removeAt(i)),
                              ),
                      );
                    },
                  ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton.icon(
                  onPressed: _files.isEmpty || _sending ? null : _send,
                  icon: _sending
                      ? const SizedBox(
                          width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.send),
                  label: Text(_sending
                      ? 'Envoi ${_current + 1}/${_files.length}…'
                      : 'Envoyer (${_files.length})'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AddChip extends StatelessWidget {
  const _AddChip({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12)),
            onPressed: onTap,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [Icon(icon), const SizedBox(height: 4), Text(label, style: const TextStyle(fontSize: 11))],
            ),
          ),
        ),
      );
}
