import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import '../protocol/autres_tv.dart';
import '../protocol/pairing.dart';
import '../services/app_state.dart';
import '../services/models.dart';
import 'i18n_text.dart';
import '../services/i18n.dart';

/// Affiche l'assistant d'appairage. Renvoie true si l'appairage a réussi.
Future<bool> showPairingDialog(BuildContext context, TvDevice tv) async {
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _PairingDialog(tv: tv),
  );
  return ok ?? false;
}

enum _Step { preparing, code, verifying, error }

class _PairingDialog extends StatefulWidget {
  const _PairingDialog({required this.tv});
  final TvDevice tv;

  @override
  State<_PairingDialog> createState() => _PairingDialogState();
}

class _PairingDialogState extends State<_PairingDialog> {
  final app = AppState.instance;
  final _code = TextEditingController();
  PairingSession? _session;
  AutreTv? _autre;
  Completer<String?>? _codeAttendu;

  bool get _google => widget.tv.marque == MarqueTv.google;
  int get _longueur => _google ? _session?.longueurCode ?? 6 : 4;
  _Step _step = _Step.preparing;
  String _status = '';
  String? _error;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _begin();
  }

  Future<void> _begin() async {
    setState(() {
      _step = _Step.preparing;
      _error = null;
      _status = app.hasIdentity
          ? 'Connexion à la TV…'
          : 'Création de la clé de sécurité (une seule fois, ~10 s)…';
    });
    if (!_google) return _autreMarque();
    try {
      if (!app.hasIdentity) {
        await app.identity();
        if (!mounted) return;
        setState(() => _status = 'Connexion à la TV…');
      }
      _session = await app.beginPairing(widget.tv);
      if (!mounted) return;
      setState(() => _step = _Step.code);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _step = _Step.error;
        _error = e is PairingException ? e.message : 'Erreur : $e';
      });
    }
  }

  /// Samsung, LG, Roku, Fire TV : la TV demande l'accord. Vizio : elle affiche un code.
  Future<void> _autreMarque() async {
    try {
      await app.associerAutre(
        widget.tv,
        dire: (m) {
          if (mounted) setState(() => _status = m);
        },
        demanderCode: () {
          final attendu = _codeAttendu = Completer<String?>();
          if (mounted) setState(() => _step = _Step.code);
          return attendu.future;
        },
        ouverte: (c) => _autre = c,
      );
      _done = true;
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _step = _Step.error;
        _error = e is PairingException ? e.message : 'Erreur : $e';
      });
    }
  }

  Future<void> _submit() async {
    final attendu = _codeAttendu;
    if (attendu != null) {
      if (_code.text.length != _longueur || attendu.isCompleted) return;
      setState(() => _step = _Step.verifying);
      attendu.complete(_code.text);
      return;
    }
    final session = _session;
    if (session == null) return;
    setState(() {
      _step = _Step.verifying;
      _error = null;
    });
    try {
      await app.finishPairing(widget.tv, session, _code.text);
      _done = true;
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      final message = e is PairingException ? e.message : 'Erreur : $e';
      // Un code mal saisi (vérification locale) permet de réessayer
      // sans relancer l'appairage.
      final retryable = message.startsWith('Code incorrect') ||
          message.startsWith('Le code doit');
      setState(() {
        _step = retryable ? _Step.code : _Step.error;
        _error = message;
      });
    }
  }

  @override
  void dispose() {
    if (!_done) {
      _session?.close();
      final attendu = _codeAttendu;
      if (attendu != null && !attendu.isCompleted) {
        attendu.complete(null);
      } else {
        _autre?.close();
      }
    }
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget content;
    List<Widget> actions;
    switch (_step) {
      case _Step.preparing:
      case _Step.verifying:
        content = Row(
          children: [
            const SizedBox(
                width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
            const SizedBox(width: 16),
            Expanded(child: Text(_step == _Step.verifying ? 'Vérification du code…' : _status)),
          ],
        );
        actions = [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
        ];
      case _Step.code:
        content = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_longueur == 4
                ? 'Tape le code à 4 caractères affiché sur ta TV.'
                : 'Tape le code à 6 caractères affiché sur ta TV.'),
            const SizedBox(height: 14),
            TextField(
              controller: _code,
              autofocus: true,
              textAlign: TextAlign.center,
              textCapitalization: TextCapitalization.characters,
              autocorrect: false,
              enableSuggestions: false,
              style: const TextStyle(fontSize: 28, letterSpacing: 8, fontWeight: FontWeight.w600),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp('[0-9a-fA-F]')),
                LengthLimitingTextInputFormatter(_longueur),
                _UpperCase(),
              ],
              decoration: InputDecoration(
                hintText: !_google ? '1234' : _longueur == 4 ? 'A1B2' : tr('A1B2C3'),
                errorText: _error,
                errorMaxLines: 3,
                border: const OutlineInputBorder(),
              ),
              onSubmitted: (_) => _submit(),
            ),
          ],
        );
        actions = [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
          FilledButton(onPressed: _submit, child: const Text('Valider')),
        ];
      case _Step.error:
        content = Text(_error ?? 'Erreur inconnue');
        actions = [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Fermer')),
          FilledButton(onPressed: _begin, child: const Text('Réessayer')),
        ];
    }
    return AlertDialog(
      title: Text('Appairer ${widget.tv.name}'),
      content: content,
      actions: actions,
    );
  }
}

class _UpperCase extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) =>
      newValue.copyWith(text: newValue.text.toUpperCase());
}
