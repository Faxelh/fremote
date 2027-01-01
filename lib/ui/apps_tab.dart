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

class AppsTab extends StatefulWidget {
  const AppsTab({super.key});

  @override
  State<AppsTab> createState() => _AppsTabState();
}

class _AppsTabState extends State<AppsTab> {
  final _recherche = TextEditingController();

  @override
  void dispose() {
    _recherche.dispose();
    super.dispose();
  }

  /// Majuscules, espaces et signes ne comptent pas : « youtube », « You Tube » et « disney+ » se trouvent.
  bool _voulu(String nom) {
    String net(String t) => t.toLowerCase().replaceAll(RegExp(r'[\s+.\-]'), '');
    return net(nom).contains(net(_recherche.text));
  }

  static const _palette = [
    0xFF4F8CFF, 0xFFE91E63, 0xFF00BFA5, 0xFFFF9800, 0xFF9C27B0, 0xFF607D8B,
  ];

  /// Apps connues : un toucher remplit le nom et le lien.
  static const _connues = [
    ('Hulu', 'https://www.hulu.com', 0xFF1CB367), ('Spectrum TV', 'https://watch.spectrum.net', 0xFF003057),
    ('Sling TV', 'https://watch.sling.com', 0xFF0A74DA), ('The Roku Channel', 'https://therokuchannel.roku.com', 0xFF662D91),
    ('TED', 'https://www.ted.com', 0xFFE62B1E), ('Apple TV', 'https://tv.apple.com', 0xFF222222),
    ('Max', 'https://play.max.com', 0xFF1B2BDB), ('Paramount+', 'https://www.paramountplus.com', 0xFF0064FF),
    ('Tubi', 'https://tubitv.com', 0xFF6A1B9A), ('Pluto TV', 'https://pluto.tv', 0xFF1A1A1A),
    ('Crunchyroll', 'https://www.crunchyroll.com', 0xFFF47521), ('Dailymotion', 'https://www.dailymotion.com', 0xFF0D47A1),
    ('Deezer', 'https://www.deezer.com', 0xFF7B2FF7), ('ARTE', 'https://www.arte.tv', 0xFFE0491B),
    ('France.tv', 'https://www.france.tv', 0xFF1E3A8A), ('Molotov', 'https://www.molotov.tv', 0xFFC9A000),
    ('RMC BFM Play', 'https://www.rmcbfmplay.com', 0xFF0B4F9E), //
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
                for (final (nom, lien, _) in _connues)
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
    final android = const {MarqueTv.google, MarqueTv.fire, MarqueTv.box}.contains(marque);
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _recherche,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: tr('Rechercher une app'),
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _recherche.text.isEmpty
                    ? null
                    : IconButton(icon: const Icon(Icons.clear), onPressed: () => setState(_recherche.clear)),
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
              ),
            ),
          ),
        ),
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
        if (marque == MarqueTv.whale) const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Text('Sur Whale OS, seuls YouTube et Netflix peuvent s\'ouvrir d\'ici. Pour les autres, passe par l\'accueil de la TV.',
                style: TextStyle(fontSize: 13)),
          ),
        ),
        if (marque == MarqueTv.kodi) const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Text('Kodi n\'ouvre pas les apps de la TV. Passe par son accueil avec la télécommande.', style: TextStyle(fontSize: 13)),
          ),
        ),
        if (const {MarqueTv.philips, MarqueTv.panasonic, MarqueTv.vestel, MarqueTv.universelle}.contains(marque)) const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Text('Sur cette TV, seuls YouTube et Netflix peuvent s\'ouvrir d\'ici, si elle le permet. Pour les autres, passe par l\'accueil de la TV.',
                style: TextStyle(fontSize: 13)),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          sliver: SliverGrid.extent(
            maxCrossAxisExtent: 230,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.75,
            children: [
              for (final (i, a) in surTv.indexed)
                if (_voulu(a.nom)) _AppTile(
                  app: TvApp(name: a.nom, link: 'app:${a.id}', color: _palette[i % _palette.length]),
                  onTap: () {
                    Vibre.lightImpact();
                    app.launch('app:${a.id}');
                  },
                  onLongPress: () {},
                ),
              if (surTv.isEmpty) for (final a in app.apps)
                if (_voulu(a.name)) _AppTile(
                  app: a,
                  onTap: () {
                    Vibre.lightImpact();
                    app.launch(a.link);
                  },
                  onLongPress: () => _remove(context, a),
                ),
              if (surTv.isEmpty && _recherche.text.isEmpty) _AddTile(onTap: () => _addApp(context)),
            ],
          ),
        ),
        if (surTv.isEmpty) ...[
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Text('Encore plus d\'apps', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Elles s\'ouvrent si elles sont installées sur la TV. Appui long : l\'app rejoint ta liste.',
                style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            sliver: SliverGrid.extent(
              maxCrossAxisExtent: 230,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.75,
              children: [
                for (final (nom, lien, couleur) in _connues)
                  if (_voulu(nom) && !app.apps.any((a) => a.link == lien || a.name == nom))
                    _AppTile(
                      app: TvApp(name: nom, link: lien, color: couleur),
                      onTap: () {
                        Vibre.lightImpact();
                        app.launch(lien);
                      },
                      onLongPress: () => app.addApp(TvApp(name: nom, link: lien, color: couleur)),
                    ),
              ],
            ),
          ),
        ],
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
    // Fond clair : texte sombre.
    final encre = color.computeLuminance() > 0.55 ? Colors.black : Colors.white;
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Center(
            child: Text(
              app.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 20, height: 1.1, fontWeight: FontWeight.w800, color: encre),
            ),
          ),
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
