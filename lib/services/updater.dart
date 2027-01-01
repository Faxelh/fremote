// Mises à jour intégrées, comme Music : chaque compilation GitHub publie
// l'APK (android-NUMÉRO) et l'IPA (ios-NUMÉRO) dans « Releases ».
// Fremote compare ce numéro au sien et propose la nouvelle version.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:pointycastle/export.dart' show SHA256Digest;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'reseau.dart';

class AvailableVersion {
  AvailableVersion({
    required this.number,
    required this.version,
    required this.url,
    required this.notes,
    this.taille = 0,
    this.date,
    this.empreinte = '',
  });
  final int number;
  final String version;
  final String url;
  final String notes;
  final int taille;
  final DateTime? date;

  /// SHA-256 publié par GitHub, vide s'il n'est pas donné.
  final String empreinte;

  Map<String, Object?> versJson() => {
        'number': number, 'version': version, 'url': url, 'notes': notes,
        'taille': taille, 'date': date?.toIso8601String(), 'empreinte': empreinte,
      };

  static AvailableVersion? deJson(String? texte) {
    if (texte == null) return null;
    try {
      final m = jsonDecode(texte) as Map;
      return AvailableVersion(
        number: m['number'] as int,
        version: m['version'] as String,
        url: m['url'] as String,
        notes: m['notes'] as String,
        taille: m['taille'] as int? ?? 0,
        date: DateTime.tryParse(m['date'] as String? ?? ''),
        empreinte: m['empreinte'] as String? ?? '',
      );
    } catch (_) {
      return null;
    }
  }
}

class Updater extends ChangeNotifier {
  Updater._();
  static final Updater instance = Updater._();

  static const repo = 'Faxelh/fremote';
  static const sideStoreSource =
      'https://github.com/$repo/releases/download/ios-source/source.json';
  static const _channel = MethodChannel('fremote/update');

  /// Numéro et version injectés par le workflow GitHub (--dart-define).
  static const currentBuild = int.fromEnvironment('APP_BUILD');
  static const currentVersion =
      String.fromEnvironment('APP_VERSION', defaultValue: '2.2.0');

  /// Auteur, affiché sous la version.
  static const auteur = 'dev Faxel Kwadio';

  AvailableVersion? available;
  bool checking = false;
  bool checked = false;
  String? error;
  double? downloadProgress;
  bool downloading = false;

  String get _prefix => Platform.isWindows ? 'windows-' : (Platform.isIOS ? 'ios-' : 'android-');
  String get _asset => Platform.isWindows ? '.exe' : (Platform.isIOS ? '.ipa' : '.apk');

  /// Interroge GitHub toutes les six heures au plus, sauf si [force] ; entre-temps, garde la dernière réponse.
  Future<AvailableVersion?> check({bool force = false}) => Reseau.parInternet(() => _check(force));

