// Lecture de NOUVEAUTES.md : ce qui change, version par version, rangé en
// Nouveautés / Correctifs / Plus rapide comme dans Cinevo et Music.
enum Genre { nouveaute, correctif, rapidite }

class VersionNotes {
  const VersionNotes(this.version, this.lignes);
  final String version;
  final List<String> lignes;
}

class Nouveautes {
  static final _titre = RegExp(r'^#*\s*Fremote\s+(\d+(?:\.\d+)+)', caseSensitive: false);
  static final _correctif = RegExp(
      r"corrig|correction|bug|plant|crash|répar|réglé|erreur|échou|figé|écran noir|bloqu|impossible de|ne s'ouvr|disparai|n'appara|ne marchait|ne fonctionn",
      caseSensitive: false);
  static final _rapidite = RegExp(
      r'rapide|fluide|perform|batterie|chauff|mémoire|lenteur|plus léger|économ|stabilité',
      caseSensitive: false);

  static List<VersionNotes> lire(String texte) {
    final sortie = <VersionNotes>[];
    for (final brute in texte.split('\n')) {
      final ligne = brute.trim();
      final titre = _titre.firstMatch(ligne);
      if (titre != null) {
        sortie.add(VersionNotes(titre.group(1)!, []));
      } else if (ligne.startsWith('- ') && sortie.isNotEmpty) {
        sortie.last.lignes.add(ligne.substring(2).trim());
      }
    }
    return sortie;
  }

  /// Le dernier chiffre est un numéro de compilation (2.15.120) : seuls les deux premiers comptent.
  static int rang(String version) {
    final n = version.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    return n.first * 10000 + (n.length > 1 ? n[1] : 0);
  }

  /// Les versions que l'utilisateur n'a pas encore.
  static List<VersionNotes> depuis(List<VersionNotes> toutes, String installee) =>
      toutes.where((v) => rang(v.version) > rang(installee)).toList();

  static Genre genre(String ligne) {
    if (_correctif.hasMatch(ligne)) return Genre.correctif;
    if (_rapidite.hasMatch(ligne)) return Genre.rapidite;
    return Genre.nouveaute;
  }

  static Map<Genre, List<String>> ranger(Iterable<VersionNotes> versions) {
    final sortie = {for (final g in Genre.values) g: <String>[]};
    for (final v in versions) {
      for (final l in v.lignes) {
        sortie[genre(l)]!.add(l);
      }
    }
    return sortie..removeWhere((_, l) => l.isEmpty);
  }
}
