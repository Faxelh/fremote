import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart' hide Text;

import '../protocol/keycodes.dart';
import '../services/app_state.dart';
import '../services/hors_wifi.dart';
import '../services/i18n.dart';
import '../services/recherche_ir.dart';
import '../services/saisie_mac.dart';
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

  Future<void> _trouver(BuildContext context) async {
    if (!await AppState.instance.connect()) {
      if (context.mounted) {
        _dire(context, 'Allume la TV et connecte Fremote en Wi‑Fi : c\'est comme ça qu\'il voit la TV réagir.');
      }
      return;
    }
    final t = await HorsWifi.instance.pourRecherche();
    if (!context.mounted) return;
    await Navigator.push(
        context, MaterialPageRoute<void>(builder: (_) => _RechercheAuto(telecommandes: t)));
  }

  Future<void> _bluetooth(BuildContext context) => Navigator.push(
      context, MaterialPageRoute<void>(builder: (_) => const _RechercheBluetooth()));

  Future<void> _telecommande(BuildContext context) => Navigator.push(
      context, MaterialPageRoute<void>(builder: (_) => const _AssociationTv()));

  Future<void> _ordre(BuildContext context, Future<bool> Function() ordre) async {
    final ok = await ordre();
    if (!ok && context.mounted) {
      _dire(context, 'La TV n\'écoute pas encore. Rapproche-toi, garde Fremote ouvert et réessaie dans quelques secondes.');
    }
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
          enableSuggestions: false,
          textCapitalization: TextCapitalization.characters,
          inputFormatters: [SaisieMac()],
          style: const TextStyle(fontSize: 20, letterSpacing: 1.5),
          onSubmitted: (v) => Navigator.pop(ctx, v),
          decoration: InputDecoration(
            hintText: 'AA:BB:CC:DD:EE:FF',
            helperText: '${tr('Écris seulement les lettres et les chiffres : les « : » se placent tout seuls.')}\n${tr('Sur la TV : Paramètres › Système › À propos › État.')}',
            helperMaxLines: 5,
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
    final app = AppState.instance;
    if (await app.tvRepond(ms: 1500)) {
      if (context.mounted) {
        _dire(context, 'La TV répond déjà sur le réseau : le bouton Allumer passe par le Wi‑Fi. '
            'Pour ce test, éteins la TV et attends une minute.');
      }
      return;
    }
    if (!context.mounted) return;
    _dire(context, 'Réveil envoyé à la TV…');
    if (!await HorsWifi.instance.reveiller(app.active?.host)) {
      if (context.mounted) {
        _dire(context, 'Le réveil n\'est pas parti : connecte cet appareil au même réseau.');
      }
      return;
    }
    for (var i = 0; i < 15; i++) {
      if (await app.tvRepond(ms: 1500)) {
        if (context.mounted) _dire(context, 'La TV s\'est réveillée par le réseau.');
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    if (context.mounted) {
      _dire(context, 'La TV n\'a pas réagi : elle coupe sans doute son Wi‑Fi en veille. '
          'Utilise l\'infrarouge ou le Bluetooth, ou branche-la par câble.');
    }
  }

  static String _code(HorsWifi h) {
    final c = h.touches[TvKey.power] ?? h.touches[TvKey.volumeUp] ?? '';
    return c.startsWith('raw') ? '' : c;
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
                  ? 'Associe Fremote une fois à la TV en Bluetooth : il l\'allume et l\'éteint ensuite sans Wi‑Fi, comme sa télécommande.'
                  : 'Fremote choisit tout seul : le Wi‑Fi si la TV répond, sinon l\'infrarouge, sinon le Bluetooth.',
              style: TextStyle(color: AppColors.muted(context)),
            ),
            const SizedBox(height: 16),
            if (h.aBle)
              _Bloc(
                icone: Icons.settings_remote,
                titre: 'Comme la télécommande de la TV',
                pret: h.bluetoothPret && h.ble,
                texte: h.bluetoothPret && h.ble
                    ? (h.lie
                        ? 'La TV écoute Fremote en ce moment.'
                        : 'Associée. La TV se reconnecte dès que Fremote est ouvert.')
                    : 'La TV ajoute Fremote dans ses accessoires, une seule fois. Ensuite : allumer, éteindre, volume et flèches sans Wi‑Fi.',
                boutons: [
                  if (!(h.bluetoothPret && h.ble))
                    FilledButton(onPressed: () => _telecommande(context), child: const Text('Associer à la TV')),
                  if (h.bluetoothPret && h.ble) ...[
                    FilledButton(
                        onPressed: () => _ordre(context, h.allumer), child: const Text('Allumer')),
                    FilledButton.tonal(
                        onPressed: () => _ordre(context, h.eteindre), child: const Text('Éteindre')),
                    TextButton(onPressed: h.oublierBluetooth, child: const Text('Oublier')),
                  ],
                ],
              ),
            if (Platform.isAndroid) ...[
              _Bloc(
                icone: Icons.settings_remote,
                titre: 'Infrarouge',
                pret: h.infrarougePret && h.codeSur,
                texte: !h.aInfrarouge
                    ? 'Ce téléphone n\'a pas d\'émetteur infrarouge. Utilise le Bluetooth ci-dessous.'
                    : !h.infrarougePret
                        ? 'Comme une vraie télécommande, sans aucun réseau. TV allumée, Fremote essaie les codes et voit lui-même lequel marche.'
                        : h.codeSur
                            ? '${tr(h.marque ?? 'Télécommande trouvée par essais')}\n${_code(h)}'
                            : 'Ce code n\'a jamais été vérifié. Relance la recherche : Fremote voit lui-même quand la TV réagit.',
                boutons: [
                  if (h.aInfrarouge)
                    FilledButton(
                        onPressed: () => _trouver(context), child: const Text('Trouver mon code')),
                  if (h.aInfrarouge)
                    TextButton(
                        onPressed: () => _infrarouge(context), child: const Text('Choisir la marque')),
                  if (h.touches[TvKey.power] != null)
                    TextButton(
                      onPressed: () => h.infrarouge(h.touches[TvKey.power]!),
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
                titre: 'Bluetooth, autre méthode',
                pret: h.bluetoothPret && !h.ble,
                texte: !h.aBluetooth
                    ? 'Il faut Android 9 ou plus récent.'
                    : h.bluetoothPret && !h.ble
                        ? (h.bluetoothNom ?? '')
                        : h.aBle
                        ? 'À essayer seulement si la TV ne trouve pas Fremote avec la première méthode.'
                        : 'La TV voit ton téléphone comme une télécommande. À associer une fois, TV allumée. '
                            'L\'allumage depuis la veille dépend du modèle de TV.',
                boutons: [
                  if (h.aBluetooth)
                    TextButton(
                        onPressed: () => _bluetooth(context), child: const Text('Chercher ma TV')),
                  if (h.bluetoothPret && !h.ble)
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
  const _EssaiInfrarouge({required this.marque, required this.telecommandes, this.volumeTrouve = false});
  final String? marque;

  /// Le volume marche déjà : il reste à trouver l'allumage.
  final bool volumeTrouve;
  final List<Telecommande> telecommandes;

  @override
  State<_EssaiInfrarouge> createState() => _EssaiInfrarougeState();
}

class _EssaiInfrarougeState extends State<_EssaiInfrarouge> {
  int _i = 0;
  bool _envoye = false;
  bool _echec = false;

  /// La TV a réagi une fois : on renvoie le même code pour en être sûr.
  bool _verifie = false;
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
    setState(() {
      _i = (_i + pas).clamp(0, _total - 1);
      _verifie = false;
    });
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
    if (!_verifie) {
      setState(() {
        _verifie = true;
        _envoye = false;
      });
      return;
    }
    await HorsWifi.instance.choisirTelecommande(widget.marque, widget.telecommandes[_i]);
    if (!mounted) return;
    Navigator.pop(context);
  }

  Future<void> _volumeSeul() async {
    await HorsWifi.instance.choisirTelecommande(
        widget.marque, {...widget.telecommandes.first}..remove(TvKey.power));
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
          if (widget.volumeTrouve) ...[
            const SizedBox(height: 16),
            const Text(
              'Code du volume trouvé et vérifié. Il reste l\'allumage : envoie ce code, la TV doit s\'éteindre ou s\'allumer.',
              textAlign: TextAlign.center,
            ),
          ],
          if (_verifie && !_envoye) ...[
            const SizedBox(height: 16),
            const Text(
              'On vérifie : attends que la TV ait fini, puis renvoie le même code. Elle doit réagir une deuxième fois.',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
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
          const SizedBox(height: 16),
          Text(
            'Doute sur l\'émetteur ? Filme le haut de ce téléphone avec un autre : à chaque envoi, une lumière violette clignote.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.muted(context), fontSize: 13),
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
              label: Text(_verifie ? 'Oui, garder ce code' : 'Oui, elle a réagi'),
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
            if (fini && !defile && widget.volumeTrouve)
              TextButton(
                  onPressed: _volumeSeul, child: const Text('Garder seulement le volume')),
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

/// La TV réelle, vue par la recherche : infrarouge d'un côté, volume par Wi‑Fi de l'autre.
class _TvEcoutee implements EcouteTv {
  @override
  bool get connectee => AppState.instance.connected;
  @override
  bool get allumee => AppState.instance.connection?.isOn != false;
  @override
  int get volume => AppState.instance.connection?.volume ?? 0;
  @override
  int get volumeMax => AppState.instance.connection?.volumeMax ?? 0;

  @override
  Future<bool> infrarouge(String code) {
    AppState.instance.resterConnecte();
    return HorsWifi.instance.infrarouge(code);
  }

  @override
  Future<void> touche(int code) async => AppState.instance.connection?.sendKey(code);

  @override
  Future<void> attendre(int ms) => Future<void>.delayed(Duration(milliseconds: ms));
}

/// Fremote envoie les codes et regarde le volume de la TV bouger.
class _RechercheAuto extends StatefulWidget {
  const _RechercheAuto({required this.telecommandes});
  final List<Telecommande> telecommandes;

  @override
  State<_RechercheAuto> createState() => _RechercheAutoState();
}

class _RechercheAutoState extends State<_RechercheAuto> {
  RechercheIr? _recherche;
  int _fait = 0;
  int _total = 0;
  FinRecherche? _fin;

  @override
  void dispose() {
    _recherche?.arreter();
    super.dispose();
  }

  Future<void> _lancer() async {
    final r = RechercheIr(_TvEcoutee(), widget.telecommandes);
    setState(() {
      _recherche = r;
      _fin = null;
      _fait = 0;
    });
    final (fin, possibles) = await r.lancer((fait, total) {
      if (mounted) {
        setState(() {
          _fait = fait;
          _total = total;
        });
      }
    });
    if (!mounted) return;
    setState(() {
      _recherche = null;
      _fin = fin;
    });
    if (possibles.isEmpty) return;
    await Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(
            builder: (_) => _EssaiInfrarouge(
                  marque: null,
                  telecommandes: possibles,
                  volumeTrouve: fin == FinRecherche.trouve,
                )));
  }

  @override
  Widget build(BuildContext context) {
    final encours = _recherche != null;
    final fin = switch (_fin) {
      FinRecherche.rien =>
        'Aucun code connu ne fait réagir cette TV. Rapproche-toi à 2 mètres et recommence, ou utilise le Bluetooth.',
      FinRecherche.sansVolume =>
        'La TV n\'annonce pas son volume (barre de son ou ampli branché ?). Choisis plutôt la marque et essaie les codes à la main.',
      FinRecherche.deconnectee => 'La liaison Wi‑Fi avec la TV s\'est coupée. Reconnecte Fremote, puis recommence.',
      FinRecherche.emetteur => 'L\'émetteur infrarouge n\'a pas répondu.',
      _ => null,
    };
    return Scaffold(
      appBar: AppBar(title: const Text('Trouver mon code')),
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
            'Laisse la TV allumée et ne bouge plus : Fremote envoie les codes et s\'arrête dès que le volume bouge. Environ une minute.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.muted(context)),
          ),
          const SizedBox(height: 24),
          if (encours) ...[
            LinearProgressIndicator(value: _total == 0 ? null : _fait / _total),
            const SizedBox(height: 8),
            Text(
              trf('Code {n} sur {total}', {'n': '$_fait', 'total': '$_total'}),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: _recherche?.arreter, child: const Text('Arrêter')),
          ] else
            FilledButton.icon(
              onPressed: _lancer,
              icon: const Icon(Icons.search),
              label: Text(_fin == null ? 'Commencer' : 'Recommencer'),
            ),
          if (fin != null) ...[
            const SizedBox(height: 24),
            Text(fin, textAlign: TextAlign.center),
          ],
        ],
      ),
    );
  }
}

/// Le téléphone cherche la TV, puis s'y associe comme télécommande.
class _RechercheBluetooth extends StatefulWidget {
  const _RechercheBluetooth();

  @override
  State<_RechercheBluetooth> createState() => _RechercheBluetoothState();
}

class _RechercheBluetoothState extends State<_RechercheBluetooth> {
  final h = HorsWifi.instance;
  String? _etat;
  String? _choisie;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _chercher());
  }

  @override
  void dispose() {
    unawaited(h.arreterRecherche());
    super.dispose();
  }

  Future<void> _chercher() async {
    setState(() => _choisie = null);
    final etat = await h.chercher();
    if (mounted) setState(() => _etat = etat);
  }

  void _associer(String adresse) {
    setState(() => _choisie = adresse);
    h.jumeler(adresse);
  }

  String? _message() {
    if (h.enAssociation != null) {
      return 'Association en cours… Accepte sur le téléphone et sur la TV si un code s\'affiche.';
    }
    if (_choisie != null && h.bluetoothAdresse == _choisie && h.echecBluetooth == null) {
      return 'C\'est prêt : la TV reconnaît Fremote comme une télécommande.';
    }
    switch (h.echecBluetooth) {
      case 'service':
        return 'Ce téléphone ne permet pas de servir de télécommande Bluetooth.';
      case 'refus':
        return 'L\'association a été refusée ou a expiré. Rouvre « Ajouter un accessoire » sur la TV, puis recommence.';
      case 'liaison':
        return 'La TV est associée mais n\'accepte pas les touches. Supprime l\'association dans le Bluetooth du téléphone et de la TV, puis recommence.';
    }
    return switch (_etat) {
      'refuse' => 'Autorise les appareils à proximité pour que Fremote utilise le Bluetooth.',
      'eteint' => 'Allume le Bluetooth, puis relance la recherche.',
      'absent' || 'erreur' => 'Le Bluetooth n\'a pas pu s\'ouvrir. Allume-le, puis réessaie.',
      _ => !h.recherche && _etat != null && h.trouves.isEmpty
          ? 'Aucune TV trouvée. Vérifie que la page « Ajouter un accessoire » est ouverte sur la TV.'
          : null,
    };
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Chercher ma TV')),
      body: ListenableBuilder(
        listenable: h,
        builder: (context, _) {
          final message = _message();
          final occupe = h.enAssociation != null;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Sur la TV, ouvre Paramètres › Télécommandes et accessoires › Ajouter un accessoire, et laisse cette page ouverte.',
                style: TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 8),
              Text(
                'La TV n\'affichera pas ton téléphone : c\'est ici que la TV apparaît. Touche son nom.',
                style: TextStyle(color: AppColors.muted(context)),
              ),
              const SizedBox(height: 12),
              if (h.recherche || occupe) const LinearProgressIndicator(),
              if (message != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(message, style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
              for (final t in h.trouves)
                ListTile(
                  leading: Icon(t.$3 ? Icons.tv : Icons.bluetooth),
                  title: Text(t.$1),
                  trailing: h.bluetoothAdresse == t.$2
                      ? const Icon(Icons.check_circle, color: Colors.green)
                      : null,
                  onTap: occupe ? null : () => _associer(t.$2),
                ),
              const SizedBox(height: 12),
              if (!h.recherche && !occupe)
                OutlinedButton(onPressed: _chercher, child: const Text('Chercher de nouveau')),
              if (h.bluetoothPret && !occupe)
                TextButton(
                  onPressed: () => h.parBluetooth(TvKey.home),
                  child: const Text('Essayer : aller à l\'accueil de la TV'),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// La TV ajoute Fremote dans ses accessoires, comme sa propre télécommande.
class _AssociationTv extends StatefulWidget {
  const _AssociationTv();

  @override
  State<_AssociationTv> createState() => _AssociationTvState();
}

class _AssociationTvState extends State<_AssociationTv> {
  final h = HorsWifi.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => h.associerBle());
  }

  @override
  void dispose() {
    // Plus tard : l'écran qui se ferme n'a pas le droit d'en redessiner un autre.
    unawaited(Future<void>.delayed(Duration.zero, h.arreterBle));
    super.dispose();
  }

  String? _probleme() => switch (h.associationBle) {
        'refuse' => 'Autorise le Bluetooth pour Fremote dans les réglages du téléphone, puis réessaie.',
        'eteint' => 'Allume le Bluetooth du téléphone, puis réessaie.',
        'absent' || 'annonce' => 'Ce téléphone n\'arrive pas à se montrer en Bluetooth. Éteins puis rallume le Bluetooth, et réessaie.',
        'service' => 'Ce téléphone refuse de servir de télécommande Bluetooth.',
        'erreur' => 'Le Bluetooth n\'a pas pu s\'ouvrir. Allume-le, puis réessaie.',
        _ => null,
      };

  Widget _etape(int n, String texte) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(radius: 14, child: Text('$n')),
            const SizedBox(width: 12),
            Expanded(child: Text(texte, style: const TextStyle(fontSize: 16))),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Associer à la TV')),
      body: ListenableBuilder(
        listenable: h,
        builder: (context, _) {
          final probleme = _probleme();
          final pret = h.associationBle == 'pret';
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (!pret) ...[
                _etape(1, 'Allume la TV avec sa télécommande habituelle.'),
                _etape(2, 'Sur la TV : Paramètres › Télécommandes et accessoires › Associer un accessoire.'),
                _etape(
                    3,
                    trf('Choisis « Fremote » ou « {nom} » dans la liste de la TV.', {
                      'nom': h.nomVisible.isEmpty ? tr('le nom de ton téléphone') : h.nomVisible,
                    })),
                _etape(4, 'Accepte sur la TV et sur le téléphone.'),
                const SizedBox(height: 16),
                if (probleme == null) ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: 12),
                  const Text('Fremote est visible. Garde cet écran ouvert.', textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  Text(
                    'Déjà essayé ? Supprime d\'abord l\'ancienne association dans le Bluetooth du téléphone et dans les accessoires de la TV.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.muted(context), fontSize: 13),
                  ),
                ] else ...[
                  Text(probleme, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: h.associerBle, child: const Text('Réessayer')),
                ],
              ] else ...[
                const Icon(Icons.check_circle, size: 64, color: Colors.green),
                const SizedBox(height: 12),
                const Text(
                  'C\'est prêt : la TV reconnaît Fremote comme une télécommande.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 20),
                const Text('Essaie maintenant, Wi‑Fi du téléphone coupé :', textAlign: TextAlign.center),
                const SizedBox(height: 12),
                FilledButton.tonalIcon(
                  onPressed: () => h.parBluetooth(TvKey.volumeUp),
                  icon: const Icon(Icons.volume_up),
                  label: const Text('Volume +'),
                ),
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                  onPressed: h.eteindre,
                  icon: const Icon(Icons.power_settings_new),
                  label: const Text('Éteindre'),
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: h.allumer,
                  icon: const Icon(Icons.power_settings_new),
                  label: const Text('Allumer'),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
