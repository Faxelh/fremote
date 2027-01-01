// État global de l'appli : TV enregistrées, connexion, apps, actions rapides.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:quick_actions/quick_actions.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../protocol/adb.dart';
import '../protocol/autres_systemes.dart';
import '../protocol/autres_tv.dart';
import '../protocol/der.dart';
import '../protocol/identity.dart';
import '../protocol/keycodes.dart';
import '../protocol/pairing.dart';
import '../protocol/remote.dart';
import '../protocol/whale_tv.dart';
import 'vibre.dart';
import 'hors_wifi.dart';
import 'models.dart';
import 'reseau.dart';

enum ConnStatus { noTv, idle, connecting, connected, needsPairing, unreachable }

class AppState extends ChangeNotifier with WidgetsBindingObserver {
  AppState._();
  static final AppState instance = AppState._();

  static const _channel = MethodChannel('fremote/actions');
  static const _system = MethodChannel('fremote/system');

  late SharedPreferences _prefs;
  List<TvDevice> tvs = [];
  String? activeId;
  List<TvApp> apps = [];
  ClientIdentity? _identity;
  RemoteConnection? _conn;
  Future<bool>? _connecting;

  ConnStatus status = ConnStatus.noTv;

  /// Nom de ce téléphone, affiché par la TV.
  String deviceName = 'Fremote';

  /// Clavier : true = touches (plus fiable), false = texte (IME).
  bool keysMode = true;

  /// Boutons de volume du téléphone → volume de la TV (Android).
  bool volumeKeys = true;
  String? message;

  /// Émis quand la TV demande le clavier ou via un raccourci.
  final keyboardRequests = StreamController<void>.broadcast();

