// Les TV qui ne sont pas Android : Samsung (Tizen), LG (webOS), Roku, Fire TV et Vizio, pilotées en Wi‑Fi.
// Philips, Panasonic, Vestel, Kodi et les systèmes inconnus sont dans autres_systemes.dart.
// Chacune a son langage ; toutes se présentent ici comme une RemoteConnection, avec les mêmes touches (TvKey).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'adb.dart';
import 'autres_systemes.dart';
import 'identity.dart';
import 'keycodes.dart';
import 'pairing.dart';
import 'remote.dart';
import 'whale_tv.dart';

enum MarqueTv {
  google('Google TV / Android TV', 6466),
  samsung('Samsung', 8002),
  lg('LG', 3001),
  roku('Roku', 8060),
  fire('Fire TV', 5555),
  vizio('Vizio', 7345),
  box('Box Android', 5555),
  whale('Whale OS', 1900),
  philips('Philips', 1925),
  panasonic('Panasonic', 55000),
  vestel('Toshiba / Vestel', 56789),
  kodi('Kodi', 8080),
  universelle('TV connectée', 1900);

  const MarqueTv(this.nom, this.port);
  final String nom;
  final int port;

  static MarqueTv lire(Object? nom) =>
      values.firstWhere((m) => m.name == nom, orElse: () => google);
}

/// Une app installée sur la TV.
typedef AppTv = ({String id, String nom});

abstract class AutreTv extends RemoteConnection {
  AutreTv({required super.host, required super.port, this.cle = ''})
      : super(identity: ClientIdentity(certPem: '', keyPem: ''));

  /// Ce que la TV a donné à l'association et qu'il faut lui rendre à chaque connexion.
  String cle;

  /// Adresse MAC annoncée par la TV : elle servira à la rallumer.
  String? macTv;
  List<AppTv> catalogue = [];
  bool _fini = false;
  Future<void> _file = Future<void>.value();

  /// Première rencontre. [dire] explique quoi faire sur la TV ; [demanderCode] attend le code qu'elle affiche.
  Future<void> associer(void Function(String) dire, Future<String?> Function() demanderCode) => connect();

  void liberer();

  /// Affiche une photo, une vidéo ou une musique que la TV vient chercher à [adresse]. Vizio passe par Cast.
  Future<void> montrer(String adresse, String type, String titre) async =>
      throw PairingException('Cette TV ne reçoit pas les photos et les vidéos de cette façon.');

  /// Pendant la lecture : 'lire', 'pause' ou 'stop'.
  void lecteur(String ordre) =>
      sendKey(switch (ordre) { 'lire' => TvKey.play, 'pause' => TvKey.pause, _ => TvKey.stop });

  /// Demandé juste avant d'éteindre : la touche Marche rallumerait une TV en veille.
  Future<bool> estAllumee() async => isOn != false;
  void ouvrir(String id, {String? lien});
  void ouvrirLien(String lien) {}
  Map<String, String> get secours => const {};

  /// La TV n'accepte qu'une partie des touches par le Wi‑Fi.
  bool get limitee => false;

  /// Seulement utile si [limitee] : cette touche passe‑t‑elle par le Wi‑Fi ?
  bool connaitTouche(int touche) => true;

  @override
  bool get imeReady => true;
  @override
  bool get champOuvert => false;
  @override
  bool get voiceSupported => false;

  /// Les ordres partent l'un après l'autre, dans l'ordre des appuis.
  void enFile(Future<void> Function() travail) {
    _file = _file.then((_) => _fini ? Future<void>.value() : travail()).catchError((Object e) => perdue(e));
  }

  void perdue(Object erreur) {
    if (_fini) return;
    _fini = true;
    liberer();
    onClosed?.call(erreur);
  }

  @override
  Future<void> close() async {
    _fini = true;
    liberer();
  }

  /// « app:… » ouvre une app de la TV ; les liens connus (YouTube, Netflix…) retrouvent leur app sur chaque marque.
  @override
  void launch(String link) {
    if (link.startsWith('app:')) return ouvrir(link.substring(4));
    final nom = nomDuLien(link);
    final id = nom == null ? null : trouver(nom, catalogue) ?? secours[nom];
    if (id != null) {
      ouvrir(id, lien: link);
    } else {
      ouvrirLien(link);
    }
  }

  static String _net(String s) => s.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

  static String? nomDuLien(String lien) {
    final l = lien.toLowerCase();
    if (l.contains('music.youtube')) return 'youtubemusic';
    for (final (mot, nom) in const [
      ('youtube', 'youtube'), ('netflix', 'netflix'), ('primevideo', 'primevideo'), ('disney', 'disney'), //
      ('spotify', 'spotify'), ('twitch', 'twitch'), ('plex', 'plex'),
    ]) {
      if (l.contains(mot)) return nom;
    }
    return null;
  }

  static String? trouver(String nom, List<AppTv> apps) {
    for (final a in apps) {
      if (_net(a.nom) == nom) return a.id;
    }
    // « YouTube Kids » n'est pas YouTube ; « Disney+ Hotstar » est bien Disney.
    if (nom == 'youtube') return null;
    for (final a in apps) {
      if (_net(a.nom).contains(nom)) return a.id;
    }
    return null;
  }