  Future<AvailableVersion?> _check(bool force) async {
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now().millisecondsSinceEpoch;
    final last = prefs.getInt('updates.last') ?? 0;
    if (!force && now - last < const Duration(hours: 6).inMilliseconds) {
      final gardee = available ?? AvailableVersion.deJson(prefs.getString('updates.version'));
      available = gardee != null && gardee.number > currentBuild ? gardee : null;
      notifyListeners();
      return available;
    }
    checking = true;
    error = null;
    notifyListeners();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client
          .getUrl(Uri.parse('https://api.github.com/repos/$repo/releases?per_page=20'));
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('User-Agent', 'Fremote');
      final res = await req.close();
      if (res.statusCode != 200) throw HttpException('GitHub : ${res.statusCode}');
      final list = jsonDecode(await res.transform(utf8.decoder).join()) as List;
      AvailableVersion? best;
      for (final r in list.whereType<Map>()) {
        final tag = r['tag_name'] as String? ?? '';
        if (!tag.startsWith(_prefix)) continue;
        final number = int.tryParse(tag.substring(_prefix.length));
        if (number == null) continue;
        final assets = (r['assets'] as List? ?? []).whereType<Map>();
        final file = assets
            .where((a) => (a['name'] as String? ?? '').endsWith(_asset))
            .firstOrNull;
        if (file == null) continue;
        if (best == null || number > best.number) {
          final name = (r['name'] as String? ?? '').trim();
          best = AvailableVersion(
            number: number,
            version: name.isEmpty ? '$number' : name.split(' ').last,
            url: file['browser_download_url'] as String,
            notes: (r['body'] as String? ?? '').trim(),
            taille: file['size'] as int? ?? 0,
            date: DateTime.tryParse(r['published_at'] as String? ?? ''),
            empreinte: (file['digest'] as String? ?? '').replaceFirst('sha256:', ''),
          );
        }
      }
      await prefs.setInt('updates.last', now);
      available = (best != null && best.number > currentBuild) ? best : null;
      final trouvee = available;
      if (trouvee == null) {
        await prefs.remove('updates.version');
      } else {
        await prefs.setString('updates.version', jsonEncode(trouvee.versJson()));
      }
      return available;
    } catch (e) {
      error = '$e';
      return null;
    } finally {
      client.close();
      checking = false;
      checked = true;
      notifyListeners();
    }
  }

  Future<bool> isIgnored(AvailableVersion v) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt('updates.ignored') == v.number;
  }

  Future<void> ignore(AvailableVersion v) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('updates.ignored', v.number);
  }

  /// « Plus tard » : une simple pastille au démarrage pendant un jour.
  Future<void> plusTard() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('updates.later',
        DateTime.now().add(const Duration(hours: 24)).millisecondsSinceEpoch);
  }

  Future<bool> enAttente() async {
    final prefs = await SharedPreferences.getInstance();
    return DateTime.now().millisecondsSinceEpoch < (prefs.getInt('updates.later') ?? 0);
  }

  /// Android et Windows : télécharge puis lance l'installateur.
  /// Renvoie false si l'autorisation « applis inconnues » doit d'abord être donnée.
  Future<bool> installer(AvailableVersion v) => Reseau.parInternet(() => _installer(v));

  Future<bool> _installer(AvailableVersion v) async {
    final can = Platform.isWindows || (await _channel.invokeMethod<bool>('canInstall') ?? true);
    if (!can) {
      await _channel.invokeMethod<void>('openInstallSettings');
      return false;
    }
    downloading = true;
    downloadProgress = 0;
    error = null;
    notifyListeners();
    final client = HttpClient();
    try {
      final cache = Platform.isWindows
          ? '${Directory.systemTemp.path}/fremote'
          : await _channel.invokeMethod<String>('cacheDir') ?? Directory.systemTemp.path;
      final dir = Directory('$cache/maj');
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      dir.createSync(recursive: true);
      final file = File('${dir.path}/Fremote-${v.number}$_asset');
      // Une coupure de réseau reprend là où elle s'est arrêtée.
      for (var essai = 1;; essai++) {
        try {
          await _recevoir(client, v, file);
          break;
        } on IOException {
          if (essai >= 4) rethrow;
          await Future<void>.delayed(Duration(milliseconds: 1500 * essai));
        }
      }
      downloadProgress = null;
      notifyListeners();
      if (Platform.isWindows) {
        // L'installateur remplace Fremote puis le relance.
        await Process.start(file.path.replaceAll('/', r'\'), ['/SILENT', '/NORESTART'],
            mode: ProcessStartMode.detached);
        exit(0);
      }
      await _channel.invokeMethod<bool>('installApk', {'path': file.path});
      return true;
    } finally {
      client.close();
      downloading = false;
      downloadProgress = null;
      notifyListeners();
    }
  }

  /// Ajoute à [file] ce qui lui manque, puis vérifie sa taille et son empreinte.
  Future<void> _recevoir(HttpClient client, AvailableVersion v, File file) async {
    var got = file.existsSync() ? file.lengthSync() : 0;
    if (v.taille > 0 && got > v.taille) {
      file.deleteSync();
      got = 0;
    }
    if (v.taille == 0 || got < v.taille) {
      final req = await client.getUrl(Uri.parse(v.url));
      req.followRedirects = true;
      req.maxRedirects = 8;
      req.headers.set('User-Agent', 'Fremote');
      if (got > 0) req.headers.set('Range', 'bytes=$got-');
      final res = await req.close();
      if (res.statusCode != 200 && res.statusCode != 206) {
        throw HttpException('Téléchargement : ${res.statusCode}');
      }
      if (res.statusCode == 200) got = 0;
      final total = v.taille > 0 ? v.taille : got + res.contentLength;
      final sortie = file.openSync(mode: got > 0 ? FileMode.append : FileMode.write);
      var montre = DateTime(0);
      try {
        await for (final chunk in res.timeout(const Duration(seconds: 30))) {
          sortie.writeFromSync(chunk);
          got += chunk.length;
          final maintenant = DateTime.now();
          if (total > 0 && maintenant.difference(montre).inMilliseconds > 100) {
            montre = maintenant;
            downloadProgress = (got / total).clamp(0.0, 1.0).toDouble();
            notifyListeners();
          }
        }
      } on TimeoutException {
        throw const HttpException('Téléchargement interrompu');
      } finally {
        sortie.closeSync();
      }
      if (total > 0 && got != total) throw const HttpException('Téléchargement incomplet');
    }
    if (v.empreinte.isEmpty) return;
    if (await compute(empreinteDe, file.path) != v.empreinte.toLowerCase()) {
      file.deleteSync(); // abîmé en route : on repart de zéro
      throw const HttpException('Fichier abîmé');
    }
  }

  /// SHA-256 d'un fichier, hors du fil de l'interface.
  static String empreinteDe(String chemin) {
    final lecture = File(chemin).openSync();
    try {
      final sha = SHA256Digest();
      while (true) {
        final bloc = lecture.readSync(1 << 20);
        if (bloc.isEmpty) break;
        sha.update(bloc, 0, bloc.length);
      }
      final sortie = Uint8List(32);
      sha.doFinal(sortie, 0);
      return sortie.map((o) => o.toRadixString(16).padLeft(2, '0')).join();
    } finally {
      lecture.closeSync();
    }
  }

  /// iPhone : SideStore (ou AltStore) télécharge et installe cette version tout de suite.
  Future<bool> installerIphone(AvailableVersion v) async {
    final lien = Uri.encodeComponent(v.url);
    for (final scheme in ['sidestore', 'altstore']) {
      try {
        if (await launchUrl(Uri.parse('$scheme://install?url=$lien'),
            mode: LaunchMode.externalApplication)) {
          return true;
        }
      } catch (_) {}
    }
    return false;
  }

  /// iPhone : ouvre SideStore / AltStore sur la source Fremote
  /// (les mises à jour s'y font ensuite toutes seules).
  Future<bool> openInSideStore() async {
    final encoded = Uri.encodeComponent(sideStoreSource);
    for (final scheme in ['sidestore', 'altstore']) {
      try {
        if (await launchUrl(Uri.parse('$scheme://source?url=$encoded'),
            mode: LaunchMode.externalApplication)) {
          return true;
        }
      } catch (_) {}
    }
    return false;
  }

  /// Ouvre le lien de téléchargement direct (IPA pour Sideloadly, ou APK).
  Future<void> openDownload(AvailableVersion v) =>
      launchUrl(Uri.parse(v.url), mode: LaunchMode.externalApplication);

  Future<void> openReleases() => launchUrl(
      Uri.parse('https://github.com/$repo/releases'),
      mode: LaunchMode.externalApplication);
}
