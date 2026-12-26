import 'dart:io';

import 'package:flutter/material.dart' hide Text;

import '../services/app_state.dart';
import '../services/i18n.dart';
import '../services/saisie_mac.dart';
import 'i18n_text.dart';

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
    adb.loadPort().then((_) {
      if (!adb.connected && adb.status != AdbStatus.connecting) adb.connect();
    });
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

  Future<void> _editPort() async {
    final c = TextEditingController(text: '${adb.port}');
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Port ADB'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: c,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            const Text(
              'Débogage sans fil : le port affiché sous « Adresse IP et port » (ex. 35449). '
              'Il change à chaque activation. ADB classique : 5555.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, int.tryParse(c.text.trim())),
              child: const Text('OK')),
        ],
      ),
    );
    if (v != null && v > 0 && v < 65536) await adb.setPort(v);
  }

  Future<void> _pairDialog() async {
    final tvHost = AppState.instance.active?.host ?? '';
    final hostC = TextEditingController(text: tvHost);
    final portC = TextEditingController();
    final codeC = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Associer avec un code'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Sur la TV : Débogage sans fil › « Associer l\'appareil avec un code d\'association ». '
                'Recopie l\'adresse, le port et le code affichés.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: hostC,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [SaisieIp()],
              decoration: InputDecoration(labelText: tr('Adresse IP')),
              ),
              TextField(
                controller: portC,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: tr('Port d\'association')),
              ),
              TextField(
                controller: codeC,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: InputDecoration(labelText: tr('Code d\'association (6 chiffres)')),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Associer')),
        ],
      ),
    );
    final pairPort = int.tryParse(portC.text.trim());
    if (ok != true || pairPort == null || codeC.text.trim().isEmpty) return;
    final done = await adb.pair(hostC.text.trim(), pairPort, codeC.text.trim());
    if (!mounted) return;
    if (done) {
      _snack(tr('Association réussie ✅ Indique maintenant le port de connexion, puis Connecter.'));
      await _editPort();
      if (mounted) await adb.connect();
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
            'La TV affiche « Autoriser le débogage ? ». Coche « Toujours autoriser » puis choisis Autoriser.',
            textAlign: TextAlign.center,
          )
        else if (!Platform.isAndroid) ...[
          const Text(
            'Pour installer des APK, transférer des fichiers et gérer les apps, Fremote utilise le débogage de la TV.',
          ),
          const SizedBox(height: 12),
          Text(
            Platform.isWindows
                ? 'Sur ordinateur, Fremote utilise l\'ADB classique, sur le port 5555 :'
                : 'Sur iPhone, Apple ne permet pas l\'association par code du « Débogage sans fil ». '
                    'Il faut donc l\'ADB classique, sur le port 5555 :',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          const _Step(1, 'Sur la TV : Paramètres › Système › À propos, clique 7 fois sur « Build ».'),
          const _Step(2, 'Options pour les développeurs : active « Débogage USB ».'),
          const _Step(3,
              'Si ta TV propose « Débogage ADB réseau » ou « ADB over network », active-le : le port est alors 5555.'),
          const _Step(4,
              'Sinon, ouvre Fremote sur un téléphone Android, connecte-toi à la TV, puis utilise « Activer l\'ADB classique ». Cet appareil pourra se connecter ensuite.'),
          const SizedBox(height: 8),
          const Text(
            'Ici, le port est toujours 5555.',
            style: TextStyle(fontSize: 12),
          ),
        ] else ...[
          const Text(
            'Pour installer des APK, transférer des fichiers et gérer les apps, Fremote utilise le débogage ADB de la TV. À faire une seule fois :',
          ),
          const SizedBox(height: 12),
          const _Step(1, 'Sur la TV : Paramètres › Système › À propos, clique 7 fois sur « Build ».'),
          const _Step(2, 'Système › Options pour les développeurs : active « Débogage USB » puis « Débogage sans fil ».'),
          const _Step(3, 'Ouvre « Débogage sans fil » › « Associer l\'appareil avec un code », puis appuie sur « Associer avec un code » ici.'),
          const _Step(4, 'Indique le port affiché sous « Adresse IP et port » (ex. 35449) et appuie sur Connecter.'),
        ],
        if (adb.status == AdbStatus.error && adb.message != null) ...[
          const SizedBox(height: 12),
          Text(adb.message!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            leading: const Icon(Icons.settings_ethernet),
            title: Text('${AppState.instance.active?.host ?? '?'} : ${adb.port}'),
            subtitle: const Text('Adresse et port de connexion ADB'),
            trailing: const Icon(Icons.edit),
            onTap: _editPort,
          ),
        ),
        const SizedBox(height: 12),
        if (Platform.isAndroid)
          OutlinedButton.icon(
            onPressed: connecting || waiting ? null : _pairDialog,
            icon: const Icon(Icons.qr_code_2),
            label: const Text('Associer avec un code'),
          ),
        if (Platform.isAndroid) const SizedBox(height: 8),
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
            if (adb.connected) ...[
              IconButton(
                tooltip: tr('Actualiser'),
                icon: const Icon(Icons.refresh),
                onPressed: adb.refreshApps,
              ),
              if (Platform.isAndroid)
                PopupMenuButton<String>(
                  onSelected: (v) async {
                    if (v == 'legacy') {
                      final ok = await adb.enableLegacyPort();
                      _snack(ok
                          ? tr('ADB classique activé sur la TV (port 5555) : ton iPhone peut maintenant se connecter.')
                          : tr('Impossible d\'activer l\'ADB classique sur cette TV.'));
                    }
                    if (v == 'disconnect') adb.disconnect();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'legacy', child: Text('Activer l\'ADB classique (iPhone)')),
                    PopupMenuItem(value: 'disconnect', child: Text('Se déconnecter')),
                  ],
                ),
            ],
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
                ? const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 12),
                        Text('Lecture des apps de la TV…'),
                      ],
                    ),
                  )
                : adb.apps.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.apps_outage, size: 48),
                              const SizedBox(height: 12),
                              Text(adb.message ?? 'Aucune app trouvée.', textAlign: TextAlign.center),
                              const SizedBox(height: 12),
                              FilledButton.icon(
                                onPressed: () async {
                                  adb.disconnect();
                                  if (await adb.connect()) await adb.refreshApps();
                                },
                                icon: const Icon(Icons.refresh),
                                label: const Text('Réessayer'),
                              ),
                            ],
                          ),
                        ),
                      )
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
                            tooltip: tr('Ouvrir'),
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
