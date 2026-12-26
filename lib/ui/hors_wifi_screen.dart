import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart' hide Text;

import '../protocol/keycodes.dart';
import '../services/app_state.dart';
import '../services/hors_wifi.dart';
import '../services/i18n.dart';
import 'i18n_text.dart';
import 'palette.dart';

/// Allumer et commander la TV sans Wi‑Fi.
class HorsWifiScreen extends StatelessWidget {
  const HorsWifiScreen({super.key});

  static void _dire(BuildContext context, String texte) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(texte)));
  }

  Future<void> _infrarouge(BuildContext context) async {
    final choix = await Navigator.push<(String?, List<Telecommande>)>(
        context, MaterialPageRoute(builder: (_) => const _ChoixMarque()));
    if (choix == null || !context.mounted) return;
    await Navigator.push(
        context,
        MaterialPageRoute<void>(
            builder: (_) => _EssaiInfrarouge(marque: choix.$1, telecommandes: choix.$2)));
  }

  Future<void> _associer(BuildContext context) async {
    final etat = await HorsWifi.instance.associer();
    if (!context.mounted) return;
    switch (etat) {
      case 'visible':
        _dire(context, 'Téléphone visible 2 minutes. Sur la TV, ajoute un accessoire Bluetooth et choisis ce téléphone.');
      case 'refuse':
        _dire(context, 'Autorise les appareils à proximité pour que Fremote utilise le Bluetooth.');
      default:
        _dire(context, 'Le Bluetooth n\'a pas pu s\'ouvrir. Allume-le, puis réessaie.');
    }
  }

  Future<void> _dejaAssocie(BuildContext context) async {
    final liste = await HorsWifi.instance.appareils();
    if (!context.mounted) return;
    if (liste.isEmpty) {
      _dire(context, 'Aucun appareil associé. Commence par « Associer la TV ».');
      return;
    }
    final choix = await showDialog<(String, String)>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Choisis ta TV'),
        children: [
          for (final a in liste)
            SimpleDialogOption(onPressed: () => Navigator.pop(ctx, a), child: Text(a.$1)),
        ],
      ),
    );
    if (choix == null || !context.mounted) return;
    _dire(context, 'Connexion en cours…');
    final ok = await HorsWifi.instance.connecter(choix.$1, choix.$2);
    if (!context.mounted) return;
    _dire(
        context,
        ok
            ? 'C\'est prêt : la TV reconnaît Fremote comme une télécommande.'
            : 'La TV n\'a pas répondu. Allume-la, puis associe-la de nouveau.');
  }

  Future<void> _mac(BuildContext context) async {
    final h = HorsWifi.instance;
    final c = TextEditingController(text: h.mac ?? '');
    final saisie = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Adresse MAC de la TV'),
        content: TextField(
          controller: c,
          autofocus: true,
          autocorrect: false,
          decoration: InputDecoration(
            hintText: 'AA:BB:CC:DD:EE:FF',
            helperText: tr('Sur la TV : Paramètres › Système › À propos › État.'),
            helperMaxLines: 3,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('OK')),
        ],
      ),
    );
    if (saisie == null || !context.mounted) return;
    if (saisie.trim().isEmpty) {
      await h.choisirMac(null);
      return;
    }
    final m = HorsWifi.normaliserMac(saisie);
    if (m == null) {
      _dire(context, 'Cette adresse MAC n\'est pas valable : il faut 12 chiffres ou lettres de A à F.');
      return;
    }
    await h.choisirMac(m);
  }

  Future<void> _testerReveil(BuildContext context) async {
    final ok = await HorsWifi.instance.reveiller(AppState.instance.active?.host);
    if (!context.mounted) return;
    _dire(context, ok ? 'Réveil envoyé à la TV…' : 'Le réveil n\'est pas parti : connecte cet appareil au même réseau.');
  }

  @override
  Widget build(BuildContext context) {
    final h = HorsWifi.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('Allumer sans Wi‑Fi')),
      body: ListenableBuilder(
        listenable: h,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              Platform.isWindows
                  ? 'Un ordinateur n\'a ni infrarouge ni télécommande Bluetooth. Il peut réveiller la TV par le réseau, '
                      'surtout si elle est branchée par câble.'
                  : Platform.isIOS
                  ? 'L\'iPhone n\'a pas d\'infrarouge et Apple ne permet pas à une app d\'imiter une télécommande Bluetooth. '
                      'Il reste le réseau : il suffit d\'être sur le même Wi‑Fi, même sans Internet.'
                  : 'Fremote choisit tout seul : le Wi‑Fi si la TV répond, sinon l\'infrarouge, sinon le Bluetooth.',
              style: TextStyle(color: AppColors.muted(context)),
            ),
            const SizedBox(height: 16),
            if (Platform.isAndroid) ...[
              _Bloc(
                icone: Icons.settings_remote,
                titre: 'Infrarouge',
                pret: h.infrarougePret,
                texte: !h.aInfrarouge
                    ? 'Ce téléphone n\'a pas d\'émetteur infrarouge. Utilise le Bluetooth ci-dessous.'
                    : h.infrarougePret
                        ? '${tr(h.marque ?? 'Télécommande trouvée par essais')}\n'
                            '${h.touches[TvKey.power]!.startsWith('raw') ? '' : h.touches[TvKey.power]}'
                        : 'Comme une vraie télécommande, sans aucun réseau. Toutes les marques.',
                boutons: [
                  if (h.aInfrarouge)
                    FilledButton(
                      onPressed: () => _infrarouge(context),
                      child: Text(h.infrarougePret ? 'Changer de marque' : 'Choisir la marque'),
                    ),
                  if (h.infrarougePret)
                    TextButton(
                      onPressed: () => h.infrarouge(h.touches[TvKey.power] ?? ''),
                      child: const Text('Tester'),
                    ),
                  if (h.infrarougePret)
                    TextButton(
                      onPressed: () => h.choisirTelecommande(null, {}),
                      child: const Text('Oublier'),
                    ),
                ],
              ),
              _Bloc(
                icone: Icons.bluetooth,
                titre: 'Bluetooth',
                pret: h.bluetoothPret,
                texte: !h.aBluetooth
                    ? 'Il faut Android 9 ou plus récent.'
                    : h.bluetoothPret
                        ? (h.bluetoothNom ?? '')
                        : h.association
                            ? 'En attente de la TV… Sur la TV : Paramètres › Télécommandes et accessoires › Ajouter un accessoire.'
                            : 'La TV voit ton téléphone comme une télécommande. À associer une fois, TV allumée. '
                                'L\'allumage depuis la veille dépend du modèle de TV.',
                boutons: [
                  if (h.aBluetooth)
                    FilledButton(onPressed: () => _associer(context), child: const Text('Associer la TV')),
                  if (h.aBluetooth && !h.bluetoothPret)
                    TextButton(onPressed: () => _dejaAssocie(context), child: const Text('Déjà associée')),
                  if (h.bluetoothPret)
                    TextButton(onPressed: h.oublierBluetooth, child: const Text('Oublier')),
                ],
              ),
            ],
            _Bloc(
              icone: Icons.wifi_tethering,
              titre: 'Réveil par le réseau',
              pret: h.mac != null,
              texte: h.mac ??
                  'Pour une TV qui reste sur le réseau en veille, surtout branchée par câble. '
                      'Active aussi l\'allumage par le réseau dans ses réglages.',
              boutons: [
                FilledButton(onPressed: () => _mac(context), child: const Text('Adresse MAC')),
                if (h.mac != null)
                  TextButton(onPressed: () => _testerReveil(context), child: const Text('Tester')),
              ],
            ),
            if (Platform.isIOS)
              const _Bloc(
                icone: Icons.phone_iphone,
                titre: 'Pas de box ?',
                pret: false,
                texte: 'Active le partage de connexion de l\'iPhone et connecte la TV dessus : '
                    'Fremote la commande sans autre Wi‑Fi.',
                boutons: [],
              ),
          ],
        ),
      ),
    );
  }
}

