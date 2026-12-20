import 'dart:io';

import 'package:flutter/material.dart' hide Text;

import '../services/updater.dart';
import 'i18n_text.dart';
import 'palette.dart';

/// Vérification au démarrage (une fois par jour) : propose la nouvelle version.
Future<void> checkForUpdateOnStart(BuildContext context) async {
  final updater = Updater.instance;
  final v = await updater.check();
  if (v == null || !context.mounted || await updater.isIgnored(v)) return;
  if (!context.mounted) return;
  await showUpdateDialog(context, v);
}

Future<void> showUpdateDialog(BuildContext context, AvailableVersion v) {
  return showDialog<void>(
    context: context,
    builder: (_) => _UpdateDialog(version: v),
  );
}

class _UpdateDialog extends StatelessWidget {
  const _UpdateDialog({required this.version});
  final AvailableVersion version;

  @override
  Widget build(BuildContext context) {
    final updater = Updater.instance;
    return ListenableBuilder(
      listenable: updater,
      builder: (context, _) => AlertDialog(
        title: const Text('Nouvelle version disponible'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Fremote ${version.version}',
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
              Text('Version actuelle : ${Updater.currentVersion}',
                  style:  TextStyle(fontSize: 12, color: AppColors.muted(context))),
              if (version.notes.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(version.notes),
              ],
              if (updater.downloading) ...[
                const SizedBox(height: 16),
                LinearProgressIndicator(value: updater.downloadProgress),
                const SizedBox(height: 6),
                Text(updater.downloadProgress == null
                    ? 'Ouverture de l\'installateur…'
                    : 'Téléchargement… ${((updater.downloadProgress ?? 0) * 100).round()} %'),
              ],
              if (Platform.isIOS) ...[
                const SizedBox(height: 12),
                const Text(
                  'Avec SideStore ou AltStore, la mise à jour s\'installe directement. '
                  'Sinon, télécharge l\'IPA et installe-la avec Sideloadly.',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ],
          ),
        ),
        actions: updater.downloading
            ? const []
            : [
                TextButton(
                  onPressed: () {
                    updater.ignore(version);
                    Navigator.pop(context);
                  },
                  child: const Text('Ignorer'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Plus tard'),
                ),
                if (Platform.isIOS) ...[
                  TextButton(
                    onPressed: () => updater.openDownload(version),
                    child: const Text('IPA'),
                  ),
                  FilledButton(
                    onPressed: () async {
                      final ok = await updater.openInSideStore();
                      if (!ok && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                            content: Text('SideStore / AltStore introuvable : télécharge l\'IPA.')));
                      }
                    },
                    child: const Text('SideStore'),
                  ),
                ] else
                  FilledButton(
                    onPressed: () async {
                      try {
                        final started = await updater.installAndroid(version);
                        if (!started && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                              content: Text(
                                  'Autorise Fremote à installer des applis, puis appuie de nouveau sur Installer.')));
                        }
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context)
                              .showSnackBar(SnackBar(content: Text('Échec : $e')));
                        }
                      }
                    },
                    child: const Text('Installer'),
                  ),
              ],
      ),
    );
  }
}

/// Écran « Mises à jour » : version actuelle et recherche manuelle.
class UpdateScreen extends StatelessWidget {
  const UpdateScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final updater = Updater.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('Mises à jour')),
      body: ListenableBuilder(
        listenable: updater,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Icon(Icons.system_update, size: 56),
            const SizedBox(height: 12),
            Text('Fremote ${Updater.currentVersion}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
            Text(Updater.auteur,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.muted(context))),
            if (Updater.currentBuild > 0)
              Text('Compilation ${Updater.currentBuild}',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.faint(context), fontSize: 12)),
            const SizedBox(height: 20),
            if (updater.checking)
              const Center(child: CircularProgressIndicator())
            else if (updater.available != null)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.new_releases_outlined),
                  title: Text('Version ${updater.available!.version} disponible'),
                  subtitle: const Text('Appuie pour l\'installer'),
                  onTap: () => showUpdateDialog(context, updater.available!),
                ),
              )
            else if (updater.checked && updater.error == null)
              const Text('✅ Tu as la dernière version.', textAlign: TextAlign.center)
            else if (updater.error != null)
              Text('Vérification impossible : ${updater.error}',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: updater.checking ? null : () => updater.check(force: true),
              icon: const Icon(Icons.refresh),
              label: const Text('Rechercher une mise à jour'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: updater.openReleases,
              icon: const Icon(Icons.open_in_new),
              label: const Text('Toutes les versions (GitHub)'),
            ),
            if (Platform.isIOS) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: updater.openInSideStore,
                icon: const Icon(Icons.storefront_outlined),
                label: const Text('Ajouter la source à SideStore'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
