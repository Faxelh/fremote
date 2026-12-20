import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import '../protocol/keycodes.dart';
import '../services/app_state.dart';
import 'i18n_text.dart';
import '../services/i18n.dart';
import 'palette.dart';

/// Clavier AZERTY intégré : chaque touche est envoyée tout de suite à la TV.
class AzertyTab extends StatefulWidget {
  const AzertyTab({super.key});

  @override
  State<AzertyTab> createState() => _AzertyTabState();
}

enum _Layer { letters, numbers, accents }

class _AzertyTabState extends State<AzertyTab> {
  final app = AppState.instance;
  bool _shift = false;
  bool _caps = false;
  _Layer _layer = _Layer.letters;
  String _typed = '';
  double _keyH = 50;

  static const _letters = [
    ['a', 'z', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'],
    ['q', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', 'm'],
    ['w', 'x', 'c', 'v', 'b', 'n', '\''],
  ];
  static const _numbers = [
    ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
    ['@', '#', '€', '&', '-', '_', '(', ')', '/', ':'],
    ['?', '!', '"', '+', '=', '%', '*'],
  ];
  static const _accents = [
    ['é', 'è', 'ê', 'ë', 'à', 'â', 'ç', 'ù', 'û', 'ü'],
    ['ô', 'ö', 'î', 'ï', 'œ', 'æ', '«', '»', ';', '\$'],
    ['<', '>', '[', ']', '{', '}', '~'],
  ];

  List<List<String>> get _rows => switch (_layer) {
        _Layer.letters => _letters,
        _Layer.numbers => _numbers,
        _Layer.accents => _accents,
      };

  void _type(String ch) {
    HapticFeedback.selectionClick();
    final upper = _layer != _Layer.numbers && (_shift || _caps);
    final out = upper ? ch.toUpperCase() : ch;
    app.typeChar(out);
    setState(() {
      _typed += out;
      if (_shift && !_caps) _shift = false;
    });
  }

  void _backspace() {
    HapticFeedback.selectionClick();
    app.sendKey(TvKey.del);
    if (_typed.isNotEmpty) {
      setState(() => _typed = _typed.substring(0, _typed.length - 1));
    }
  }

  void _enter() {
    HapticFeedback.mediumImpact();
    app.sendKey(TvKey.enter);
    setState(() => _typed = '');
  }

  Widget _key(String label,
      {VoidCallback? onTap,
      VoidCallback? onLongPress,
      int flex = 1,
      Color? color,
      IconData? icon,
      bool active = false}) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Material(
          color: active
              ? scheme.primary
              : color ?? AppColors.key2(context),
          borderRadius: BorderRadius.circular(9),
          child: InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: onTap ?? () => _type(label),
            onLongPress: onLongPress,
            child: SizedBox(
              height: _keyH,
              child: Center(
                child: icon != null
                    ? Icon(icon, size: 22, color: active ? scheme.onPrimary : null)
                    : Text(
                        _layer != _Layer.numbers && (_shift || _caps) && label.length == 1
                            ? label.toUpperCase()
                            : label,
                        style: TextStyle(
                          fontSize: label.length > 2 ? 14 : 20,
                          color: active ? scheme.onPrimary : null,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) => LayoutBuilder(builder: (context, c) {
      _keyH = ((c.maxHeight - 120) / 6 - 6).clamp(32.0, 56.0).toDouble();
      return Center(
        child: SizedBox(width: c.maxWidth > 720 ? 720 : c.maxWidth, child: _board(context)),
      );
    }),
    );
  }

  /// Texte réellement présent dans le champ de la TV (sinon ce qui a été tapé).
  String get _shown {
    final t = app.connection?.fieldText ?? '';
    return t.isNotEmpty ? t : _typed;
  }

  String get _label => app.connection?.fieldLabel ?? '';

  Widget _board(BuildContext context) {
    final rows = _rows;
    final special = AppColors.key2(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              color: AppColors.field(context),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                 Icon(Icons.tv, size: 18, color: AppColors.muted(context)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _shown.isEmpty
                        ? (_label.isNotEmpty ? _label : 'Sélectionne un champ sur la TV puis tape…')
                        : _shown,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      color: _shown.isEmpty
                          ? AppColors.faint(context)
                          : Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
                if (_shown.isNotEmpty)
                  IconButton(
                    tooltip: tr('Effacer tout sur la TV'),
                    icon: const Icon(Icons.delete_sweep_outlined),
                    onPressed: () {
                      final n = _shown.length + 2;
                      for (var i = 0; i < n; i++) {
                        app.sendKey(TvKey.del);
                      }
                      setState(() => _typed = '');
                    },
                  ),
              ],
            ),
          ),
          const Spacer(),
          for (var r = 0; r < rows.length; r++)
            Row(
              children: [
                if (r == 2)
                  _key('⇧',
                      flex: 2,
                      color: special,
                      icon: _caps ? Icons.keyboard_capslock : Icons.arrow_upward,
                      active: _shift || _caps,
                      onTap: () => setState(() {
                            if (_caps) {
                              _caps = false;
                              _shift = false;
                            } else {
                              _shift = !_shift;
                            }
                          }),
                      onLongPress: () => setState(() {
                            _caps = true;
                            _shift = true;
                          })),
                for (final k in rows[r]) _key(k),
                if (r == 2)
                  _key('⌫',
                      flex: 2,
                      color: special,
                      icon: Icons.backspace_outlined,
                      onTap: _backspace,
                      onLongPress: () {
                        for (var i = 0; i < 10; i++) {
                          app.sendKey(TvKey.del);
                        }
                        setState(() => _typed = '');
                      }),
              ],
            ),
          Row(
            children: [
              _key(_layer == _Layer.letters ? '123' : 'ABC',
                  flex: 2,
                  color: special,
                  onTap: () => setState(() =>
                      _layer = _layer == _Layer.letters ? _Layer.numbers : _Layer.letters)),
              _key('éàç',
                  flex: 2,
                  color: special,
                  active: _layer == _Layer.accents,
                  onTap: () => setState(() =>
                      _layer = _layer == _Layer.accents ? _Layer.letters : _Layer.accents)),
              _key(',', onTap: () => _type(',')),
              _key('espace', flex: 5, onTap: () => _type(' ')),
              _key('.', onTap: () => _type('.')),
              _key('⏎',
                  flex: 2,
                  color: Theme.of(context).colorScheme.primaryContainer,
                  icon: Icons.keyboard_return,
                  onTap: _enter),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              _key('◀', color: special, icon: Icons.chevron_left,
                  onTap: () => app.sendKey(TvKey.left)),
              _key('▶', color: special, icon: Icons.chevron_right,
                  onTap: () => app.sendKey(TvKey.right)),
              _key('Retour', flex: 2, color: special, icon: Icons.arrow_back,
                  onTap: () => app.sendKey(TvKey.back)),
              _key('Recherche', flex: 2, color: special, icon: Icons.search,
                  onTap: () => app.sendKey(TvKey.search)),
              _key('Masquer', flex: 2, color: special, icon: Icons.keyboard_hide_outlined,
                  onTap: () => app.sendKey(TvKey.back)),
            ],
          ),
        ],
      ),
    );
  }
}
