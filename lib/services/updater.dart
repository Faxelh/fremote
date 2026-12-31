// Mises à jour intégrées, comme Music : chaque compilation GitHub publie
// l'APK (android-NUMÉRO) et l'IPA (ios-NUMÉRO) dans « Releases ».
// Fremote compare ce numéro au sien et propose la nouvelle version.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'reseau.dart';

class AvailableVersion {
  AvailableVersion({
    required this.number,
    required this.version,
    required this.url,
    required this.notes,
  });
  final int number;
  final String version;
  final String url;
  final String notes;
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

  /// Vérifie au plus une fois par jour, sauf si [force].
  Future<AvailableVersion?> check({bool force = false}) => Reseau.parInternet(() => _check(force));

  Future<AvailableVersion?> _check(bool force) async {
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now().millisecondsSinceEpoch;
    final last = prefs.getInt('updates.last') ?? 0;
    if (!force && now - last < const Duration(hours: 24).inMilliseconds) return available;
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
          );
        }
      }
      await prefs.setInt('updates.last', now);
      available = (best != null && best.number > currentBuild) ? best : null;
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
      final req = await client.getUrl(Uri.parse(v.url));
      req.followRedirects = true;
      req.maxRedirects = 8;
      req.headers.set('User-Agent', 'Fremote');
      final res = await req.close();
      if (res.statusCode != 200) throw HttpException('Téléchargement : ${res.statusCode}');
      final total = res.contentLength;
      var got = 0;
      final sink = file.openWrite();
      await for (final chunk in res) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0) {
          downloadProgress = got / total;
          notifyListeners();
        }
      }
      await sink.close();
      if (total > 0 && got != total) throw const HttpException('Téléchargement incomplet');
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
    } catch (e) {
      error = '$e';
      rethrow;
    } finally {
      client.close();
      downloading = false;
      downloadProgress = null;
      notifyListeners();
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
