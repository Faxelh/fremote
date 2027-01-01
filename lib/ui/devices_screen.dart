import 'package:flutter/material.dart' hide Text;

import '../protocol/autres_tv.dart';
import '../services/app_state.dart';
import '../services/discovery.dart';
import '../services/models.dart';
import '../services/saisie_mac.dart';
import 'pairing_dialog.dart';
import 'i18n_text.dart';
import 'marques_screen.dart';
import '../services/i18n.dart';

class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key});

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  final app = AppState.instance;
  final discovery = TvDiscovery();

  @override
  void initState() {
    super.initState();
    discovery.start();
  }

  @override
  void dispose() {
    discovery.stop();
    super.dispose();
  }

  Future<void> _pair(TvDevice tv) async {
    final ok = await showPairingDialog(context, tv);
    if (ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${tv.name} est appairée ✅')),
      );
      Navigator.pop(context);
    }
  }

  Future<void> _addManual() async {
    // Le début de l'adresse est prérempli avec celui du téléphone :
    // il n'y a souvent que le dernier nombre à taper.
    final prefixes = await TvDiscovery.localPrefixes();
    if (!mounted) return;
    final name = TextEditingController();
    final ip = TextEditingController(text: prefixes.isNotEmpty ? prefixes.first : '');
    ip.selection = TextSelection.collapsed(offset: ip.text.length);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ajouter par adresse IP'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: name, decoration: InputDecoration(labelText: tr('Nom (facultatif)'))),
            const SizedBox(height: 8),
            TextField(
              controller: ip,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [SaisieIp()],
              decoration: InputDecoration(labelText: tr('Adresse IP (ex. 192.168.1.25)')),
            ),
            const SizedBox(height: 8),
            const Text(
              'Sur la TV : Paramètres › Réseau et Internet › ton Wi‑Fi › Adresse IP.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 6),
            const Text(
              'La TV affiche une longue adresse avec des « : » ? Elle ne sert pas ici : ferme et touche Balayer le Wi‑Fi.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Continuer')),
        ],
      ),
    );
    // Un point resté à la fin suffisait à rendre l'adresse introuvable.
    final host = ip.text.trim().replaceAll(RegExp(r'^\.+|\.+$'), '');
    if (ok != true || host.isEmpty || !mounted) return;

    // On vérifie que la TV répond avant d'enchaîner sur l'appairage.
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
            SizedBox(width: 16),
            Expanded(child: Text('Vérification de l\'adresse…')),
          ],
        ),
      ),
    );
    final found = await TvDiscovery.check(host);
    if (mounted) Navigator.pop(context);
    if (!mounted) return;
    if (found == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(trf('Aucune TV ne répond à {ip}. Vérifie l\'adresse et le Wi‑Fi.', {'ip': host})),
      ));
      return;
    }
    final tv = app.addOrUpdateTv(
      name: name.text.trim().isEmpty ? found.name : name.text.trim(),
      host: host,
      port: found.port,
      marque: found.marque,
    );
    await _pair(tv);
  }

  Future<void> _rename(TvDevice tv) async {
    final c = TextEditingController(text: tv.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Renommer'),
        content: TextField(controller: c, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('OK')),
        ],
      ),
    );
    if (ok == true && c.text.trim().isNotEmpty) {
      app.addOrUpdateTv(name: c.text.trim(), host: tv.host, port: tv.port);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mes TV'),
        actions: [
          IconButton(
            tooltip: tr('Relancer la recherche'),
            icon: const Icon(Icons.refresh),
            onPressed: discovery.start,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addManual,
        icon: const Icon(Icons.add),
        label: const Text('Adresse IP'),
      ),
      body: ListenableBuilder(
        listenable: app,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.only(bottom: 96),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: FilledButton.tonalIcon(
                onPressed: () async {
                  await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const MarquesScreen()));
                },
                icon: const Icon(Icons.apps),
                label: const Text('Choisir ma marque'),
              ),
            ),
            if (app.tvs.isNotEmpty) const _Header('Enregistrées'),
            for (final tv in app.tvs)
              ListTile(
                leading: Icon(
                  Icons.tv,
                  color: tv.id == app.activeId
                      ? Theme.of(context).colorScheme.primary
                      : null,
                ),
                title: Text(tv.name),
                subtitle: Text('${tv.marque == MarqueTv.google ? '' : '${tv.marque.nom} · '}${tv.host}${tv.paired ? '' : ' · ${tr('non appairée')}'}'),
                onTap: () async {
                  if (!tv.paired) {
                    await _pair(tv);
                  } else {
                    await app.selectTv(tv);
                    if (context.mounted) Navigator.pop(context);
                  }
                },
                trailing: PopupMenuButton<String>(
                  onSelected: (v) {
                    if (v == 'pair') _pair(tv);
                    if (v == 'rename') _rename(tv);
                    if (v == 'delete') app.removeTv(tv);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'pair', child: Text('Refaire l\'appairage')),
                    PopupMenuItem(value: 'rename', child: Text('Renommer')),
                    PopupMenuItem(value: 'delete', child: Text('Supprimer')),
                  ],
                ),
              ),
            const _Header('Sur ce Wi‑Fi'),
            ValueListenableBuilder<double?>(
              valueListenable: discovery.progress,
              builder: (_, p, __) => p == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Balayage du Wi‑Fi… ${(p * 100).round()} %',
                              style: const TextStyle(fontSize: 12)),
                          const SizedBox(height: 6),
                          LinearProgressIndicator(value: p, minHeight: 4),
                        ],
                      ),
                    ),
            ),
            ValueListenableBuilder<String?>(
              valueListenable: discovery.error,
              builder: (_, err, __) => err == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Text(err),
                    ),
            ),
            ValueListenableBuilder<List<DiscoveredTv>>(
              valueListenable: discovery.found,
              builder: (_, list, __) {
                final fresh = list
                    .where((d) => !app.tvs.any((t) => t.host == d.host && t.paired))
                    .toList();
                if (fresh.isEmpty) {
                  return Column(
                    children: [
                      const ListTile(
                        leading: SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        title: Text('Recherche des TV…'),
                        subtitle: Text(
                            'Google TV, Android TV, Samsung, LG, Roku, Fire TV, Vizio, Whale OS, Philips, Panasonic, Toshiba, Kodi et les autres TV connectées. Le téléphone et la TV doivent être sur le même Wi‑Fi.'),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                        child: Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: discovery.scanSubnet,
                                icon: const Icon(Icons.wifi_find),
                                label: const Text('Balayer le Wi‑Fi'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _addManual,
                                icon: const Icon(Icons.keyboard),
                                label: const Text('Adresse IP'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                }
                return Column(
                  children: [
                    for (final d in fresh)
                      ListTile(
                        leading: const Icon(Icons.cast),
                        title: Text(d.name),
                        subtitle: Text(d.how.isEmpty ? d.host : '${d.host} · ${d.how}'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () async {
                          final tv = app.addOrUpdateTv(name: d.name, host: d.host, port: d.port, marque: d.marque);
                          await _pair(tv);
                        },
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(
          text.toUpperCase(),
          style: TextStyle(
            fontSize: 12,
            letterSpacing: 1.2,
            fontWeight: FontWeight.w600,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      );
}
