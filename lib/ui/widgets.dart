import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import '../services/app_state.dart';
import 'i18n_text.dart';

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
    HapticFeedback.lightImpact();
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
      color: widget.color ?? const Color(0xFF1C1E24),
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
        color: const Color(0xFF1C1E24),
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
        return const SizedBox.shrink();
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
        color = scheme.errorContainer;
        action = TextButton(onPressed: app.connect, child: const Text('Réessayer'));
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
