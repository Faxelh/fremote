// TV sous Whale OS (Zeasn) : Smart Technology, et beaucoup d'autres marques.
// Elles se trouvent par SSDP et se commandent par leur lecteur DLNA : les touches voyagent dans la
// demande « Seek », le volume passe par le service standard. Rien à accepter, pas de code.
// Format des messages d'après le projet libre OscarArmas/whale-tv-remote (licence MIT).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'autres_tv.dart';
import 'keycodes.dart';
import 'pairing.dart';

/// Ce que la TV dit d'elle‑même : où envoyer les touches et le volume.
class FicheWhale {
  FicheWhale({required this.nom, required this.lieu, required this.touches, this.son, this.sure = true, this.tele = true});
  final String nom;
  final Uri lieu;
  final Uri touches;
  final Uri? son;

  /// Vrai si la TV se présente comme une Whale ; sinon c'est un lecteur DLNA quelconque.
  final bool sure;

  /// La fiche parle bien d'une télévision, et non d'une enceinte ou d'un ordinateur.
  final bool tele;

  static String _texte(String s) => s
      .replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&quot;', '"').replaceAll('&apos;', '\'')
      .replaceAll('&amp;', '&').trim();

  static String? _balise(String xml, String nom) {
    final v = RegExp('<$nom(?:\\s[^>]*)?>([^<]*)</$nom>', caseSensitive: false).firstMatch(xml)?.group(1);
    return v == null ? null : _texte(v);
  }

  /// [serveur] : l'en‑tête « Server », où Zeasn signe souvent son nom.
  static FicheWhale? lire(String xml, Uri lieu, {String serveur = ''}) {
    final annoncee = Uri.tryParse(_balise(xml, 'URLBase') ?? '');
    var base = annoncee != null && annoncee.host == lieu.host
        ? '$annoncee'
        : '${lieu.scheme}://${lieu.host}:${lieu.port}${lieu.path.substring(0, lieu.path.lastIndexOf('/') < 0 ? 0 : lieu.path.lastIndexOf('/'))}';
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    Uri? adresse(String service) {
      for (final m in RegExp('<service>(.*?)</service>', dotAll: true, caseSensitive: false).allMatches(xml)) {
        if (!(_balise(m.group(1)!, 'serviceType') ?? '').contains(':service:$service:')) continue;
        final chemin = _balise(m.group(1)!, 'controlURL');
        if (chemin == null || chemin.isEmpty) return null;
        final u = Uri.tryParse(chemin.startsWith('http') ? chemin : '$base${chemin.startsWith('/') ? '' : '/'}$chemin');
        // Une TV ne peut renvoyer Fremote vers un autre appareil.
        return u != null && u.host == lieu.host ? u : null;
      }
      return null;
    }

    final touches = adresse('AVTransport');
    if (touches == null) return null;
    final nom = _balise(xml, 'friendlyName') ?? '';
    return FicheWhale(
      nom: nom.isEmpty ? 'Whale TV (${lieu.host})' : nom,
      lieu: lieu,
      touches: touches,
      son: adresse('RenderingControl'),
      sure: RegExp('zeasn|whale', caseSensitive: false).hasMatch('$serveur $xml'),
      tele: RegExp(r'\b(smart ?)?tv\b|televi|télévi|bravia|viera|aquos|webos|vidaa|titan ?os|tizen|netcast|saphi|roku', caseSensitive: false).hasMatch(xml),
    );
  }
}

