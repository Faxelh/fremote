// « Nos applications » : les apps de Faxel et leur dernière version publiée.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

class Appli {
  const Appli(this.nom, this.depot, this.texte, this.systemes, {this.icone});
  final String nom;
  final String depot;
  final String texte;
  final List<String> systemes;
  final String? icone;

  bool get estFremote => depot == 'Faxelh/fremote';
  String get page => 'https://github.com/$depot';
  String get source => '$page/releases/download/ios-source/source.json';
}

class NosApplis extends ChangeNotifier {
  NosApplis._();
  static final NosApplis instance = NosApplis._();

  /// Par ordre alphabétique.
  static const catalogue = [
    Appli('Cinevo', 'Faxelh/Cinevo',
        'Vos vidéos et séries hors ligne : téléchargement, sous-titres IA, doublage et plus.',
        ['iPhone', 'Android', 'Windows'], icone: 'assets/apps/cinevo.png'),
    Appli('Fremote', 'Faxelh/fremote',
        'Télécommande Google TV et Android TV. Rien à installer sur la télé.',
        ['iPhone', 'Android', 'Windows'], icone: 'assets/apps/fremote.png'),
    Appli('Music', 'Faxelh/Music',
        'Votre musique hors ligne : paroles synchronisées, égaliseur, karaoké, sonneries et plus.',
        ['iPhone', 'Android'], icone: 'assets/apps/music.png'),
    Appli('Nyx Downloader', 'Faxelh/Nyx-Downloader-3.0.0',
        'Téléchargeur de vidéos et de sons pour PC, avec convertisseur MP3 et MP4.', ['Windows']),
  ];

  /// Système de cet appareil, tel qu'écrit dans le catalogue.
  static String get systeme =>
      Platform.isWindows ? 'Windows' : (Platform.isIOS ? 'iPhone' : 'Android');

  /// Dépôt → (version, adresse du fichier pour cet appareil).
  final Map<String, (String, String)> publiees = {};
  bool cherche = false;
  DateTime _demande = DateTime(2000);

  /// GitHub est interrogé une fois par heure au plus.
  Future<void> actualiser() async {
    if (cherche || DateTime.now().difference(_demande).inMinutes < 60) return;
    cherche = true;
    notifyListeners();
    final suffixe = Platform.isWindows ? '.exe' : (Platform.isIOS ? '.ipa' : '.apk');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      for (final a in catalogue) {
        if (a.estFremote || !a.systemes.contains(systeme)) continue;
        try {
          final req = await client
              .getUrl(Uri.parse('https://api.github.com/repos/${a.depot}/releases?per_page=40'));
          req.headers.set('Accept', 'application/vnd.github+json');
          req.headers.set('User-Agent', 'Fremote');
          final res = await req.close().timeout(const Duration(seconds: 12));
          if (res.statusCode != 200) continue;
          final trouvee = derniere(jsonDecode(await res.transform(utf8.decoder).join()) as List, suffixe);
          if (trouvee != null) {
            publiees[a.depot] = trouvee;
            _demande = DateTime.now();
          }
        } catch (_) {
          // Hors ligne : la page GitHub reste proposée.
        }
      }
    } finally {
      client.close();
      cherche = false;
      notifyListeners();
    }
  }

  /// Dernier fichier publié avec cette extension : (version, adresse).
  @visibleForTesting
  static (String, String)? derniere(List<dynamic> versions, String suffixe) {
    for (final r in versions.whereType<Map<dynamic, dynamic>>()) {
      if (r['draft'] == true) continue;
      for (final f in (r['assets'] as List? ?? const []).whereType<Map<dynamic, dynamic>>()) {
        final lien = f['browser_download_url'];
        if (lien is String && '${f['name']}'.toLowerCase().endsWith(suffixe)) {
          return ('${r['name'] ?? ''}'.trim().split(' ').last, lien);
        }
      }
    }
    return null;
  }

  static Future<bool> ouvrir(String lien) async {
    try {
      return await launchUrl(Uri.parse(lien), mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  /// iPhone : ajoute la source de l'app à SideStore, sinon à AltStore.
  static Future<bool> ajouterSource(Appli a) async {
    final s = Uri.encodeComponent(a.source);
    return await ouvrir('sidestore://source?url=$s') || await ouvrir('altstore://source?url=$s');
  }
}
