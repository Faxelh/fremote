import 'package:flutter/material.dart' hide Text;

import '../protocol/autres_tv.dart';
import '../services/app_state.dart';
import '../services/discovery.dart';
import 'fiche_tv_screen.dart';
import 'hors_wifi_screen.dart';
import 'i18n_text.dart';
import 'pairing_dialog.dart';
import 'palette.dart';

/// Une marque : son nom en couleur, ce que Fremote sait en faire et ce qu'il faut préparer sur la TV.
class _Marque {
  const _Marque(this.nom, this.fond, this.types, this.aide, {this.encre = Colors.white});
  final String nom;
  final Color fond;
  final Color encre;
  final Set<MarqueTv> types;
  final String aide;
}

const _google = 'Allume la TV et garde‑la sur le même Wi‑Fi que cet appareil. Un code s\'affichera sur l\'écran : tu le recopies ici.';

const _directe = 'Allume la TV et garde‑la sur le même Wi‑Fi. Fremote la trouve seul, sans code. Les modèles sous Google TV ou Fire TV se trouvent aussi ici.';
const _inconnue = 'Toute TV connectée, même si son système n\'est pas dans la liste : volume, photos, vidéos, YouTube et Netflix. Pour les flèches, ajoute l\'infrarouge ou le Bluetooth.';
const _whale = 'TV sous Whale OS, allumée et sur le même Wi‑Fi. Fremote la trouve seul, sans code. Ne recopie pas l\'adresse avec des « : » affichée par la TV : si besoin, touche Balayer le Wi‑Fi.';
const _smart = 'Google TV ou Whale OS : garde la TV allumée sur le même Wi‑Fi, Fremote la trouve seul. Ne recopie pas l\'adresse avec des « : » affichée par la TV : si besoin, touche Balayer le Wi‑Fi. Les autres modèles se pilotent en infrarouge, avec un téléphone Android qui en a un.';

const _marques = [
  _Marque('SAMSUNG', Color(0xFF1428A0), {MarqueTv.samsung},
      'TV de 2016 ou plus récente, allumée et sur le même Wi‑Fi. Elle demandera ton accord : choisis « Autoriser » avec sa télécommande.'),
  _Marque('LG', Color(0xFFA50034), {MarqueTv.lg},
      'TV webOS, allumée et sur le même Wi‑Fi. Elle demandera ton accord : accepte avec sa télécommande.'),
  _Marque('SONY', Color(0xFF111111), {MarqueTv.google, MarqueTv.universelle}, _google),
  _Marque('TCL', Color(0xFFE2231A), {MarqueTv.google, MarqueTv.roku}, _google),
  _Marque('Hisense', Color(0xFF00A79D), {MarqueTv.google, MarqueTv.roku, MarqueTv.fire, MarqueTv.universelle}, _directe),
  _Marque('Roku', Color(0xFF662D91), {MarqueTv.roku},
      'Rien à accepter. Si elle refuse : Paramètres › Système › Paramètres système avancés › Contrôle par des applis mobiles.'),
  _Marque('Fire TV', Color(0xFFF08A00), {MarqueTv.fire},
      'Active d\'abord : Paramètres › Ma Fire TV › Options pour les développeurs › Débogage ADB.'),
  _Marque('VIZIO', Color(0xFF30343B), {MarqueTv.vizio}, 'TV SmartCast, sur le même Wi‑Fi. Elle affichera un code à quatre chiffres.'),
  _Marque('Android TV', Color(0xFF3DBB61), {MarqueTv.google}, _google),
  _Marque('Google TV', Color(0xFF4285F4), {MarqueTv.google}, _google),
  _Marque('Xiaomi', Color(0xFFFF6900), {MarqueTv.google, MarqueTv.fire}, _google),
  _Marque('PHILIPS', Color(0xFF0B5ED7), {MarqueTv.google, MarqueTv.philips, MarqueTv.universelle}, _directe),
  _Marque('Panasonic', Color(0xFF0A4A8F), {MarqueTv.google, MarqueTv.panasonic, MarqueTv.fire, MarqueTv.universelle}, _directe),
  _Marque('TOSHIBA', Color(0xFFB71C1C), {MarqueTv.google, MarqueTv.vestel, MarqueTv.fire, MarqueTv.universelle}, _directe),
  _Marque('Telefunken', Color(0xFF8D6E00), {MarqueTv.google, MarqueTv.vestel, MarqueTv.universelle}, _directe),
  _Marque('Kodi', Color(0xFF12799F), {MarqueTv.kodi},
      'Sur la TV : Paramètres › Services › Contrôle, active « Autoriser le contrôle à distance via HTTP », sans mot de passe.'),
  _Marque('SMART', Color(0xFF7C3AED), {MarqueTv.google, MarqueTv.whale, MarqueTv.universelle}, _smart),
  _Marque('Whale TV', Color(0xFF0284C7), {MarqueTv.whale}, _whale),
  _Marque('NASCO', Color(0xFFC62828), {MarqueTv.google, MarqueTv.whale, MarqueTv.universelle}, _smart),
  _Marque('Autre TV', Color(0xFF455A64), {MarqueTv.universelle, MarqueTv.whale, MarqueTv.vestel, MarqueTv.philips, MarqueTv.panasonic, MarqueTv.kodi, MarqueTv.google}, _inconnue),
];