class _Bloc extends StatelessWidget {
  const _Bloc({
    required this.icone,
    required this.titre,
    required this.texte,
    required this.pret,
    required this.boutons,
  });

  final IconData icone;
  final String titre;
  final String texte;
  final bool pret;
  final List<Widget> boutons;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icone, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 12),
                Expanded(
                    child: Text(titre,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600))),
                if (pret) const Icon(Icons.check_circle, color: Colors.green, size: 20),
              ],
            ),
            const SizedBox(height: 8),
            Text(texte, style: TextStyle(color: AppColors.muted(context))),
            if (boutons.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 4, children: boutons),
            ],
          ],
        ),
      ),
    );
  }
}

/// Liste des marques avec recherche.
class _ChoixMarque extends StatefulWidget {
  const _ChoixMarque();

  @override
  State<_ChoixMarque> createState() => _ChoixMarqueState();
}

class _ChoixMarqueState extends State<_ChoixMarque> {
  final _marques = HorsWifi.instance.marques();
  String _filtre = '';

  Future<void> _toutes() async {
    final t = await HorsWifi.instance.toutes();
    if (mounted) Navigator.pop(context, (null as String?, t));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Marque de la TV')),
      body: FutureBuilder<Map<String, List<Telecommande>>>(
        future: _marques,
        builder: (context, etat) {
          final base = etat.data;
          if (base == null) return const Center(child: CircularProgressIndicator());
          final noms = [
            for (final n in base.keys)
              if (n.toLowerCase().contains(_filtre.toLowerCase())) n,
          ];
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: TextField(
                  autocorrect: false,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: tr('Chercher une marque'),
                  ),
                  onChanged: (v) => setState(() => _filtre = v.trim()),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.travel_explore),
                title: const Text('Ma marque n\'est pas dans la liste'),
                subtitle: const Text('Fremote essaie tous les codes connus, du plus courant au plus rare.'),
                onTap: _toutes,
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.builder(
                  itemCount: noms.length,
                  itemBuilder: (context, i) => ListTile(
                    title: Text(noms[i]),
                    subtitle: HorsWifi.instance.aChercher.contains(noms[i])
                        ? const Text('Code à trouver ensemble : Fremote les essaie tous')
                        : null,
                    onTap: () => Navigator.pop(context, (noms[i] as String?, base[noms[i]]!)),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Essaie les codes d'allumage un par un jusqu'à ce que la TV réagisse.
class _EssaiInfrarouge extends StatefulWidget {
  const _EssaiInfrarouge({required this.marque, required this.telecommandes});
  final String? marque;
  final List<Telecommande> telecommandes;

  @override
  State<_EssaiInfrarouge> createState() => _EssaiInfrarougeState();
}

class _EssaiInfrarougeState extends State<_EssaiInfrarouge> {
  int _i = 0;
  bool _envoye = false;
  bool _echec = false;
  Timer? _defile;

  int get _total => widget.telecommandes.length;

  @override
  void dispose() {
    _defile?.cancel();
    super.dispose();
  }

  Future<void> _envoyer() async {
    final ok = await HorsWifi.instance.infrarouge(widget.telecommandes[_i][TvKey.power]!);
    if (!mounted) return;
    setState(() {
      _envoye = true;
      _echec = !ok;
    });
    if (!ok) _arreter();
  }

  void _aller(int pas) {
    setState(() => _i = (_i + pas).clamp(0, _total - 1));
    _envoyer();
  }

  void _arreter() {
    _defile?.cancel();
    if (mounted) setState(() => _defile = null);
  }

  void _defiler() {
    if (_defile != null) {
      _arreter();
      return;
    }
    if (_envoye && _i < _total - 1) {
      _aller(1);
    } else {
      _envoyer();
    }
    setState(() {
      _defile = Timer.periodic(const Duration(milliseconds: 2500), (_) {
        if (_i >= _total - 1) {
          _arreter();
        } else {
          _aller(1);
        }
      });
    });
  }

  Future<void> _trouve() async {
    _arreter();
    await HorsWifi.instance.choisirTelecommande(widget.marque, widget.telecommandes[_i]);
    if (!mounted) return;
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final fini = _envoye && _i == _total - 1;
    final defile = _defile != null;
    return Scaffold(
      appBar: AppBar(title: Text(widget.marque ?? 'Recherche automatique')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Icon(Icons.settings_remote, size: 64, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 16),
          const Text(
            'Pointe le haut du téléphone vers la TV, à moins de 4 mètres.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 17),
          ),
          const SizedBox(height: 8),
          Text(
            trf('Code {n} sur {total}', {'n': '${_i + 1}', 'total': '$_total'}),
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.muted(context)),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: defile ? null : _envoyer,
            icon: const Icon(Icons.power_settings_new),
            label: const Text('Envoyer ce code'),
          ),
          const SizedBox(height: 8),
          if (_total > 3)
            OutlinedButton.icon(
              onPressed: _defiler,
              icon: Icon(defile ? Icons.stop : Icons.fast_forward),
              label: Text(defile ? 'Arrêter' : 'Essayer tous les codes à la suite'),
            ),
          const SizedBox(height: 24),
          if (_echec)
            const Text('L\'émetteur infrarouge n\'a pas répondu.', textAlign: TextAlign.center)
          else if (_envoye) ...[
            const Text('La TV a réagi ?',
                textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              onPressed: _trouve,
              icon: const Icon(Icons.check),
              label: const Text('Oui, garder ce code'),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton(
                  onPressed: _i > 0 && !defile ? () => _aller(-1) : null,
                  child: const Text('Code précédent'),
                ),
                TextButton(
                  onPressed: !fini && !defile ? () => _aller(1) : null,
                  child: const Text('Non, code suivant'),
                ),
              ],
            ),
            if (fini && !defile)
              Text(
                widget.marque == null || HorsWifi.instance.aChercher.contains(widget.marque)
                    ? 'Aucun code connu ne marche ? Ta TV n\'a peut-être pas de récepteur infrarouge : essaie le Bluetooth.'
                    : 'Aucun code de cette marque ne marche ? Reviens et choisis « Ma marque n\'est pas dans la liste ».',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.muted(context)),
              ),
          ],
        ],
      ),
    );
  }
}
