// Gestion des apps de la TV et installation d'APK via ADB réseau.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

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
  AdbService._();
  static final AdbService instance = AdbService._();

  AdbConnection? _conn;
  String? _host;
  AdbStatus status = AdbStatus.disconnected;
  String? message;
  List<TvAppInfo> apps = [];
  bool loadingApps = false;

  double? installProgress;
  String? installStep;

  bool get connected => status == AdbStatus.connected && (_conn?.isOpen ?? false);

  Future<AdbKey> _key() async {
    final id = await AppState.instance.identity();
    final k = rsaPrivateFromPkcs8Pem(id.keyPem);
    return AdbKey(n: k.n, e: k.e, d: k.d);
  }

  Future<bool> connect() async {
    final tv = AppState.instance.active;
    if (tv == null) {
      status = AdbStatus.error;
      message = 'Choisis d\'abord une TV.';
      notifyListeners();
      return false;
    }
    if (connected && _host == tv.host) return true;
    _conn?.close();
    status = AdbStatus.connecting;
    message = null;
    notifyListeners();
    try {
      final key = await _key();
      final c = AdbConnection(tv.host, key);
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
      _host = tv.host;
      status = AdbStatus.connected;
      notifyListeners();
      unawaited(refreshApps());
      return true;
    } catch (e) {
      status = AdbStatus.error;
      message = '$e';
      notifyListeners();
      return false;
    }
  }

  Future<String> _shell(String cmd) async {
    if (!await connect()) throw AdbException(message ?? 'Non connecté');
    return _conn!.shell(cmd);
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
      const remote = '/data/local/tmp/fremote_install.apk';
      await _conn!.push(apk, remote, onProgress: (p) {
        installProgress = p;
        notifyListeners();
      });
      installProgress = null;
      installStep = 'Installation sur la TV…';
      notifyListeners();
      final out = await _conn!.shell('pm install -r $remote', timeout: const Duration(minutes: 5));
      await _conn!.shell('rm -f $remote');
      unawaited(refreshApps());
      return out.trim();
    } finally {
      installProgress = null;
      installStep = null;
      notifyListeners();
    }
  }

  static const transferFolder = '/sdcard/Download/FRemote';

  /// Transfert de fichiers vers la TV (dossier Téléchargements/FRemote).
  Future<void> sendFiles(List<({File file, String name})> files,
      {void Function(int index, double progress)? onProgress}) async {
    if (!await connect()) throw AdbException(message ?? 'Non connecté');
    await _conn!.shell('mkdir -p $transferFolder');
    for (var i = 0; i < files.length; i++) {
      final safe = files[i].name.replaceAll(RegExp(r'[^\w.\- ]'), '_');
      final dest = '$transferFolder/$safe';
      await _conn!.push(files[i].file, dest, onProgress: (p) => onProgress?.call(i, p));
      await _conn!.shell(
          'am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$dest"');
    }
  }

  void disconnect() {
    _conn?.close();
    _conn = null;
    status = AdbStatus.disconnected;
    notifyListeners();
  }
}
