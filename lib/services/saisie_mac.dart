// Saisie d'une adresse MAC ou IP : Fremote place les « : » et les « . » lui-même.
import 'package:flutter/services.dart';

/// « 7c013e » devient « 7C:01:3E: » au fil de la frappe, jusqu'à 12 caractères.
class SaisieMac extends TextInputFormatter {
  static final _hors = RegExp('[^0-9A-F]');

  static String _nets(String s) => s.toUpperCase().replaceAll(_hors, '');

  /// [suite] : un « : » suit aussi le dernier groupe complet, pour enchaîner.
  static String decouper(String chiffres, {bool suite = false}) {
    final h = chiffres.length > 12 ? chiffres.substring(0, 12) : chiffres;
    final b = StringBuffer();
    for (var i = 0; i < h.length; i++) {
      if (i > 0 && i.isEven) b.write(':');
      b.write(h[i]);
    }
    if (suite && h.isNotEmpty && h.length.isEven && h.length < 12) b.write(':');
    return b.toString();
  }

  @override
  TextEditingValue formatEditUpdate(TextEditingValue avant, TextEditingValue apres) {
    var h = _nets(apres.text);
    final fin = apres.selection.isValid ? apres.selection.end.clamp(0, apres.text.length) : apres.text.length;
    var place = _nets(apres.text.substring(0, fin)).length;
    final efface = apres.text.length < avant.text.length;
    // Effacer un « : » efface le caractère d'avant, sinon il reviendrait aussitôt.
    if (efface && h == _nets(avant.text) && place > 0) {
      h = h.substring(0, place - 1) + h.substring(place);
      place--;
    }
    if (h.length > 12) h = h.substring(0, 12);
    if (place > h.length) place = h.length;
    final texte = decouper(h, suite: !efface);
    final curseur = place == h.length ? texte.length : decouper(h.substring(0, place), suite: !efface).length;
    return TextEditingValue(text: texte, selection: TextSelection.collapsed(offset: curseur));
  }
}

/// « 192 » devient « 192. » ; une virgule ou une espace compte comme un point.
class SaisieIp extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue avant, TextEditingValue apres) {
    final auBout = !apres.selection.isValid || apres.selection.end >= apres.text.length;
    var t = apres.text.replaceAll(RegExp('[, ]'), '.').replaceAll(RegExp('[^0-9.]'), '');
    if (!auBout) return t == apres.text ? apres : avant;
    final groupes = t.replaceAll(RegExp(r'\.{2,}'), '.').split('.');
    t = groupes.take(4).map((g) => g.length > 3 ? g.substring(0, 3) : g).join('.');
    final dernier = groupes.last;
    if (apres.text.length > avant.text.length && groupes.length < 4 && dernier.length == 3) t += '.';
    return TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
  }
}
