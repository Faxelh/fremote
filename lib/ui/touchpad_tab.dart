import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import '../protocol/keycodes.dart';
import '../services/app_state.dart';
import 'widgets.dart';
import 'i18n_text.dart';
import 'palette.dart';

/// Pavé tactile : glisser = flèches, toucher = OK, appui long = OK maintenu.
class TouchpadTab extends StatefulWidget {
  const TouchpadTab({super.key});

  @override
  State<TouchpadTab> createState() => _TouchpadTabState();
}

class _TouchpadTabState extends State<TouchpadTab> {
  static const _step = 38.0;
  Offset _acc = Offset.zero;
  String _hint = 'Glisse pour naviguer · Touche pour valider';

  final app = AppState.instance;

  void _onPanUpdate(DragUpdateDetails d) {
    _acc += d.delta;
    while (_acc.dx.abs() >= _step || _acc.dy.abs() >= _step) {
      if (_acc.dx.abs() > _acc.dy.abs()) {
        final right = _acc.dx > 0;
        app.sendKey(right ? TvKey.right : TvKey.left);
        _acc = Offset(_acc.dx - (right ? _step : -_step), 0);
      } else {
        final down = _acc.dy > 0;
        app.sendKey(down ? TvKey.down : TvKey.up);
        _acc = Offset(0, _acc.dy - (down ? _step : -_step));
      }
      HapticFeedback.selectionClick();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.mediumImpact();
                app.sendKey(TvKey.center);
              },
              onLongPressStart: (_) {
                HapticFeedback.heavyImpact();
                setState(() => _hint = 'OK maintenu…');
                app.sendKey(TvKey.center, direction: KeyDirection.startLong);
              },
              onLongPressEnd: (_) {
                setState(() => _hint = 'Glisse pour naviguer · Touche pour valider');
                app.sendKey(TvKey.center, direction: KeyDirection.endLong);
              },
              onPanStart: (_) => _acc = Offset.zero,
              onPanUpdate: _onPanUpdate,
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(28),
                  gradient:  LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [AppColors.pad1(context), AppColors.pad2(context)],
                  ),
                  border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.4)),
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.touch_app_outlined, size: 48, color: scheme.onSurfaceVariant),
                      const SizedBox(height: 10),
                      Text(_hint, style: TextStyle(color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              TvButton(icon: Icons.arrow_back, onPressed: () => app.sendKey(TvKey.back)),
              TvButton(icon: Icons.home_rounded, onPressed: () => app.sendKey(TvKey.home)),
              TvButton(icon: Icons.play_arrow_rounded, onPressed: () => app.sendKey(TvKey.playPause)),
              TvButton(icon: Icons.volume_down, repeat: true, onPressed: () => app.sendKey(TvKey.volumeDown)),
              TvButton(icon: Icons.volume_up, repeat: true, onPressed: () => app.sendKey(TvKey.volumeUp)),
            ],
          ),
        ],
      ),
    );
  }
}
