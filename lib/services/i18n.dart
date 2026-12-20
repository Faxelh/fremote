// Traductions : français (langue de référence), anglais, espagnol, russe, allemand.
// Les textes français servent de clés ; s'il manque une traduction, le français s'affiche.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'i18n_strings.dart';

class Lang {
  const Lang(this.code, this.name);
  final String code;
  final String name;
}

const languages = [
  Lang('system', 'Langue du téléphone'),
  Lang('fr', 'Français'),
  Lang('en', 'English'),
  Lang('es', 'Español'),
  Lang('ru', 'Русский'),
  Lang('de', 'Deutsch'),
];

class LocaleService extends ChangeNotifier {
  LocaleService._();
  static final LocaleService instance = LocaleService._();

  String choice = 'system';
  String current = 'fr';

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    choice = p.getString('lang') ?? 'system';
    _resolve();
  }

  void _resolve() {
    if (choice != 'system') {
      current = choice;
      return;
    }
    var code = 'fr';
    try {
      code = ui.PlatformDispatcher.instance.locale.languageCode;
    } catch (_) {
      code = Platform.localeName.split(RegExp('[_-]')).first;
    }
    current = const ['fr', 'en', 'es', 'ru', 'de'].contains(code) ? code : 'en';
  }

  Future<void> set(String code) async {
    choice = code;
    _resolve();
    final p = await SharedPreferences.getInstance();
    await p.setString('lang', code);
    notifyListeners();
  }

  /// Langue pour la reconnaissance vocale.
  String get speechLocale => switch (current) {
        'en' => 'en_US',
        'es' => 'es_ES',
        'ru' => 'ru_RU',
        'de' => 'de_DE',
        _ => 'fr_FR',
      };
}

/// Traduit un texte français.
String tr(String fr) {
  final lang = LocaleService.instance.current;
  if (lang == 'fr') return fr;
  return translations[lang]?[fr] ?? fr;
}

/// Traduit un texte avec des variables : trf('Bonjour {nom}', {'nom': 'Ana'}).
String trf(String fr, Map<String, String> vars) {
  var s = tr(fr);
  vars.forEach((k, v) => s = s.replaceAll('{$k}', v));
  return s;
}
