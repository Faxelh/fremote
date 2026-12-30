import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart' hide Text;

import '../protocol/autres_tv.dart';
import '../protocol/keycodes.dart';
import '../services/app_state.dart';
import '../services/confort.dart';
import '../services/i18n.dart';
import '../services/invite.dart';
import '../services/qr.dart';
import '../services/vibre.dart';
import 'i18n_text.dart';
import 'palette.dart';

String _reste(DateTime fin) {
  final s = fin.difference(DateTime.now()).inSeconds.clamp(0, 1 << 30) + 1;
  final m = s ~/ 60;
  return m >= 60 ? '${m ~/ 60} h ${(m % 60).toString().padLeft(2, '0')}' : '$m:${(s % 60).toString().padLeft(2, '0')}';
}

/// Ce qui est en marche, visible depuis tous les onglets, avec de quoi l'arrêter.
class ConfortBar extends StatelessWidget {
  const ConfortBar({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Confort.instance;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        Widget ligne(IconData icone, String texte, String action, VoidCallback faire) => Container(
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              padding: const EdgeInsets.only(left: 14, right: 4),
              decoration: BoxDecoration(color: AppColors.field(context), borderRadius: BorderRadius.circular(14)),
              child: Row(children: [
                Icon(icone, size: 18),
                const SizedBox(width: 10),
                Expanded(child: Text(texte, style: const TextStyle(fontSize: 13))),
                TextButton(onPressed: faire, child: Text(action)),
              ]),
            );
        return Column(mainAxisSize: MainAxisSize.min, children: [
          if (c.finPub != null)
            ligne(Icons.volume_off, trf('Son coupé encore {t}', {'t': _reste(c.finPub!)}), 'Remettre', c.remettreSon),
          if (c.finVeille != null)
            ligne(Icons.bedtime_outlined, trf('La TV s\'éteint dans {t}', {'t': _reste(c.finVeille!)}), 'Annuler', c.annulerVeille),
          if (c.zappe) ligne(Icons.fast_forward, tr('Zapping en cours'), 'Rester ici', c.rester),
        ]);
      },
    );
  }
}

