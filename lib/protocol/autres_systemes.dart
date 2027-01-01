// Les TV qui ne sont ni Android, ni des grandes familles déjà connues : Philips, Panasonic,
// Toshiba et les marques fabriquées par Vestel, Kodi, et toute TV connectée au système inconnu.
// Adresses, portes et codes de touches relevés dans la documentation publique de chaque système et
// dans les projets libres bcyran/philipstv, florianholzapfel/panasonic-viera et T3m3z/pyvesteltv (MIT).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'autres_tv.dart';
import 'keycodes.dart';
import 'pairing.dart';
import 'whale_tv.dart';

int? _chiffre(int touche) => touche >= TvKey.num0 && touche <= TvKey.num0 + 9 ? touche - TvKey.num0 : null;

/// Une requête courte ; renvoie le code et le corps.
Future<(int, String)> _demander(HttpClient client, String methode, Uri u,
    {String? corps, Map<String, String> entetes = const {}, int secondes = 4}) async {
  final d = Duration(seconds: secondes);
  final q = await client.openUrl(methode, u).timeout(d);
  entetes.forEach(q.headers.set);
  if (corps != null) {
    final octets = utf8.encode(corps);
    q.contentLength = octets.length;
    q.add(octets);
  }
  final r = await q.close().timeout(d);
  final texte = await r.cast<List<int>>().transform(const Utf8Decoder(allowMalformed: true)).join().timeout(d);
  return (r.statusCode, texte);
}

