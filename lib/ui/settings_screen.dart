import 'dart:io';

import 'package:flutter/material.dart' hide Text;

import '../services/app_state.dart';
import '../services/updater.dart';
import 'devices_screen.dart';
import 'help_screen.dart';
import 'update_ui.dart';
import 'i18n_text.dart';
import '../services/i18n.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _rename(BuildContext context) async {
    final app = AppState.instance;
    final c = TextEditingController(text: app.deviceName);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nom de l\'appareil'),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: InputDecoration(helperText: tr('Nom affiché par la TV pour ce téléphone')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('OK')),
        ],
      ),
    );
    if (ok == true) await app.setDeviceName(c.text);
  }

  Future<void> _pickLanguage(BuildContext context) async {
    final loc = LocaleService.instance;
    final code = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Langue'),
        children: [
          for (final l in languages)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, l.code),
              child: Row(
                children: [
                  Icon(l.code == loc.choice ? Icons.radio_button_checked : Icons.radio_button_off,
                      size: 20),
                  const SizedBox(width: 12),
                  Text(l.name),
                ],
              ),
            ),
        ],
      ),
    );
    if (code != null) await loc.set(code);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([app, LocaleService.instance]),
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('Réglages')),
        body: ListView(
          children: [
            ListTile(
              leading: const Icon(Icons.smartphone),
              title: const Text('Nom de l\'appareil'),
              subtitle: Text(app.deviceName),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _rename(context),
            ),
            ListTile(
              leading: const Icon(Icons.tv),
              title: const Text('Mes TV'),
              subtitle: Text(app.active?.name ?? 'Aucune'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                  context, MaterialPageRoute<void>(builder: (_) => const DevicesScreen())),
            ),
            const Divider(),
            SwitchListTile(
              secondary: const Icon(Icons.keyboard_outlined),
              title: const Text('Clavier en mode touches'),
              subtitle: Text(app.keysMode
                  ? 'Recommandé : chaque lettre est envoyée comme une touche (accents et majuscules en texte).'
                  : 'Mode texte : tout est envoyé comme texte saisi (selon les apps).'),
              value: app.keysMode,
              onChanged: app.setKeysMode,
            ),
            if (Platform.isAndroid)
              SwitchListTile(
                secondary: const Icon(Icons.volume_up_outlined),
                title: const Text('Boutons de volume → TV'),
                subtitle: const Text('Les boutons de volume du téléphone règlent le volume de la TV.'),
                value: app.volumeKeys,
                onChanged: app.setVolumeKeys,
              ),
            ListTile(
              leading: const Icon(Icons.translate),
              title: const Text('Langue'),
              subtitle: Text(languages
                  .firstWhere((l) => l.code == LocaleService.instance.choice,
                      orElse: () => languages.first)
                  .name),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _pickLanguage(context),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.system_update),
              title: const Text('Mises à jour'),
              subtitle: Text(Updater.currentVersion),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                  context, MaterialPageRoute<void>(builder: (_) => const UpdateScreen())),
            ),
            ListTile(
              leading: const Icon(Icons.help_outline),
              title: const Text('Centre d\'aide'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                  context, MaterialPageRoute<void>(builder: (_) => const HelpScreen())),
            ),
            const SizedBox(height: 24),
            const Center(
              child: Text('FRemote · par Faxel Kwadio',
                  style: TextStyle(color: Colors.white38, fontSize: 12)),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}