  static AutreTv creer(MarqueTv marque, {required String host, required int port, String cle = '', AdbKey? cleAdb}) =>
      switch (marque) {
        MarqueTv.samsung => SamsungTv(host: host, port: port, cle: cle),
        MarqueTv.lg => LgTv(host: host, port: port, cle: cle),
        MarqueTv.roku => RokuTv(host: host, port: port),
        MarqueTv.fire => FireTv(host: host, port: port, cleAdb: cleAdb!),
        MarqueTv.box => BoxAndroid(host: host, port: port, cleAdb: cleAdb!),
        MarqueTv.whale => WhaleTv(host: host, port: port, cle: cle),
        MarqueTv.vizio => VizioTv(host: host, port: port, cle: cle),
        MarqueTv.philips => PhilipsTv(host: host, port: port, cle: cle),
        MarqueTv.panasonic => PanasonicTv(host: host, port: port, cle: cle),
        MarqueTv.vestel => VestelTv(host: host, port: port, cle: cle),
        MarqueTv.kodi => KodiTv(host: host, port: port),
        MarqueTv.universelle => TvUniverselle(host: host, port: port, cle: cle),
        MarqueTv.google => throw ArgumentError('Google TV'),
      };
}

/// Les certificats de ces TV sont faits par elles-mêmes : seul le réseau de la maison est concerné.
HttpClient _clientTv() => HttpClient()
  ..connectionTimeout = const Duration(seconds: 6)
  ..badCertificateCallback = (_, __, ___) => true;

Future<String> _lire(Uri adresse) async {
  final client = _clientTv();
  try {
    final r = await (await client.getUrl(adresse)).close().timeout(const Duration(seconds: 5));
    final corps = await r.transform(utf8.decoder).join().timeout(const Duration(seconds: 5));
    if (r.statusCode != 200) throw HttpException('${r.statusCode}');
    return corps;
  } finally {
    client.close(force: true);
  }
}

String? _mac(Object? valeur) {
  final m = '$valeur'.toUpperCase().replaceAll('-', ':');
  return RegExp(r'^([0-9A-F]{2}:){5}[0-9A-F]{2}$').hasMatch(m) && m != '00:00:00:00:00:00' ? m : null;
}

int? _chiffre(int touche) => touche >= 7 && touche <= 16 ? touche - 7 : null;

// ---------- Samsung (2016 et après) ----------

class SamsungTv extends AutreTv {
  SamsungTv({required super.host, required super.port, super.cle});

  WebSocket? _ws;
  String _texte = '';

  static const touches = {
    TvKey.power: 'KEY_POWER', TvKey.home: 'KEY_HOME', TvKey.back: 'KEY_RETURN', TvKey.up: 'KEY_UP', TvKey.down: 'KEY_DOWN',
    TvKey.left: 'KEY_LEFT', TvKey.right: 'KEY_RIGHT', TvKey.center: 'KEY_ENTER', TvKey.enter: 'KEY_ENTER',
    TvKey.volumeUp: 'KEY_VOLUP', TvKey.volumeDown: 'KEY_VOLDOWN', TvKey.mute: 'KEY_MUTE', TvKey.channelUp: 'KEY_CHUP',
    TvKey.channelDown: 'KEY_CHDOWN', TvKey.menu: 'KEY_MENU', TvKey.settings: 'KEY_MENU', TvKey.input: 'KEY_SOURCE', TvKey.info: 'KEY_INFO',
    TvKey.guide: 'KEY_GUIDE', TvKey.tools: 'KEY_TOOLS', TvKey.exit: 'KEY_EXIT', TvKey.playPause: 'KEY_PLAY_BACK', TvKey.play: 'KEY_PLAY',
    TvKey.pause: 'KEY_PAUSE', TvKey.stop: 'KEY_STOP', TvKey.rewind: 'KEY_REWIND', TvKey.fastForward: 'KEY_FF', TvKey.record: 'KEY_REC',
    TvKey.captions: 'KEY_CAPTION', TvKey.red: 'KEY_RED', TvKey.green: 'KEY_GREEN', TvKey.yellow: 'KEY_YELLOW', TvKey.blue: 'KEY_BLUE',
    TvKey.lastChannel: 'KEY_PRECH', TvKey.channelList: 'KEY_CH_LIST', //
  };

  @override
  Map<String, String> get secours => const {
        'youtube': '111299001912', 'netflix': '3201907018807', 'primevideo': '3201910019365', 'disney': '3201901017640', //
        'spotify': '3201606009684',
      };

  @override
  Future<void> associer(void Function(String) dire, Future<String?> Function() demanderCode) {
    dire('Regarde la TV : choisis « Autoriser » avec sa télécommande.');
    return _ouvrirCanal(const Duration(seconds: 60));
  }

  @override
  Future<void> connect() => _ouvrirCanal(const Duration(seconds: 8));

