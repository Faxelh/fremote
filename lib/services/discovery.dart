// Recherche des Google TV sur le Wi‑Fi : trois méthodes en parallèle.
//  1. mDNS « _androidtvremote2._tcp » (la télécommande officielle)
//  2. mDNS « _googlecast._tcp » (le Chromecast intégré, souvent plus fiable)
//  3. balayage du Wi‑Fi (ports 6466 et 8009) quand le mDNS est bloqué
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/foundation.dart';

class DiscoveredTv {
  DiscoveredTv({
    required this.name,
    required this.host,
    this.port = 6466,
    this.how = '',
  });
  final String name;
  final String host;
  final int port;

  /// Comment la TV a été trouvée (affiché sous son nom).
  final String how;
}

class TvDiscovery {
  static const remoteService = '_androidtvremote2._tcp';
  static const castService = '_googlecast._tcp';

  final ValueNotifier<List<DiscoveredTv>> found = ValueNotifier([]);
  final ValueNotifier<String?> error = ValueNotifier(null);

  /// Avancement du balayage : 0 → 1, puis null quand c'est fini.
  final ValueNotifier<double?> progress = ValueNotifier(null);

  final List<BonsoirDiscovery> _discoveries = [];
  final List<StreamSubscription<BonsoirDiscoveryEvent>> _subs = [];
  bool _stopScan = false;
  int _running = 0;

  static String? _pickHost(BonsoirService s) {
    final ipv4 = s.hostAddresses.where((a) => a.contains('.') && !a.contains(':'));
    if (ipv4.isNotEmpty) return ipv4.first;
    if (s.hostAddresses.isNotEmpty) return s.hostAddresses.first;
    final h = s.hostname;
    if (h == null || h.isEmpty) return null;
    return h.endsWith('.') ? h.substring(0, h.length - 1) : h;
  }

  void _add(String name, String host, String how) {
    if (host.isEmpty) return;
    final list = [...found.value];
    final i = list.indexWhere((t) => t.host == host);
    if (i >= 0) {
      // On garde le nom le plus parlant.
      if (list[i].name.startsWith('Google TV (') && !name.startsWith('Google TV (')) {
        list[i] = DiscoveredTv(name: name, host: host, how: list[i].how);
      } else {
        return;
      }
    } else {
      list.add(DiscoveredTv(name: name, host: host, how: how));
    }
    found.value = list;
  }

  void _remove(String name) {
    found.value = [...found.value]..removeWhere((t) => t.name == name);
  }

  Future<void> _listen(String type, String how) async {
    try {
      final d = BonsoirDiscovery(type: type, printLogs: false);
      _discoveries.add(d);
      await d.initialize();
      final sub = d.eventStream?.listen((event) {
        switch (event) {
          case BonsoirDiscoveryServiceFoundEvent(:final service):
            service.resolve(d.serviceResolver);
          case BonsoirDiscoveryServiceResolvedEvent(:final service):
            final host = _pickHost(service);
            if (host != null) _add(service.name, host, how);
          case BonsoirDiscoveryServiceUpdatedEvent(:final service):
            final host = _pickHost(service);
            if (host != null) _add(service.name, host, how);
          case BonsoirDiscoveryServiceLostEvent(:final service):
            _remove(service.name);
          default:
            break;
        }
      });
      if (sub != null) _subs.add(sub);
      await d.start();
    } catch (_) {
      if (found.value.isEmpty) {
        error.value = 'Recherche automatique limitée : le balayage du Wi‑Fi prend le relais.';
      }
    }
  }

  Future<void> start() async {
    await stop();
    found.value = [];
    error.value = null;
    unawaited(_listen(remoteService, 'télécommande'));
    unawaited(_listen(castService, 'Chromecast'));
    unawaited(scanSubnet());
  }

  /// Balayage du Wi‑Fi : essaie les ports 6466 (télécommande) et 8009 (Cast)
  /// sur toutes les adresses du réseau.
  Future<void> scanSubnet() async {
    _stopScan = false;
    progress.value = 0;
    try {
      final prefixes = await localPrefixes();
      if (prefixes.isEmpty) {
        error.value = 'Téléphone hors Wi‑Fi : connecte-le au même réseau que la TV.';
        return;
      }
      var done = 0;
      final total = prefixes.length * 254;
      for (final prefix in prefixes) {
        final hosts = [for (var n = 1; n < 255; n++) '$prefix$n'];
        for (var i = 0; i < hosts.length && !_stopScan; i += 64) {
          final batch = hosts.sublist(i, (i + 64).clamp(0, hosts.length).toInt());
          await Future.wait(batch.map(_probe));
          done += batch.length;
          progress.value = done / total;
        }
      }
    } catch (_) {
    } finally {
      progress.value = null;
    }
  }

  /// Préfixes IPv4 du téléphone, par exemple « 192.168.1. ».
  static Future<List<String>> localPrefixes() async {
    final out = <String>{};
    try {
      final ifaces = await NetworkInterface.list(
          type: InternetAddressType.IPv4, includeLoopback: false);
      for (final i in ifaces) {
        for (final a in i.addresses) {
          final p = a.address.split('.');
          if (p.length == 4 &&
              (a.address.startsWith('192.168.') ||
                  a.address.startsWith('10.') ||
                  a.address.startsWith('172.'))) {
            out.add('${p[0]}.${p[1]}.${p[2]}.');
          }
        }
      }
    } catch (_) {}
    return out.toList();
  }

  static Future<bool> _open(String ip, int port, int ms) async {
    try {
      final s = await Socket.connect(ip, port, timeout: Duration(milliseconds: ms));
      s.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _probe(String ip) async {
    if (found.value.any((t) => t.host == ip)) return;
    _running++;
    try {
      final remote = await _open(ip, 6466, 650);
      final cast = remote ? true : await _open(ip, 8009, 500);
      if (!remote && !cast) return;
      final name = await _friendlyName(ip) ?? 'Google TV ($ip)';
      _add(name, ip, remote ? 'trouvée sur le Wi‑Fi' : 'Chromecast');
    } finally {
      _running--;
    }
  }

  /// Nom de la TV via le Chromecast intégré (si disponible).
  static Future<String?> _friendlyName(String ip) async {
    final client = HttpClient()..connectionTimeout = const Duration(milliseconds: 1500);
    try {
      final req = await client
          .getUrl(Uri.parse('http://$ip:8008/setup/eureka_info?params=name'))
          .timeout(const Duration(seconds: 2));
      final res = await req.close().timeout(const Duration(seconds: 2));
      final body = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 2));
      final j = jsonDecode(body);
      final n = j is Map ? (j['name'] ?? j['ssdp_udn']) : null;
      return n is String && n.isNotEmpty ? n : null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Vérifie une adresse saisie à la main et renvoie son nom si elle répond.
  static Future<String?> check(String ip) async {
    if (!await _open(ip, 6466, 2500)) return null;
    return await _friendlyName(ip) ?? 'Google TV ($ip)';
  }

  Future<void> stop() async {
    _stopScan = true;
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    for (final d in _discoveries) {
      try {
        await d.stop();
      } catch (_) {}
    }
    _discoveries.clear();
  }
}
