import 'package:flutter/material.dart' hide Text;

import '../protocol/autres_tv.dart';
import '../services/vibre.dart';
import '../services/app_state.dart';
import '../services/models.dart';
import 'apk_install.dart';
import 'tv_apps_screen.dart';
import 'i18n_text.dart';
import '../services/i18n.dart';
import 'palette.dart';

class AppsTab extends StatelessWidget {
  const AppsTab({super.key});

  static const _palette = [
    0xFF4F8CFF, 0xFFE91E63, 0xFF00BFA5, 0xFFFF9800, 0xFF9C27B0, 0xFF607D8B,
  ];

  /// Apps connues : un toucher remplit le nom et le lien.
  static const _connues = [
    ('Hulu', 'https://www.hulu.com'), ('Max', 'https://play.max.com'), ('Sling', 'https://watch.sling.com'),
    ('Spectrum TV', 'https://watch.spectrum.net'), ('The Roku Channel', 'https://therokuchannel.roku.com'),
    ('TED', 'https://www.ted.com'), ('Tubi', 'https://tubitv.com'), ('Pluto TV', 'https://pluto.tv'),
    ('Apple TV', 'https://tv.apple.com'), ('Paramount+', 'https://www.paramountplus.com'), ('Crunchyroll', 'https://www.crunchyroll.com'),
    ('Dailymotion', 'https://www.dailymotion.com'), ('Deezer', 'https://www.deezer.com'), ('ARTE', 'https://www.arte.tv'),
    ('France.tv', 'https://www.france.tv'), ('Molotov', 'https://www.molotov.tv'), ('RMC BFM Play', 'https://www.rmcbfmplay.com'), //
  ];

  Future<void> _addApp(BuildContext context) async {
    final name = TextEditingController();
    final link = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ajouter une app'),
        content: SingleChildScrollView(child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: 6,
              children: [
                for (final (nom, lien) in _connues)
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(nom),
                    onPressed: () {
                      name.text = nom;
                      link.text = lien;
                    },
                  ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: name,
              decoration: InputDecoration(labelText: tr('Nom (ex. Canal+)')),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: link,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: tr('Lien (ex. https://… ou appli://)'),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'La TV ouvre l\'app qui gère ce lien. Les liens peuvent varier selon les apps installées.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Ajouter')),
        ],
      ),
    );
    if (ok == true && name.text.trim().isNotEmpty && link.text.trim().isNotEmpty) {
      final app = AppState.instance;
      app.addApp(TvApp(
        name: name.text.trim(),
        link: link.text.trim(),
        color: _palette[app.apps.length % _palette.length],
      ));
    }
  }

  Future<void> _remove(BuildContext context, TvApp tvApp) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Retirer ${tvApp.name} ?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Retirer')),
        ],
      ),
    );
    if (ok == true) AppState.instance.removeApp(tvApp);
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: AppState.instance, builder: (context, _) => _contenu(context));

  Widget _contenu(BuildContext context) {
    final app = AppState.instance;
    final marque = app.active?.marque ?? MarqueTv.google;
    // Samsung, LG, Roku, Fire TV : la TV donne elle-même la liste de ses apps.
    final conn = app.connection;
    final surTv = conn is AutreTv ? conn.catalogue : const <AppTv>[];
    final android = marque == MarqueTv.google || marque == MarqueTv.fire;
    return CustomScrollView(
      slivers: [
        if (android) SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: () => Navigator.push(context,
                        MaterialPageRoute<void>(builder: (_) => const TvAppsScreen())),
                    icon: const Icon(Icons.tv),
                    label: const Text('Apps installées'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: () => pickAndInstallApk(context),
                    icon: const Icon(Icons.android),
                    label: const Text('Installer un APK'),
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          sliver: SliverGrid.count(
            crossAxisCount: 3,
            mainAxisSpacing: 14,
            crossAxisSpacing: 14,
            childAspectRatio: 0.95,
            children: [
              for (final (i, a) in surTv.indexed)
                _AppTile(
                  app: TvApp(name: a.nom, link: 'app:${a.id}', color: _palette[i % _palette.length]),
                  onTap: () {
                    Vibre.lightImpact();
                    app.launch('app:${a.id}');
                  },
                  onLongPress: () {},
                ),
              if (surTv.isEmpty) for (final a in app.apps)
                _AppTile(
                  app: a,
                  onTap: () {
                    Vibre.lightImpact();
                    app.launch(a.link);
                  },
                  onLongPress: () => _remove(context, a),
                ),
              if (surTv.isEmpty) _AddTile(onTap: () => _addApp(context)),
            ],
          ),
        ),
        if (surTv.isEmpty) SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Column(
              children: [
                 Text(
                  'Appui long sur une app pour la retirer.',
                  style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
                ),
                TextButton(onPressed: app.resetApps, child: const Text('Remettre la liste par défaut')),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _AppTile extends StatelessWidget {
  const _AppTile({required this.app, required this.onTap, required this.onLongPress});

  final TvApp app;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final color = Color(app.color);
    return Material(
      color: AppColors.card(context),
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircleAvatar(
              radius: 26,
              backgroundColor: color,
              child: Text(
                app.name.characters.first.toUpperCase(),
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white),
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(app.name,
                  maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddTile extends StatelessWidget {
  const _AddTile({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side:  BorderSide(color: AppColors.faint(context)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: const Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [Icon(Icons.add, size: 32), SizedBox(height: 6), Text('Ajouter')],
        ),
      ),
    );
  }
}