class ConfortScreen extends StatelessWidget {
  const ConfortScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Confort.instance;
    final app = AppState.instance;
    final discret = TextStyle(fontSize: 13, color: AppColors.muted(context));
    Widget bloc(IconData icone, String titre, String aide, List<Widget> contenu) => Card(
          margin: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(icone, size: 22),
                const SizedBox(width: 10),
                Expanded(child: Text(titre, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
              ]),
              const SizedBox(height: 6),
              Text(aide, style: discret),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 4, children: contenu),
            ]),
          ),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Confort')),
      body: ListenableBuilder(
        listenable: Listenable.merge([c, app]),
        builder: (context, _) {
          final sansVolume = app.connected && (app.connection?.volumeMax ?? 0) == 0;
          return ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              const ConfortBar(),
              if (c.message != null) Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 8), child: Text(c.message!)),
              bloc(Icons.volume_off, 'Couper la pub', 'Le son se coupe, puis revient tout seul. Un nouvel appui ajoute du temps.', [
                for (final s in const [30, 60, 120, 300])
                  ActionChip(label: Text(s < 60 ? '$s s' : '${s ~/ 60} min'), onPressed: () => c.couperPub(s)),
              ]),
              bloc(
                Icons.bedtime_outlined,
                'Éteindre plus tard',
                c.veilleSurTv
                    ? 'La TV compte toute seule : tu peux fermer Fremote.'
                    : Platform.isWindows
                        ? 'Le son baisse doucement, puis la TV s\'éteint. Laisse Fremote ouvert et l\'ordinateur allumé.'
                        : 'Le son baisse doucement, puis la TV s\'éteint. Laisse Fremote ouvert à l\'écran. '
                            'Sur une Google TV connectée dans « Apps installées », la TV compte toute seule.',
                [
                  for (final m in const [15, 30, 45, 60, 90, 120])
                    ActionChip(label: Text('$m min'), onPressed: () => c.eteindreDans(m)),
                ],
              ),
              bloc(Icons.fast_forward, 'Zapping automatique', 'La chaîne change toutes les 8 secondes, jusqu\'à ce qu\'un programme te plaise.', [
                c.zappe
                    ? FilledButton(onPressed: c.rester, child: const Text('Rester ici'))
                    : FilledButton.tonal(onPressed: c.zapper, child: const Text('Commencer')),
              ]),
              bloc(
                Icons.hearing,
                'Volume maximum',
                sansVolume
                    ? 'Cette TV ne donne pas son volume à Fremote : la limite n\'agit pas ici.'
                    : 'Une pub trop forte ou un enfant sur la télécommande : le volume redescend tout seul, tant que Fremote est ouvert.',
                [
                  for (final v in const [0, 20, 30, 40, 50, 70])
                    ChoiceChip(
                      label: Text(v == 0 ? tr('Sans limite') : '$v %'),
                      selected: c.plafond == v,
                      onSelected: (_) => c.reglerPlafond(v),
                    ),
                  if (c.plafond > 0)
                    FilterChip(
                      label: const Text('Seulement de 21 h à 7 h'),
                      selected: c.plafondNuit,
                      onSelected: (v) => c.reglerPlafond(c.plafond, seulementNuit: v),
                    ),
                ],
              ),
              bloc(Icons.accessibility_new, 'Mode facile', 'De très gros boutons, et rien d\'autre : pour les parents, les grands-parents et les enfants.', [
                FilledButton.tonal(
                  onPressed: () {
                    Navigator.popUntil(context, (r) => r.isFirst);
                    c.choisirFacile(true);
                  },
                  child: const Text('Activer'),
                ),
              ]),
              bloc(Icons.qr_code_2, 'Télécommande d\'invité', 'Un ami scanne le code et pilote la TV depuis son navigateur, sans rien installer.', [
                FilledButton.tonal(
                  onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const InviteScreen())),
                  child: const Text('Partager'),
                ),
              ]),
              bloc(Icons.how_to_vote_outlined, 'Vote en famille', 'Choisis de deux à six chaînes ou apps : chacun vote depuis son téléphone, et le gagnant s\'ouvre sur la TV.', [
                FilledButton.tonal(
                  onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const VoteScreen())),
                  child: const Text('Préparer un vote'),
                ),
              ]),
              bloc(Icons.casino_outlined, 'La roue', 'Personne n\'est d\'accord ? La roue tire au sort une chaîne ou une app.', [
                FilledButton.tonal(
                  onPressed: () => showDialog<void>(context: context, builder: (_) => const _Roue()),
                  child: const Text('Tourner la roue'),
                ),
              ]),
              if (app.tvs.where((t) => t.paired).length > 1)
                bloc(Icons.power_settings_new, 'Éteindre toutes les TV', 'Chaque TV associée qui est allumée s\'éteint, l\'une après l\'autre.', [
                  FilledButton.tonal(
                    onPressed: () async {
                      final messager = ScaffoldMessenger.of(context);
                      final noms = await app.eteindreTout();
                      messager.showSnackBar(SnackBar(
                          content: Text(noms.isEmpty ? tr('Aucune TV allumée n\'a répondu.') : trf('Éteintes : {noms}', {'noms': noms.join(', ')}))));
                    },
                    child: const Text('Tout éteindre'),
                  ),
                ]),
            ],
          );
        },
      ),
    );
  }
}

typedef _Choix = ({String nom, void Function() lancer});

/// Les chaînes préférées, puis les apps (celles de la TV si elle les donne).
List<_Choix> _possibles() {
  final app = AppState.instance;
  final conn = app.connection;
  return [
    for (final c in app.chaines) (nom: c.nom, lancer: () => app.allerChaine(c.numero)),
    if (conn is AutreTv && conn.catalogue.isNotEmpty)
      for (final a in conn.catalogue) (nom: a.nom, lancer: () => app.launch('app:${a.id}'))
    else
      for (final a in app.apps) (nom: a.name, lancer: () => app.launch(a.link)),
  ];
}

class _Roue extends StatefulWidget {
  const _Roue();

  @override
  State<_Roue> createState() => _RoueState();
}

