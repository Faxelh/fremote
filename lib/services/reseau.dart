// Le bon chemin vers la TV. Quand le Wi‑Fi n'a pas Internet, ou quand un VPN est allumé, Android
// envoie les connexions ailleurs (données mobiles) : la TV est vue, mais ne répond jamais.
import 'dart:io';

import 'package:flutter/services.dart';

/// Ce qui répond à l'adresse d'une TV Google qu'on n'arrive pas à appairer.
enum EtatTv {
  /// Le débogage ADB est ouvert : on peut la commander par là.
  adb,

  /// L'appareil est là, mais son service de télécommande est absent ou arrêté.
  sansService,

  /// Rien ne répond à cette adresse.
  absente,
}

class Reseau {
  static const _canal = MethodChannel('fremote/system');

  /// Fait passer Fremote par le Wi‑Fi, même si Android préfère un autre réseau.
  static Future<void> versTv() => _choisir(true);

  /// Rend à Android le choix du réseau, le temps de [travail] (mises à jour).
  static Future<T> parInternet<T>(Future<T> Function() travail) async {
    await _choisir(false);
    try {
      return await travail();
    } finally {
      await _choisir(true);
    }
  }

  static Future<void> _choisir(bool wifi) async {
    if (!Platform.isAndroid) return;
    try {
      await _canal.invokeMethod<bool>('parWifi', wifi);
    } catch (_) {}
  }

  /// « Connexion refusée » : un appareil est bien là, cette porte est fermée.
  static bool refus(Object e) =>
      e is SocketException && const {61, 111, 1225, 10061}.contains(e.osError?.errorCode);

  static Future<EtatTv> examiner(String hote, {int adb = 5555, List<int> autres = const [6467, 6466, 8009, 8008, 7000, 80]}) async {
    // true : ouverte, false : refusée, null : aucune réponse.
    Future<bool?> frapper(int porte) async {
      try {
        final s = await Socket.connect(hote, porte, timeout: const Duration(seconds: 4));
        s.destroy();
        return true;
      } catch (e) {
        return refus(e) ? false : null;
      }
    }

    final reponses = await Future.wait([adb, ...autres].map(frapper));
    if (reponses.first == true) return EtatTv.adb;
    return reponses.any((r) => r != null) ? EtatTv.sansService : EtatTv.absente;
  }
}