/// Ce que presque toutes les TV connectées partagent, quel que soit leur système : le lecteur DLNA
/// (photos, vidéos, volume) et le lancement de YouTube et Netflix (DIAL).
abstract class TvDlna extends AutreTv {
  TvDlna({required super.host, required super.port, super.cle});

  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 4)
    ..idleTimeout = const Duration(seconds: 15);
  FicheWhale? fiche;
  Timer? coeur;

  Future<String> soap(Uri u, String service, String action, String corps) async {
    final type = 'urn:schemas-upnp-org:service:$service:1';
    final q = await client.postUrl(u);
    q.headers.set('Content-Type', 'text/xml; charset="utf-8"');
    q.headers.set('SOAPAction', '"$type#$action"');
    final octets = utf8.encode('<?xml version="1.0" encoding="utf-8"?>\n'
        '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
        '<s:Body><u:$action xmlns:u="$type"><InstanceID>0</InstanceID>$corps</u:$action></s:Body></s:Envelope>');
    q.contentLength = octets.length;
    q.add(octets);
    final r = await q.close().timeout(const Duration(seconds: 6));
    final texte = await r.cast<List<int>>().transform(const Utf8Decoder(allowMalformed: true)).join().timeout(const Duration(seconds: 6));
    if (r.statusCode ~/ 100 != 2 || texte.contains('UPnPError')) throw HttpException('$action : ${r.statusCode}');
    return texte;
  }

  /// Une touche refusée ne coupe pas la liaison ; une TV disparue, si.
  void envoyer(Future<void> Function() travail) => enFile(() async {
        try {
          await travail();
        } on HttpException {
          // La TV ne connaît pas cet ordre.
        }
      });

  Future<String> lireSonTv(String action, String balise) async =>
      FicheWhale._balise(await soap(fiche!.son!, 'RenderingControl', action, '<Channel>Master</Channel>'), balise) ?? '';

  Future<void> lireSon() async {
    if (fiche?.son == null) return;
    volume = int.tryParse(await lireSonTv('GetVolume', 'CurrentVolume')) ?? 0;
    volumeMax = 100;
    onChanged?.call();
  }

  Future<void> changerSon(int pas) async {
    final avant = int.tryParse(await lireSonTv('GetVolume', 'CurrentVolume'));
    if (avant == null) return sonParTouche(pas);
    final apres = (avant + pas).clamp(0, 100).toInt();
    await soap(fiche!.son!, 'RenderingControl', 'SetVolume', '<Channel>Master</Channel><DesiredVolume>$apres</DesiredVolume>');
    volume = apres;
    volumeMax = 100;
    onChanged?.call();
  }

  Future<void> couperSon() async {
    final coupe = const {'1', 'true'}.contains((await lireSonTv('GetMute', 'CurrentMute')).toLowerCase());
    await soap(fiche!.son!, 'RenderingControl', 'SetMute', '<Channel>Master</Channel><DesiredMute>${coupe ? 0 : 1}</DesiredMute>');
    muted = !coupe;
    onChanged?.call();
  }

  // ---------- Apps : DIAL, le lancement commun à YouTube et Netflix ----------

  /// Où demander l'ouverture d'une app, si la TV le permet.
  Uri? apps;

  @override
  Map<String, String> get secours => const {'youtube': 'YouTube', 'netflix': 'Netflix'};

  Future<Uri?> chercherApps() async {
    if (apps != null) return apps;
    await for (final (lieu, _) in WhaleTv.annonces([host], type: WhaleTv.dial, attente: const Duration(seconds: 3))) {
      if (lieu.host != host) continue;
      final u = Uri.tryParse((await WhaleTv.page(lieu))?.$2.value('application-url') ?? '');
      if (u != null && u.host == host) return apps = u;
    }
    return null;
  }

  /// La fiche du lecteur DLNA, pour les photos, les vidéos et le volume. Sans elle, les touches marchent quand même.
  Future<void> trouverLecteur() async {
    fiche = await WhaleTv.lecteurDe(host, ancien: cle);
    final f = fiche;
    if (f != null) cle = '${f.lieu}';
  }

  @override
  void ouvrir(String id, {String? lien}) => envoyer(() async {
        final base = await chercherApps();
        if (base == null) return;
        final video = lien == null || id != 'YouTube' ? null : Uri.tryParse(lien)?.queryParameters['v'];
        final q = await client.postUrl(Uri.parse('$base${'$base'.endsWith('/') ? '' : '/'}$id'));
        final corps = utf8.encode(video == null ? '' : 'v=${Uri.encodeQueryComponent(video)}');
        q.headers.set('Content-Type', 'text/plain; charset="utf-8"');
        q.contentLength = corps.length;
        q.add(corps);
        await (await q.close().timeout(const Duration(seconds: 6))).drain<void>();
      });

  @override
  void sendText(String text) {}

  // ---------- Photos et vidéos ----------

  @override
  Future<void> montrer(String adresse, String type, String titre) async {
    final f = fiche;
    if (f == null) throw PairingException('TV non connectée');
    try {
      await soap(f.touches, 'AVTransport', 'SetAVTransportURI', '<CurrentURI>${WhaleTv.echapper(adresse)}</CurrentURI>'
          '<CurrentURIMetaData>${WhaleTv.echapper(SamsungTv.fiche(adresse, type, titre))}</CurrentURIMetaData>');
      await soap(f.touches, 'AVTransport', 'Play', '<Speed>1</Speed>');
    } on HttpException {
      throw PairingException('La TV a refusé ce fichier : format non pris en charge.');
    }
  }

  @override
  void lecteur(String ordre) => envoyer(() async {
        final f = fiche;
        if (f == null) return;
        await soap(f.touches, 'AVTransport', switch (ordre) { 'lire' => 'Play', 'pause' => 'Pause', _ => 'Stop' },
            ordre == 'lire' ? '<Speed>1</Speed>' : '');
      });

  @override
  void liberer() {
    coeur?.cancel();
    client.close(force: true);
  }

  /// Le volume, quand la TV ne dit pas le sien.
  Future<void> sonParTouche(int pas) async {}
}