  TvDevice? get active => tvs.where((t) => t.id == activeId).firstOrNull;
  bool get connected => status == ConnStatus.connected && _conn != null;
  RemoteConnection? get connection => _conn;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    tvs = _liste('tvs', TvDevice.fromJson) ?? [];
    activeId = _prefs.getString('activeTv');
    deviceName = _prefs.getString('deviceName') ?? 'Fremote';
    keysMode = _prefs.getBool('keysMode') ?? true;
    volumeKeys = _prefs.getBool('volumeKeys') ?? true;
    partageAuto = _prefs.getBool('partageAuto') ?? true;
    Vibre.actif = _prefs.getBool('vibration') ?? true;
    if (active == null && tvs.isNotEmpty) activeId = tvs.first.id;
    apps = _liste('apps', TvApp.fromJson) ?? TvApp.defaults();
    chaines = _liste('chaines', (j) => (nom: j['nom'] as String, numero: j['numero'] as String)) ?? [];
    final idJson = _prefs.getString('identity');
    if (idJson != null) {
      _identity = ClientIdentity.fromJson(
          Map<String, dynamic>.from(jsonDecode(idJson) as Map));
    }
    await HorsWifi.instance.init(_prefs, activeId);
    HorsWifi.instance.addListener(notifyListeners);
    status = active == null ? ConnStatus.noTv : ConnStatus.idle;
    WidgetsBinding.instance.addObserver(this);
    _setupQuickActions();
    _setupPlatformActions();
    _setupVolumeKeys();
    if (active?.paired == true) unawaited(connect());
  }

  // ---------- Persistance ----------

  /// Liste gardée dans le téléphone. Une donnée abîmée ne doit jamais empêcher
  /// l'app de s'ouvrir : elle est ignorée.
  List<T>? _liste<T>(String cle, T Function(Map<String, dynamic>) lire) {
    final json = _prefs.getString(cle);
    if (json == null) return null;
    try {
      return (jsonDecode(json) as List)
          .map((e) => lire(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveTvs() async {
    await _prefs.setString('tvs', jsonEncode(tvs.map((t) => t.toJson()).toList()));
    if (activeId != null) await _prefs.setString('activeTv', activeId!);
    if (HorsWifi.instance.tv != (activeId ?? '')) HorsWifi.instance.choisirTv(activeId);
  }

  Future<void> _saveApps() =>
      _prefs.setString('apps', jsonEncode(apps.map((a) => a.toJson()).toList()));

  Future<ClientIdentity> identity() async {
    final existing = _identity;
    if (existing != null) return existing;
    final created = await compute(generateIdentity, 'Fremote');
    _identity = created;
    await _prefs.setString('identity', jsonEncode(created.toJson()));
    return created;
  }

  bool get hasIdentity => _identity != null;

  // ---------- TV ----------

  TvDevice addOrUpdateTv({required String name, required String host, int port = 6466, MarqueTv? marque}) {
    final existing = tvs.where((t) => t.host == host).firstOrNull;
    if (existing != null) {
      existing.name = name;
      existing.port = port;
      // L'adresse a changé de TV : l'ancienne association ne vaut plus.
      if (marque != null && marque != existing.marque) {
        existing.marque = marque;
        existing.cle = '';
        existing.paired = false;
      }
      _saveTvs();
      notifyListeners();
      return existing;
    }
    final tv = TvDevice(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: name,
      host: host,
      port: port,
      marque: marque ?? MarqueTv.google,
    );
    tvs.add(tv);
    _saveTvs();
    notifyListeners();
    return tv;
  }

  /// Une box sans service de télécommande se commande par ADB, et inversement.
  Future<void> changerMarque(TvDevice tv, MarqueTv marque) async {
    if (tv.marque == marque) return;
    tv.marque = marque;
    tv.port = marque.port;
    tv.cle = '';
    tv.paired = false;
    await _saveTvs();
    notifyListeners();
  }

  Future<void> removeTv(TvDevice tv) async {
    tvs.remove(tv);
    if (activeId == tv.id) {
      _dropConnection();
      activeId = tvs.firstOrNull?.id;
      status = active == null ? ConnStatus.noTv : ConnStatus.idle;
      if (activeId == null) await _prefs.remove('activeTv');
    }
    await _saveTvs();
    notifyListeners();
    if (active?.paired == true) unawaited(connect());
  }

  Future<void> selectTv(TvDevice tv) async {
    if (activeId == tv.id && connected) return;
    _dropConnection();
    activeId = tv.id;
    status = ConnStatus.idle;
    await _saveTvs();
    _armVolumeKeys();
    notifyListeners();
    if (tv.paired) await connect();
  }

  // ---------- Appairage ----------

  Future<PairingSession> beginPairing(TvDevice tv) async {
    final id = await identity();
    await Reseau.versTv();
    // La porte d'appairage suit toujours celle de la télécommande (6466, 6467).
    final session = PairingSession(
        host: tv.host, port: tv.port + 1, identity: id, clientName: deviceName);
    await session.start();
    return session;
  }

  Future<AutreTv> _autre(TvDevice tv) async {
    AdbKey? cleAdb;
    if (tv.marque == MarqueTv.fire || tv.marque == MarqueTv.box) {
      final k = rsaPrivateFromPkcs8Pem((await identity()).keyPem);
      cleAdb = AdbKey(n: k.n, e: k.e, d: k.d);
    }
    return AutreTv.creer(tv.marque, host: tv.host, port: tv.port, cle: tv.cle, cleAdb: cleAdb);
  }

  /// Samsung, LG, Roku, Fire TV, Vizio : la TV demande l'accord (ou un code), puis Fremote s'en souvient.
  /// [ouverte] reçoit la connexion en cours, pour pouvoir l'arrêter.
  Future<void> associerAutre(TvDevice tv,
      {required void Function(String) dire,
      required Future<String?> Function() demanderCode,
      required void Function(AutreTv) ouverte}) async {
    _dropConnection();
    await Reseau.versTv();
    tv.cle = '';
    final c = await _autre(tv);
    ouverte(c);
    try {
      await c.associer(dire, demanderCode).timeout(const Duration(seconds: 150));
    } on PairingException {
      rethrow;
    } on Exception {
      throw PairingException('Impossible de joindre la TV (${tv.host}). Vérifie qu\'elle est allumée et sur le même Wi‑Fi.');
    } finally {
      await c.close();
    }
    tv.cle = c.cle;
    tv.paired = true;
    activeId = tv.id;
    status = ConnStatus.idle;
    await _saveTvs();
    notifyListeners();
    await connect();
  }

  Future<void> finishPairing(TvDevice tv, PairingSession session, String code) async {
    await session.submitCode(code);
    tv.paired = true;
    tv.ancien = session.ancien;
    _dropConnection();
    activeId = tv.id;
    status = ConnStatus.idle;
    await _saveTvs();
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 600));
    await connect();
  }

  // ---------- Connexion ----------

  void _dropConnection() {
    final c = _conn;
    _conn = null;
    c?.close();
  }

  Future<bool> connect() {
    enPause = false;
    if (connected) return Future.value(true);
    final pending = _connecting;
    if (pending != null) return pending;
    final tv = active;
    if (tv == null) {
      status = ConnStatus.noTv;
      notifyListeners();
      return Future.value(false);
    }
    final f = _doConnect(tv).whenComplete(() => _connecting = null);
    _connecting = f;
    return f;
  }

  Future<RemoteConnection> _liaison(TvDevice tv) async => tv.marque != MarqueTv.google
      ? await _autre(tv)
      : tv.ancien
          ? AncienneConnexion(host: tv.host, port: tv.port, identity: _identity!)
          : RemoteConnection(host: tv.host, port: tv.port, identity: _identity!);

  /// Éteint chaque TV associée qui se dit allumée, l'une après l'autre. Une TV qui ne dit pas son état
  /// est laissée : la touche Marche risquerait de l'allumer. Renvoie les noms des TV éteintes.
  Future<List<String>> eteindreTout() async {
    final faites = <String>[];
    for (final tv in tvs.where((t) => t.paired).toList()) {
      if (tv.marque == MarqueTv.google && _identity == null) continue;
      final deja = tv.id == activeId && connected ? _conn : null;
      final c = deja ?? await _liaison(tv);
      try {
        if (deja == null) {
          c.deviceName = deviceName;
          await c.connect().timeout(const Duration(seconds: 8));
          // L'état arrive juste après l'ouverture.
          for (var i = 0; i < 15 && c.isOn == null; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 100));
          }
        }
        if (c is AutreTv ? await c.estAllumee() : c.isOn == true) {
          c.sendKey(TvKey.power);
          faites.add(tv.name);
          await Future<void>.delayed(const Duration(milliseconds: 600));
        }
      } catch (_) {
        // Éteinte ou absente du Wi‑Fi.
      } finally {
        if (deja == null) await c.close();
      }
    }
    return faites;
  }

  Future<bool> _doConnect(TvDevice tv) async {
    status = ConnStatus.connecting;
    message = null;
    notifyListeners();

    // 1) La TV répond-elle sur le réseau ?
    await Reseau.versTv();
    try {
      if (!await _repond(tv, tv.marque == MarqueTv.universelle ? 8000 : 4000)) throw const SocketException('TV injoignable');
    } catch (_) {
      status = ConnStatus.unreachable;
      _injoignable = DateTime.now();
      message = HorsWifi.instance.pretSur
          ? 'Pas de Wi‑Fi avec la TV : la télécommande passe en direct.'
          : 'TV injoignable. Vérifie qu\'elle est allumée et sur le même Wi‑Fi.';
      notifyListeners();
      return false;
    }

    final google = tv.marque == MarqueTv.google;
    if (!tv.paired || (google && _identity == null)) {
      status = ConnStatus.needsPairing;
      message = 'Appairage nécessaire';
      notifyListeners();
      return false;
    }

    // 2) Session sécurisée avec notre certificat
    final c = await _liaison(tv);
    c.deviceName = deviceName;
    c.onChanged = () {
      // La TV donne son adresse MAC : le bouton Marche pourra la réveiller.
      if (c is AutreTv && c.macTv != null && activeId == tv.id && HorsWifi.instance.mac == null) {
        unawaited(HorsWifi.instance.choisirMac(c.macTv));
      }
      notifyListeners();
    };
    c.onImeRequest = () => keyboardRequests.add(null);
    c.onClosed = (e) {
      if (_conn != c) return;
      _conn = null;
      status = ConnStatus.idle;
      message = e is PairingException ? e.message : 'Connexion perdue';
      notifyListeners();
      if (e is! PairingException) _scheduleReconnect();
    };
    try {
      await c.connect();
    } catch (e) {
      await c.close();
      if (activeId != tv.id) return false;
      if (e is PairingException) {
        status = ConnStatus.needsPairing;
        message = e.message;
        notifyListeners();
        return false;
      }
      // L'appairage est conservé. Deux échecs très différents :
      // le certificat refusé (il faut réappairer) et la session fermée
      // aussitôt, qui veut presque toujours dire qu'une autre télécommande
      // tient déjà la TV. Redemander l'appairage dans ce cas ne sert à rien.
      final certificat = e is HandshakeException ||
          e is TlsException ||
          '$e'.contains('CERTIFICATE');
      final occupee = !certificat && '$e'.contains('fermée');
      if (certificat && _refusals >= 1) {
        status = ConnStatus.needsPairing;
        message = 'La TV a refusé la connexion : refais l\'appairage.';
      } else if (occupee && _refusals >= 1) {
        status = ConnStatus.idle;
        message = 'La TV est déjà prise par une autre télécommande. '
            'Ferme l\'autre app, puis réessaie.';
        _scheduleReconnect();
      } else {
        if (certificat || occupee) _refusals++;
        status = ConnStatus.idle;
        message = 'Connexion interrompue, nouvelle tentative…';
        _scheduleReconnect();
      }
      notifyListeners();
      return false;
    }
    _refusals = 0;
    if (activeId != tv.id) {
      await c.close();
      return false;
    }
    _conn = c;
    if (c is AutreTv) {
      if (c.cle != tv.cle) {
        tv.cle = c.cle;
        unawaited(_saveTvs());
      }
      c.onChanged?.call();
    }
    status = ConnStatus.connected;
    message = null;
    _armerInactivite();
    _armVolumeKeys();
    notifyListeners();
    return true;
  }

  int _refusals = 0;
  Timer? _retry;
  bool _foreground = true;

  /// Vrai quand on a volontairement rendu la TV à une autre télécommande :
  /// la reconnexion automatique est suspendue tant qu'on ne reprend pas.
  bool enPause = false;

  /// Beaucoup de TV n'acceptent qu'une télécommande connectée à la fois.
  /// Après une minute sans rien faire, Fremote rend la main tout seul :
  /// l'autre téléphone peut prendre la suite, et le premier se reconnecte
  /// de lui-même dès qu'on appuie sur une touche.
  bool partageAuto = true;

  /// Le volume maximum doit entendre la TV en permanence.
  bool garderLiaison = false;
  Timer? _inactif;

  void _armerInactivite() {
    _inactif?.cancel();
    // Les autres marques acceptent plusieurs télécommandes : rien à rendre.
    if (!partageAuto || garderLiaison || active?.marque != MarqueTv.google) return;
    _inactif = Timer(const Duration(seconds: 60), () {
      if (!connected || enPause) return;
      _dropConnection();
      status = ConnStatus.idle;
      message = 'TV libérée après une minute sans action. '
          'Appuie sur une touche pour reprendre la main.';
      notifyListeners();
    });
  }

  Future<void> setPartageAuto(bool v) async {
    partageAuto = v;
    await _prefs.setBool('partageAuto', v);
    if (v) {
      _armerInactivite();
    } else {
      _inactif?.cancel();
    }
    notifyListeners();
  }

  /// Rend la main : la TV n'accepte souvent qu'une télécommande à la fois,
  /// et ceci la libère pour l'autre téléphone sans défaire l'appairage.
  void liberer() {
    enPause = true;
    _retry?.cancel();
    _inactif?.cancel();
    _dropConnection();
    status = ConnStatus.idle;
    message = 'TV libérée : une autre télécommande peut se connecter.';
    notifyListeners();
  }

  Future<bool> reprendre() {
    enPause = false;
    _refusals = 0;
    message = null;
    notifyListeners();
    return connect();
  }

  /// Reconnexion automatique (la TV reste appairée).
  void _scheduleReconnect() {
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 3), () {
      if (_foreground && !enPause && !connected && active?.paired == true) {
        connect();
      }
    });
  }

  // ---------- Commandes ----------

  Future<void> sendKey(int code, {int direction = KeyDirection.short}) async {
    final h = HorsWifi.instance;
    // Allumer et éteindre : la voie directe passe devant, comme une vraie télécommande. Le Wi‑Fi peut
    // paraître connecté alors que la TV vient de le couper, et la touche se perdait.
    if (code == TvKey.power && h.immediat && await h.envoyer(code, direction: direction)) {
      if (!connected) _retrouverWifi(true);
      return;
    }
    // Le Wi‑Fi d'abord s'il répond : c'est la seule voie qui confirme. Sinon
    // l'infrarouge ou le Bluetooth prend la suite, sans attendre.
    if (!connected && (h.pret || h.mac != null) && !await _joindreVite()) {
      final allumage = code == TvKey.power;
      // Le réveil ne peut qu'allumer : il accompagne toujours les autres voies.
      final reveil = allumage && h.mac != null;
      if (reveil) unawaited(h.reveiller(active?.host));
      if (await h.envoyer(code, direction: direction) || reveil) {
        if (reveil) {
          message = 'Réveil envoyé à la TV…';
          notifyListeners();
        }
        _retrouverWifi(allumage);
        return;
      }
    }
    // Système inconnu : ce que le Wi‑Fi ne sait pas faire part en infrarouge ou en Bluetooth.
    final c = _conn;
    if (c is AutreTv && c.limitee && !c.connaitTouche(code)) {
      await h.envoyer(code, direction: direction);
      return;
    }
    if (!await connect()) {
      if (code == TvKey.power && status == ConnStatus.unreachable) {
        message = 'La TV a coupé son Wi‑Fi en veille. Voir Réglages › Allumer sans Wi‑Fi.';
        notifyListeners();
      }
      return;
    }
    _conn?.sendKey(code, direction: direction);
    _armerInactivite();
  }

  DateTime _dernierEssai = DateTime(2000);
  DateTime _injoignable = DateTime(2000);

  /// Whale OS change de porte à chaque démarrage : on lui demande sa fiche au lieu de frapper à la même.
  Future<bool> _repond(TvDevice tv, int ms) async {
    try {
      if (tv.marque == MarqueTv.whale) {
        return await WhaleTv.trouver(tv.host, ancien: tv.cle).timeout(Duration(milliseconds: ms)) != null;
      }
      if (tv.marque == MarqueTv.universelle) {
        final c = TvUniverselle(host: tv.host, port: tv.port, cle: tv.cle);
        await Future.any([c.trouverLecteur().then((_) => c.fiche ?? c.chercherApps()), Future<void>.delayed(Duration(milliseconds: ms))]);
        await c.close();
        return c.fiche != null || c.apps != null;
      }
      (await Socket.connect(tv.host, tv.port, timeout: Duration(milliseconds: ms))).destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// La TV répond-elle sur le réseau, là, maintenant ?
  Future<bool> tvRepond({int ms = 900}) async {
    final tv = active;
    if (tv == null) return false;
    return _repond(tv, ms);
  }

  /// Se reconnecte seulement si la TV répond vite. Une TV injoignable il y a
  /// moins de 20 s n'est pas redemandée : la touche part tout de suite.
  Future<bool> _joindreVite() async {
    if (active?.paired != true) return false;
    if (DateTime.now().difference(_injoignable).inSeconds < 20) return false;
    if (!await tvRepond()) {
      _injoignable = DateTime.now();
      return false;
    }
    return connect();
  }

  /// Garde la liaison ouverte pendant une recherche de code.
  void resterConnecte() => _armerInactivite();

  /// Après une touche envoyée sans Wi‑Fi, on tente de retrouver la TV sur le
  /// réseau, sans insister : elle met un moment à démarrer.
  void _retrouverWifi(bool allumage) {
    if (enPause || active?.paired != true) return;
    final maintenant = DateTime.now();
    if (!allumage && maintenant.difference(_dernierEssai).inSeconds < 30) return;
    _dernierEssai = maintenant;
    _retry?.cancel();
    _retry = Timer(Duration(seconds: allumage ? 12 : 1), () {
      if (_foreground && !enPause && !connected) connect();
    });
  }

  Future<void> sendText(String text) => _aLaSuite(() async {
        if (!await connect()) return;
        _conn?.sendText(text);
        _armerInactivite();
      });

  /// Tape un caractère sur la TV : en touche si possible, sinon en texte.
  Future<void> typeChar(String ch) => typeText(ch);

  /// Tape du texte sur la TV. Si la TV a signalé un champ de saisie actif,
  /// le texte passe par la méthode de saisie (comme l'app Google TV) ;
  /// sinon chaque caractère est envoyé comme une touche.
  Future<void> typeText(String text) => taper(0, text);

  /// Efface puis écrit. Tout passe à la suite : en tapant vite, les lettres
  /// partaient en même temps et arrivaient dans le désordre sur la TV.
  Future<void> taper(int effacer, String text) => _aLaSuite(() async {
        for (var i = 0; i < effacer; i++) {
          await sendKey(TvKey.del);
        }
        await _ecrire(text);
      });

  Future<void> _frappe = Future<void>.value();

  Future<void> _aLaSuite(Future<void> Function() travail) =>
      _frappe = _frappe.then((_) => travail()).catchError((Object _) {});

  Future<void> _ecrire(String text) async {
    if (text.isEmpty || !await connect()) return;
    // Écrire, c'est se servir de la TV : elle n'est pas rendue pendant la saisie.
    _armerInactivite();
    final c = _conn;
    if (c == null) return;
    if (!keysMode || c.imeReady) {
      c.sendText(text);
      return;
    }
    for (final rune in text.runes) {
      final ch = String.fromCharCode(rune);
      final code = TvKey.forChar(ch);
      if (code != null) {
        c.sendKey(code);
      } else {
        c.sendText(ch);
      }
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    _armerInactivite();
  }

  Future<void> setDeviceName(String name) async {
    deviceName = name.trim().isEmpty ? 'Fremote' : name.trim();
    await _prefs.setString('deviceName', deviceName);
    notifyListeners();
    // La TV n'apprend le nom qu'à la connexion : on se reconnecte tout de suite.
    if (connected) {
      _dropConnection();
      status = ConnStatus.idle;
      await connect();
    }
  }

  /// Émis quand un bouton de volume du téléphone part vers la TV.
  final volumePresses = StreamController<bool>.broadcast();

  void _setupVolumeKeys() {
    _system.setMethodCallHandler((call) async {
      if (call.method == 'volumeKey') {
        final up = call.arguments == 'up';
        volumePresses.add(up);
        await sendKey(up ? TvKey.volumeUp : TvKey.volumeDown);
      }
      return null;
    });
    _armVolumeKeys();
  }

  /// (Ré)active l'interception côté Android. Appelée au démarrage, au retour
  /// dans l'app et à chaque changement de TV : le réglage ne se perd plus.
  void _armVolumeKeys() {
    // Android : interception des touches. iPhone : surveillance du volume de
    // sortie (iOS ne donne pas les touches aux apps).
    final on = volumeKeys && active != null && _foreground;
    _system.invokeMethod<bool>('setVolumeKeys', on).catchError((Object _) => false);
  }

  Future<void> setVolumeKeys(bool v) async {
    volumeKeys = v;
    await _prefs.setBool('volumeKeys', v);
    _armVolumeKeys();
    notifyListeners();
  }

  Future<void> setVibration(bool v) async {
    Vibre.actif = v;
    if (v) Vibre.mediumImpact();
    await _prefs.setBool('vibration', v);
    notifyListeners();
  }

  Future<void> setKeysMode(bool v) async {
    keysMode = v;
    await _prefs.setBool('keysMode', v);
    notifyListeners();
  }

  Future<void> launch(String link) async {
    if (!await connect()) return;
    _conn?.launch(link);
    _armerInactivite();
  }

  // ---------- Chaînes préférées ----------

  /// Nom et numéro : Fremote tape le numéro à ta place.
  List<({String nom, String numero})> chaines = [];

  Future<void> garderChaine(String nom, String numero) async {
    chaines = [...chaines.where((c) => c.numero != numero), (nom: nom, numero: numero)]
      ..sort((a, b) => int.parse(a.numero).compareTo(int.parse(b.numero)));
    await _garderChaines();
  }

  Future<void> retirerChaine(String numero) async {
    chaines = chaines.where((c) => c.numero != numero).toList();
    await _garderChaines();
  }

  Future<void> _garderChaines() async {
    notifyListeners();
    await _prefs.setString('chaines', jsonEncode([for (final c in chaines) {'nom': c.nom, 'numero': c.numero}]));
  }

  Future<void> allerChaine(String numero) => _aLaSuite(() async {
        for (final c in numero.split('')) {
          await sendKey(TvKey.digit(int.parse(c)));
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
        await sendKey(TvKey.center);
      });

  // ---------- Apps ----------

  void addApp(TvApp app) {
    apps.add(app);
    _saveApps();
    notifyListeners();
  }

  void removeApp(TvApp app) {
    apps.remove(app);
    _saveApps();
    notifyListeners();
  }

  void resetApps() {
    apps = TvApp.defaults();
    _saveApps();
    notifyListeners();
  }

  // ---------- Raccourcis (icône, widget Android) ----------

  Future<void> runAction(String action) async {
    switch (action) {
      case 'power':
        await sendKey(TvKey.power);
      case 'vol_up':
        await sendKey(TvKey.volumeUp);
      case 'vol_down':
        await sendKey(TvKey.volumeDown);
      case 'mute':
        await sendKey(TvKey.mute);
      case 'play_pause':
        await sendKey(TvKey.playPause);
      case 'home':
        await sendKey(TvKey.home);
      case 'keyboard':
        keyboardRequests.add(null);
      default:
        if (action.startsWith('app_')) {
          final i = int.tryParse(action.substring(4));
          if (i != null && i < apps.length) await launch(apps[i].link);
        }
    }
  }

  void _setupQuickActions() {
    if (Platform.isWindows) return;
    try {
      const qa = QuickActions();
      qa.initialize((type) => runAction(type));
      qa.setShortcutItems(const [
        ShortcutItem(type: 'power', localizedTitle: 'Allumer / éteindre'),
        ShortcutItem(type: 'keyboard', localizedTitle: 'Clavier'),
        ShortcutItem(type: 'play_pause', localizedTitle: 'Lecture / pause'),
        ShortcutItem(type: 'mute', localizedTitle: 'Couper le son'),
      ]);
    } catch (_) {}
  }

  void _setupPlatformActions() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'action' && call.arguments is String) {
        await runAction(call.arguments as String);
      }
      return null;
    });
    // Action reçue au lancement (widget Android).
    _channel.invokeMethod<String>('getInitialAction').then((a) {
      if (a != null) runAction(a);
    }).catchError((Object _) {});
  }

  // ---------- Cycle de vie ----------

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      unawaited(HorsWifi.instance.preparer());
      _armVolumeKeys();
      if (!enPause && active?.paired == true) connect();
    } else if (state == AppLifecycleState.paused) {
      _foreground = false;
      unawaited(HorsWifi.instance.pause());
      _retry?.cancel();
      _armVolumeKeys();
      _dropConnection();
      if (active != null && status == ConnStatus.connected) {
        status = ConnStatus.idle;
        notifyListeners();
      }
    }
  }
}
