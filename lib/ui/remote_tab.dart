import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import '../protocol/keycodes.dart';
import '../services/app_state.dart';
import '../services/assistant.dart';
import '../services/i18n.dart';
import '../services/confort.dart';
import '../services/rappels.dart';
import 'confort_screen.dart';
import 'i18n_text.dart';
import 'rappels_screen.dart';
import '../services/vibre.dart';
import 'shortcuts_ui.dart';
import 'touchpad_tab.dart';
import 'widgets.dart';
import 'palette.dart';

/// Télécommande : s'adapte à la taille de l'écran (téléphone, tablette, paysage).
class RemoteTab extends StatefulWidget {
  const RemoteTab({super.key, required this.onKeyboard});

  final VoidCallback onKeyboard;

  @override
  State<RemoteTab> createState() => _RemoteTabState();
}

class _RemoteTabState extends State<RemoteTab> {
  int _page = 0; // 0 = télécommande, 1 = pavé tactile, 2 = chiffres

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    return LayoutBuilder(builder: (context, c) {
      final w = math.min(c.maxWidth, 560.0);
      final scale = (w / 400).clamp(0.8, 1.35).toDouble();
      return Center(
        child: SizedBox(
          width: w,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: SegmentedButton<int>(
                        showSelectedIcon: false,
                        segments: [
                          ButtonSegment(value: 0, icon: const Icon(Icons.gamepad_outlined), tooltip: tr('Touches')),
                          ButtonSegment(value: 1, icon: const Icon(Icons.touch_app_outlined), tooltip: tr('Pavé tactile')),
                          ButtonSegment(value: 2, icon: const Icon(Icons.dialpad), tooltip: tr('Chiffres')),
                        ],
                        selected: {_page},
                        onSelectionChanged: (v) => setState(() => _page = v.first),
                      ),
                    ),
                    const SizedBox(width: 12),
                    TvButton(icon: Icons.home_rounded, size: 48, onPressed: () => app.sendKey(TvKey.home)),
                    const SizedBox(width: 10),
                    TvButton(
                      icon: Icons.power_settings_new,
                      size: 48,
                      color: AppColors.powerBg(context),
                      iconColor: AppColors.powerFg(context),
                      onPressed: () => app.sendKey(TvKey.power),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: switch (_page) {
                  0 => _RemotePad(scale: scale, onKeyboard: widget.onKeyboard),
                  1 => const TouchpadTab(),
                  _ => _NumberPad(scale: scale),
                },
              ),
            ],
          ),
        ),
      );
    });
  }
}

/// Toutes les touches d'une vraie télécommande sur un seul écran.
class _RemotePad extends StatelessWidget {
  const _RemotePad({required this.scale, required this.onKeyboard});
  final double scale;
  final VoidCallback onKeyboard;

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    void key(int k) => app.sendKey(k);
    final cote = 62 * scale;
    final petit = 44 * scale;