class WhaleTv extends TvDlna {
  WhaleTv({required super.host, required super.port, super.cle});

  /// La TV annonce aussi un double sur cette porte : il répond oui à tout, et ne fait rien.
  static const leurre = 1393;

  static const touches = {
    TvKey.home: 'SMARTTV', TvKey.back: 'BACK', TvKey.up: 'UP', TvKey.down: 'DOWN', TvKey.left: 'LEFT', TvKey.right: 'RIGHT',
    TvKey.center: 'OK', TvKey.enter: 'ENTER', TvKey.volumeUp: 'VOL_UP', TvKey.volumeDown: 'VOL_DOWN', TvKey.mute: 'MUTE',
    TvKey.menu: 'OPTION', TvKey.tools: 'OPTION', TvKey.settings: 'MAINMENU', TvKey.input: 'SOURCE', TvKey.info: 'INFO',
    TvKey.channelUp: 'CH_UP', TvKey.channelDown: 'CH_DOWN', TvKey.power: 'POWER', TvKey.exit: 'SMARTTV', TvKey.red: 'RED',
    TvKey.green: 'GREEN', TvKey.yellow: 'YELLOW', TvKey.blue: 'BLUE', //
  };

  String _moi = '0.0.0.0';

  // ---------- Recherche ----------

  static const _tous = 'urn:schemas-upnp-org:device:MediaRenderer:1';
  static const dial = 'urn:dial-multiscreen-org:service:dial:1';

