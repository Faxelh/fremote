import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'adb_service.dart';
import 'app_state.dart';

/// Un raccourci : ouvre éventuellement une app, rejoue une suite d'appuis,
/// puis écrit un texte. De quoi atteindre « Reprendre », « Favoris » ou
/// « Mes téléchargements » d'une app de la TV en une seule touche.
class Raccourci {
  Raccourci({
    required this.id,
    required this.nom,
    this.icone = 0,
    this.couleur = 0,
    this.app = '',
    this.attente = 2500,
    List<int>? touches,
    List<int>? pauses,
    this.texte = '',
    this.vitesse = 1.0,
    List<String>? cibles,
  })  : cibles = cibles ?? <String>[],
        touches = touches ?? <int>[],
        pauses = pauses ?? <int>[];

  final String id;
  String nom;

  /// Index dans [Raccourcis.icones] et [Raccourcis.couleurs] : on ne stocke
  /// pas l'IconData elle-même, sinon l'icône disparaît du build final.
  int icone;
  int couleur;

  /// Ce qu'il faut ouvrir avant : un paquet Android (via ADB) ou un lien.
  String app;

  /// Temps laissé à l'app pour s'afficher, en millisecondes.
  int attente;

  /// Codes des touches à rejouer et pause avant chacune.
  List<int> touches;
  List<int> pauses;

  /// Texte écrit à la fin (recherche, identifiant…).
  String texte;

  /// Noms d'éléments à toucher après les appuis : « Favoris », « Reprendre »…
  /// Fremote lit ce qui est affiché sur la TV et touche le bouton portant ce
  /// nom, où qu'il se trouve. C'est une cible, pas une direction.
  final List<String> cibles;

  /// Multiplie les pauses au rejeu. 2 = deux fois plus lent, pour les apps
  /// qui mettent du temps à déplacer le curseur.
  double vitesse;

  IconData get iconeData => Raccourcis.icones[icone % Raccourcis.icones.length];
  Color get couleurData =>
      Raccourcis.couleurs[couleur % Raccourcis.couleurs.length];

  Map<String, Object> get json => {
        'id': id,
        'n': nom,
        'i': icone,
        'c': couleur,
        'a': app,
        'w': attente,
        'k': touches,
        'p': pauses,
        't': texte,
        'v': vitesse,
        'c2': cibles,
      };

  static Raccourci? lire(String brut) {
    try {
      final m = jsonDecode(brut) as Map<String, dynamic>;
      return Raccourci(
        id: m['id'] as String,
        nom: m['n'] as String,
        icone: (m['i'] as num?)?.toInt() ?? 0,
        couleur: (m['c'] as num?)?.toInt() ?? 0,
        app: (m['a'] as String?) ?? '',
        attente: (m['w'] as num?)?.toInt() ?? 2500,
        touches: ((m['k'] as List?) ?? const []).map((e) => (e as num).toInt()).toList(),
        pauses: ((m['p'] as List?) ?? const []).map((e) => (e as num).toInt()).toList(),
        texte: (m['t'] as String?) ?? '',
        vitesse: (m['v'] as num?)?.toDouble() ?? 1.0,
        cibles: ((m['c2'] as List?) ?? const []).map((e) => '$e').toList(),
      );
    } catch (_) {
      return null;
    }
  }

  Raccourci copie() => Raccourci(
        id: id,
        nom: nom,
        icone: icone,
        couleur: couleur,
        app: app,
        attente: attente,
        touches: [...touches],
        pauses: [...pauses],
        texte: texte,
        vitesse: vitesse,
        cibles: [...cibles],
      );
}

/// Modèle proposé quand on crée un raccourci, repris des apps de TV
/// courantes (easyplaytv, MovieBox…) : le nom et l'icône sont prêts,
/// il reste à enregistrer le chemin.
class ModeleRaccourci {
  const ModeleRaccourci(this.nom, this.icone, this.couleur);
  final String nom;
  final int icone;
  final int couleur;
}

class Raccourcis extends ChangeNotifier {
  Raccourcis._();
  static final instance = Raccourcis._();

  /// Liste figée : l'index est ce qu'on enregistre. Ne jamais réordonner,
  /// seulement ajouter à la fin.
  static const icones = <IconData>[
    Icons.play_arrow,          // 0
    Icons.replay,              // 1  reprendre
    Icons.star,                // 2
    Icons.favorite,            // 3
    Icons.bookmark,            // 4  favoris
    Icons.download,            // 5  téléchargements
    Icons.folder,              // 6
    Icons.history,             // 7
    Icons.search,              // 8
    Icons.home,                // 9
    Icons.apps,                // 10
    Icons.movie,               // 11
    Icons.live_tv,             // 12
    Icons.sports_soccer,       // 13
    Icons.tv,                  // 14
    Icons.subtitles,           // 15
    Icons.settings,            // 16
    Icons.person,              // 17
    Icons.grid_view,           // 18
    Icons.skip_next,           // 19
    Icons.queue_play_next,     // 20
    Icons.language,            // 21
    Icons.hd,                  // 22
    Icons.child_care,          // 23
    Icons.music_note,          // 24
    Icons.bolt,                // 25
  ];