  Future<void> _ouvrirCanal(Duration attente) async {
    final nom = Uri.encodeQueryComponent(base64.encode(utf8.encode('Fremote')));
    final jeton = cle.isEmpty ? '' : '&token=$cle';
    final ws = await WebSocket.connect(
      '${port == 8002 ? 'wss' : 'ws'}://$host:$port/api/v2/channels/samsung.remote.control?name=$nom$jeton',
      customClient: _clientTv(),
    ).timeout(const Duration(seconds: 8));
    _ws = ws..pingInterval = const Duration(seconds: 15);
    final pret = Completer<void>();
    void echec(Object e) => pret.isCompleted ? perdue(e) : pret.completeError(e);
    ws.listen((donnees) {
      final m = _objet(donnees);
      final data = m['data'];
      switch (m['event']) {
        case 'ms.channel.connect':
          final jeton = data is Map ? data['token'] : null;
          if (jeton != null) cle = '$jeton';
          if (!pret.isCompleted) pret.complete();
        case 'ms.channel.unauthorized' || 'ms.channel.timeOut':
          echec(PairingException('La TV a refusé Fremote. Réessaie et choisis « Autoriser ». '
              'Si rien ne s\'affiche : Paramètres › Général › Gestionnaire de périphériques externes › Liste des périphériques.'));
        case 'ms.remote.imeStart' || 'ms.remote.imeEnd':
          _texte = '';
        case 'ed.installedApp.get':
          final liste = data is Map ? data['data'] : null;
          if (liste is List) {
            catalogue = [
              for (final a in liste)
                if (a is Map && a['appId'] != null) (id: '${a['appId']}', nom: '${a['name'] ?? a['appId']}'),
            ];
            onChanged?.call();
          }
      }
    }, onError: echec, onDone: () => echec(const SocketException('Connexion fermée par la TV')));
    await pret.future.timeout(attente, onTimeout: () {
      ws.close();
      throw PairingException('La TV n\'a pas répondu. Réessaie et accepte la demande affichée.');
    });
    isOn = true;
    _dire('ms.channel.emit', {'event': 'ed.installedApp.get', 'to': 'host'});
    unawaited(_identite());
  }

  Future<void> _identite() async {
    try {
      final d = _objet(await _lire(Uri.http('$host:8001', '/api/v2/')))['device'];
      if (d is Map) macTv = _mac(d['wifiMac']);
      onChanged?.call();
    } catch (_) {}
  }

  @override
  Future<bool> estAllumee() async {
    try {
      final d = _objet(await _lire(Uri.http('$host:8001', '/api/v2/')))['device'];
      return d is! Map || d['PowerState'] != 'standby';
    } catch (_) {
      return true;
    }
  }

  void _dire(String methode, Map<String, Object?> contenu) {
    try {
      _ws?.add(jsonEncode({'method': methode, 'params': contenu}));
    } catch (e) {
      perdue(e);
    }
  }

  @override
  void sendKey(int keyCode, {int direction = KeyDirection.short}) {
    if (keyCode == TvKey.del) {
      if (_texte.isNotEmpty) _ecrire(String.fromCharCodes(_texte.runes.toList()..removeLast()));
      return;
    }
    final n = _chiffre(keyCode);
    final nom = n != null ? 'KEY_$n' : touches[keyCode];
    if (nom == null) return;
    _dire('ms.remote.control', {
      'Cmd': switch (direction) { KeyDirection.startLong => 'Press', KeyDirection.endLong => 'Release', _ => 'Click' },
      'DataOfCmd': nom,
      'Option': 'false',
      'TypeOfRemote': 'SendRemoteKey',
    });
  }

  /// La TV remplace tout le champ à chaque envoi : on lui redonne donc le texte entier.
  void _ecrire(String texte) {
    _texte = texte;
    _dire('ms.remote.control', {
      'Cmd': base64.encode(utf8.encode(texte)),
      'DataOfCmd': 'base64',
      'TypeOfRemote': 'SendInputString',
    });
  }

  @override
  void sendText(String text) => _ecrire(_texte + text);

  @override
  void ouvrir(String id, {String? lien}) => _lancer(id, id.startsWith('org.') ? 'NATIVE_LAUNCH' : 'DEEP_LINK', '');

  @override
  void ouvrirLien(String lien) {
    if (lien.startsWith('http')) _lancer('org.tizen.browser', 'NATIVE_LAUNCH', lien);
  }

  void _lancer(String id, String type, String lien) => _dire('ms.channel.emit', {
        'event': 'ed.apps.launch',
        'to': 'host',
        'data': {'action_type': type, 'appId': id, 'metaTag': lien},
      });

  // Photos et vidéos : le lecteur DLNA de la TV, sur sa propre porte.
  int portDlna = 9197;

  Future<void> _dlna(String action, String corps) async {
    final client = _clientTv();
    try {
      final q = await client.postUrl(Uri.http('$host:$portDlna', '/upnp/control/AVTransport1'));
      q.headers.set('Content-Type', 'text/xml; charset="utf-8"');
      q.headers.set('SOAPACTION', '"urn:schemas-upnp-org:service:AVTransport:1#$action"');
      q.add(utf8.encode('<?xml version="1.0" encoding="utf-8"?>'
          '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
          '<s:Body><u:$action xmlns:u="urn:schemas-upnp-org:service:AVTransport:1"><InstanceID>0</InstanceID>$corps</u:$action></s:Body>'
          '</s:Envelope>'));
      final r = await q.close().timeout(const Duration(seconds: 8));
      await r.drain<void>();
      if (r.statusCode != 200) throw PairingException('La TV a refusé ce fichier : format non pris en charge.');
    } finally {
      client.close(force: true);
    }
  }

