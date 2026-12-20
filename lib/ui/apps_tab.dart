import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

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

  Future<void> _addApp(BuildContext context) async {
    final name = TextEditingController();
    final link = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ajouter une app'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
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
        ),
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
  Widget build(BuildContext context) {
    final app = AppState.instance;
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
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
              for (final a in app.apps)
                _AppTile(
                  app: a,
                  onTap: () {
                    HapticFeedback.lightImpact();
                    app.launch(a.link);
                  },
                  onLongPress: () => _remove(context, a),
                ),
              _AddTile(onTap: () => _addApp(context)),
            ],
          ),
        ),
        SliverToBoxAdapter(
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