    /// Touche à texte, au coin de la croix.
    Widget mot(String nom, int touche) => _Mot(nom: nom, largeur: cote, hauteur: 40 * scale, onPressed: () => key(touche));
    Widget couleur(Color c, String nom, int touche) =>
        _Couleur(couleur: c, nom: nom, largeur: 46 * scale, hauteur: 30 * scale, onPressed: () => key(touche));
    Widget rond(IconData icone, String nom, int touche, {Color? encre}) => Semantics(
          button: true,
          label: tr(nom),
          child: TvButton(icon: icone, size: petit, iconColor: encre, onPressed: () => key(touche)),
        );
    Widget colonne(List<Widget> l) =>
        SizedBox(width: cote, child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: l));

    return LayoutBuilder(builder: (context, c) {
      final marge = 12 * scale;
      final croix = math.min(236 * scale, c.maxWidth - 2 * marge - 2 * cote - 8);
      return ListView(
        padding: EdgeInsets.fromLTRB(marge, 4, marge, 24),
        children: [
          SizedBox(
            height: croix,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                colonne([
                  mot('Outils', TvKey.tools),
                  couleur(const Color(0xFFD93A3A), 'Rouge', TvKey.red),
                  couleur(const Color(0xFF2E9E4F), 'Vert', TvKey.green),
                  mot('Retour', TvKey.back),
                ]),
                DPad(size: croix),
                colonne([
                  mot('Infos', TvKey.info),
                  couleur(const Color(0xFFE3B71F), 'Jaune', TvKey.yellow),
                  couleur(const Color(0xFF2F62D9), 'Bleu', TvKey.blue),
                  mot('Quitter', TvKey.exit),
                ]),
              ],
            ),
          ),
          SizedBox(height: 18 * scale),
          SizedBox(
            height: 154 * scale,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                colonne([
                  rond(Icons.play_arrow_rounded, 'Lecture', TvKey.play),
                  rond(Icons.pause, 'Pause', TvKey.pause),
                  rond(Icons.stop, 'Stop', TvKey.stop),
                ]),
                Rocker(label: 'VOL', scale: scale, onUp: () => key(TvKey.volumeUp), onDown: () => key(TvKey.volumeDown)),
                Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final (nom, touche) in const [('Menu', TvKey.menu), ('Muet', TvKey.mute), ('Source', TvKey.input)])
                      _Mot(nom: nom, largeur: 74 * scale, hauteur: petit, onPressed: () => key(touche)),
                  ],
                ),
                Rocker(
                  label: 'CH',
                  scale: scale,
                  upIcon: Icons.keyboard_arrow_up,
                  downIcon: Icons.keyboard_arrow_down,
                  onUp: () => key(TvKey.channelUp),
                  onDown: () => key(TvKey.channelDown),
                ),
                colonne([
                  rond(Icons.fast_forward, 'Avance rapide', TvKey.fastForward),
                  rond(Icons.fast_rewind, 'Retour rapide', TvKey.rewind),
                  rond(Icons.fiber_manual_record, 'Enregistrer', TvKey.record, encre: const Color(0xFFE53935)),
                ]),
              ],
            ),
          ),
          SizedBox(height: 18 * scale),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TvButton(icon: Icons.skip_previous, size: petit, onPressed: () => key(TvKey.previous)),
              MicButton(size: 54 * scale),
              TvButton(
                icon: Icons.play_arrow_rounded,
                size: 58 * scale,
                color: Theme.of(context).colorScheme.primaryContainer,
                onPressed: () => key(TvKey.playPause),
              ),
              TvButton(icon: Icons.keyboard, label: 'Clavier', size: 54 * scale, onPressed: onKeyboard),
              TvButton(icon: Icons.skip_next, size: petit, onPressed: () => key(TvKey.next)),
            ],
          ),
          SizedBox(height: 14 * scale),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final (icone, nom, touche) in const [
                (Icons.view_list, 'Guide', TvKey.guide),
                (Icons.list, 'Liste', TvKey.channelList),
                (Icons.undo, 'Avant', TvKey.lastChannel),
                (Icons.closed_caption_outlined, 'Sous-titres', TvKey.captions),
                (Icons.settings, 'Réglages', TvKey.settings),
              ])
                Expanded(child: TvButton(icon: icone, label: nom, size: 50 * scale, onPressed: () => key(touche))),
            ],
          ),
          SizedBox(height: 10 * scale),
          const ShortcutsBar(),
          const _MesChaines(),
        ],
      );
    });
  }
}

class _Mot extends StatelessWidget {
  const _Mot({required this.nom, required this.largeur, required this.hauteur, required this.onPressed});
  final String nom;
  final double largeur;
  final double hauteur;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.key(context),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            Vibre.lightImpact();
            onPressed();
          },
          child: SizedBox(
            width: largeur,
            height: hauteur,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(nom, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                ),
              ),
            ),
          ),
        ),
      );
}

class _Couleur extends StatelessWidget {
  const _Couleur({required this.couleur, required this.nom, required this.largeur, required this.hauteur, required this.onPressed});
  final Color couleur;
  final String nom;
  final double largeur;
  final double hauteur;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: tr(nom),
        child: Material(
          color: couleur,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              Vibre.lightImpact();
              onPressed();
            },
            child: SizedBox(width: largeur, height: hauteur),
          ),
        ),
      );
}