  static String fiche(String adresse, String type, String titre) {
    const e = HtmlEscape(HtmlEscapeMode.element);
    final classe = type.startsWith('image') ? 'imageItem.photo' : type.startsWith('audio') ? 'audioItem.musicTrack' : 'videoItem';
    return '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" xmlns:dc="http://purl.org/dc/elements/1.1/" '
        'xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/"><item id="0" parentID="-1" restricted="1"><dc:title>${e.convert(titre)}</dc:title>'
        '<upnp:class>object.item.$classe</upnp:class><res protocolInfo="http-get:*:$type:*">${e.convert(adresse)}</res></item></DIDL-Lite>';
  }

  @override
  Future<void> montrer(String adresse, String type, String titre) async {
    const e = HtmlEscape(HtmlEscapeMode.element);
    await _dlna('SetAVTransportURI', '<CurrentURI>${e.convert(adresse)}</CurrentURI>'
        '<CurrentURIMetaData>${e.convert(fiche(adresse, type, titre))}</CurrentURIMetaData>');
    await _dlna('Play', '<Speed>1</Speed>');
  }

  @override
  void lecteur(String ordre) {
    final (action, corps) = switch (ordre) { 'lire' => ('Play', '<Speed>1</Speed>'), 'pause' => ('Pause', ''), _ => ('Stop', '') };
    _dlna(action, corps).catchError((Object _) {});
  }

  @override
  void liberer() {
    _ws?.close();
    _ws = null;
  }
}

Map<String, dynamic> _objet(Object? donnees) {
  try {
    final v = jsonDecode('$donnees');
    return v is Map ? Map<String, dynamic>.from(v) : {};
  } catch (_) {
    return {};
  }
}

// ---------- LG (webOS) ----------

class LgTv extends AutreTv {
  LgTv({required super.host, required super.port, super.cle});

  WebSocket? _ws;
  WebSocket? _boutons;
  int _numero = 0;
  bool _lecture = true;
  final _reponses = <String, void Function(Map<String, dynamic>)>{};

  static const touches = {
    TvKey.home: 'HOME', TvKey.back: 'BACK', TvKey.up: 'UP', TvKey.down: 'DOWN', TvKey.left: 'LEFT', TvKey.right: 'RIGHT',
    TvKey.center: 'ENTER', TvKey.volumeUp: 'VOLUMEUP', TvKey.volumeDown: 'VOLUMEDOWN', TvKey.mute: 'MUTE', TvKey.channelUp: 'CHANNELUP',
    TvKey.channelDown: 'CHANNELDOWN', TvKey.menu: 'MENU', TvKey.settings: 'MENU', TvKey.input: 'INPUT_HUB', TvKey.info: 'INFO',
    TvKey.guide: 'GUIDE', TvKey.tools: 'QMENU', TvKey.exit: 'EXIT', TvKey.play: 'PLAY', TvKey.pause: 'PAUSE', TvKey.stop: 'STOP',
    TvKey.rewind: 'REWIND', TvKey.fastForward: 'FASTFORWARD', TvKey.record: 'RECORD', TvKey.captions: 'CC', TvKey.red: 'RED',
    TvKey.green: 'GREEN', TvKey.yellow: 'YELLOW', TvKey.blue: 'BLUE', TvKey.channelList: 'LIST', //
  };

  @override
  Map<String, String> get secours => const {
        'youtube': 'youtube.leanback.v4', 'netflix': 'netflix', 'primevideo': 'amazon', 'disney': 'com.disney.disneyplus-prod', //
        'spotify': 'spotify-beta',
      };

  static const _droits = [
    'LAUNCH', 'LAUNCH_WEBAPP', 'CLOSE', 'CONTROL_AUDIO', 'CONTROL_DISPLAY', 'CONTROL_INPUT_JOYSTICK', 'CONTROL_INPUT_MEDIA_RECORDING',
    'CONTROL_INPUT_MEDIA_PLAYBACK', 'CONTROL_INPUT_TV', 'CONTROL_POWER', 'READ_APP_STATUS', 'READ_CURRENT_CHANNEL', 'READ_INPUT_DEVICE_LIST',
    'READ_NETWORK_STATE', 'READ_RUNNING_APPS', 'READ_TV_CHANNEL_LIST', 'READ_POWER_STATE', 'CONTROL_INPUT_TEXT',
    'CONTROL_MOUSE_AND_KEYBOARD', 'READ_INSTALLED_APPS', //
  ];

  @override
  Future<void> associer(void Function(String) dire, Future<String?> Function() demanderCode) {
    dire('Regarde la TV : accepte la demande de Fremote avec sa télécommande.');
    return _ouvrirCanal(const Duration(seconds: 100));
  }

  @override
  Future<void> connect() => _ouvrirCanal(const Duration(seconds: 10));