class MarquesScreen extends StatelessWidget {
  const MarquesScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Quelle est ta TV ?')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 2.5,
                  children: [
                    for (final m in _marques)
                      Material(
                        color: m.fond,
                        borderRadius: BorderRadius.circular(40),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(40),
                          onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => _MarqueScreen(m))),
                          child: Center(
                            child: Text(m.nom, style: TextStyle(color: m.encre, fontSize: 20, fontWeight: FontWeight.w800)),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                ListTile(
                  leading: const Icon(Icons.help_outline),
                  title: const Text('Ma TV n\'est pas dans la liste'),
                  subtitle: const Text('Lire sa fiche, pour que Fremote apprenne son système.'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const FicheTvScreen())),
                ),
                ListTile(
                  leading: const Icon(Icons.settings_remote),
                  title: const Text('Autre marque, ou TV sans Wi‑Fi'),
                  subtitle: const Text('Infrarouge ou Bluetooth, comme la télécommande d\'origine.'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const HorsWifiScreen())),
                ),
              ],
            ),
          ),
        ),
      );
}

/// Ce qu'il faut préparer sur la TV, puis celles de cette marque trouvées sur le Wi‑Fi.
class _MarqueScreen extends StatefulWidget {
  const _MarqueScreen(this.marque);
  final _Marque marque;

  @override
  State<_MarqueScreen> createState() => _MarqueScreenState();
}

class _MarqueScreenState extends State<_MarqueScreen> {
  final _recherche = TvDiscovery();

  @override
  void initState() {
    super.initState();
    _recherche.start();
  }

  @override
  void dispose() {
    _recherche.stop();
    super.dispose();
  }

  Future<void> _choisir(DiscoveredTv d) async {
    final tv = AppState.instance.addOrUpdateTv(name: d.name, host: d.host, port: d.port, marque: d.marque);
    final ok = await showPairingDialog(context, tv);
    if (ok == true && mounted) Navigator.popUntil(context, (r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.marque;
    return Scaffold(
      appBar: AppBar(title: Text(m.nom)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: AppColors.card(context), borderRadius: BorderRadius.circular(20)),
            child: Text(m.aide, style: const TextStyle(fontSize: 15)),
          ),
          const SizedBox(height: 16),
          ValueListenableBuilder<List<DiscoveredTv>>(
            valueListenable: _recherche.found,
            builder: (context, trouvees, _) {
              final bonnes = trouvees.where((d) => m.types.contains(d.marque)).toList();
              return Column(
                children: [
                  for (final d in bonnes)
                    ListTile(
                      leading: const Icon(Icons.tv),
                      title: Text(d.name),
                      subtitle: Text('${d.host} · ${d.marque.nom}'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _choisir(d),
                    ),
                  if (bonnes.isEmpty)
                    const ListTile(
                      leading: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)),
                      title: Text('Recherche des TV…'),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _recherche.scanSubnet,
            icon: const Icon(Icons.wifi_find),
            label: const Text('Balayer le Wi‑Fi'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const HorsWifiScreen())),
            icon: const Icon(Icons.settings_remote),
            label: const Text('Piloter sans Wi‑Fi'),
          ),
        ],
      ),
    );
  }
}
