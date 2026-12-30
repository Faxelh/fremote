// Petit serveur HTTP sur le téléphone : la TV vient y lire les vidéos,
// musiques et photos choisies (avec prise en charge des « Range » pour
// pouvoir avancer / reculer dans une vidéo).
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';

String mimeFor(String name) {
  final ext = name.split('.').last.toLowerCase();
  const map = {
    'mp4': 'video/mp4',
    'm4v': 'video/mp4',
    'mov': 'video/mp4',
    'mkv': 'video/x-matroska',
    'webm': 'video/webm',
    'avi': 'video/x-msvideo',
    'ts': 'video/mp2t',
    'm3u8': 'application/x-mpegURL',
    'mp3': 'audio/mpeg',
    'm4a': 'audio/mp4',
    'aac': 'audio/aac',
    'wav': 'audio/wav',
    'flac': 'audio/flac',
    'ogg': 'audio/ogg',
    'opus': 'audio/ogg',
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'gif': 'image/gif',
    'webp': 'image/webp',
    'bmp': 'image/bmp',
    'heic': 'image/heic',
    'apk': 'application/vnd.android.package-archive',
  };
  return map[ext] ?? 'application/octet-stream';
}

/// Renvoie un vrai fichier local pour un fichier choisi (copie si besoin,
/// par exemple pour les « content:// » d'Android).
Future<File> localCopy(PlatformFile f) async {
  final path = f.path;
  if (path != null && File(path).existsSync()) return File(path);
  final dir = Directory('${Directory.systemTemp.path}/fremote_media');
  await dir.create(recursive: true);
  final safe = f.name.replaceAll(RegExp(r'[^\w.\-]'), '_');
  final out = File('${dir.path}/${DateTime.now().millisecondsSinceEpoch}_$safe');
  final sink = out.openWrite();
  await sink.addStream(f.readAsByteStream());
  await sink.close();
  return out;
}

class MediaServer {
  MediaServer._();
  static final MediaServer instance = MediaServer._();

  HttpServer? _server;
  final Map<String, File> _files = {};
  final _rnd = Random.secure();

  Future<void> _ensure() async {
    if (_server != null) return;
    final s = await HttpServer.bind(InternetAddress.anyIPv4, 0, shared: true);
    s.listen(_handle, onError: (Object _) {});
    _server = s;
  }

  /// Adresse IP du téléphone sur le même réseau que la TV.
  static Future<String> localIpFor(String tvHost) async {
    final ifaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4, includeLoopback: false);
    final addrs = [for (final i in ifaces) ...i.addresses.map((a) => a.address)];
    final parts = tvHost.split('.');
    if (parts.length == 4) {
      final prefix = '${parts[0]}.${parts[1]}.${parts[2]}.';
      final same = addrs.where((a) => a.startsWith(prefix));
      if (same.isNotEmpty) return same.first;
    }
    final private = addrs.where((a) =>
        a.startsWith('192.168.') || a.startsWith('10.') || a.startsWith('172.'));
    if (private.isNotEmpty) return private.first;
    if (addrs.isNotEmpty) return addrs.first;
    throw const SocketException('Aucune adresse Wi‑Fi trouvée sur le téléphone');
  }

  /// Publie un fichier et renvoie l'URL que la TV pourra lire.
  Future<String> publish(File file, {required String tvHost}) async {
    await _ensure();
    final token = List.generate(12, (_) => _rnd.nextInt(36).toRadixString(36)).join();
    _files[token] = file;
    final ip = await localIpFor(tvHost);
    final name = Uri.encodeComponent(file.uri.pathSegments.last);
    return 'http://$ip:${_server!.port}/m/$token/$name';
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      final seg = req.uri.pathSegments;
      final file = seg.length >= 2 && seg[0] == 'm' ? _files[seg[1]] : null;
      res.headers.set('Access-Control-Allow-Origin', '*');
      if (file == null || !file.existsSync()) {
        res.statusCode = HttpStatus.notFound;
        await res.close();
        return;
      }
      final length = await file.length();
      res.headers.set(HttpHeaders.contentTypeHeader, mimeFor(file.path));
      res.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      // Attendu par les lecteurs DLNA (Samsung).
      res.headers.set('transferMode.dlna.org', mimeFor(file.path).startsWith('image') ? 'Interactive' : 'Streaming');
      var start = 0;
      var end = length - 1;
      final range = req.headers.value(HttpHeaders.rangeHeader);
      final m = range == null ? null : RegExp(r'bytes=(\d*)-(\d*)').firstMatch(range);
      if (m != null) {
        final a = m.group(1) ?? '';
        final b = m.group(2) ?? '';
        if (a.isEmpty && b.isNotEmpty) {
          start = max(0, length - int.parse(b));
        } else {
          start = int.tryParse(a) ?? 0;
          if (b.isNotEmpty) end = min(int.parse(b), length - 1);
        }
        if (start > end || start >= length) {
          res.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          res.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$length');
          await res.close();
          return;
        }
        res.statusCode = HttpStatus.partialContent;
        res.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$length');
      }
      res.contentLength = end - start + 1;
      if (req.method == 'HEAD') {
        await res.close();
        return;
      }
      await res.addStream(file.openRead(start, end + 1));
      await res.close();
    } catch (_) {
      try {
        await res.close();
      } catch (_) {}
    }
  }
}
