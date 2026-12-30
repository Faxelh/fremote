// Gestion des apps de la TV et installation d'APK via ADB réseau.
import 'dart:convert';
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../protocol/adb.dart';
import '../protocol/der.dart';
import 'app_state.dart';

enum AdbStatus { disconnected, connecting, waitingApproval, connected, error }

class TvAppInfo {
  TvAppInfo(this.package);
  final String package;

  static const _known = {
    'com.google.android.youtube.tv': 'YouTube',
    'com.google.android.youtube.tvmusic': 'YouTube Music',
    'com.google.android.youtube.tvkids': 'YouTube Kids',
    'com.netflix.ninja': 'Netflix',
    'com.amazon.amazonvideo.livingroom': 'Prime Video',
    'com.disney.disneyplus': 'Disney+',
    'com.spotify.tv.android': 'Spotify',
    'com.canal.android.canal': 'myCANAL',
    'com.google.android.apps.tv.launcherx': 'Accueil Google TV',
    'com.android.vending': 'Play Store',
    'com.google.android.play.games': 'Play Jeux',
    'org.videolan.vlc': 'VLC',
    'com.plexapp.android': 'Plex',
    'tv.twitch.android.app': 'Twitch',
    'com.android.tv.settings': 'Paramètres',
    'com.google.android.tv': 'Live Channels',
    'com.apple.atve.androidtv.appletv': 'Apple TV',
    'com.mxtech.videoplayer.ad': 'MX Player',
    'com.kodi': 'Kodi',
    'org.xbmc.kodi': 'Kodi',
  };

  String get label {
    final k = _known[package];
    if (k != null) return k;
    final parts = package.split('.');
    var last = parts.last;
    if (['android', 'tv', 'app', 'atv', 'androidtv', 'leanback'].contains(last) && parts.length > 1) {
      last = parts[parts.length - 2];
    }
    return last.isEmpty ? package : last[0].toUpperCase() + last.substring(1);
  }
}

class AdbService extends ChangeNotifier {
  AdbService._() {
    _native.setMethodCallHandler((call) async {
      if (call.method == 'progress') {
        final m = Map<String, dynamic>.from(call.arguments as Map);
        _onNativeProgress?.call((m['value'] as num).toDouble());
      }
      return null;
    });
  }
  static final AdbService instance = AdbService._();

  /// Android : libadb-android (ADB classique + débogage sans fil).
  /// iPhone : client Dart (ADB classique, port 5555).
  static const _native = MethodChannel('fremote/adb');
  bool get _useNative => Platform.isAndroid;
  void Function(double)? _onNativeProgress;

  AdbConnection? _conn;
  bool _nativeConnected = false;
  String? _host;
  AdbStatus status = AdbStatus.disconnected;
  String? message;
  List<TvAppInfo> apps = [];
  bool loadingApps = false;

  /// Port ADB mémorisé (5555 = ADB classique, sinon port du débogage sans fil).
  int port = 5555;

  double? installProgress;
  String? installStep;

  bool get connected =>
      status == AdbStatus.connected && (_useNative ? _nativeConnected : (_conn?.isOpen ?? false));

  Future<void> loadPort() async {
    if (!_useNative) {
      // iPhone : seul l'ADB classique est possible.
      port = 5555;
      notifyListeners();
      return;
    }
    final p = await SharedPreferences.getInstance();
    final tv = AppState.instance.active;
    port = p.getInt('adbPort.${tv?.host}') ?? 5555;
    notifyListeners();
  }

  Future<void> setPort(int value) async {
    if (!_useNative) return;
    port = value;
    final p = await SharedPreferences.getInstance();
    await p.setInt('adbPort.${AppState.instance.active?.host}', value);
    notifyListeners();
  }

  Future<Map<String, String>> _keys() async {
    final id = await AppState.instance.identity();
    return {'cert': id.certPem, 'key': id.keyPem, 'name': AppState.instance.deviceName};
  }

  Future<AdbKey> _key() async {
    final id = await AppState.instance.identity();
    final k = rsaPrivateFromPkcs8Pem(id.keyPem);
    return AdbKey(n: k.n, e: k.e, d: k.d);
  }

