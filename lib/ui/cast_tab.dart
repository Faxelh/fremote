import 'dart:io';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import '../services/app_state.dart';
import '../services/cast_service.dart';
import '../services/i18n.dart';
import 'apk_install.dart';
import 'creative_screen.dart';
import 'file_transfer_screen.dart';
import 'help_screen.dart';
import 'i18n_text.dart';
import 'media_browser.dart';
import 'player_screen.dart';
import 'send_link_screen.dart';
import 'touch_screen.dart';
import 'tv_apps_screen.dart';
import 'palette.dart';

/// Accueil : lien, recopie d'écran, télécommande, diffusion créative,
/// transfert de fichiers, vidéos / musique / photos, APK, apps de la TV.
class CastTab extends StatelessWidget {
  const CastTab({super.key, required this.onOpenRemote});

  final VoidCallback onOpenRemote;

  static const _system = MethodChannel('fremote/update');

  Future<void> _mirror(BuildContext context) async {
    if (!Platform.isAndroid) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Recopier l\'écran'),
          content: Text(Platform.isWindows
              ? 'Ouvre Google Chrome, menu ⋮ › Caster, enregistrer et partager › Caster, choisis la TV, '
                  'puis Sources › Caster l\'écran.'
              : 'Apple ne permet pas de recopier l\'écran de l\'iPhone vers une Google TV '
              '(elle ne reçoit pas AirPlay). Utilise « Caster une vidéo / photo » à la place.'),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
        ),
      );
      return;
    }
    final tv = AppState.instance.active?.name ?? tr('ta TV');
    final go = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Recopier l\'écran', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              const _MirrorStep(1, 'Touche « Ouvrir la recopie » ci-dessous.'),
              _MirrorStep(2, trf('Dans la liste, touche « {tv} ». La TV affiche l\'écran du téléphone en quelques secondes.', {'tv': tv})),
              const _MirrorStep(3, 'Pour arrêter : notification « Caster » › Déconnecter, ou reviens ici.'),
              const SizedBox(height: 8),
               Text(
                'Astuce : sur Xiaomi, la vignette « Caster » est aussi dans le centre de contrôle (glisser depuis le haut).',
                style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.icon(
                  onPressed: () => Navigator.pop(ctx, true),
                  icon: const Icon(Icons.cast),
                  label: const Text('Ouvrir la recopie'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (go != true) return;
    final ok = await _system.invokeMethod<bool>('openCastSettings').catchError((Object _) => false);
    if (ok != true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Ouvre le centre de contrôle du téléphone et touche « Caster ».')));
    }
  }

  Future<void> _pick(BuildContext context, MediaKind kind) async {
    final tab = switch (kind) {
      MediaKind.video => BrowserTab.videos,
      MediaKind.audio => BrowserTab.music,
      _ => BrowserTab.images,
    };
    final picked = await openMediaBrowser(
      context,
      title: tr('Caster sur la TV'),
      action: 'Caster',
      tabs: const {BrowserTab.videos, BrowserTab.music, BrowserTab.images},
      initial: tab,
    );
    if (picked == null || picked.isEmpty || !context.mounted) return;
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PlayerScreen()));
    await CastService.instance
        .castMedia([for (final p in picked) (file: p.file, name: p.name)], null);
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
              decoration: InputDecoration(
                hintText: tr('https://…  (YouTube, mp4, m3u8, mp3…)'),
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
          if (AppState.instance.active == null)
             Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: Text('Aucune TV : menu ⋮ › Mes TV pour en ajouter une.',
                  style: TextStyle(color: AppColors.muted(context))),
            ),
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
            title: 'Caster depuis un lien',
            subtitle: 'YouTube, vidéo ou musique en ligne',
            colors: const [Color(0xFF3D7BFF), Color(0xFFFF7A6B)],
            onTap: () => _castUrl(context),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _Wide(
                  icon: Icons.send_to_mobile,
                  color: const Color(0xFF4F8CFF),
                  label: 'Envoyer à la TV',
                  onTap: () => Navigator.push(context,
                      MaterialPageRoute<void>(builder: (_) => const SendLinkScreen()))),
              _Wide(icon: Icons.settings_remote, color: const Color(0xFFFF7A50), label: 'Télécommande',
                  onTap: onOpenRemote),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _Wide(
                icon: Icons.auto_awesome,
                color: const Color(0xFFE53935),
                label: 'Diffusion créative',
                onTap: () => Navigator.push(
                    context, MaterialPageRoute<void>(builder: (_) => const CreativeScreen())),
              ),
              _Wide(
                icon: Icons.touch_app,
                color: const Color(0xFF8E6CFF),
                label: 'Écran tactile',
                onTap: () => Navigator.push(context,
                    MaterialPageRoute<void>(builder: (_) => const TouchScreen())),
              ),
            ],
          ),
          if (!Platform.isIOS) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                _Wide(
                  icon: Icons.cast_connected,
                  color: const Color(0xFF2EA86A),
                  label: 'Recopier l\'écran',
                  onTap: () => _mirror(context),
                ),
                _Wide(
                  icon: Icons.drive_file_move_outline,
                  color: const Color(0xFF6C7A8E),
                  label: 'Transfert de fichiers',
                  onTap: () => openFileTransfer(context),
                ),
              ],
            ),
          ],
          if (Platform.isIOS) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                _Wide(
                  icon: Icons.drive_file_move_outline,
                  color: const Color(0xFF6C7A8E),
                  label: 'Transfert de fichiers',
                  onTap: () => openFileTransfer(context),
                ),
                _Wide(
                  icon: Icons.help_outline,
                  color: const Color(0xFF4F8CFF),
                  label: 'Centre d\'aide',
                  onTap: () => Navigator.push(context,
                      MaterialPageRoute<void>(builder: (_) => const HelpScreen())),
                ),
              ],
            ),
          ],
          const SizedBox(height: 18),
          const _Section('Caster des fichiers'),
          Row(
            children: [
              _Tile(icon: Icons.movie_outlined, label: 'Vidéo', onTap: () => _pick(context, MediaKind.video)),
              _Tile(icon: Icons.music_note_outlined, label: 'Audio', onTap: () => _pick(context, MediaKind.audio)),
              _Tile(icon: Icons.photo_outlined, label: 'Photo', onTap: () => _pick(context, MediaKind.photo)),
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
          const _Section('Centre d\'aide'),
          _BigCard(
            icon: Icons.menu_book,
            title: 'Guide et questions fréquentes',
            subtitle: 'Connexion, clavier, Assistant, APK…',
            colors: const [Color(0xFF7986CB), Color(0xFFB39DDB)],
            onTap: () => Navigator.push(
                context, MaterialPageRoute<void>(builder: (_) => const HelpScreen())),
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
          color: AppColors.card(context),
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
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(label, maxLines: 1, style: const TextStyle(fontSize: 13)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Wide extends StatelessWidget {
  const _Wide({required this.icon, required this.color, required this.label, required this.onTap});
  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Material(
          color: AppColors.card(context),
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: color, size: 22),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        label,
                        maxLines: 1,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MirrorStep extends StatelessWidget {
  const _MirrorStep(this.n, this.text);
  final int n;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(radius: 12, child: Text('$n', style: const TextStyle(fontSize: 12))),
            const SizedBox(width: 10),
            Expanded(child: Text(text)),
          ],
        ),
      );
}