  Future<void> _ouvrirCanal(Duration attente) async {
    final ws = await WebSocket.connect('${port == 3001 ? 'wss' : 'ws'}://$host:$port', customClient: _clientTv())
        .timeout(const Duration(seconds: 8));
    _ws = ws..pingInterval = const Duration(seconds: 15);
    final pret = Completer<void>();
    void echec(Object e) => pret.isCompleted ? perdue(e) : pret.completeError(e);
    ws.listen((donnees) {
      final m = _objet(donnees);
      final contenu = m['payload'] is Map ? Map<String, dynamic>.from(m['payload'] as Map) : <String, dynamic>{};
      if (m['id'] == 'association') {
        if (m['type'] == 'registered') {
          cle = '${contenu['client-key'] ?? cle}';
          if (!pret.isCompleted) pret.complete();
        } else if (m['type'] == 'error') {
          echec(PairingException('La TV a refusé Fremote. Réessaie et accepte la demande affichée.'));
        }
        return;
      }
      if (m['type'] == 'error') return;
      _reponses['${m['id']}']?.call(contenu);
    }, onError: echec, onDone: () => echec(const SocketException('Connexion fermée par la TV')));
    ws.add(jsonEncode({
      'type': 'register',
      'id': 'association',
      'payload': {
        'forcePairing': false,
        'pairingType': 'PROMPT',
        'manifest': {'manifestVersion': 1, 'appVersion': '1.0', 'permissions': _droits},
        if (cle.isNotEmpty) 'client-key': cle,
      },
    }));
    await pret.future.timeout(attente, onTimeout: () {
      ws.close();
      throw PairingException('La TV n\'a pas répondu. Réessaie et accepte la demande affichée.');
    });
    isOn = true;
    // Les touches passent par un second canal, dont la TV donne l'adresse.
    final chemin = Completer<String>();
    _demander('com.webos.service.networkinput/getPointerInputSocket', (r) {
      if (!chemin.isCompleted) chemin.complete('${r['socketPath'] ?? ''}');
    });
    final adresse = await chemin.future.timeout(const Duration(seconds: 6), onTimeout: () => '');
    if (adresse.isEmpty) {
      throw PairingException('La TV n\'autorise pas les touches. Supprime Fremote de ses appareils connectés, puis refais l\'association.');
    }
    final boutons = await WebSocket.connect(adresse, customClient: _clientTv()).timeout(const Duration(seconds: 6));
    boutons.listen((_) {}, onError: perdue, onDone: () => perdue(const SocketException('Connexion fermée par la TV')));
    _boutons = boutons;

    _demander('audio/getVolume', (r) {
      final v = r['volumeStatus'] is Map ? r['volumeStatus'] as Map : r;
      volume = (v['volume'] as num?)?.toInt() ?? volume;
      volumeMax = (v['maxVolume'] as num?)?.toInt() ?? 100;
      muted = (v['muteStatus'] ?? v['muted'] ?? v['mute']) == true;
      onChanged?.call();
    }, suivre: true);
    _demander('com.webos.applicationManager/getForegroundAppInfo', (r) {
      final id = '${r['appId'] ?? ''}';
      currentApp = catalogue.where((a) => a.id == id).map((a) => a.nom).firstOrNull ?? id;
      onChanged?.call();
    }, suivre: true);
    _demander('com.webos.applicationManager/listLaunchPoints', (r) {
      final liste = r['launchPoints'];
      if (liste is! List) return;
      catalogue = [
        for (final a in liste)
          if (a is Map && a['id'] != null) (id: '${a['id']}', nom: '${a['title'] ?? a['id']}'),
      ];
      onChanged?.call();
    });
    _demander('com.webos.service.connectionmanager/getinfo', (r) {
      String? de(String nom) => r[nom] is Map ? _mac((r[nom] as Map)['macAddress']) : null;
      macTv = de('wiredInfo') ?? de('wifiInfo');
      onChanged?.call();
    });
  }

  void _demander(String service, void Function(Map<String, dynamic>)? reponse, {Map<String, Object?>? contenu, bool suivre = false}) {
    final id = 'f${_numero++}';
    if (reponse != null) _reponses[id] = reponse;
    try {
      _ws?.add(jsonEncode({'type': suivre ? 'subscribe' : 'request', 'id': id, 'uri': 'ssap://$service', 'payload': contenu ?? {}}));
    } catch (e) {
      perdue(e);
    }
  }

  @override
  void sendKey(int keyCode, {int direction = KeyDirection.short}) {
    if (direction == KeyDirection.endLong) return;
    switch (keyCode) {
      case TvKey.power:
        return _demander('system/turnOff', null);
      case TvKey.del:
        return _demander('com.webos.service.ime/deleteCharacters', null, contenu: {'count': 1});
      case TvKey.enter:
        return _demander('com.webos.service.ime/sendEnterKey', null);
      case TvKey.playPause:
        _lecture = !_lecture;
        return sendKey(_lecture ? TvKey.play : TvKey.pause);
    }
    final n = _chiffre(keyCode);
    final nom = n != null ? '$n' : touches[keyCode];
    if (nom == null) return;
    try {
      _boutons?.add('type:button\nname:$nom\n\n');
    } catch (e) {
      perdue(e);
    }
  }

  @override
  void sendText(String text) =>
      _demander('com.webos.service.ime/insertText', null, contenu: {'text': text, 'replace': 0});

  @override
  void ouvrir(String id, {String? lien}) => _demander('system.launcher/launch', null, contenu: {
        'id': id,
        // YouTube sait ouvrir une recherche ou une vidéo précise.
        if (lien != null && lien.contains('youtube.com/') && lien.contains('?')) 'params': {'contentTarget': lien},
      });

