import 'package:flutter/material.dart';

/// Couleurs des surfaces de l'app, qui suivent le thème clair ou sombre.
/// Elles prennent le contexte : les écrans se remettent à jour tout seuls
/// quand on change de thème.
class AppColors {
  static bool light(BuildContext c) => Theme.of(c).brightness == Brightness.light;

  /// Fond des cartes et vignettes.
  static Color card(BuildContext c) =>
      light(c) ? const Color(0xFFFFFFFF) : const Color(0xFF1A1C22);

  /// Fond des touches rondes et des boutons.
  static Color key(BuildContext c) =>
      light(c) ? const Color(0xFFEDEDF2) : const Color(0xFF1C1E24);

  /// Variante un peu plus claire (touches du clavier, centre de la croix).
  static Color key2(BuildContext c) =>
      light(c) ? const Color(0xFFE2E2EA) : const Color(0xFF23262E);

  /// Fond des champs et bandeaux.
  static Color field(BuildContext c) =>
      light(c) ? const Color(0xFFEDEDF2) : const Color(0xFF15171C);

  /// Dégradé du pavé tactile et de la croix directionnelle.
  static Color pad1(BuildContext c) =>
      light(c) ? const Color(0xFFF7F7FB) : const Color(0xFF23262E);
  static Color pad2(BuildContext c) =>
      light(c) ? const Color(0xFFE8E8EF) : const Color(0xFF16181D);

  /// Texte secondaire.
  static Color muted(BuildContext c) =>
      light(c) ? const Color(0xFF5B5B66) : Colors.white60;

  /// Bouton d'allumage.
  static Color powerBg(BuildContext c) =>
      light(c) ? const Color(0xFFFFE3E3) : const Color(0xFF3A1518);
  static Color powerFg(BuildContext c) =>
      light(c) ? const Color(0xFFD32F2F) : const Color(0xFFFF6B6B);

  /// Texte discret (astuces).
  static Color faint(BuildContext c) =>
      light(c) ? const Color(0xFF8A8A96) : Colors.white38;
}