  /// Demande à chaque adresse de [cibles] où se trouve sa fiche. La demande part aussi droit vers
  /// chaque appareil : l'iPhone et certains routeurs bloquent l'appel général.
  static Stream<(Uri, String)> annonces(Iterable<String> cibles,
      {String type = _tous, int porte = 1900, bool general = true, Duration attente = const Duration(seconds: 4)}) {
    late StreamController<(Uri, String)> sortie;
    RawDatagramSocket? prise;
    Timer? fin;
    var fini = false;
    Future<void> partir() async {
      try {
        final s = prise = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
        if (fini) return s.close();
        final vues = <String>{};
        s.listen((e) {
          if (e != RawSocketEvent.read) return;
          final d = s.receive();
          if (d == null) return;
          final texte = utf8.decode(d.data, allowMalformed: true);
          String entete(String nom) =>
              RegExp('^$nom:[ \t]*([^\r\n]*)', caseSensitive: false, multiLine: true).firstMatch(texte)?.group(1)?.trim() ?? '';
          final lieu = Uri.tryParse(entete('location'));
          if (lieu == null || lieu.scheme != 'http' || lieu.host != d.address.address || !vues.add('$lieu')) return;
          if (!fini && !sortie.isClosed) sortie.add((lieu, entete('server')));
        }, onError: (Object _) {}, cancelOnError: false);
        final adresses = [
          if (general && !Platform.isIOS) InternetAddress('239.255.255.250'),
          for (final c in cibles)
            if (InternetAddress.tryParse(c) case final a? when a.type == InternetAddressType.IPv4) a,
        ];
        for (var tour = 0; tour < 3 && !fini; tour++) {
          for (var i = 0; i < adresses.length && !fini; i++) {
            final demande = 'M-SEARCH * HTTP/1.1\r\nHOST: ${adresses[i].address}:1900\r\nMAN: "ssdp:discover"\r\nMX: 1\r\nST: $type\r\n\r\n';
            try {
              s.send(utf8.encode(demande), adresses[i], porte);
            } catch (_) {}
            if (i % 24 == 23) await Future<void>.delayed(const Duration(milliseconds: 20));
          }
          await Future<void>.delayed(const Duration(milliseconds: 350));
        }
      } catch (_) {
        if (!sortie.isClosed) await sortie.close();
      }
    }

    sortie = StreamController(onListen: () {
      fin = Timer(attente, () => sortie.close());
      unawaited(partir());
    }, onCancel: () {
      fini = true;
      fin?.cancel();
      prise?.close();
    });
    return sortie.stream;
  }

  static Future<(String, HttpHeaders)?> page(Uri u) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final r = await (await client.getUrl(u)).close().timeout(const Duration(seconds: 3));
      if (r.statusCode != 200) return null;
      final octets = BytesBuilder();
      await for (final m in r.timeout(const Duration(seconds: 3))) {
        octets.add(m);
        if (octets.length > 200000) return null;
      }
      return (utf8.decode(octets.takeBytes(), allowMalformed: true), r.headers);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Future<FicheWhale?> lireFiche(Uri lieu, [String serveur = '']) async {
    if (lieu.port == leurre) return null;
    final p = await page(lieu);
    return p == null ? null : FicheWhale.lire(p.$1, lieu, serveur: '$serveur ${p.$2.value('server') ?? ''}');
  }

  /// Les TV Whale parmi [cibles], une par appareil, au fur et à mesure. [toutes] : aussi les lecteurs
  /// DLNA qui disent être une TV, sans dire leur système.
  static Stream<FicheWhale> chercher(Iterable<String> cibles, {int porte = 1900, bool general = true, bool toutes = false}) async* {
    final hotes = <String>{}, autres = <String>{};
    await for (final (lieu, serveur) in annonces(cibles, porte: porte, general: general, attente: const Duration(seconds: 6))) {
      if (hotes.contains(lieu.host)) continue;
      final f = await lireFiche(lieu, serveur);
      if (f == null) continue;
      if (f.sure ? hotes.add(lieu.host) : toutes && f.tele && autres.add(lieu.host)) yield f;
    }
  }

  /// La fiche d'une TV précise. [ancien] : l'endroit de la dernière fois, essayé d'abord ; la TV
  /// change de porte à chaque redémarrage. [souple] : accepte une TV qui ne dit pas son système.
  static Future<FicheWhale?> trouver(String hote, {String ancien = '', bool souple = true, int porte = 1900}) async {
    final connu = Uri.tryParse(ancien);
    if (connu != null && connu.host == hote) {
      final f = await lireFiche(connu);
      if (f != null) return f;
    }
    await for (final (lieu, serveur) in annonces([hote], porte: porte)) {
      if (lieu.host != hote) continue;
      final f = await lireFiche(lieu, serveur);
      if (f != null && (f.sure || (souple && await _obeit(f)))) return f;
    }
    return null;
  }