  @override
  void ouvrirLien(String lien) {
    if (lien.startsWith('http')) _demander('system.launcher/open', null, contenu: {'target': lien});
  }

  @override
  Future<void> montrer(String adresse, String type, String titre) {
    final fini = Completer<void>();
    _demander('media.viewer/open', (r) {
      if (fini.isCompleted) return;
      r['returnValue'] == false
          ? fini.completeError(PairingException('La TV a refusé ce fichier : format non pris en charge.'))
          : fini.complete();
    }, contenu: {'target': adresse, 'title': titre, 'description': '', 'mimeType': type, 'loop': false});
    // Une erreur de webOS n'a pas de réponse : le silence veut dire non.
    return fini.future.timeout(const Duration(seconds: 6),
        onTimeout: () => throw PairingException('La TV a refusé ce fichier : format non pris en charge.'));
  }

  @override
  void lecteur(String ordre) =>
      _demander('media.controls/${switch (ordre) { 'lire' => 'play', 'pause' => 'pause', _ => 'stop' }}', null);

  @override
  void liberer() {
    _boutons?.close();
    _ws?.close();
    _boutons = _ws = null;
  }
}

// ---------- Roku ----------

class RokuTv extends AutreTv {
  RokuTv({required super.host, required super.port});

  final _client = _clientTv();

  static const touches = {
    TvKey.power: 'Power', TvKey.home: 'Home', TvKey.back: 'Back', TvKey.up: 'Up', TvKey.down: 'Down', TvKey.left: 'Left',
    TvKey.right: 'Right', TvKey.center: 'Select', TvKey.enter: 'Enter', TvKey.volumeUp: 'VolumeUp', TvKey.volumeDown: 'VolumeDown',
    TvKey.mute: 'VolumeMute', TvKey.channelUp: 'ChannelUp', TvKey.channelDown: 'ChannelDown', TvKey.info: 'Info', TvKey.menu: 'Info',
    TvKey.tools: 'Info', TvKey.playPause: 'Play', TvKey.play: 'Play', TvKey.pause: 'Play', TvKey.rewind: 'Rev', TvKey.fastForward: 'Fwd',
    TvKey.previous: 'InstantReplay', TvKey.search: 'Search', TvKey.del: 'Backspace', TvKey.input: 'InputTuner', TvKey.exit: 'Home', //
  };

  static const _aide = 'La Roku refuse les télécommandes. Sur la TV : Paramètres › Système › Paramètres système avancés › '
      'Contrôle par des applis mobiles, puis choisis « Activé ».';

  @override
  Map<String, String> get secours => const {
        'youtube': '837', 'netflix': '12', 'primevideo': '13', 'disney': '291097', 'spotify': '22297', //
      };

  static String? balise(String xml, String nom) => RegExp('<$nom[^>]*>([^<]*)</$nom>').firstMatch(xml)?.group(1);

  static List<AppTv> apps(String xml) => [
        for (final m in RegExp('<app id="([^"]+)"[^>]*>([^<]*)</app>').allMatches(xml))
          (id: m.group(1)!, nom: m.group(2)!.replaceAll('&amp;', '&').replaceAll('&apos;', '\'').replaceAll('&quot;', '"')),
      ];

  @override
  Future<void> connect() async {
    final infos = await _lire(Uri.http('$host:$port', '/query/device-info'));
    if (balise(infos, 'ecp-setting-mode') == 'disabled') throw PairingException(_aide);
    macTv = _mac(balise(infos, 'ethernet-mac')) ?? _mac(balise(infos, 'wifi-mac'));
    isOn = balise(infos, 'power-mode') != 'PowerOff';
    unawaited(_lire(Uri.http('$host:$port', '/query/apps')).then((xml) {
      catalogue = apps(xml);
      onChanged?.call();
    }).catchError((Object _) {}));
  }

  @override
  Future<bool> estAllumee() async {
    try {
      return balise(await _lire(Uri.http('$host:$port', '/query/device-info')), 'power-mode') == 'PowerOn';
    } catch (_) {
      return false;
    }
  }

  void _poster(String chemin) => enFile(() async {
        final r = await (await _client.postUrl(Uri.parse('http://$host:$port/$chemin'))).close().timeout(const Duration(seconds: 5));
        await r.drain<void>();
        if (r.statusCode == 401 || r.statusCode == 403) throw PairingException(_aide);
      });

  @override
  void sendKey(int keyCode, {int direction = KeyDirection.short}) {
    final n = _chiffre(keyCode);
    final nom = n != null ? 'Lit_$n' : touches[keyCode];
    if (nom == null) return;
    final sens = switch (direction) { KeyDirection.startLong => 'keydown', KeyDirection.endLong => 'keyup', _ => 'keypress' };
    _poster('$sens/$nom');
  }

  @override
  void sendText(String text) {
    for (final r in text.runes) {
      _poster('keypress/Lit_${Uri.encodeComponent(String.fromCharCode(r))}');
    }
  }

  @override
  void ouvrir(String id, {String? lien}) => _poster('launch/${Uri.encodeComponent(id)}');

