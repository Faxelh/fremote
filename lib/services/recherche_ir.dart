// Trouver le code infrarouge tout seul : Fremote envoie les codes de volume un
// par un et écoute, par le Wi‑Fi, si le volume de la TV bouge.
import '../protocol/keycodes.dart';
import 'hors_wifi.dart';

/// Ce que la recherche demande au monde extérieur : remplaçable pour les essais.
abstract class EcouteTv {
  bool get connectee;
  bool get allumee;
  int get volume;
  int get volumeMax;
  Future<bool> infrarouge(String code);

  /// Touche envoyée par le Wi‑Fi.
  Future<void> touche(int code);
  Future<void> attendre(int ms);
}

enum FinRecherche { trouve, eteinte, rien, sansVolume, deconnectee, emetteur, arret }

class RechercheIr {
  RechercheIr(this.tv, this.telecommandes);

  final EcouteTv tv;
  final List<Telecommande> telecommandes;
  bool _arret = false;

  void arreter() => _arret = true;

  /// Codes distincts, dans l'ordre des télécommandes. [touche] : volume + ou −.
  List<String> codes(int touche) =>
      {for (final t in telecommandes) if (t[touche] != null) t[touche]!}.toList();

  Future<bool> _bouge(int avant, int ms) async {
    for (var t = 0; t < ms; t += 40) {
      if (tv.volume != avant) return true;
      await tv.attendre(40);
    }
    return tv.volume != avant;
  }

  /// Le code fait-il vraiment bouger le volume, deux fois de suite ?
  Future<bool> _confirme(String code) async {
    for (var i = 0; i < 2; i++) {
      await tv.attendre(500);
      final avant = tv.volume;
      if (!await tv.infrarouge(code) || !await _bouge(avant, 1200)) return false;
    }
    return true;
  }

  /// Renvoie la raison de fin et les télécommandes qui restent possibles.
  Future<(FinRecherche, List<Telecommande>)> lancer(void Function(int fait, int total) avance) async {
    if (!tv.connectee) return (FinRecherche.deconnectee, const <Telecommande>[]);
    // La TV annonce-t-elle son volume ? Une barre de son ou une box HDMI peut le cacher.
    var avant = tv.volume;
    await tv.touche(TvKey.volumeDown);
    if (!await _bouge(avant, 1500)) {
      await tv.touche(TvKey.volumeUp);
      if (!await _bouge(avant, 1500)) return (FinRecherche.sansVolume, const <Telecommande>[]);
    }
    // On cherche avec « volume + » ; de la marge au-dessus évite de buter au maximum.
    for (var i = 0; i < 6 && tv.volumeMax > 0 && tv.volume > tv.volumeMax - 5; i++) {
      await tv.touche(TvKey.volumeDown);
      await tv.attendre(250);
    }
    const touche = TvKey.volumeUp;
    final liste = codes(touche);
    for (var i = 0; i < liste.length; i++) {
      if (_arret) return (FinRecherche.arret, const <Telecommande>[]);
      avance(i + 1, liste.length);
      avant = tv.volume;
      if (!await tv.infrarouge(liste[i])) return (FinRecherche.emetteur, const <Telecommande>[]);
      final bouge = await _bouge(avant, 360);
      if (!tv.connectee || !tv.allumee) {
        // Ce « volume » éteint cette TV : c'est donc son code d'allumage.
        return (
          FinRecherche.eteinte,
          [for (var k = i; k >= 0 && k > i - 4; k--) <int, String>{TvKey.power: liste[k]}],
        );
      }
      if (!bouge) continue;
      // La réponse peut arriver en retard : on vérifie aussi les codes d'avant.
      for (var k = i; k >= 0 && k > i - 4; k--) {
        if (_arret) return (FinRecherche.arret, const <Telecommande>[]);
        if (await _confirme(liste[k])) {
          return (
            FinRecherche.trouve,
            [for (final t in telecommandes) if (t[touche] == liste[k]) t],
          );
        }
      }
    }
    return (FinRecherche.rien, const <Telecommande>[]);
  }
}
