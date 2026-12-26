import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart' hide Text;

import '../protocol/keycodes.dart';
import '../services/app_state.dart';
import '../services/assistant.dart';
import '../services/i18n.dart';
import 'i18n_text.dart';
import 'shortcuts_ui.dart';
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
  int _page = 0; // 0 = télécommande, 1 = pavé numérique

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final w = math.min(c.maxWidth, 560.0);
      final scale = (w / 400).clamp(0.8, 1.35);
      return Center(
        child: SizedBox(
          width: w,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 0, icon: Icon(Icons.settings_remote), label: Text('Télécommande')),
                    ButtonSegment(value: 1, icon: Icon(Icons.dialpad), label: Text('Pavé numérique')),
                  ],
                  selected: {_page},
                  onSelectionChanged: (v) => setState(() => _page = v.first),
                ),
              ),
              if (_page == 0) const ShortcutsBar(),
              Expanded(
                child: _page == 0
                    ? _RemotePad(scale: scale.toDouble(), onKeyboard: widget.onKeyboard)
                    : _NumberPad(scale: scale.toDouble()),
              ),
            ],
          ),
        ),
      );
    });
  }
}

class _RemotePad extends StatelessWidget {
  const _RemotePad({required this.scale, required this.onKeyboard});
  final double scale;
  final VoidCallback onKeyboard;

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    void key(int k) => app.sendKey(k);
    final b = 60 * scale;
    final gap = 18 * scale;

    return ListView(
      padding: EdgeInsets.fromLTRB(16 * scale, 4, 16 * scale, 24),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            TvButton(
              icon: Icons.power_settings_new,
              label: 'Power',
              size: b,
              color: AppColors.powerBg(context),
              iconColor: AppColors.powerFg(context),
              onPressed: () => key(TvKey.power),
            ),
            TvButton(icon: Icons.input, label: 'Source', size: b, onPressed: () => key(TvKey.input)),
            TvButton(icon: Icons.settings, label: 'Réglages', size: b, onPressed: () => key(TvKey.settings)),
            TvButton(icon: Icons.keyboard, label: 'Clavier', size: b, onPressed: onKeyboard),
          ],
        ),
        SizedBox(height: gap),
        Center(child: DPad(size: 250 * scale)),
        SizedBox(height: gap),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            TvButton(icon: Icons.arrow_back, label: 'Retour', size: b, onPressed: () => key(TvKey.back)),
            TvButton(icon: Icons.home_rounded, label: 'Accueil', size: b, onPressed: () => key(TvKey.home)),
            MicButton(size: b),
          ],
        ),
        SizedBox(height: gap),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            Rocker(
              label: 'VOL',
              scale: scale,
              onUp: () => key(TvKey.volumeUp),
              onDown: () => key(TvKey.volumeDown),
            ),
            Column(
              children: [
                TvButton(icon: Icons.volume_off, label: 'Muet', size: b, onPressed: () => key(TvKey.mute)),
                SizedBox(height: 14 * scale),
                TvButton(icon: Icons.menu, label: 'Menu', size: b, onPressed: () => key(TvKey.menu)),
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
          ],
        ),
        SizedBox(height: gap),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            TvButton(icon: Icons.skip_previous, size: 50 * scale, onPressed: () => key(TvKey.previous)),
            TvButton(icon: Icons.fast_rewind, size: 50 * scale, onPressed: () => key(TvKey.rewind)),
            TvButton(
              icon: Icons.play_arrow_rounded,
              size: 62 * scale,
              color: Theme.of(context).colorScheme.primaryContainer,
              onPressed: () => key(TvKey.playPause),
            ),
            TvButton(icon: Icons.fast_forward, size: 50 * scale, onPressed: () => key(TvKey.fastForward)),
            TvButton(icon: Icons.skip_next, size: 50 * scale, onPressed: () => key(TvKey.next)),
          ],
        ),
      ],
    );
  }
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