  static const couleurs = <Color>[
    Color(0xFF4F8CFF),
    Color(0xFF2EA86A),
    Color(0xFFE53935),
    Color(0xFFFF7A50),
    Color(0xFF8E6CFF),
    Color(0xFFF5B301),
    Color(0xFF00A8E1),
    Color(0xFF6C7A8E),
  ];

  static const modeles = <ModeleRaccourci>[
    ModeleRaccourci('Reprendre', 1, 1),
    ModeleRaccourci('Favoris', 4, 5),
    ModeleRaccourci('Mes téléchargements', 5, 0),
    ModeleRaccourci('Recherche', 8, 6),
    ModeleRaccourci('TV en direct', 12, 2),
    ModeleRaccourci('Films', 11, 4),
    ModeleRaccourci('Séries', 20, 3),
    ModeleRaccourci('Sports', 13, 1),
    ModeleRaccourci('Enfants', 23, 5),
    ModeleRaccourci('Mon profil', 17, 7),
  ];

  static const _cle = 'raccourcis';

  List<Raccourci> liste = [];
  String? enCours;
  String? erreur;

  /// Étape en cours pendant un rejeu, pour voir où le chemin dérape.
  int etape = 0;
  int total = 0;

  Future<void> charger() async {
    final p = await SharedPreferences.getInstance();
    liste = (p.getStringList(_cle) ?? const [])
        .map(Raccourci.lire)
        .whereType<Raccourci>()
        .toList();
    notifyListeners();
  }

  Future<void> _sauver() async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList(
        _cle, liste.map((r) => jsonEncode(r.json)).toList(growable: false));
    notifyListeners();
  }

  Future<void> ajouter(Raccourci r) async {
    liste = [...liste, r];
    await _sauver();
  }

  Future<void> remplacer(Raccourci r) async {
    final i = liste.indexWhere((x) => x.id == r.id);
    if (i < 0) return ajouter(r);
    liste[i] = r;
    await _sauver();
  }

  Future<void> retirer(String id) async {
    liste = liste.where((x) => x.id != id).toList();
    await _sauver();
  }

  Future<void> deplacer(int de, int vers) async {
    if (de < 0 || de >= liste.length) return;
    final r = liste.removeAt(de);
    liste.insert(vers.clamp(0, liste.length), r);
    await _sauver();
  }

  String get nouvelId => DateTime.now().microsecondsSinceEpoch.toString();

  /// Rejoue le raccourci. Les pauses enregistrées sont respectées : certaines
  /// apps mettent un instant à afficher le menu suivant.
  Future<void> jouer(Raccourci r) async {
    final app = AppState.instance;
    if (app.connection == null && !AdbService.instance.connected) {
      erreur = 'Connecte-toi d\'abord à la TV.';
      notifyListeners();
      return;
    }
    enCours = r.id;
    erreur = null;
    etape = 0;
    total = r.touches.length;
    notifyListeners();
    try {
      if (r.app.isNotEmpty) {
        if (r.app.startsWith('http')) {
          app.connection?.launch(r.app);
        } else {
          await AdbService.instance.openPackage(r.app);
        }
        await Future<void>.delayed(Duration(milliseconds: r.attente));
      }
      for (var i = 0; i < r.touches.length; i++) {
        final brut = i < r.pauses.length ? r.pauses[i] : 300;
        final pause = (brut * r.vitesse).round();
        if (pause > 0) {
          await Future<void>.delayed(Duration(milliseconds: pause));
        }
        etape = i + 1;
        notifyListeners();
        await app.sendKey(r.touches[i]);
      }
      for (final cible in r.cibles) {
        await Future<void>.delayed(
            Duration(milliseconds: (600 * r.vitesse).round()));
        final trouve = await AdbService.instance.tapElement(cible);
        if (!trouve) {
          erreur = 'Rien ne s\'appelle « $cible » sur l\'écran de la TV.';
          notifyListeners();
          break;
        }
      }
      if (r.texte.isNotEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 400));
        await app.typeText(r.texte);
      }
    } catch (e) {
      erreur = '$e';
    }
    enCours = null;
    etape = 0;
    total = 0;
    notifyListeners();
  }
}