class DPad extends StatelessWidget {
  const DPad({super.key, this.size = 250});
  final double size;

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    Widget arrow(IconData icon, int code, Alignment align) => Align(
          alignment: align,
          child: TvButton(
            icon: icon,
            size: size * 0.29,
            color: Colors.transparent,
            repeat: true,
            onPressed: () => app.sendKey(code),
          ),
        );
    return Container(
      width: size,
      height: size,
      decoration:  BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [AppColors.key2(context), AppColors.pad2(context)]),
      ),
      child: Stack(
        children: [
          arrow(Icons.keyboard_arrow_up, TvKey.up, Alignment.topCenter),
          arrow(Icons.keyboard_arrow_down, TvKey.down, Alignment.bottomCenter),
          arrow(Icons.keyboard_arrow_left, TvKey.left, Alignment.centerLeft),
          arrow(Icons.keyboard_arrow_right, TvKey.right, Alignment.centerRight),
          Center(
            child: TvButton(
              icon: Icons.circle_outlined,
              size: size * 0.38,
              color: AppColors.key2(context),
              onPressed: () => app.sendKey(TvKey.center),
            ),
          ),
        ],
      ),
    );
  }
}

/// Pavé numérique bien visible (chaînes, codes PIN…).
class _NumberPad extends StatelessWidget {
  const _NumberPad({required this.scale});
  final double scale;

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    Widget digit(int d) => _Key(
          label: '$d',
          scale: scale,
          onTap: () => app.sendKey(TvKey.digit(d)),
        );
    Widget row(List<Widget> keys) => Padding(
          padding: EdgeInsets.symmetric(vertical: 7 * scale),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: keys),
        );
    return ListView(
      padding: EdgeInsets.symmetric(horizontal: 24 * scale, vertical: 8),
      children: [
        row([digit(1), digit(2), digit(3)]),
        row([digit(4), digit(5), digit(6)]),
        row([digit(7), digit(8), digit(9)]),
        row([
          _Key(icon: Icons.info_outline, scale: scale, onTap: () => app.sendKey(TvKey.info)),
          digit(0),
          _Key(icon: Icons.backspace_outlined, scale: scale, onTap: () => app.sendKey(TvKey.del)),
        ]),
        SizedBox(height: 16 * scale),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            Rocker(label: 'CH', scale: scale, upIcon: Icons.keyboard_arrow_up,
                downIcon: Icons.keyboard_arrow_down,
                onUp: () => app.sendKey(TvKey.channelUp), onDown: () => app.sendKey(TvKey.channelDown)),
            Column(children: [
              TvButton(icon: Icons.check, label: 'OK', size: 60 * scale, onPressed: () => app.sendKey(TvKey.center)),
              SizedBox(height: 12 * scale),
              TvButton(icon: Icons.list_alt, label: 'Guide', size: 60 * scale, onPressed: () => app.sendKey(TvKey.guide)),
            ]),
            Rocker(label: 'VOL', scale: scale,
                onUp: () => app.sendKey(TvKey.volumeUp), onDown: () => app.sendKey(TvKey.volumeDown)),
          ],
        ),
      ],
    );
  }
}

/// Aides rapides et chaînes préférées, sous les touches.
class _MesChaines extends StatelessWidget {
  const _MesChaines();