class _RoueState extends State<_Roue> {
  final _choix = _possibles();
  final _hasard = Random();
  int _i = 0;
  int _tours = 0;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _tourner();
  }

  void _tourner() {
    if (_choix.isEmpty) return;
    setState(() => _tours = 18);
    _cran();
  }

  /// Vite au début, puis de plus en plus lentement.
  void _cran() {
    _t = Timer(Duration(milliseconds: 60 + (18 - _tours) * 14), () {
      if (!mounted) return;
      setState(() {
        _tours--;
        final avant = _i;
        _i = _hasard.nextInt(_choix.length);
        if (_i == avant) _i = (_i + 1) % _choix.length;
      });
      if (_tours > 0) {
        _cran();
      } else {
        Vibre.lightImpact();
      }
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('La roue'),
        content: SizedBox(
          width: 280,
          height: 110,
          child: Center(
            child: Text(
              _choix.isEmpty ? tr('Ajoute d\'abord des chaînes ou des apps.') : _choix[_i].nom,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: _tours > 0 ? AppColors.muted(context) : null),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: _tours > 0 || _choix.isEmpty ? null : _tourner, child: const Text('Relancer')),
          FilledButton(
            onPressed: _tours > 0 || _choix.isEmpty
                ? null
                : () {
                    Navigator.pop(context);
                    _choix[_i].lancer();
                  },
            child: const Text('Ouvrir sur la TV'),
          ),
        ],
      );
}

class VoteScreen extends StatefulWidget {
  const VoteScreen({super.key});

  @override
  State<VoteScreen> createState() => _VoteScreenState();
}

class _VoteScreenState extends State<VoteScreen> {
  final invite = Invite.instance;
  final _possible = _possibles();
  final _pris = <int>{};

  Future<void> _commencer() async {
    try {
      await invite.commencerVote([for (final i in _pris) _possible[i]]);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Connecte d\'abord cet appareil au Wi‑Fi.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Vote en famille')),
        body: ListenableBuilder(
          listenable: invite,
          builder: (context, _) => ListView(padding: const EdgeInsets.all(20), children: invite.vote ? _urne(context) : _liste(context)),
        ),
      );

  List<Widget> _liste(BuildContext context) => [
        Text('Choisis de deux à six propositions.', style: TextStyle(color: AppColors.muted(context))),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (i, c) in _possible.indexed)
            FilterChip(
              label: Text(c.nom),
              selected: _pris.contains(i),
              onSelected: _pris.length >= 6 && !_pris.contains(i) ? null : (v) => setState(() => v ? _pris.add(i) : _pris.remove(i)),
            ),
        ]),
        const SizedBox(height: 20),
        FilledButton(onPressed: _pris.length < 2 ? null : _commencer, child: const Text('Ouvrir le vote')),
      ];

  List<Widget> _urne(BuildContext context) {
    final a = invite.adresse;
    final tete = invite.gagnant;
    return [
      if (a != null) ...[
        Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: CustomPaint(size: const Size(220, 220), painter: _Qr(qr(a))),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Chacun scanne ce code sur le même Wi‑Fi, puis touche son choix. Un appareil, une voix.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.muted(context)),
        ),
        const SizedBox(height: 18),
      ],
      for (final (i, c) in invite.choix.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(c.nom, style: TextStyle(fontWeight: i == tete ? FontWeight.w800 : FontWeight.w500))),
              Text('${invite.voixPour(i)}'),
            ]),
            const SizedBox(height: 4),
            LinearProgressIndicator(value: invite.votants == 0 ? 0 : invite.voixPour(i) / invite.votants, minHeight: 8),
          ]),
        ),
      const SizedBox(height: 8),
      FilledButton(
        onPressed: tete == null
            ? null
            : () {
                final gagnant = invite.choix[tete];
                invite.fermer();
                Navigator.pop(context);
                gagnant.lancer();
              },
        child: const Text('Ouvrir le gagnant sur la TV'),
      ),
      TextButton(
        onPressed: () {
          invite.fermer();
          Navigator.pop(context);
        },
        child: const Text('Annuler le vote'),
      ),
    ];
  }
}

class InviteScreen extends StatefulWidget {
  const InviteScreen({super.key});

  @override
  State<InviteScreen> createState() => _InviteScreenState();
}

class _InviteScreenState extends State<InviteScreen> {
  final invite = Invite.instance;
  bool _echec = false;