  /// Débogage sans fil : « Associer l'appareil avec un code d'association ».
  Future<bool> pair(String host, int pairPort, String code) async {
    status = AdbStatus.connecting;
    message = null;
    notifyListeners();
    try {
      if (!_useNative) {
        throw AdbException('L\'association par code n\'est disponible que sur Android pour le moment.');
      }
      final ok = await _native.invokeMethod<bool>(
              'pair', {...await _keys(), 'host': host, 'port': pairPort, 'code': code.trim()}) ??
          false;
      status = ok ? AdbStatus.disconnected : AdbStatus.error;
      message = ok ? null : 'Association refusée : vérifie le code.';
      notifyListeners();
      return ok;
    } on PlatformException catch (e) {
      status = AdbStatus.error;
      message = 'Association impossible : ${e.message}';
      notifyListeners();
      return false;
    } catch (e) {
      status = AdbStatus.error;
      message = '$e';
      notifyListeners();
      return false;
    }
  }

  Future<bool>? _connecting;
  int? _connectedPort;

  /// Une seule tentative de connexion à la fois (deux connexions en même
  /// temps se coupaient l'une l'autre et tout restait bloqué).
  Future<bool> connect() {
    final tv = AppState.instance.active;
    if (tv != null && connected && _host == tv.host && _connectedPort == port) {
      return Future.value(true);
    }
    final pending = _connecting;
    if (pending != null) return pending;
    final f = _connect().whenComplete(() => _connecting = null);
    _connecting = f;
    return f;
  }

  Future<bool> _connect() async {
    final tv = AppState.instance.active;
    if (tv == null) {
      status = AdbStatus.error;
      message = 'Choisis d\'abord une TV.';
      notifyListeners();
      return false;
    }
    if (_host != tv.host) await loadPort();
    if (!_useNative && port != 5555) {
      status = AdbStatus.error;
      message = 'Sur iPhone, seul l\'ADB classique (port 5555) est possible. '
          'Le débogage sans fil (port qui change, code d\'association) fonctionne depuis Android.';
      notifyListeners();
      return false;
    }
    status = AdbStatus.connecting;
    message = null;
    notifyListeners();
    try {
      if (_useNative) {
        // L'autorisation peut s'afficher sur la TV pendant la connexion.
        final t = Timer(const Duration(seconds: 3), () {
          if (status == AdbStatus.connecting) {
            status = AdbStatus.waitingApproval;
            notifyListeners();
          }
        });
        try {
          await _native
              .invokeMethod<bool>('connect', {...await _keys(), 'host': tv.host, 'port': port})
              .timeout(const Duration(seconds: 75));
        } on TimeoutException {
          throw AdbException('La TV ne répond pas sur le port $port.');
        } finally {
          t.cancel();
        }
        _nativeConnected = await _native.invokeMethod<bool>('isConnected') ?? false;
        if (!_nativeConnected) throw AdbException('La TV a refusé la connexion.');
      } else {
        _conn?.close();
        final key = await _key();
        final c = AdbConnection(tv.host, key, port: port);
        c.onAuthorizationNeeded = () {
          status = AdbStatus.waitingApproval;
          notifyListeners();
        };
        c.onClosed = () {
          if (_conn == c) {
            _conn = null;
            status = AdbStatus.disconnected;
            notifyListeners();
          }
        };
        await c.connect();
        _conn = c;
      }
      _host = tv.host;
      _connectedPort = port;
      status = AdbStatus.connected;
      notifyListeners();
      unawaited(refreshApps());
      return true;
    } on PlatformException catch (e) {
      status = AdbStatus.error;
      final m = e.message ?? '';
      message = (e.details == 'AdbPairingRequiredException' || m.contains('pair'))
          ? 'La TV demande une association : utilise « Associer avec un code ».'
          : 'Connexion ADB impossible (${tv.host}:$port) : $m';
      notifyListeners();
      return false;
    } catch (e) {
      status = AdbStatus.error;
      message = '$e';
      notifyListeners();
      return false;
    }
  }

  /// Une commande pour la TV déjà connectée.
  Future<String> commande(String cmd) => _shell(cmd);

  Future<String> _shell(String cmd) async {
    if (!await connect()) throw AdbException(message ?? 'Non connecté');
    return _run(cmd);
  }

