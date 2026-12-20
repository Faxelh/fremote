import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../services/cast_service.dart';
import 'apk_install.dart';
import 'player_screen.dart';
import 'tv_apps_screen.dart';

/// Onglet « Caster » : lien, vidéos, musique, photos, APK, apps de la TV.
class CastTab extends StatelessWidget {
  const CastTab({super.key});

  static const _compat = DarwinOptions(
    assetRepresentationMode: DarwinAssetRepresentationMode.compatible,
  );

  Future<void> _pick(BuildContext context, MediaKind kind) async {
    final type = switch (kind) {
      MediaKind.video => FileType.video,
      MediaKind.audio => FileType.audio,
      _ => FileType.image,
    };
    List<PlatformFile> files;
    try {
      files = await FilePicker.pickFiles(type: type, darwinOptions: _compat);
    } catch (e) {
      if (kind == MediaKind.audio) {
        // Sur iPhone la musique peut aussi venir de l'app Fichiers.
        files = await FilePicker.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['mp3', 'm4a', 'aac', 'wav', 'flac', 'ogg'],
        );
      } else {
        rethrow;
      }
    }
    if (files.isEmpty || !context.mounted) return;
    final service = CastService.instance;
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PlayerScreen()));
    await service.castFiles(files, kind);
  }

  Future<void> _castUrl(BuildContext context) async {
    final c = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Caster un lien'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: c,
              autofocus: true,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(
                hintText: 'https://…  (YouTube, mp4, m3u8, mp3…)',
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Les liens YouTube s\'ouvrent dans l\'app YouTube de la TV. '
              'Les liens directs vers une vidéo ou une musique sont lus par le lecteur Cast.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Caster')),
        ],
      ),
    );
    if (url == null || url.trim().isEmpty || !context.mounted) return;
    final service = CastService.instance;
    final yt = url.contains('youtube.com') || url.contains('youtu.be');
    if (!yt) {
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PlayerScreen()));
    }
    await service.castUrl(url);
    if (yt && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Ouverture dans YouTube sur la TV…')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = CastService.instance;
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          if (service.current != null)
            Card(
              color: Theme.of(context).colorScheme.primaryContainer,
              child: ListTile(
                leading: Icon(service.playing ? Icons.play_circle : Icons.pause_circle),
                title: Text(service.current!.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: const Text('En cours sur la TV'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                    context, MaterialPageRoute<void>(builder: (_) => const PlayerScreen())),
              ),
            ),
          _BigCard(
            icon: Icons.link,
            title: 'Caster un lien',
            subtitle: 'YouTube, vidéo ou musique en ligne',
            colors: const [Color(0xFF3D7BFF), Color(0xFFFF7A6B)],
            onTap: () => _castUrl(context),
          ),
          const SizedBox(height: 18),
          const _Section('Fichiers du téléphone'),
          Row(
            children: [
              _Tile(icon: Icons.movie_outlined, label: 'Vidéos', onTap: () => _pick(context, MediaKind.video)),
              _Tile(icon: Icons.music_note_outlined, label: 'Musique', onTap: () => _pick(context, MediaKind.audio)),
              _Tile(icon: Icons.photo_outlined, label: 'Photos', onTap: () => _pick(context, MediaKind.photo)),
            ],
          ),
          const SizedBox(height: 18),
          const _Section('Gérer la TV'),
          Row(
            children: [
              _Tile(
                icon: Icons.android,
                label: 'Installer un APK',
                onTap: () => pickAndInstallApk(context),
              ),
              _Tile(
                icon: Icons.apps,
                label: 'Apps de la TV',
                onTap: () => Navigator.push(
                    context, MaterialPageRoute<void>(builder: (_) => const TvAppsScreen())),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Text(
            'Le téléphone et la TV doivent être sur le même Wi‑Fi. '
            'Garde FRemote ouvert pendant la lecture d\'un fichier du téléphone.',
            style: TextStyle(fontSize: 12, color: Colors.white54),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8, left: 2),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
      );
}

class _BigCard extends StatelessWidget {
  const _BigCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.colors,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final List<Color> colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(gradient: LinearGradient(colors: colors)),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
            child: Row(
              children: [
                Icon(icon, size: 34, color: Colors.white),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w600, color: Colors.white)),
                      Text(subtitle, style: const TextStyle(color: Colors.white70)),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: Colors.white),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Material(
          color: const Color(0xFF1A1C22),
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: SizedBox(
              height: 96,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 30, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(height: 8),
                  Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
