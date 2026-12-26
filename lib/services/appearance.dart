// Apparence (comme Cinevo) : couleur d'accent, police et taille du texte.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppFont {
  const AppFont(this.name, this.family);
  final String name;
  final String? family;
}

class AppIcon {
  const AppIcon(this.id, this.name);
  final String id;
  final String name;
  String get preview => 'assets/icon/apercu_${id.toLowerCase()}.png';
}

class AppearanceService extends ChangeNotifier {
  AppearanceService._();
  static final AppearanceService instance = AppearanceService._();

  static const _channel = MethodChannel('fremote/update');

  static const icons = [
    AppIcon('Original', 'Original'),
    AppIcon('Nuit', 'Nuit'),
    AppIcon('Corail', 'Corail'),
    AppIcon('Foret', 'Forêt'),
    AppIcon('Violet', 'Violet'),
    AppIcon('Minimal', 'Minimal'),
  ];

  static const accents = <int>[
    0xFF4F8CFF, // bleu
    0xFF00C7BE, // turquoise
    0xFF34C759, // vert
    0xFFFF9500, // orange
    0xFFFF375F, // rose
    0xFFAF52DE, // violet
    0xFFFFD60A, // jaune
  ];

  static List<AppFont> get fonts => Platform.isWindows
      ? const [
          AppFont('Système', null),
          AppFont('Segoe UI', 'Segoe UI'),
          AppFont('Calibri', 'Calibri'),
          AppFont('Verdana', 'Verdana'),
          AppFont('Trebuchet MS', 'Trebuchet MS'),
          AppFont('Georgia', 'Georgia'),
          AppFont('Consolas', 'Consolas'),
        ]
      : Platform.isIOS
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
  ThemeMode mode = ThemeMode.dark;
  String icon = 'Original';

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    accent = p.getInt('look.accent') ?? accents.first;
    font = p.getString('look.font');
    textScale = p.getDouble('look.scale') ?? 1.0;
    icon = p.getString('look.icon') ?? 'Original';
    mode = switch (p.getString('look.mode')) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    };
  }

  String get modeName => switch (mode) {
        ThemeMode.light => 'Clair',
        ThemeMode.system => 'Comme le téléphone',
        _ => 'Sombre',
      };

  Future<void> setMode(ThemeMode m) async {
    mode = m;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setString('look.mode', switch (m) {
      ThemeMode.light => 'light',
      ThemeMode.system => 'system',
      _ => 'dark',
    });
  }

  String get iconName =>
      icons.firstWhere((i) => i.id == icon, orElse: () => icons.first).name;

  /// Change l'icône de l'app. Renvoie null si c'est fait, sinon le problème.
  Future<String?> setIcon(String id) async {
    try {
      await _channel.invokeMethod<bool>('setIcon', id);
      icon = id;
      notifyListeners();
      final p = await SharedPreferences.getInstance();
      await p.setString('look.icon', id);
      return null;
    } on PlatformException catch (e) {
      return e.message ?? 'Changement d\'icône impossible';
    } catch (e) {
      return 'Changement d\'icône impossible sur cet appareil';
    }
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

  ThemeData theme(Brightness b) {
    final seed = Color(accent);
    final dark = b == Brightness.dark;
    final bg = dark ? const Color(0xFF0B0B0F) : const Color(0xFFF4F4F8);
    final surface = dark ? const Color(0xFF15151B) : Colors.white;
    final card = dark ? const Color(0xFF1A1A22) : Colors.white;
    return ThemeData(
      useMaterial3: true,
      brightness: b,
      fontFamily: font,
      colorScheme: ColorScheme.fromSeed(
        seedColor: seed,
        brightness: b,
        primary: seed,
        surface: surface,
      ),
      scaffoldBackgroundColor: bg,
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: dark ? const Color(0xFF111116) : Colors.white,
        indicatorColor: seed.withValues(alpha: 0.22),
        height: 66,
      ),
      cardTheme: CardThemeData(
        color: card,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: dark ? const Color(0xFF1E1E26) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
    );
  }

}
