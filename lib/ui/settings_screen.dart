import 'package:flutter/material.dart';

import '../services/app_state.dart';
import '../services/updater.dart';
import 'devices_screen.dart';
import 'help_screen.dart';
import 'update_ui.dart';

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
          decoration: const InputDecoration(helperText: 'Nom affiché par la TV pour ce téléphone'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('OK')),
        ],
      ),
    );
    if (ok == true) await app.setDeviceName(c.text);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    return ListenableBuilder(
      listenable: app,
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
