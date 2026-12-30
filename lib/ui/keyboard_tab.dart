import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import '../protocol/keycodes.dart';
import '../services/vibre.dart';
import '../services/app_state.dart';
import '../services/i18n.dart';
import 'azerty_tab.dart';
import 'i18n_text.dart';
import 'keyboard_sheet.dart';
import 'palette.dart';

/// Onglet Clavier : clavier du téléphone (synchronisé en direct avec la TV)
/// ou clavier AZERTY intégré.
class KeyboardTab extends StatefulWidget {
  const KeyboardTab({super.key});

  @override
  State<KeyboardTab> createState() => _KeyboardTabState();
}

class _KeyboardTabState extends State<KeyboardTab> {
  int _mode = 0; // 0 = clavier du téléphone, 1 = AZERTY intégré

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: SegmentedButton<int>(
            segments: [
              ButtonSegment(
                  value: 0,
                  icon: Icon(Platform.isWindows ? Icons.computer : Icons.smartphone),
                  label: Text(Platform.isWindows ? 'Ordinateur' : 'Téléphone')),
              const ButtonSegment(value: 1, icon: Icon(Icons.keyboard_alt_outlined), label: Text('AZERTY')),
            ],
            selected: {_mode},
            onSelectionChanged: (v) => setState(() => _mode = v.first),
          ),
        ),
        Expanded(child: _mode == 0 ? const PhoneKeyboard() : const AzertyTab()),
      ],
    );
  }
}

/// Le clavier du téléphone (Gboard, iOS…) : chaque lettre tapée ou effacée
/// est reproduite aussitôt dans le champ de la TV.
class PhoneKeyboard extends StatefulWidget {
  const PhoneKeyboard({super.key});

  @override
  State<PhoneKeyboard> createState() => _PhoneKeyboardState();
}

class _PhoneKeyboardState extends State<PhoneKeyboard> {
  final app = AppState.instance;
  final _c = TextEditingController();
  final _focus = FocusNode();
  String _last = '';
  DateTime _lastLocalEdit = DateTime(2000);
  String _lastRemote = '';

  @override
  void initState() {
    super.initState();
    app.addListener(_fromTv);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    app.removeListener(_fromTv);
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Le texte du champ de la TV change : on l'affiche (sans le renvoyer).
  void _fromTv() {
    final remote = app.connection?.fieldText ?? '';
    if (remote == _lastRemote) return;
    _lastRemote = remote;
    if (DateTime.now().difference(_lastLocalEdit) < const Duration(milliseconds: 1200)) return;
    if (remote == _c.text) return;
    _last = remote;
    _c.value = TextEditingValue(
      text: remote,
      selection: TextSelection.collapsed(offset: remote.length),
    );
    if (mounted) setState(() {});
  }

  Future<void> _onChanged(String value) async {
    _lastLocalEdit = DateTime.now();
    final old = _last;
    _last = value;
    var p = 0;
    while (p < old.length && p < value.length && old[p] == value[p]) {
      p++;
    }
    final deletions = old.length - p;
    final insertion = value.substring(p);
    if (mounted) setState(() {});
    await app.taper(deletions, insertion);
  }

  Future<void> _clearAll() async {
    final n = _c.text.length + 2;
    _lastLocalEdit = DateTime.now();
    _c.clear();
    _last = '';
    if (mounted) setState(() {});
    await app.taper(n, '');
  }

  Future<void> _enter() async {
    Vibre.mediumImpact();
    // Sans champ ouvert sur la TV, Entrée ouvrirait l'app sélectionnée à l'écran.
    if (_c.text.trim().isNotEmpty && app.connection?.champOuvert != true) {
      if (await rechercherSurTv(context, _c.text, dejaEcrit: true)) {
        _c.clear();
        _last = '';
        if (mounted) setState(() {});
      }
      return;
    }
    await app.sendKey(TvKey.enter);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = app.connection?.fieldLabel ?? '';
    final imeActive = app.connection?.champOuvert ?? false;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      children: [
        Row(
          children: [
            Icon(imeActive ? Icons.link : Icons.link_off,
                size: 16, color: imeActive ? Colors.greenAccent : AppColors.faint(context)),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                imeActive
                    ? (label.isNotEmpty ? label : 'Champ de la TV synchronisé')
                    : 'Sélectionne un champ de saisie sur la TV',
                style:  TextStyle(fontSize: 12, color: AppColors.muted(context)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _c,
          focusNode: _focus,
          autocorrect: false,
          enableSuggestions: false,
          minLines: 1,
          maxLines: 3,
          textInputAction: TextInputAction.search,
          style: const TextStyle(fontSize: 20),
          onChanged: _onChanged,
          onSubmitted: (_) {
            _enter();
            _focus.requestFocus();
          },
          decoration: InputDecoration(
            hintText: tr('Tape ici, le texte apparaît sur la TV…'),
            filled: true,
            fillColor: scheme.surfaceContainerHighest,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
            suffixIcon: _c.text.isEmpty
                ? null
                : IconButton(icon: const Icon(Icons.clear), onPressed: _clearAll),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _Action(icon: Icons.backspace_outlined, label: 'Effacer', onTap: () {
              app.sendKey(TvKey.del);
              if (_c.text.isNotEmpty) {
                final t = _c.text.substring(0, _c.text.length - 1);
                _c.text = t;
                _last = t;
                setState(() {});
              }
            }),
            _Action(icon: Icons.keyboard_return, label: 'Entrée', onTap: _enter, primary: true),
            _Action(icon: Icons.search, label: 'Recherche', onTap: () => app.sendKey(TvKey.search)),
            _Action(icon: Icons.arrow_back, label: 'Retour', onTap: () => app.sendKey(TvKey.back)),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _Action(icon: Icons.chevron_left, label: '◀', onTap: () => app.sendKey(TvKey.left)),
            _Action(icon: Icons.keyboard_arrow_up, label: '▲', onTap: () => app.sendKey(TvKey.up)),
            _Action(icon: Icons.keyboard_arrow_down, label: '▼', onTap: () => app.sendKey(TvKey.down)),
            _Action(icon: Icons.chevron_right, label: '▶', onTap: () => app.sendKey(TvKey.right)),
          ],
        ),
        const SizedBox(height: 12),
         Text(
          'Astuce : le texte du champ de la TV s\'affiche ici quand la TV le partage. '
          'Si rien ne s\'écrit, essaie le mode de clavier dans Réglages.',
          style: TextStyle(fontSize: 12, color: AppColors.faint(context)),
        ),
      ],
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.label, required this.onTap, this.primary = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: Material(
          color: primary ? scheme.primaryContainer : AppColors.key(context),
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              Vibre.selectionClick();
              onTap();
            },
            child: SizedBox(
              height: 56,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 22),
                  if (label.length > 1)
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(label, style: const TextStyle(fontSize: 11)),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
