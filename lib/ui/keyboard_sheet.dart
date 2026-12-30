import 'package:flutter/material.dart' hide Text;

import '../protocol/keycodes.dart';
import '../services/app_state.dart';
import 'i18n_text.dart';
import '../services/i18n.dart';
import 'palette.dart';
import 'send_link_screen.dart';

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

/// Rechercher, sans jamais valider au hasard : un site ou une app s'ouvre ; dans un champ ouvert, le texte est écrit
/// puis validé ; sinon on demande où chercher. Renvoie vrai si le texte a été utilisé.
Future<bool> rechercherSurTv(BuildContext context, String texte, {bool dejaEcrit = false}) async {
  final app = AppState.instance;
  final t = texte.trim();
  if (t.isEmpty) return false;
  void dire(String m) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(m)));

  Future<void> ecrire() async {
    if (!dejaEcrit) app.keysMode ? await app.typeText(t) : await app.sendText(t);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    await app.sendKey(TvKey.enter);
  }

  if (app.connection?.champOuvert == true) {
    await ecrire();
    return true;
  }
  final d = Service.destination(t);
  if (d != null) {
    await app.launch(d.lien);
    dire(trf('Ouverture de {app}', {'app': d.nom}));
    return true;
  }
  if (!context.mounted) return false;
  final choix = await showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text(trf('Chercher « {q} » où ?', {'q': t})),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text('Aucun champ de texte n\'est ouvert sur la TV.', style: TextStyle(fontSize: 13, color: AppColors.muted(ctx))),
        ),
        for (final s in Service.tous.where((s) => const {'YouTube', 'Netflix', 'Google'}.contains(s.nom)))
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, s.modele.replaceAll('{q}', Uri.encodeQueryComponent(t))),
            child: ListTile(leading: Icon(s.icone, color: s.couleur), title: Text(s.nom)),
          ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, 'tv'),
          child: const ListTile(leading: Icon(Icons.manage_search), title: Text('Recherche de la TV')),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, 'ecrire'),
          child: const ListTile(leading: Icon(Icons.keyboard), title: Text('Écrire quand même, un champ est ouvert')),
        ),
      ],
    ),
  );
  if (choix == null) return false;
  if (choix == 'ecrire') {
    await ecrire();
  } else if (choix == 'tv') {
    await app.sendKey(TvKey.search);
    // La TV annonce son champ quand il est prêt ; sans lui, rien n'est validé.
    for (var i = 0; i < 40 && app.connection?.champOuvert != true; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (app.connection?.champOuvert != true) {
      dire(tr('La TV n\'a pas ouvert sa recherche. Choisis YouTube ou Netflix, ou ouvre un champ sur la TV.'));
      return false;
    }
    app.keysMode ? await app.typeText(t) : await app.sendText(t);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    await app.sendKey(TvKey.enter);
  } else {
    await app.launch(choix);
  }
  return true;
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
    if (thenEnter) {
      if (!await rechercherSurTv(context, text)) return;
    } else if (app.keysMode) {
      for (final ch in text.characters) {
        await app.typeChar(ch);
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
    } else {
      await app.sendText(text);
    }
    if (!mounted) return;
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
            'Une app (YouTube), un site, ou ta recherche : Fremote l\'ouvre au bon endroit.',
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
