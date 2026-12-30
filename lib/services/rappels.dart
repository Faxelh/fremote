// Rappels de programme : une notification à l'heure de l'émission, même quand Fremote est fermé.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'i18n.dart';

class Rappel {
  const Rappel({required this.id, required this.nom, required this.quand, this.numero = '', this.jours = 0});

  final int id;
  final String nom;
  final String numero;
  final DateTime quand;

  /// 0 = une fois, 1 = chaque jour, 7 = chaque semaine.
  final int jours;

  /// Prochaine sonnerie, ou null si le rappel est passé. L'heure de la montre reste la même au changement d'heure.
  DateTime? prochain(DateTime maintenant) {
    var d = quand;
    if (d.isAfter(maintenant)) return d;
    if (jours == 0) return null;
    final ecart = maintenant.difference(d).inDays ~/ jours * jours;
    d = DateTime(d.year, d.month, d.day + ecart, d.hour, d.minute);
    while (!d.isAfter(maintenant)) {
      d = DateTime(d.year, d.month, d.day + jours, d.hour, d.minute);
    }
    return d;
  }

  Map<String, dynamic> toJson() =>
      {'id': id, 'nom': nom, 'numero': numero, 'quand': quand.millisecondsSinceEpoch, 'jours': jours};

  factory Rappel.fromJson(Map<String, dynamic> j) => Rappel(
        id: j['id'] as int,
        nom: j['nom'] as String,
        numero: j['numero'] as String? ?? '',
        quand: DateTime.fromMillisecondsSinceEpoch(j['quand'] as int),
        jours: j['jours'] as int? ?? 0,
      );
}

class Rappels extends ChangeNotifier {
  Rappels._();
  static final Rappels instance = Rappels._();
  static const _canal = MethodChannel('fremote/rappels');

  /// Un ordinateur éteint ne prévient personne : réservé au téléphone.
  static bool get possible => Platform.isAndroid || Platform.isIOS;

  List<Rappel> liste = [];
  bool _lu = false;

  Future<void> charger() async {
    if (_lu) return;
    _lu = true;
    try {
      final brut = (await SharedPreferences.getInstance()).getString('rappels');
      if (brut != null) {
        liste = [for (final j in jsonDecode(brut) as List) Rappel.fromJson(Map<String, dynamic>.from(j as Map))];
      }
    } catch (_) {}
    liste.removeWhere((r) => r.prochain(DateTime.now()) == null);
    _trier();
  }

  void _trier() {
    final t = DateTime.now();
    liste.sort((a, b) => (a.prochain(t) ?? a.quand).compareTo(b.prochain(t) ?? b.quand));
    notifyListeners();
  }

  /// Faux si le téléphone refuse les notifications.
  Future<bool> ajouter({required String nom, required String numero, required DateTime quand, required int jours}) async {
    await charger();
    if (await _canal.invokeMethod<bool>('autoriser') != true) return false;
    final id = DateTime.now().millisecondsSinceEpoch ~/ 100 % 1000000000;
    final r = Rappel(id: id, nom: nom, numero: numero, quand: quand, jours: jours);
    await _canal.invokeMethod<void>('programmer', {
      'id': id,
      'titre': nom,
      'texte': numero.isEmpty ? tr('Ton programme commence.') : trf('Ton programme commence sur la chaîne {n}.', {'n': numero}),
      'quand': quand.millisecondsSinceEpoch,
      'jours': jours,
    });
    liste.add(r);
    await _garder();
    return true;
  }

  Future<void> retirer(Rappel r) async {
    liste.removeWhere((x) => x.id == r.id);
    await _garder();
    await _canal.invokeMethod<void>('annuler', r.id);
  }

  Future<void> _garder() async {
    _trier();
    await (await SharedPreferences.getInstance()).setString('rappels', jsonEncode(liste));
  }
}