  Future<String> _run(String cmd,
      {Duration timeout = const Duration(seconds: 40), bool retry = true}) async {
    try {
      if (_useNative) {
        return (await _native
                .invokeMethod<String>('shell', {'cmd': cmd, 'timeout': timeout.inSeconds})
                .timeout(timeout + const Duration(seconds: 5))) ??
            '';
      }
      final conn = _conn;
      if (conn == null) {
        throw AdbException('ADB non connecté. Active l\'ADB sur la TV, '
            'puis connecte-toi depuis « Apps de la TV » ou « Installer un APK ».');
      }
      return await conn.shell(cmd, timeout: timeout);
    } on TimeoutException {
      _lost('La TV ne répond plus aux commandes. Reconnecte-toi.');
      throw AdbException('La TV ne répond plus aux commandes. Reconnecte-toi.');
    } on PlatformException catch (e) {
      final m = e.message ?? '';
      // La TV a coupé la session : on se reconnecte et on réessaie une fois.
      if (retry && (m.contains('connect()') || m.contains('Non connecté'))) {
        _nativeConnected = false;
        if (await connect()) return _run(cmd, timeout: timeout, retry: false);
      }
      throw AdbException(m.isEmpty ? 'Commande impossible' : m);
    }
  }

  void _lost(String why) {
    _nativeConnected = false;
    status = AdbStatus.error;
    message = why;
    notifyListeners();
  }

  Future<void> _push(File f, String remote, void Function(double) onProgress) async {
    if (_useNative) {
      // Délai de garde : si la progression n'avance plus pendant 45 s, on abandonne.
      final stalled = Completer<void>();
      Timer? guard;
      void arm() {
        guard?.cancel();
        guard = Timer(const Duration(seconds: 45), () {
          if (!stalled.isCompleted) stalled.completeError(TimeoutException('bloqué'));
        });
      }

      _onNativeProgress = (p) {
        arm();
        onProgress(p);
      };
      arm();
      try {
        // Deux chemins : « exec » (on verse le fichier dans un cat sur la TV)
        // et « sync », le protocole historique que certaines TV refusent en
        // restant muettes. On commence par exec, plus simple et plus fiable.
        try {
          await Future.any([
            _native.invokeMethod<bool>(
                'pushExec', {'local': f.path, 'remote': remote, 'id': 0}),
            stalled.future,
          ]);
        } on PlatformException {
          arm();
          await Future.any([
            _native.invokeMethod<bool>(
                'push', {'local': f.path, 'remote': remote, 'id': 0}),
            stalled.future,
          ]);
        }
      } on TimeoutException {
        _lost('Le transfert vers la TV est bloqué. Reconnecte-toi et réessaie.');
        throw AdbException('Le transfert vers la TV ne progresse plus.');
      } on PlatformException catch (e) {
        final m = e.message ?? '';
        if (m.contains('connect()') || m.contains('Non connecté')) {
          _nativeConnected = false;
          throw AdbException('Connexion à la TV perdue : reconnecte-toi et réessaie.');
        }
        throw AdbException(m.isEmpty ? 'Copie impossible' : m);
      } finally {
        guard?.cancel();
        _onNativeProgress = null;
      }
      return;
    }
    await _conn!.push(f, remote, onProgress: onProgress);
  }

  Future<String> _installStream(File apk) async {
    final stalled = Completer<void>();
    Timer? guard;
    void arm() {
      guard?.cancel();
      guard = Timer(const Duration(seconds: 45), () {
        if (!stalled.isCompleted) stalled.completeError(TimeoutException('bloqué'));
      });
    }

    _onNativeProgress = (p) {
      arm();
      installProgress = p;
      notifyListeners();
    };
    arm();
    try {
      final out = await Future.any([
        _native.invokeMethod<String>('installStream', {'local': apk.path, 'id': 0}),
        stalled.future.then((_) => null),
      ]);
      installProgress = null;
      installStep = 'Installation sur la TV…';
      notifyListeners();
      final texte = (out ?? '').trim();
      if (texte.isEmpty || texte.toLowerCase().contains('failure')) {
        throw AdbException(texte.isEmpty ? 'Installation sans réponse' : texte);
      }
      return texte;
    } finally {
      guard?.cancel();
      _onNativeProgress = null;
    }
  }

