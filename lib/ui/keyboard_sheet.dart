import 'package:flutter/material.dart' hide Text;

import '../protocol/keycodes.dart';
import '../services/app_state.dart';
import 'i18n_text.dart';
import '../services/i18n.dart';
import 'palette.dart';

/// Clavier : tu tapes sur le téléphone, le texte arrive dans le champ actif
/// de la TV (recherche YouTube, Netflix, identifiants…).
Future<void> showKeyboardSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _KeyboardSheet(),
  );
}

class _KeyboardSheet extends StatefulWidget {
  const _KeyboardSheet();

  @override
  State<_KeyboardSheet> createState() => _KeyboardSheetState();
}

class _KeyboardSheetState extends State<_KeyboardSheet> {
  final _controller = TextEditingController();
  final app = AppState.instance;
  final List<String> _history = [];

  Future<void> _send({bool thenEnter = false}) async {
    final text = _controller.text;
    if (text.isEmpty) return;
    if (app.keysMode) {
      for (final ch in text.characters) {
        await app.typeChar(ch);
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
    } else {
      await app.sendText(text);
    }
    if (thenEnter) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await app.sendKey(TvKey.enter);
    }
    setState(() {
      _history.remove(text);
      _history.insert(0, text);
      if (_history.length > 6) _history.removeLast();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, bottom + 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Clavier', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
           Text(
            'Sélectionne d\'abord un champ de recherche sur la TV.',
            style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _send(thenEnter: true),
            decoration: InputDecoration(
              hintText: tr('Tape ta recherche…'),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              suffixIcon: IconButton(
                icon: const Icon(Icons.clear),
                onPressed: _controller.clear,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              IconButton.filledTonal(
                tooltip: tr('Effacer un caractère sur la TV'),
                onPressed: () => app.sendKey(TvKey.del),
                icon: const Icon(Icons.backspace_outlined),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _send(),
                  child: const Text('Envoyer'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _send(thenEnter: true),
                  icon: const Icon(Icons.search),
                  label: const Text('Rechercher'),
                ),
              ),
            ],
          ),
          if (_history.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final h in _history)
                  ActionChip(
                    label: Text(h),
                    onPressed: () {
                      _controller.text = h;
                      _controller.selection =
                          TextSelection.collapsed(offset: h.length);
                    },
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
