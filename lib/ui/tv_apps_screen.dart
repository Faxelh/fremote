import 'package:flutter/material.dart';

import '../services/adb_service.dart';
import 'apk_install.dart';

/// Apps installées sur la TV : ouvrir, arrêter, désinstaller (via ADB).
class TvAppsScreen extends StatefulWidget {
  const TvAppsScreen({super.key});

  @override
  State<TvAppsScreen> createState() => _TvAppsScreenState();
}

class _TvAppsScreenState extends State<TvAppsScreen> {
  final adb = AdbService.instance;

  @override
  void initState() {
    super.initState();
    if (!adb.connected && adb.status != AdbStatus.connecting) adb.connect();
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _actions(TvAppInfo app) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(app.label, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(app.package),
            ),
            ListTile(
              leading: const Icon(Icons.play_arrow),
              title: const Text('Ouvrir sur la TV'),
              onTap: () => Navigator.pop(ctx, 'open'),
            ),
            ListTile(
              leading: const Icon(Icons.stop),
              title: const Text('Forcer l\'arrêt'),
              onTap: () => Navigator.pop(ctx, 'stop'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
              title: const Text('Désinstaller', style: TextStyle(color: Colors.redAccent)),
              onTap: () => Navigator.pop(ctx, 'uninstall'),
            ),
          ],
        ),
      ),
    );
    try {
      switch (choice) {
        case 'open':
          await adb.launch(app);
          _snack('${app.label} s\'ouvre sur la TV');
        case 'stop':
          await adb.forceStop(app);
          _snack('${app.label} arrêtée');
        case 'uninstall':
          if (!mounted) return;
          final ok = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text('Désinstaller ${app.label} ?'),
              content: const Text('L\'app et ses données seront supprimées de la TV.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Désinstaller')),
              ],
            ),
          );
          if (ok == true) {
            final done = await adb.uninstall(app);
            _snack(done ? '${app.label} désinstallée' : 'Impossible (app système ?)');
          }
      }
    } catch (e) {
      _snack('Erreur : $e');
    }
  }

  Widget _setup() {
    final waiting = adb.status == AdbStatus.waitingApproval;
    final connecting = adb.status == AdbStatus.connecting;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Icon(waiting ? Icons.tv : Icons.developer_mode, size: 56),
        const SizedBox(height: 12),
        Text(
          waiting ? 'Regarde ta TV' : 'Activer le contrôle des apps',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        if (waiting)
          const Text(
            'La TV affiche « Autoriser le débogage ? ». Coche « Toujours autoriser depuis cet ordinateur » puis choisis Autoriser.',
            textAlign: TextAlign.center,
          )
        else ...[
          const Text(
            'Pour installer des APK et gérer les apps, FRemote utilise le débogage ADB de la TV. À faire une seule fois :',
          ),
          const SizedBox(height: 12),
          const _Step(1, 'Sur la TV : Paramètres › Système › À propos.'),
          const _Step(2, 'Clique 7 fois sur « Build du système d\'exploitation Android TV » jusqu\'au message « Vous êtes développeur ».'),
          const _Step(3, 'Reviens dans Système › Options pour les développeurs et active « Débogage USB » (et « Débogage ADB réseau » s\'il existe).'),
          const _Step(4, 'Appuie sur Connecter ci-dessous puis accepte la demande sur la TV.'),
        ],
        if (adb.status == AdbStatus.error && adb.message != null) ...[
          const SizedBox(height: 12),
          Text(adb.message!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: connecting || waiting ? null : adb.connect,
          icon: connecting || waiting
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.link),
          label: Text(connecting ? 'Connexion…' : waiting ? 'En attente de la TV…' : 'Connecter'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: adb,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: const Text('Apps de la TV'),
          actions: [
            if (adb.connected)
              IconButton(
                tooltip: 'Actualiser',
                icon: const Icon(Icons.refresh),
                onPressed: adb.refreshApps,
              ),
          ],
        ),
        floatingActionButton: adb.connected
            ? FloatingActionButton.extended(
                onPressed: () => pickAndInstallApk(context),
                icon: const Icon(Icons.android),
                label: const Text('Installer un APK'),
              )
            : null,
        body: !adb.connected
            ? _setup()
            : adb.loadingApps && adb.apps.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: adb.refreshApps,
                    child: ListView.builder(
                      padding: const EdgeInsets.only(bottom: 96),
                      itemCount: adb.apps.length,
                      itemBuilder: (context, i) {
                        final app = adb.apps[i];
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor: Colors.primaries[app.package.hashCode.abs() % Colors.primaries.length],
                            child: Text(app.label.characters.first.toUpperCase(),
                                style: const TextStyle(color: Colors.white)),
                          ),
                          title: Text(app.label),
                          subtitle: Text(app.package, maxLines: 1, overflow: TextOverflow.ellipsis),
                          trailing: IconButton(
                            tooltip: 'Ouvrir',
                            icon: const Icon(Icons.play_circle_outline),
                            onPressed: () async {
                              try {
                                await adb.launch(app);
                              } catch (e) {
                                _snack('Erreur : $e');
                              }
                            },
                          ),
                          onTap: () => _actions(app),
                        );
                      },
                    ),
                  ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step(this.n, this.text);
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