  /// Image de ce qu'affiche la TV, pour l'écran tactile. Sur Android elle
  /// arrive en PNG brut par un flux exec ; sur iPhone, en base64, seul moyen
  /// de traverser le shell sans abîmer les octets.
  Future<Uint8List> screenshot() async {
    if (!await connect()) {
      throw AdbException(message ??
          'ADB non connecté. Active l\'ADB sur la TV, puis connecte-toi '
          'depuis « Apps de la TV » ou « Installer un APK ».');
    }
    if (_useNative) {
      try {
        final png = await _native
            .invokeMethod<Uint8List>('screencap')
            .timeout(const Duration(seconds: 40));
        if (png != null && png.length > 100) return png;
      } on TimeoutException {
        throw AdbException('La TV met trop de temps à envoyer son écran.');
      } on PlatformException catch (e) {
        throw AdbException(e.message ?? 'Capture impossible');
      }
      throw AdbException('La TV n\'a pas renvoyé d\'image.');
    }
    final b64 = await _run('screencap -p | base64',
        timeout: const Duration(seconds: 60));
    final propre = b64.replaceAll(RegExp(r'\s'), '');
    if (propre.isEmpty) throw AdbException('La TV n\'a pas renvoyé d\'image.');
    return base64Decode(propre);
  }

  /// Un élément visible à l'écran de la TV, avec son centre en pixels.
  /// C'est ce qui permet de viser « Favoris » plutôt que « trois fois à
  /// droite » : le bouton garde son nom même quand la grille bouge.
  Future<List<({String nom, int x, int y})>> uiElements() async {
    if (!await connect()) throw AdbException(message ?? 'Non connecté');
    const fichier = '/sdcard/fremote_ui.xml';
    final xml = await _run(
        'uiautomator dump $fichier >/dev/null 2>&1; cat $fichier; rm -f $fichier',
        timeout: const Duration(seconds: 45));
    final sortie = <({String nom, int x, int y})>[];
    final vus = <String>{};
    final noeuds = RegExp(r'<node\b[^>]*>').allMatches(xml);
    for (final n in noeuds) {
      final balise = n.group(0)!;
      String? attr(String nom) =>
          RegExp('$nom="([^"]*)"').firstMatch(balise)?.group(1);
      final texte = (attr('text') ?? '').trim();
      final desc = (attr('content-desc') ?? '').trim();
      final nom = texte.isNotEmpty ? texte : desc;
      if (nom.isEmpty || nom.length > 60) continue;
      final b = RegExp(r'\[(\d+),(\d+)\]\[(\d+),(\d+)\]')
          .firstMatch(attr('bounds') ?? '');
      if (b == null) continue;
      final x1 = int.parse(b.group(1)!), y1 = int.parse(b.group(2)!);
      final x2 = int.parse(b.group(3)!), y2 = int.parse(b.group(4)!);
      if (x2 <= x1 || y2 <= y1) continue;
      if (!vus.add(nom.toLowerCase())) continue;
      sortie.add((nom: nom, x: (x1 + x2) ~/ 2, y: (y1 + y2) ~/ 2));
    }
    return sortie;
  }

  /// Cherche l'élément portant ce nom et le touche. Plusieurs essais : le
  /// menu met parfois un instant à apparaître.
  Future<bool> tapElement(String nom, {int essais = 3}) async {
    final cherche = nom.trim().toLowerCase();
    for (var i = 0; i < essais; i++) {
      final elements = await uiElements();
      for (final e in elements) {
        final n = e.nom.toLowerCase();
        if (n == cherche || n.contains(cherche)) {
          await tap(e.x, e.y);
          return true;
        }
      }
      if (i < essais - 1) {
        await Future<void>.delayed(const Duration(milliseconds: 900));
      }
    }
    return false;
  }

  /// Touche l'écran de la TV aux coordonnées données.
  Future<void> tap(int x, int y) async {
    if (!await connect()) throw AdbException(message ?? 'Non connecté');
    await _run('input tap $x $y', timeout: const Duration(seconds: 15));
  }

  /// Glisse d'un point à un autre (durée en millisecondes).
  Future<void> swipe(int x1, int y1, int x2, int y2, int duree) async {
    if (!await connect()) throw AdbException(message ?? 'Non connecté');
    await _run('input swipe $x1 $y1 $x2 $y2 $duree',
        timeout: const Duration(seconds: 15));
  }

