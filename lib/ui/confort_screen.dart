import 'dart:io';

import 'package:flutter/material.dart' hide Text;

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
            ],
          );
        },
      ),
    );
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