  Future<void> _ajouter(BuildContext context) async {
    final nom = TextEditingController();
    final numero = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ajouter une chaîne'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: nom, autofocus: true, decoration: InputDecoration(labelText: tr('Nom de la chaîne'))),
            const SizedBox(height: 8),
            TextField(
              controller: numero,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
              decoration: InputDecoration(labelText: tr('Numéro')),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Ajouter')),
        ],
      ),
    );
    final n = numero.text.trim();
    if (ok != true || n.isEmpty) return;
    await AppState.instance.garderChaine(nom.text.trim().isEmpty ? n : nom.text.trim(), n);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          ActionChip(
            avatar: const Icon(Icons.volume_off, size: 18),
            label: const Text('Couper la pub'),
            onPressed: () => Confort.instance.couperPub(60),
          ),
          ActionChip(
            avatar: const Icon(Icons.auto_awesome, size: 18),
            label: const Text('Confort'),
            onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const ConfortScreen())),
          ),
        ]),
        const SizedBox(height: 14),
        const Text('Mes chaînes', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        ListenableBuilder(
          listenable: app,
          builder: (context, _) => Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in app.chaines)
                InputChip(
                  label: Text(c.nom == c.numero ? c.nom : '${c.numero} · ${c.nom}'),
                  onPressed: () => app.allerChaine(c.numero),
                  onDeleted: () => app.retirerChaine(c.numero),
                ),
              ActionChip(
                avatar: const Icon(Icons.add, size: 18),
                label: const Text('Ajouter une chaîne'),
                onPressed: () => _ajouter(context),
              ),
              if (Rappels.possible)
                ActionChip(
                  avatar: const Icon(Icons.notifications_none, size: 18),
                  label: const Text('Rappels'),
                  onPressed: () =>
                      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const RappelsScreen())),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Certaines touches n\'existent pas sur toutes les TV : elles ne font alors rien.',
          style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
        ),
      ],
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({this.label, this.icon, required this.scale, required this.onTap});
  final String? label;
  final IconData? icon;
  final double scale;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final size = 76 * scale;
    return Material(
      color: AppColors.key(context),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Center(
            child: icon != null
                ? Icon(icon, size: 26 * scale)
                : Text(label!, style: TextStyle(fontSize: 28 * scale, fontWeight: FontWeight.w500)),
          ),
        ),
      ),
    );
  }
}

/// Bouton Assistant : touche, dis ta commande (« ouvre Netflix »,
/// « ouvre YouTube et va sur la chaîne de H5 », « monte le volume »…).
class MicButton extends StatelessWidget {
  const MicButton({super.key, this.size = 60});
  final double size;

  @override
  Widget build(BuildContext context) {
    final a = AssistantService.instance;
    return ListenableBuilder(
      listenable: a,
      builder: (context, _) {
        final on = a.listening;
        return TvButton(
          icon: on ? Icons.mic : Icons.mic_none,
          label: on ? 'Je t\'écoute…' : 'Assistant',
          size: size,
          color: on ? const Color(0xFF1E5BFF) : null,
          iconColor: on ? Colors.white : null,
          onPressed: () async {
            if (!on) showAssistantSheet(context);
            if (!Platform.isWindows) await a.toggle();
          },
        );
      },
    );
  }
}

/// Fenêtre qui montre ce que l'Assistant entend et ce qu'il a fait.
void showAssistantSheet(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      final a = AssistantService.instance;
      return ListenableBuilder(
        listenable: a,
        builder: (ctx, _) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(a.listening ? Icons.graphic_eq : Icons.assistant,
                    size: 48, color: Theme.of(ctx).colorScheme.primary),
                const SizedBox(height: 12),
                Text(
                  a.heard.isNotEmpty
                      ? '« ${a.heard} »'
                      : (a.listening ? 'Parle maintenant…' : 'Touche le micro et parle'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 18),
                ),
                const SizedBox(height: 10),
                if (a.result != null)
                  Text('✅ ${a.result}', textAlign: TextAlign.center),
                if (a.error != null)
                  Text(a.error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
                if (Platform.isWindows) ...[
                  const SizedBox(height: 12),
                  // Un ordinateur n'a pas toujours de micro : la commande peut s'écrire.
                  TextField(
                    autofocus: true,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.keyboard),
                      hintText: tr('Ou écris ta commande, puis Entrée'),
                    ),
                    onSubmitted: a.executer,
                  ),
                ],
                const SizedBox(height: 12),
                 Text(
                  'Exemples : « ouvre Netflix », « ouvre YouTube et va sur la chaîne de H5 », '
                  '« monte le volume », « pause », « chaîne 5 »',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: a.toggle,
                  icon: Icon(a.listening ? Icons.stop : Icons.mic),
                  label: Text(a.listening ? 'Arrêter' : 'Parler'),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