  Future<void> refreshApps() async {
    loadingApps = true;
    notifyListeners();
    try {
      var out = await _shell(
          'cmd package query-activities -a android.intent.action.MAIN -c android.intent.category.LEANBACK_LAUNCHER');
      var pkgs = RegExp(r'packageName=([\w.]+)')
          .allMatches(out)
          .map((m) => m.group(1)!)
          .toSet();
      if (pkgs.isEmpty) {
        out = await _shell('pm list packages -3');
        pkgs = RegExp(r'package:([\w.]+)').allMatches(out).map((m) => m.group(1)!).toSet();
      }
      apps = pkgs.map(TvAppInfo.new).toList()
        ..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
    } catch (e) {
      message = '$e';
    } finally {
      loadingApps = false;
      notifyListeners();
    }
  }

  Future<void> launch(TvAppInfo app) => _shell(
      'monkey -p ${app.package} -c android.intent.category.LEANBACK_LAUNCHER 1');

  Future<void> forceStop(TvAppInfo app) => _shell('am force-stop ${app.package}');

  /// Ouvre une app à partir de son nom de paquet (utilisé par les raccourcis).
  Future<void> openPackage(String package) =>
      _shell('monkey -p $package -c android.intent.category.LAUNCHER 1');

  /// Ouvre un lien sur la TV (solution de repli quand la télécommande n'est
  /// pas connectée mais que l'ADB l'est).
  Future<void> openUrl(String url) =>
      _shell('am start -a android.intent.action.VIEW -d ${_quote(url)}');

  static String _quote(String v) => "'${v.replaceAll("'", "'\\''")}'";

  Future<bool> uninstall(TvAppInfo app) async {
    final out = await _shell('pm uninstall ${app.package}');
    final ok = out.contains('Success');
    if (ok) {
      apps.remove(app);
      notifyListeners();
    }
    return ok;
  }

  /// Envoie l'APK sur la TV puis lance l'installation.
  /// Renvoie le message de la TV (« Success » si tout va bien).
  Future<String> installApk(File apk) async {
    installProgress = 0;
    installStep = 'Envoi de l\'APK à la TV…';
    notifyListeners();
    try {
      if (!await connect()) throw AdbException(message ?? 'Non connecté');
      // Installation en flux : l'APK part droit dans `pm install`, sans être
      // déposé sur la TV. Plus rapide, et rien à nettoyer après.
      if (_useNative) {
        try {
          final out = await _installStream(apk);
          unawaited(refreshApps());
          return out;
        } catch (e) {
          installStep = 'Nouvel essai par dépôt du fichier…';
          notifyListeners();
        }
      }
      const remote = '/data/local/tmp/fremote_install.apk';
      await _push(apk, remote, (p) {
        installProgress = p;
        notifyListeners();
      });
      installProgress = null;
      installStep = 'Installation sur la TV…';
      notifyListeners();
      final out = await _run('pm install -r $remote', timeout: const Duration(minutes: 5));
      await _run('rm -f $remote');
      unawaited(refreshApps());
      return out.trim();
    } finally {
      installProgress = null;
      installStep = null;
      notifyListeners();
    }
  }

  static const transferFolder = '/sdcard/Download/Fremote';

  /// Transfert de fichiers vers la TV (dossier Téléchargements/Fremote).
  Future<void> sendFiles(List<({File file, String name})> files,
      {void Function(int index, double progress)? onProgress}) async {
    if (!await connect()) throw AdbException(message ?? 'Non connecté');
    await _run('mkdir -p $transferFolder');
    for (var i = 0; i < files.length; i++) {
      final safe = files[i].name.replaceAll(RegExp(r'[^\w.\- ]'), '_');
      final dest = '$transferFolder/$safe';
      await _push(files[i].file, dest, (p) => onProgress?.call(i, p));
      await _run(
          'am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$dest"');
    }
  }

  /// Active l'ADB classique (port 5555) sur la TV : c'est le seul mode
  /// que l'iPhone sait utiliser. À lancer depuis Android une fois connecté.
  Future<bool> enableLegacyPort() async {
    if (!await connect()) return false;
    await _run('setprop service.adb.tcp.port 5555');
    try {
      await _run('stop adbd');
      await _run('start adbd');
    } catch (_) {
      // Certaines TV refusent stop/start : le réglage s'applique au redémarrage.
    }
    return true;
  }

  void disconnect() {
    _conn?.close();
    _conn = null;
    if (_useNative) {
      _nativeConnected = false;
      _native.invokeMethod<bool>('disconnect').catchError((Object _) => false);
    }
    status = AdbStatus.disconnected;
    notifyListeners();
  }
}
