import 'package:flutter/material.dart';

import '../services/appearance.dart';

/// Couleurs des surfaces de l'app, qui suivent le thème clair ou sombre.
class AppColors {
  static bool get _light => AppearanceService.isLight;

  /// Fond des cartes et vignettes.
  static Color get card => _light ? const Color(0xFFFFFFFF) : const Color(0xFF1A1C22);

  /// Fond des touches rondes et des boutons.
  static Color get key => _light ? const Color(0xFFEDEDF2) : const Color(0xFF1C1E24);

  /// Variante un peu plus claire (touches du clavier, centre de la croix).
  static Color get key2 => _light ? const Color(0xFFE2E2EA) : const Color(0xFF23262E);

  /// Fond des champs et bandeaux.
  static Color get field => _light ? const Color(0xFFEDEDF2) : const Color(0xFF15171C);

  /// Dégradé du pavé tactile et de la croix directionnelle.
  static Color get pad1 => _light ? const Color(0xFFF7F7FB) : const Color(0xFF23262E);
  static Color get pad2 => _light ? const Color(0xFFE8E8EF) : const Color(0xFF16181D);

  /// Texte secondaire.
  static Color get muted => _light ? const Color(0xFF5B5B66) : Colors.white60;

  /// Texte discret (astuces).
  static Color get faint => _light ? const Color(0xFF8A8A96) : Colors.white38;
}
