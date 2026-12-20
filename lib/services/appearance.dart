// Apparence (comme Cinevo) : couleur d'accent, police et taille du texte.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppFont {
  const AppFont(this.name, this.family);
  final String name;
  final String? family;
}

class AppearanceService extends ChangeNotifier {
  AppearanceService._();
  static final AppearanceService instance = AppearanceService._();

  static const accents = <int>[
    0xFF4F8CFF, // bleu
    0xFF00C7BE, // turquoise
    0xFF34C759, // vert
    0xFFFF9500, // orange
    0xFFFF375F, // rose
    0xFFAF52DE, // violet
    0xFFFFD60A, // jaune
  ];

  static List<AppFont> get fonts => Platform.isIOS
      ? const [
          AppFont('Système', null),
          AppFont('Avenir Next', 'Avenir Next'),
          AppFont('Helvetica Neue', 'Helvetica Neue'),
          AppFont('Futura', 'Futura'),
          AppFont('Gill Sans', 'Gill Sans'),
          AppFont('Georgia', 'Georgia'),
          AppFont('Didot', 'Didot'),
          AppFont('Courier New', 'Courier New'),
          AppFont('Chalkboard', 'Chalkboard SE'),
        ]
      : const [
          AppFont('Système', null),
          AppFont('Condensée', 'sans-serif-condensed'),
          AppFont('Fine', 'sans-serif-light'),
          AppFont('Medium', 'sans-serif-medium'),
          AppFont('Grasse', 'sans-serif-black'),
          AppFont('Serif', 'serif'),
          AppFont('Mono', 'monospace'),
          AppFont('Manuscrite', 'cursive'),
          AppFont('Décontractée', 'casual'),
          AppFont('Petites capitales', 'sans-serif-smallcaps'),
        ];

  int accent = accents.first;
  String? font;
  double textScale = 1.0;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    accent = p.getInt('look.accent') ?? accents.first;
    font = p.getString('look.font');
    textScale = p.getDouble('look.scale') ?? 1.0;
  }

  Future<void> setAccent(int v) async {
    accent = v;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setInt('look.accent', v);
  }

  Future<void> setFont(String? family) async {
    font = family;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    if (family == null) {
      await p.remove('look.font');
    } else {
      await p.setString('look.font', family);
    }
  }

  Future<void> setTextScale(double v) async {
    textScale = v.clamp(0.85, 1.3).toDouble();
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setDouble('look.scale', textScale);
  }

  String get fontName =>
      fonts.firstWhere((f) => f.family == font, orElse: () => fonts.first).name;

  ThemeData theme() {
    final seed = Color(accent);
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: font,
      colorScheme: ColorScheme.fromSeed(
        seedColor: seed,
        brightness: Brightness.dark,
        primary: seed,
        surface: const Color(0xFF15151B),
      ),
      scaffoldBackgroundColor: const Color(0xFF0B0B0F),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF0B0B0F),
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: const Color(0xFF111116),
        indicatorColor: seed.withValues(alpha: 0.22),
        height: 66,
      ),
      cardTheme: CardThemeData(
        color: const Color(0xFF1A1A22),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: const Color(0xFF1E1E26),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
    );
  }
}