Future<(int, String)?> _essayer(String methode, Uri u, {String? corps, Map<String, String> entetes = const {}}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
  try {
    return await _demander(client, methode, u, corps: corps, entetes: entetes, secondes: 3);
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

// ---------- Philips (JointSpace, sans Android) ----------

class PhilipsTv extends TvDlna {
  PhilipsTv({required super.host, required super.port, super.cle});

  static const touches = {
    TvKey.power: 'Standby', TvKey.home: 'Home', TvKey.back: 'Back', TvKey.up: 'CursorUp', TvKey.down: 'CursorDown',
    TvKey.left: 'CursorLeft', TvKey.right: 'CursorRight', TvKey.center: 'Confirm', TvKey.enter: 'Confirm',
    TvKey.volumeUp: 'VolumeUp', TvKey.volumeDown: 'VolumeDown', TvKey.mute: 'Mute', TvKey.menu: 'Options', TvKey.tools: 'Options',
    TvKey.settings: 'Adjust', TvKey.input: 'Source', TvKey.info: 'Info', TvKey.channelUp: 'ChannelStepUp',
    TvKey.channelDown: 'ChannelStepDown', TvKey.red: 'RedColour', TvKey.green: 'GreenColour', TvKey.yellow: 'YellowColour',
    TvKey.blue: 'BlueColour', TvKey.playPause: 'PlayPause', TvKey.play: 'PlayPause', TvKey.pause: 'Pause', TvKey.stop: 'Stop',
    TvKey.rewind: 'Rewind', TvKey.fastForward: 'FastForward', TvKey.next: 'Next', TvKey.previous: 'Previous',
    TvKey.record: 'Record', TvKey.captions: 'Subtitle', TvKey.search: 'Find', TvKey.exit: 'WatchTV', //
  };

  /// Le nom de la TV et la version de son langage, si elle accepte d'être pilotée sans code.
  static Future<({String nom, int version})?> reconnaitre(String hote, {int porte = 1925}) async {
    for (final debut in const ['', '/6', '/5', '/1']) {
      final r = await _essayer('GET', Uri.parse('http://$hote:$porte$debut/system'));
      if (r == null) return null;
      if (r.$1 != 200) continue;
      try {
        final j = jsonDecode(r.$2) as Map;
        if (!j.containsKey('menulanguage') && !j.containsKey('api_version')) return null;
        final annonce = j['api_version'];
        final majeure = annonce is Map ? annonce['Major'] : null;
        final v = majeure is int ? majeure : (debut.isEmpty ? 1 : int.parse(debut.substring(1)));
        // Les modèles qui exigent un code refusent déjà de dire leur volume.
        if ((await _essayer('GET', Uri.parse('http://$hote:$porte/$v/audio/volume')))?.$1 != 200) return null;
        final nom = '${j['name'] ?? ''}'.trim();
        return (nom: nom.isEmpty ? 'Philips ($hote)' : nom, version: v);
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  int _version = 1;
  Uri _adresse(String chemin) => Uri.parse('http://$host:$port/$_version/$chemin');

  @override
  Future<void> connect() async {
    final t = await reconnaitre(host, porte: port);
    if (t == null) throw const SocketException('TV injoignable');
    _version = t.version;
    isOn = true;
    unawaited(_lireVolume().catchError((Object _) {}));
    unawaited(trouverLecteur());
  }

  Future<void> _lireVolume() async {
    final j = jsonDecode((await _demander(client, 'GET', _adresse('audio/volume'))).$2) as Map;
    volume = (j['current'] as num?)?.toInt() ?? 0;
    volumeMax = (j['max'] as num?)?.toInt() ?? 60;
    muted = j['muted'] == true;
    onChanged?.call();
  }

  @override
  void sendKey(int keyCode, {int direction = KeyDirection.short}) {
    if (direction == KeyDirection.endLong) return;
    final n = _chiffre(keyCode);
    final nom = n != null ? 'Digit$n' : touches[keyCode];
    if (nom == null) return;
    envoyer(() async {
      await _demander(client, 'POST', _adresse('input/key'),
          corps: jsonEncode({'key': nom}), entetes: const {'Content-Type': 'application/json'});
      if (const {TvKey.volumeUp, TvKey.volumeDown, TvKey.mute}.contains(keyCode)) await _lireVolume();
    });
  }
}

// ---------- Panasonic Viera (avant les modèles à code) ----------

class PanasonicTv extends TvDlna {
  PanasonicTv({required super.host, required super.port, super.cle});

  static const touches = {
    TvKey.power: 'POWER', TvKey.home: 'HOME', TvKey.back: 'RETURN', TvKey.up: 'UP', TvKey.down: 'DOWN', TvKey.left: 'LEFT',
    TvKey.right: 'RIGHT', TvKey.center: 'ENTER', TvKey.enter: 'ENTER', TvKey.volumeUp: 'VOLUP', TvKey.volumeDown: 'VOLDOWN',
    TvKey.mute: 'MUTE', TvKey.menu: 'MENU', TvKey.settings: 'MENU', TvKey.tools: 'SUBMENU', TvKey.input: 'CHG_INPUT',
    TvKey.info: 'INFO', TvKey.guide: 'EPG', TvKey.channelUp: 'CH_UP', TvKey.channelDown: 'CH_DOWN', TvKey.red: 'RED',
    TvKey.green: 'GREEN', TvKey.yellow: 'YELLOW', TvKey.blue: 'BLUE', TvKey.play: 'PLAY', TvKey.playPause: 'PLAY',
    TvKey.pause: 'PAUSE', TvKey.stop: 'STOP', TvKey.rewind: 'REW', TvKey.fastForward: 'FF', TvKey.next: 'SKIP_NEXT',
    TvKey.previous: 'SKIP_PREV', TvKey.record: 'REC', TvKey.captions: 'STTL', TvKey.exit: 'CANCEL', TvKey.lastChannel: 'R_TUNE', //
  };

  static const _service = 'urn:panasonic-com:service:p00NetworkControl:1';

  static Future<String?> reconnaitre(String hote, {int porte = 55000}) async {
    final r = await _essayer('GET', Uri.parse('http://$hote:$porte/nrc/sdd_0.xml'));
    if (r == null || r.$1 != 200 || !r.$2.contains('X_SendKey') || r.$2.contains('X_GetEncryptSessionId')) return null;
    final f = await _essayer('GET', Uri.parse('http://$hote:$porte/nrc/ddd.xml'));
    final nom = RegExp('<friendlyName>([^<]*)</friendlyName>').firstMatch(f?.$2 ?? '')?.group(1)?.trim() ?? '';
    return nom.isEmpty ? 'Panasonic ($hote)' : nom;
  }

  @override
  Future<void> connect() async {
    if (await reconnaitre(host, porte: port) == null) throw const SocketException('TV injoignable');
    isOn = true;
    unawaited(trouverLecteur());
  }

  @override
  void sendKey(int keyCode, {int direction = KeyDirection.short}) {
    if (direction == KeyDirection.endLong) return;
    final n = _chiffre(keyCode);
    final nom = n != null ? 'D$n' : touches[keyCode];
    if (nom == null) return;
    envoyer(() async {
      final (code, _) = await _demander(client, 'POST', Uri.parse('http://$host:$port/nrc/control_0'),
          corps: '<?xml version="1.0" encoding="utf-8"?>'
              '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
              '<s:Body><m:X_SendKey xmlns:m="$_service"><X_KeyEvent>NRC_$nom-ONOFF</X_KeyEvent></m:X_SendKey></s:Body></s:Envelope>',
          entetes: const {'Content-Type': 'text/xml; charset="utf-8"', 'SOAPAction': '"$_service#X_SendKey"'});
      if (code == 401 || code == 403) {
        throw PairingException('La TV refuse les télécommandes. Sur la TV : Menu › Réseau › Réglages TV Remote App, puis active la télécommande.');
      }
    });
  }
}

// ---------- Toshiba, Telefunken, Finlux, JVC… fabriquées par Vestel ----------

class VestelTv extends TvDlna {
  VestelTv({required super.host, required super.port, super.cle});

  static const touches = {
    TvKey.power: 1012, TvKey.mute: 1013, TvKey.volumeUp: 1016, TvKey.volumeDown: 1017, TvKey.channelUp: 1032, TvKey.channelDown: 1033,
    TvKey.up: 1020, TvKey.down: 1019, TvKey.left: 1021, TvKey.right: 1022, TvKey.center: 1053, TvKey.enter: 1053, TvKey.back: 1010,
    TvKey.home: 1048, TvKey.menu: 1048, TvKey.settings: 1048, TvKey.exit: 1037, TvKey.input: 1056, TvKey.play: 1025,
    TvKey.playPause: 1025, TvKey.stop: 1049, TvKey.rewind: 1027, TvKey.fastForward: 1028, //
  };

  @override
  Future<void> connect() async {
    (await Socket.connect(host, port, timeout: const Duration(seconds: 4))).destroy();
    isOn = true;
    unawaited(trouverLecteur().then((_) => lireSon()).catchError((Object _) {}));
  }

  @override
  void sendKey(int keyCode, {int direction = KeyDirection.short}) {
    if (direction == KeyDirection.endLong) return;
    final n = _chiffre(keyCode);
    final code = n != null ? 1000 + n : touches[keyCode];
    if (code == null) return;
    envoyer(() => _demander(client, 'POST', Uri.parse('http://$host:$port/apps/SmartCenter'),
        corps: "<?xml version='1.0' ?><remote><key code='$code'/></remote>",
        entetes: const {'Content-Type': 'text/plain; charset=ISO-8859-1'}));
  }
}

// ---------- Kodi (LibreELEC, CoreELEC et les box qui le font tourner) ----------

class KodiTv extends AutreTv {
  KodiTv({required super.host, required super.port, super.cle});

  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 4);

  static const _aide = 'Kodi demande un mot de passe. Sur la TV : Paramètres › Services › Contrôle, retire‑le, puis réessaie.';

  /// Touches qui ont leur propre commande, puis celles qui sont une « action » de Kodi.
  static const commandes = {
    TvKey.up: 'Up', TvKey.down: 'Down', TvKey.left: 'Left', TvKey.right: 'Right', TvKey.center: 'Select', TvKey.enter: 'Select',
    TvKey.back: 'Back', TvKey.home: 'Home', TvKey.menu: 'ContextMenu', TvKey.tools: 'ShowOSD', TvKey.info: 'Info', //
  };
  static const actions = {
    TvKey.volumeUp: 'volumeup', TvKey.volumeDown: 'volumedown', TvKey.mute: 'mute', TvKey.playPause: 'playpause', TvKey.play: 'play',
    TvKey.pause: 'pause', TvKey.stop: 'stop', TvKey.next: 'skipnext', TvKey.previous: 'skipprevious', TvKey.rewind: 'rewind',
    TvKey.fastForward: 'fastforward', TvKey.captions: 'showsubtitles', TvKey.channelUp: 'channelup', TvKey.channelDown: 'channeldown',
    TvKey.del: 'backspace', TvKey.exit: 'previousmenu', //
  };

  static String _corps(String methode, [Map<String, Object?> valeurs = const {}]) =>
      jsonEncode({'jsonrpc': '2.0', 'id': 1, 'method': methode, 'params': valeurs});

  /// 200 : prêt ; 401 : Kodi, mais fermé par un mot de passe ; null : autre chose.
  static Future<int?> reconnaitre(String hote, {int porte = 8080}) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final q = await client.postUrl(Uri.parse('http://$hote:$porte/jsonrpc')).timeout(const Duration(seconds: 3));
      q.headers.set('Content-Type', 'application/json');
      q.write(_corps('JSONRPC.Ping'));
      final r = await q.close().timeout(const Duration(seconds: 3));
      final texte = await r.cast<List<int>>().transform(const Utf8Decoder(allowMalformed: true)).join().timeout(const Duration(seconds: 3));
      if (r.statusCode == 200 && texte.contains('pong')) return 200;
      if (r.statusCode == 401 && RegExp('kodi|xbmc', caseSensitive: false).hasMatch('${r.headers}')) return 401;
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<void> connect() async {
    final etat = await reconnaitre(host, porte: port);
    if (etat == 401) throw PairingException(_aide);
    if (etat == null) throw const SocketException('TV injoignable');
    isOn = true;
    unawaited(_lireSon().catchError((Object _) {}));
  }

  Future<Map<String, dynamic>> _appeler(String methode, [Map<String, Object?> valeurs = const {}]) async {
    final (code, texte) = await _demander(_client, 'POST', Uri.parse('http://$host:$port/jsonrpc'),
        corps: _corps(methode, valeurs), entetes: const {'Content-Type': 'application/json'}, secondes: 6);
    if (code == 401) throw PairingException(_aide);
    if (code != 200) throw HttpException('$code');
    return jsonDecode(texte) as Map<String, dynamic>;
  }

  Future<void> _lireSon() async {
    final r = (await _appeler('Application.GetProperties', {'properties': ['volume', 'muted']}))['result'] as Map?;
    if (r == null) return;
    volume = (r['volume'] as num?)?.toInt() ?? 0;
    volumeMax = 100;
    muted = r['muted'] == true;
    onChanged?.call();
  }

  void _ordre(String methode, [Map<String, Object?> valeurs = const {}, bool son = false]) => enFile(() async {
        try {
          await _appeler(methode, valeurs);
          if (son) await _lireSon();
        } on HttpException {
          // Kodi ne connaît pas cet ordre.
        }
      });

  @override
  void sendKey(int keyCode, {int direction = KeyDirection.short}) {
    if (direction == KeyDirection.endLong) return;
    final n = _chiffre(keyCode);
    final commande = commandes[keyCode];
    final action = n != null ? 'number$n' : actions[keyCode];
    if (commande != null) return _ordre('Input.$commande');
    if (action != null) _ordre('Input.ExecuteAction', {'action': action}, action.startsWith('volume') || action == 'mute');
  }

  @override
  void sendText(String text) {
    if (text.isNotEmpty) _ordre('Input.SendText', {'text': text, 'done': false});
  }

  @override
  void ouvrir(String id, {String? lien}) {}

  @override
  Future<void> montrer(String adresse, String type, String titre) async {
    final r = await _appeler('Player.Open', {'item': {'file': adresse}});
    if (r['error'] != null) throw PairingException('La TV a refusé ce fichier : format non pris en charge.');
  }

  @override
  void liberer() => _client.close(force: true);
}

// ---------- Système inconnu ----------

/// N'importe quelle TV connectée : ce qu'elle partage avec toutes les autres (volume, photos, vidéos,
/// YouTube, Netflix). Les flèches, elles, n'ont pas de langage commun : l'infrarouge ou le Bluetooth prend la suite.
class TvUniverselle extends TvDlna {
  TvUniverselle({required super.host, required super.port, super.cle});

  @override
  bool get limitee => true;

  @override
  bool connaitTouche(int touche) => switch (touche) {
        TvKey.volumeUp || TvKey.volumeDown || TvKey.mute => fiche?.son != null,
        TvKey.play || TvKey.pause || TvKey.playPause || TvKey.stop => fiche != null && _lecture,
        _ => false,
      };

  /// Un fichier envoyé par Fremote est à l'écran.
  bool _lecture = false;
  bool _pause = false;

  @override
  Future<void> connect() async {
    await Future.wait([trouverLecteur(), chercherApps()]);
    if (fiche == null && apps == null) throw const SocketException('TV injoignable');
    isOn = true;
    unawaited(lireSon().catchError((Object _) {}));
    // Un petit bonjour régulier : sans lui, une TV éteinte paraîtrait toujours connectée.
    coeur = Timer.periodic(const Duration(seconds: 20), (_) => enFile(() async {
          final lieu = fiche?.lieu ?? apps!;
          (await Socket.connect(lieu.host, lieu.port, timeout: const Duration(seconds: 5))).destroy();
        }));
  }

  @override
  void sendKey(int keyCode, {int direction = KeyDirection.short}) {
    if (direction == KeyDirection.endLong || !connaitTouche(keyCode)) return;
    switch (keyCode) {
      case TvKey.volumeUp:
        envoyer(() => changerSon(2));
      case TvKey.volumeDown:
        envoyer(() => changerSon(-2));
      case TvKey.mute:
        envoyer(couperSon);
      case TvKey.play:
        lecteur('lire');
      case TvKey.pause:
        lecteur('pause');
      case TvKey.playPause:
        lecteur(_pause ? 'lire' : 'pause');
      case TvKey.stop:
        lecteur('stop');
    }
  }

  @override
  void lecteur(String ordre) {
    if (fiche == null) return;
    _pause = ordre == 'pause';
    if (ordre == 'stop') _lecture = false;
    super.lecteur(ordre);
  }

  @override
  Future<void> montrer(String adresse, String type, String titre) async {
    if (fiche == null) throw PairingException('Cette TV ne reçoit pas les photos et les vidéos de cette façon.');
    await super.montrer(adresse, type, titre);
    _lecture = true;
    _pause = false;
  }

  @override
  void sendText(String text) {}
}

/// Ce qu'une TV inconnue dit d'elle‑même sur le Wi‑Fi, à copier et à envoyer : de quoi apprendre son système.
/// Ni numéro de série, ni adresse MAC, ni identifiant, ni adresse du réseau.
class FicheInconnue {
  static const connues = [
    80, 443, 1925, 1926, 2870, 3000, 3001, 4998, 5555, 6466, 7000, 7345, 7681, 8001, 8002, 8008, 8009, 8060, 8080, 8443, 9080, 9197, //
    10002, 36669, 36866, 49152, 52323, 55000, 56789, 56790,
  ];

  static Future<String> rediger(String hote, {List<int> portes = connues, int ssdp = 1900}) async {
    final lignes = <String>['Fremote : fiche d\'une TV inconnue'];
    final ouvertes = <int>[];
    for (var i = 0; i < portes.length; i += 10) {
      await Future.wait(portes.skip(i).take(10).map((p) async {
        try {
          (await Socket.connect(hote, p, timeout: const Duration(milliseconds: 1500))).destroy();
          ouvertes.add(p);
        } catch (_) {}
      }));
    }
    ouvertes.sort();
    lignes.add('Portes ouvertes : ${ouvertes.isEmpty ? 'aucune' : ouvertes.join(', ')}');
    final vues = <String>{};
    await for (final (lieu, serveur) in WhaleTv.annonces([hote], type: 'ssdp:all', porte: ssdp, general: false)) {
      if (lieu.host != hote || vues.length >= 8 || !vues.add('${lieu.port}${lieu.path}')) continue;
      final p = await WhaleTv.page(lieu);
      lignes
        ..add('')
        ..add('Annonce : ${serveur.isEmpty ? 'sans signature' : serveur}');
      if (p != null) lignes.addAll(resumer(p.$1));
      if (p?.$2.value('application-url') != null) lignes.add('Apps : oui (DIAL)');
    }
    return lignes.join('\n').replaceAll(hote, 'x.x.x.x');
  }

  static List<String> resumer(String xml) => [
        for (final nom in const ['friendlyName', 'manufacturer', 'modelName', 'modelNumber', 'modelDescription', 'deviceType'])
          for (final m in RegExp('<$nom>([^<]{1,120})</$nom>').allMatches(xml).take(2)) '$nom : ${m.group(1)!.trim()}',
        for (final m in RegExp('<serviceType>([^<]{1,120})</serviceType>').allMatches(xml).take(12)) 'service : ${m.group(1)!.trim()}',
      ];
}