  @override
  void initState() {
    super.initState();
    if (invite.adresse == null) _ouvrir();
  }

  Future<void> _ouvrir() async {
    try {
      await invite.ouvrir();
      if (mounted) setState(() => _echec = false);
    } catch (_) {
      if (mounted) setState(() => _echec = true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Télécommande d\'invité')),
        body: ListenableBuilder(
          listenable: invite,
          builder: (context, _) {
            final a = invite.adresse;
            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(children: [
                  if (a != null) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: CustomPaint(size: const Size(260, 260), painter: _Qr(qr(a))),
                    ),
                    const SizedBox(height: 16),
                    SelectableText(a, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    Text(
                      'L\'ami doit être sur le même Wi‑Fi. Laisse Fremote ouvert : le partage s\'arrête au bout de deux heures, ou quand tu le décides.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.muted(context)),
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: () {
                        invite.fermer();
                        Navigator.pop(context);
                      },
                      child: const Text('Arrêter le partage'),
                    ),
                  ] else if (_echec) ...[
                    const Text('Connecte d\'abord cet appareil au Wi‑Fi.', textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: _ouvrir, child: const Text('Réessayer')),
                  ] else
                    const CircularProgressIndicator(),
                ]),
              ),
            );
          },
        ),
      );
}

class _Qr extends CustomPainter {
  const _Qr(this.cases);
  final List<List<bool>> cases;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final c = size.width / (tailleQr + 8);
    final noir = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    for (final (y, ligne) in cases.indexed) {
      for (final (x, plein) in ligne.indexed) {
        if (plein) canvas.drawRect(Rect.fromLTWH((x + 4) * c, (y + 4) * c, c + .3, c + .3), noir);
      }
    }
  }

  @override
  bool shouldRepaint(_Qr ancien) => ancien.cases != cases;
}

/// Quelques très gros boutons. On en sort en gardant le doigt sur « Quitter ».
class ModeFacile extends StatelessWidget {
  const ModeFacile({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    Widget b(String nom, IconData icone, int touche, {Color? fond, Color? encre}) => Expanded(
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Material(
              color: fond ?? AppColors.key(context),
              borderRadius: BorderRadius.circular(26),
              child: InkWell(
                borderRadius: BorderRadius.circular(26),
                onTap: () {
                  Vibre.lightImpact();
                  app.sendKey(touche);
                },
                child: Center(
                  child: FittedBox(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(icone, size: 46, color: encre),
                        Text(nom, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: encre)),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
    Widget r(List<Widget> l) => Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: l));
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: ListenableBuilder(
                listenable: app,
                builder: (context, _) => Column(children: [
                  r([
                    b('Marche', Icons.power_settings_new, TvKey.power, fond: AppColors.powerBg(context), encre: AppColors.powerFg(context)),
                    b('Accueil', Icons.home_rounded, TvKey.home),
                  ]),
                  r([b('Son +', Icons.volume_up, TvKey.volumeUp), b('Chaîne +', Icons.keyboard_arrow_up, TvKey.channelUp)]),
                  r([b('Son -', Icons.volume_down, TvKey.volumeDown), b('Chaîne -', Icons.keyboard_arrow_down, TvKey.channelDown)]),
                  r([b('Muet', Icons.volume_off, TvKey.mute), b('OK', Icons.check_circle_outline, TvKey.center), b('Retour', Icons.arrow_back, TvKey.back)]),
                  if (app.chaines.isNotEmpty)
                    SizedBox(
                      height: 64,
                      child: ListView(scrollDirection: Axis.horizontal, children: [
                        for (final c in app.chaines)
                          Padding(
                            padding: const EdgeInsets.all(6),
                            child: FilledButton.tonal(
                              onPressed: () => app.allerChaine(c.numero),
                              child: Text(c.nom, style: const TextStyle(fontSize: 20)),
                            ),
                          ),
                      ]),
                    ),
                  TextButton(
                    onPressed: () => ScaffoldMessenger.of(context)
                        .showSnackBar(const SnackBar(content: Text('Garde le doigt appuyé pour quitter le mode facile.'))),
                    onLongPress: () => Confort.instance.choisirFacile(false),
                    child: const Text('Quitter (appui long)'),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
