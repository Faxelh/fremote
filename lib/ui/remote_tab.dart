import 'package:flutter/material.dart';

import '../protocol/keycodes.dart';
import '../services/app_state.dart';
import '../services/voice_service.dart';
import 'widgets.dart';

class RemoteTab extends StatelessWidget {
  const RemoteTab({super.key, required this.onKeyboard});

  final VoidCallback onKeyboard;

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    void key(int k) => app.sendKey(k);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            TvButton(
              icon: Icons.power_settings_new,
              label: 'Power',
              color: const Color(0xFF3A1518),
              iconColor: const Color(0xFFFF6B6B),
              onPressed: () => key(TvKey.power),
            ),
            TvButton(icon: Icons.input, label: 'Source', onPressed: () => key(TvKey.input)),
            TvButton(icon: Icons.settings, label: 'Réglages', onPressed: () => key(TvKey.settings)),
            TvButton(icon: Icons.keyboard, label: 'Clavier', onPressed: onKeyboard),
          ],
        ),
        const SizedBox(height: 22),
        const Center(child: DPad()),
        const SizedBox(height: 22),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            TvButton(icon: Icons.arrow_back, label: 'Retour', onPressed: () => key(TvKey.back)),
            TvButton(icon: Icons.home_rounded, label: 'Accueil', onPressed: () => key(TvKey.home)),
            const MicButton(),
          ],
        ),
        const SizedBox(height: 22),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Rocker(
              label: 'VOL',
              onUp: () => key(TvKey.volumeUp),
              onDown: () => key(TvKey.volumeDown),
            ),
            Column(
              children: [
                TvButton(icon: Icons.volume_off, label: 'Muet', onPressed: () => key(TvKey.mute)),
                const SizedBox(height: 14),
                TvButton(icon: Icons.menu, label: 'Menu', onPressed: () => key(TvKey.menu)),
              ],
            ),
            Rocker(
              label: 'CH',
              upIcon: Icons.keyboard_arrow_up,
              downIcon: Icons.keyboard_arrow_down,
              onUp: () => key(TvKey.channelUp),
              onDown: () => key(TvKey.channelDown),
            ),
          ],
        ),
        const SizedBox(height: 22),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            TvButton(icon: Icons.skip_previous, size: 50, onPressed: () => key(TvKey.previous)),
            TvButton(icon: Icons.fast_rewind, size: 50, onPressed: () => key(TvKey.rewind)),
            TvButton(
              icon: Icons.play_arrow_rounded,
              size: 62,
              color: Theme.of(context).colorScheme.primaryContainer,
              onPressed: () => key(TvKey.playPause),
            ),
            TvButton(icon: Icons.fast_forward, size: 50, onPressed: () => key(TvKey.fastForward)),
            TvButton(icon: Icons.skip_next, size: 50, onPressed: () => key(TvKey.next)),
          ],
        ),
        const SizedBox(height: 18),
        const _NumberPad(),
      ],
    );
  }
}

class DPad extends StatelessWidget {
  const DPad({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    const size = 250.0;
    Widget arrow(IconData icon, int code, Alignment align) => Align(
          alignment: align,
          child: TvButton(
            icon: icon,
            size: 72,
            color: Colors.transparent,
            repeat: true,
            onPressed: () => app.sendKey(code),
          ),
        );
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [Color(0xFF23262E), Color(0xFF16181D)]),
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
              size: 96,
              color: const Color(0xFF2C3039),
              onPressed: () => app.sendKey(TvKey.center),
            ),
          ),
        ],
      ),
    );
  }
}

class _NumberPad extends StatelessWidget {
  const _NumberPad();

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        title: const Text('Pavé numérique'),
        childrenPadding: const EdgeInsets.only(bottom: 8),
        children: [
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 18,
            runSpacing: 12,
            children: [
              for (final d in [1, 2, 3, 4, 5, 6, 7, 8, 9, 0])
                Material(
                  color: const Color(0xFF1C1E24),
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => app.sendKey(TvKey.digit(d)),
                    child: SizedBox(
                      width: 60,
                      height: 60,
                      child: Center(
                        child: Text('$d',
                            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w500)),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}


/// Bouton Assistant : touche pour parler (la TV écoute), retouche pour finir.
class MicButton extends StatelessWidget {
  const MicButton({super.key, this.size = 60});
  final double size;

  @override
  Widget build(BuildContext context) {
    final voice = VoiceService.instance;
    return ListenableBuilder(
      listenable: voice,
      builder: (context, _) {
        final on = voice.listening;
        return TvButton(
          icon: on ? Icons.mic : Icons.mic_none,
          label: on ? 'Je t\'écoute…' : voice.starting ? '…' : 'Assistant',
          size: size,
          color: on ? const Color(0xFF1E5BFF) : null,
          iconColor: on ? Colors.white : null,
          onPressed: () async {
            await voice.toggle();
            final err = voice.error;
            if (err != null && context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
            }
          },
        );
      },
    );
  }
}