  /// « Play on Roku », le lecteur fourni avec chaque Roku.
  static String demandeLecture(String adresse, String type, String titre) {
    final format = Uri.parse(adresse).path.split('.').last.toLowerCase();
    return 'input/15985?${Uri(queryParameters: {
          't': type.startsWith('image') ? 'p' : type.startsWith('audio') ? 'a' : 'v',
          'u': adresse,
          if (type.startsWith('video')) ...{'videoName': titre, 'videoFormat': format == 'm3u8' ? 'hls' : format == 'mkv' ? 'mkv' : 'mp4'},
          if (type.startsWith('audio')) ...{'songname': titre, 'songformat': format},
        }).query}';
  }

  @override
  Future<void> montrer(String adresse, String type, String titre) async => _poster(demandeLecture(adresse, type, titre));

  @override
  void lecteur(String ordre) => sendKey(ordre == 'stop' ? TvKey.back : TvKey.playPause);

  @override
  void liberer() => _client.close(force: true);
}

// ---------- Fire TV (et toute box Android où ADB est ouvert) ----------

class FireTv extends AutreTv {
  FireTv({required super.host, required super.port, required AdbKey cleAdb}) : _adb = AdbConnection(host, cleAdb, port: port);

  final AdbConnection _adb;

  @override
  Map<String, String> get secours => const {
        'youtube': 'com.amazon.firetv.youtube', 'netflix': 'com.netflix.ninja', 'primevideo': 'com.amazon.avod', //
        'disney': 'com.disney.disneyplus', 'spotify': 'com.spotify.tv.android',
      };

  static const _noms = {
    'com.amazon.firetv.youtube': 'YouTube', 'com.google.android.youtube.tv': 'YouTube', 'com.netflix.ninja': 'Netflix',
    'com.disney.disneyplus': 'Disney+', 'com.spotify.tv.android': 'Spotify', 'tv.twitch.android.app': 'Twitch', 'com.plexapp.android': 'Plex',
    'org.videolan.vlc': 'VLC', 'org.xbmc.kodi': 'Kodi', 'com.canal.android.canal': 'myCANAL', 'com.amazon.avod': 'Prime Video', //
  };

  @override
  Future<void> associer(void Function(String) dire, Future<String?> Function() demanderCode) {
    dire('Regarde la TV : coche « Toujours autoriser », puis OK. Rien ne s\'affiche ? Active d\'abord : '
        'Paramètres › Ma Fire TV › Options pour les développeurs › Débogage ADB.');
    return connect();
  }

  @override
  Future<void> connect() async {
    _adb.onClosed = () => perdue(const SocketException('Connexion fermée par la TV'));
    try {
      await _adb.connect();
    } on AdbException catch (e) {
      throw PairingException(e.message);
    }
    isOn = true;
    enFile(() async {
      final liste = await _adb.shell('pm list packages -3', timeout: const Duration(seconds: 15));
      catalogue = [
        for (final ligne in liste.split('\n'))
          if (ligne.trim().startsWith('package:')) _app(ligne.trim().substring(8)),
      ];
      onChanged?.call();
    });
  }

  static AppTv _app(String paquet) {
    final mots = paquet.split('.')..removeWhere((m) => const ['com', 'org', 'tv', 'android', 'app', 'firetv', 'amazon'].contains(m));
    final court = mots.isEmpty ? paquet : mots.last;
    return (id: paquet, nom: _noms[paquet] ?? court[0].toUpperCase() + court.substring(1));
  }

  void _commande(String c) => enFile(() async {
        await _adb.shell(c, timeout: const Duration(seconds: 10));
      });

  @override
  void sendKey(int keyCode, {int direction = KeyDirection.short}) {
    if (direction == KeyDirection.endLong) return;
    final code = switch (keyCode) { TvKey.tools => TvKey.menu, TvKey.exit => TvKey.home, _ => keyCode };
    _commande('input keyevent ${direction == KeyDirection.startLong ? '--longpress ' : ''}$code');
  }

  /// « input text » ne connaît que les lettres simples : les accents sont retirés.
  static String texteSimple(String t) {
    const avec = 'àâäáãéèêëîïíìôöóòõùûüúçñÀÂÄÁÉÈÊËÎÏÔÖÙÛÜÇÑ’';
    const sans = 'aaaaaeeeeiiiiooooouuuucnAAAAEEEEIIOOUUUCN\'';
    final b = StringBuffer();
    for (final c in t.split('')) {
      final i = avec.indexOf(c);
      final lettre = i >= 0 ? sans[i] : c;
      if (lettre == ' ') {
        b.write('%s');
      } else if (lettre == '\'') {
        b.write('\'\\\'\'');
      } else if (lettre.codeUnitAt(0) > 32 && lettre.codeUnitAt(0) < 127) {
        b.write(lettre);
      }
    }
    return b.toString();
  }

  @override
  void sendText(String text) {
    final t = texteSimple(text);
    if (t.isNotEmpty) _commande('input text \'$t\'');
  }

  @override
  void ouvrir(String id, {String? lien}) {
    if (lien != null && lien.contains('?')) return ouvrirLien(lien);
    if (!RegExp(r'^[A-Za-z0-9._]+$').hasMatch(id)) return;
    _commande('monkey -p $id -c android.intent.category.LEANBACK_LAUNCHER -c android.intent.category.LAUNCHER 1');
  }