  /// Le lecteur DLNA d'une TV quelconque, sans rien supposer de son système.
  static Future<FicheWhale?> lecteurDe(String hote, {String ancien = '', int porte = 1900}) async {
    final connu = Uri.tryParse(ancien);
    if (connu != null && connu.host == hote) {
      final f = await lireFiche(connu);
      if (f != null) return f;
    }
    await for (final (lieu, serveur) in annonces([hote], porte: porte)) {
      if (lieu.host != hote) continue;
      final f = await lireFiche(lieu, serveur);
      if (f != null) return f;
    }
    return null;
  }

  /// Un lecteur DLNA ordinaire refuse les touches ; une Whale les accepte.
  static Future<bool> _obeit(FicheWhale f) async {
    final essai = WhaleTv(host: f.lieu.host, port: 1900)..fiche = f;
    try {
      await essai._battre();
      return true;
    } catch (_) {
      return false;
    } finally {
      await essai.close();
    }
  }

  // ---------- Liaison ----------

  @override
  Future<void> associer(void Function(String) dire, Future<String?> Function() demanderCode) async {
    dire('Fremote cherche la télécommande de la TV…');
    try {
      await connect();
    } on SocketException {
      throw PairingException('Cette TV Whale OS ne répond pas. Garde‑la allumée sur le même Wi‑Fi, puis réessaie.');
    }
  }

  @override
  Future<void> connect() async {
    final f = fiche = await trouver(host, ancien: cle);
    if (f == null) throw const SocketException('TV injoignable');
    cle = '${f.lieu}';
    _moi = await _monAdresse();
    await _battre();
    isOn = true;
    coeur = Timer.periodic(const Duration(seconds: 10), (_) => enFile(_battre));
    unawaited(lireSon().catchError((Object _) {}));
  }

  Future<String> _monAdresse() async {
    final debut = host.substring(0, host.lastIndexOf('.') + 1);
    try {
      for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        for (final a in i.addresses) {
          if (a.address.startsWith(debut)) return a.address;
        }
      }
    } catch (_) {}
    return '0.0.0.0';
  }

  Future<void> _battre() => _action('setHeartbeat', 'COMMAND_HEARTBEAT=$_moi');

  static String demande(String action, String code) => '<?xml version="1.0" encoding="utf-8"?>'
      '<root><action name="$action" eventAction="TR_PRESS" keyCode="${echapper(code)}" /></root>';

  static String echapper(String s) => s
      .replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;').replaceAll('\'', '&apos;');

  Future<void> _action(String action, String code) => soap(fiche!.touches, 'AVTransport', 'Seek',
      '<Unit>REL_TIME</Unit><Target>${echapper(demande(action, code))}</Target>');

  // ---------- Commandes ----------

  @override
  void sendKey(int keyCode, {int direction = KeyDirection.short}) {
    if (direction == KeyDirection.endLong) return;
    final son = fiche?.son;
    if (son != null) {
      if (keyCode == TvKey.volumeUp) return envoyer(() => changerSon(2));
      if (keyCode == TvKey.volumeDown) return envoyer(() => changerSon(-2));
      if (keyCode == TvKey.mute) return envoyer(couperSon);
    }
    final nom = keyCode >= TvKey.num0 && keyCode <= TvKey.num0 + 9 ? '${keyCode - TvKey.num0}' : touches[keyCode];
    if (nom != null) envoyer(() => _action('setKey', 'TR_KEY_$nom'));
  }

  @override
  Future<void> sonParTouche(int pas) => _action('setKey', pas > 0 ? 'TR_KEY_VOL_UP' : 'TR_KEY_VOL_DOWN');

  @override
  void sendText(String text) {
    if (text.isNotEmpty) envoyer(() => _action('setString', text));
  }
}
