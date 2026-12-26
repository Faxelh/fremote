import 'dart:io';

import 'package:flutter/material.dart' hide Text;

import '../services/app_state.dart';
import '../services/appearance.dart';
import '../services/updater.dart';
import '../services/vibre.dart';
import 'devices_screen.dart';
import 'help_screen.dart';
import 'hors_wifi_screen.dart';
import 'nos_applis_screen.dart';
import '../services/hors_wifi.dart';
import 'update_ui.dart';
import 'i18n_text.dart';
import '../services/i18n.dart';
import 'palette.dart';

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

  Future<void> _pickTheme(BuildContext context) async {
    final look = AppearanceService.instance;
    final m = await showDialog<ThemeMode>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Thème'),
        children: [
          for (final e in const [
            (ThemeMode.dark, 'Sombre', Icons.dark_mode_outlined),
            (ThemeMode.light, 'Clair', Icons.light_mode_outlined),
            (ThemeMode.system, 'Comme le téléphone', Icons.phone_iphone),
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, e.$1),
              child: Row(
                children: [
                  Icon(look.mode == e.$1 ? Icons.radio_button_checked : Icons.radio_button_off,
                      size: 20),
                  const SizedBox(width: 12),
                  Icon(e.$3, size: 20),
                  const SizedBox(width: 10),
                  Text(e.$2, style: const TextStyle(fontSize: 17)),
                ],
              ),
            ),
        ],
      ),
    );
    if (m != null) await look.setMode(m);
  }

  Future<void> _pickIcon(BuildContext context) async {
    final look = AppearanceService.instance;
    final id = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Icône de l\'app'),
        content: SizedBox(
          width: 320,
          child: GridView.count(
            shrinkWrap: true,
            crossAxisCount: 3,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            children: [
              for (final i in AppearanceService.icons)
                GestureDetector(
                  onTap: () => Navigator.pop(ctx, i.id),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: i.id == look.icon
                                ? Theme.of(ctx).colorScheme.primary
                                : Colors.transparent,
                            width: 3,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(15),
                          child: Image.asset(i.preview, width: 62, height: 62),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(i.name, style: const TextStyle(fontSize: 11)),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
        ],
      ),
    );
    if (id == null) return;
    final err = await look.setIcon(id);
    if (err != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    } else if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Icône changée. L\'écran d\'accueil se met à jour en quelques secondes.')),
      );
    }
  }

  Future<void> _pickFont(BuildContext context) async {
    final look = AppearanceService.instance;
    await showDialog<void>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Police'),
        children: [
          for (final f in AppearanceService.fonts)
            SimpleDialogOption(
              onPressed: () {
                look.setFont(f.family);
                Navigator.pop(ctx);
              },
              child: Row(
                children: [
                  Icon(f.family == look.font ? Icons.radio_button_checked : Icons.radio_button_off,
                      size: 20),
                  const SizedBox(width: 12),
                  Text(f.name, style: TextStyle(fontFamily: f.family, fontSize: 17)),
                ],
              ),
            ),
        ],
      ),
    );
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
      listenable: Listenable.merge([app, LocaleService.instance, AppearanceService.instance]),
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
            ListTile(
              leading: const Icon(Icons.power_settings_new),
              title: const Text('Allumer sans Wi‑Fi'),
              subtitle: Text(HorsWifi.instance.pretSur
                  ? 'Prêt : la TV répond même sans Wi‑Fi.'
                  : 'Infrarouge, Bluetooth ou réveil par le réseau.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                  context, MaterialPageRoute<void>(builder: (_) => const HorsWifiScreen())),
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
            SwitchListTile(
              secondary: const Icon(Icons.swap_horiz),
              title: const Text('Partage automatique de la TV'),
              subtitle: const Text(
                  'Beaucoup de TV n\'acceptent qu\'une télécommande à la fois. '
                  'Après une minute sans action, Fremote rend la main ; il la reprend dès que tu appuies.'),
              value: app.partageAuto,
              onChanged: app.setPartageAuto,
            ),
            if (!Platform.isWindows) SwitchListTile(
              secondary: const Icon(Icons.vibration),
              title: const Text('Vibration des touches'),
              subtitle: const Text('Un petit retour sous le doigt à chaque appui.'),
              value: Vibre.actif,
              onChanged: app.setVibration,
            ),
            if (!Platform.isWindows) SwitchListTile(
              secondary: const Icon(Icons.volume_up_outlined),
              title: const Text('Boutons de volume → TV'),
              subtitle: Text(app.connection == null
                  ? 'Connecte-toi à une TV pour que les boutons agissent sur elle.'
                  : (app.connection!.volumeMax > 0
                      ? 'Volume de la TV : ${app.connection!.volume} / ${app.connection!.volumeMax}'
                      : 'Les boutons de volume du téléphone règlent le volume de la TV.')),
              value: app.volumeKeys,
              onChanged: app.setVolumeKeys,
            ),
            if (Platform.isIOS)
              Padding(
                padding: const EdgeInsets.fromLTRB(72, 0, 16, 8),
                child: Text(
                  app.volumeKeys && app.active != null
                      ? 'Surveillance active. iOS ne donne pas les touches aux apps : Fremote suit le volume du téléphone, '
                          'qu\'il peut ramener à mi-course pour garder de la marge. Il est remis comme avant quand tu quittes l\'app.'
                      : 'En veille : choisis une TV pour que les boutons de volume agissent sur elle.',
                  style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
                ),
              ),
            const Divider(),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text('Apparence', style: TextStyle(fontWeight: FontWeight.w600)),
            ),
            ListTile(
              leading: const Icon(Icons.brightness_6_outlined),
              title: const Text('Thème'),
              subtitle: Text(AppearanceService.instance.modeName),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _pickTheme(context),
            ),
            if (!Platform.isWindows) ListTile(
              leading: const Icon(Icons.apps_outlined),
              title: const Text('Icône de l\'app'),
              subtitle: Text(AppearanceService.instance.iconName),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _pickIcon(context),
            ),
            ListTile(
              leading: const Icon(Icons.palette_outlined),
              title: const Text('Couleur'),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    for (final c in AppearanceService.accents)
                      GestureDetector(
                        onTap: () => AppearanceService.instance.setAccent(c),
                        child: CircleAvatar(
                          radius: 16,
                          backgroundColor: Color(c),
                          child: AppearanceService.instance.accent == c
                              ? const Icon(Icons.check, size: 18, color: Colors.white)
                              : null,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.font_download_outlined),
              title: const Text('Police'),
              subtitle: Text(AppearanceService.instance.fontName),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _pickFont(context),
            ),
            ListTile(
              leading: const Icon(Icons.format_size),
              title: const Text('Taille du texte'),
              subtitle: Slider(
                value: AppearanceService.instance.textScale,
                min: 0.85,
                max: 1.3,
                divisions: 9,
                label: '${(AppearanceService.instance.textScale * 100).round()} %',
                onChanged: AppearanceService.instance.setTextScale,
              ),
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
              subtitle: Text('Fremote ${Updater.currentVersion} · ${Updater.auteur}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                  context, MaterialPageRoute<void>(builder: (_) => const UpdateScreen())),
            ),
            ListTile(
              leading: const Icon(Icons.widgets_outlined),
              title: const Text('Nos applications'),
              subtitle: const Text('Cinevo, Fremote, Music, Nyx Downloader'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                  context, MaterialPageRoute<void>(builder: (_) => const NosApplisScreen())),
            ),
            ListTile(
              leading: const Icon(Icons.help_outline),
              title: const Text('Centre d\'aide'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                  context, MaterialPageRoute<void>(builder: (_) => const HelpScreen())),
            ),
            const SizedBox(height: 24),
             Center(
              child: Text('Fremote ${Updater.currentVersion} · ${Updater.auteur}',
                  style: TextStyle(color: AppColors.faint(context), fontSize: 12)),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}