  @override
  Future<void> montrer(String adresse, String type, String titre) async =>
      _commande('am start -a android.intent.action.VIEW -t $type -d \'${adresse.replaceAll('\'', '%27')}\'');

  @override
  void ouvrirLien(String lien) => _commande('am start -a android.intent.action.VIEW -d \'${lien.replaceAll('\'', '%27')}\'');

  @override
  void liberer() => _adb.close();
}

// ---------- Box Android sans service de télécommande ----------

class BoxAndroid extends FireTv {
  BoxAndroid({required super.host, required super.port, required super.cleAdb});

  @override
  Map<String, String> get secours => const {
        'youtube': 'com.google.android.youtube.tv', 'netflix': 'com.netflix.ninja', 'primevideo': 'com.amazon.amazonvideo.livingroom', //
        'disney': 'com.disney.disneyplus', 'spotify': 'com.spotify.tv.android',
      };

  @override
  Future<void> associer(void Function(String) dire, Future<String?> Function() demanderCode) {
    dire('Regarde la TV : coche « Toujours autoriser », puis OK.');
    return connect();
  }
}

// ---------- Vizio (SmartCast) ----------

class VizioTv extends AutreTv {
  VizioTv({required super.host, required super.port, super.cle});

  final _client = _clientTv();

  static const touches = {
    TvKey.power: (11, 2), TvKey.home: (4, 15), TvKey.back: (4, 0), TvKey.up: (3, 8), TvKey.down: (3, 0), TvKey.left: (3, 1),
    TvKey.right: (3, 7), TvKey.center: (3, 2), TvKey.enter: (3, 2), TvKey.volumeUp: (5, 1), TvKey.volumeDown: (5, 0), TvKey.mute: (5, 4),
    TvKey.channelUp: (8, 1), TvKey.channelDown: (8, 0), TvKey.lastChannel: (8, 2), TvKey.menu: (4, 8), TvKey.settings: (4, 8),
    TvKey.tools: (4, 8), TvKey.info: (4, 6), TvKey.input: (7, 1), TvKey.exit: (9, 0), TvKey.play: (2, 3), TvKey.pause: (2, 2),
    TvKey.fastForward: (2, 0), TvKey.rewind: (2, 1), TvKey.captions: (4, 4), //
  };

  Future<Map<String, dynamic>> _appeler(String methode, String chemin, [Map<String, Object?>? corps]) async {
    final q = await _client.openUrl(methode, Uri.https('$host:$port', chemin));
    q.headers.set('Content-Type', 'application/json');
    if (cle.isNotEmpty) q.headers.set('AUTH', cle);
    if (corps != null) q.add(utf8.encode(jsonEncode(corps)));
    final r = await q.close().timeout(const Duration(seconds: 6));
    return _objet(await r.transform(utf8.decoder).join().timeout(const Duration(seconds: 6)));
  }

  static bool _reussi(Map<String, dynamic> r) => r['STATUS'] is Map && '${(r['STATUS'] as Map)['RESULT']}'.toUpperCase() == 'SUCCESS';

  @override
  Future<void> associer(void Function(String) dire, Future<String?> Function() demanderCode) async {
    cle = '';
    const appareil = {'DEVICE_ID': 'fremote', 'DEVICE_NAME': 'Fremote'};
    final debut = await _appeler('PUT', '/pairing/start', appareil);
    final d = debut['ITEM'];
    if (!_reussi(debut) || d is! Map) {
      throw PairingException('La TV est déjà en train d\'associer un appareil. Attends une minute, puis réessaie.');
    }
    final code = await demanderCode();
    final fin = await _appeler('PUT', code == null ? '/pairing/cancel' : '/pairing/pair', {
      'DEVICE_ID': 'fremote',
      'CHALLENGE_TYPE': d['CHALLENGE_TYPE'],
      'RESPONSE_VALUE': code ?? '1111',
      'PAIRING_REQ_TOKEN': d['PAIRING_REQ_TOKEN'],
    });
    final item = fin['ITEM'];
    if (code == null) throw PairingException('Association annulée.');
    if (!_reussi(fin) || item is! Map || item['AUTH_TOKEN'] == null) throw PairingException('Code refusé par la TV.');
    cle = '${item['AUTH_TOKEN']}';
    await connect();
  }

  @override
  Future<void> connect() async {
    final r = await _appeler('GET', '/state/device/power_mode');
    if (!_reussi(r)) throw PairingException('La TV ne reconnaît plus Fremote : refais l\'association.');
    final v = r['ITEMS'];
    isOn = v is List && v.isNotEmpty && v.first is Map && (v.first as Map)['VALUE'] == 1;
  }

  @override
  void sendKey(int keyCode, {int direction = KeyDirection.short}) {
    if (direction == KeyDirection.endLong) return;
    if (keyCode == TvKey.playPause) keyCode = (_lecture = !_lecture) ? TvKey.play : TvKey.pause;
    final t = touches[keyCode];
    if (t == null) return;
    enFile(() async {
      await _appeler('PUT', '/key_command/', {
        'KEYLIST': [
          {'CODESET': t.$1, 'CODE': t.$2, 'ACTION': 'KEYPRESS'},
        ],
      });
    });
  }

  bool _lecture = true;

  @override
  bool get imeReady => false;
  @override
  void sendText(String text) {}
  @override
  void ouvrir(String id, {String? lien}) {}
  @override
  void liberer() => _client.close(force: true);
}
