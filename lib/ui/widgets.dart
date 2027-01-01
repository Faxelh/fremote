import 'dart:async';

import 'package:flutter/material.dart' hide Text;

import '../protocol/autres_tv.dart';
import '../services/vibre.dart';
import '../services/app_state.dart';
import 'i18n_text.dart';
import '../services/i18n.dart';
import 'hors_wifi_screen.dart';
import '../services/hors_wifi.dart';
import 'palette.dart';

/// Bouton rond de télécommande. Si [repeat] est vrai, maintenir le doigt
/// répète la touche (pratique pour le volume).
class TvButton extends StatefulWidget {
  const TvButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.label,
    this.size = 60,
    this.color,
    this.iconColor,
    this.repeat = false,
  });

  final IconData icon;
  final VoidCallback onPressed;
  final String? label;
  final double size;
  final Color? color;
  final Color? iconColor;
  final bool repeat;

  @override
  State<TvButton> createState() => _TvButtonState();
}

class _TvButtonState extends State<TvButton> {
  Timer? _timer;

  void _fire() {
    Vibre.lightImpact();
    widget.onPressed();
  }

  void _startRepeat() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 160), (_) => _fire());
  }

  void _stopRepeat() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    _stopRepeat();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final button = Material(
      color: widget.color ?? AppColors.key(context),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _fire,
        onLongPress: widget.repeat ? _startRepeat : null,
        onTapCancel: _stopRepeat,
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: Icon(widget.icon,
              size: widget.size * 0.42, color: widget.iconColor ?? scheme.onSurface),
        ),
      ),
    );
    final wrapped = widget.repeat
        ? Listener(onPointerUp: (_) => _stopRepeat(), child: button)
        : button;
    if (widget.label == null) return wrapped;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        wrapped,
        const SizedBox(height: 4),
        Text(widget.label!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
      ],
    );
  }
}

/// Bouton « bascule » vertical (volume / chaînes).
class Rocker extends StatelessWidget {
  const Rocker({
    super.key,
    required this.label,
    required this.onUp,
    required this.onDown,
    this.upIcon = Icons.add,
    this.downIcon = Icons.remove,
    this.scale = 1,
  });

  final double scale;
  final String label;
  final VoidCallback onUp;
  final VoidCallback onDown;
  final IconData upIcon;
  final IconData downIcon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 66 * scale,
      padding: EdgeInsets.symmetric(vertical: 6 * scale),
      decoration: BoxDecoration(
        color: AppColors.key(context),
        borderRadius: BorderRadius.circular(34 * scale),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TvButton(icon: upIcon, onPressed: onUp, size: 54 * scale, color: Colors.transparent, repeat: true),
          Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
          TvButton(icon: downIcon, onPressed: onDown, size: 54 * scale, color: Colors.transparent, repeat: true),
        ],
      ),
    );
  }
}

/// Bandeau d'état de connexion.
class StatusBanner extends StatelessWidget {
  const StatusBanner({super.key, required this.onPair, required this.onAddTv});

  final VoidCallback onPair;
  final VoidCallback onAddTv;

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final scheme = Theme.of(context).colorScheme;
    final String text;
    final Widget action;
    Color color = scheme.surfaceContainerHighest;
    switch (app.status) {
      case ConnStatus.connected:
        final c = app.connection;
        if (c is! AutreTv || !c.limitee || HorsWifi.instance.pret) return const SizedBox.shrink();
        text = 'Cette TV accepte le volume, les photos et les vidéos, pas les flèches. Ajoute l\'infrarouge ou le Bluetooth pour le reste.';
        action = FilledButton.tonal(
          onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const HorsWifiScreen())),
          child: const Text('Ajouter'),
        );
      case ConnStatus.connecting:
        text = 'Connexion à ${app.active?.name ?? 'la TV'}…';
        action = const SizedBox(
            width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2));
      case ConnStatus.needsPairing:
        text = app.message ?? 'Appairage nécessaire';
        color = scheme.tertiaryContainer;
        action = FilledButton(onPressed: onPair, child: const Text('Appairer'));
      case ConnStatus.unreachable:
        text = app.message ?? 'TV injoignable';
        final direct = HorsWifi.instance.pretSur;
        if (!direct) color = scheme.errorContainer;
        action = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!direct)
              IconButton(
                tooltip: tr('Allumer sans Wi‑Fi'),
                icon: const Icon(Icons.power_settings_new, size: 20),
                onPressed: () => Navigator.push(
                    context, MaterialPageRoute<void>(builder: (_) => const HorsWifiScreen())),
              ),
            TextButton(onPressed: app.connect, child: const Text('Réessayer')),
          ],
        );
      case ConnStatus.noTv:
        text = 'Aucune TV enregistrée';
        action = FilledButton(onPressed: onAddTv, child: const Text('Ajouter'));
      case ConnStatus.idle:
        text = app.message ?? 'Déconnecté';
        action = TextButton(onPressed: app.connect, child: const Text('Connecter'));
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
          const SizedBox(width: 8),
          action,
        ],
      ),
    );
  }
}


/// Bandeau de volume : apparaît quand les boutons du téléphone pilotent la TV.
class VolumeOverlay extends StatefulWidget {
  const VolumeOverlay({super.key});

  @override
  State<VolumeOverlay> createState() => _VolumeOverlayState();
}

class _VolumeOverlayState extends State<VolumeOverlay> {
  final app = AppState.instance;
  StreamSubscription<bool>? _sub;
  Timer? _hide;
  bool _show = false;
  bool _up = true;

  @override
  void initState() {
    super.initState();
    _sub = app.volumePresses.stream.listen((up) {
      if (!mounted) return;
      setState(() {
        _show = true;
        _up = up;
      });
      _hide?.cancel();
      _hide = Timer(const Duration(milliseconds: 1400), () {
        if (mounted) setState(() => _show = false);
      });
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final conn = app.connection;
    final max = conn?.volumeMax ?? 0;
    final level = conn?.volume ?? 0;
    final scheme = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: _show ? 1 : 0,
        duration: const Duration(milliseconds: 180),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.82),
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  (conn?.muted ?? false)
                      ? Icons.volume_off
                      : (_up ? Icons.volume_up : Icons.volume_down),
                  size: 40,
                  color: Colors.white,
                ),
                const SizedBox(height: 8),
                const Text('Volume TV', style: TextStyle(fontSize: 12, color: Colors.white70)),
                if (max > 0) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: 150,
                    child: LinearProgressIndicator(
                      value: level / max,
                      minHeight: 6,
                      backgroundColor: AppColors.faint(context),
                      color: scheme.primary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text('$level / $max', style: const TextStyle(color: Colors.white)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
