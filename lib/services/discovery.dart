// Recherche des Google TV sur le Wi‑Fi (mDNS / Bonjour), via bonsoir 7.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/foundation.dart';

class DiscoveredTv {
  DiscoveredTv({required this.name, required this.host, required this.port});
  final String name;
  final String host;
  final int port;
}

class TvDiscovery {
  static const serviceType = '_androidtvremote2._tcp';

  final ValueNotifier<List<DiscoveredTv>> found = ValueNotifier([]);
  final ValueNotifier<String?> error = ValueNotifier(null);
  final ValueNotifier<bool> scanning = ValueNotifier(false);
  bool _stopScan = false;

  BonsoirDiscovery? _discovery;
  StreamSubscription<BonsoirDiscoveryEvent>? _sub;

  static String? _pickHost(BonsoirService s) {
    final ipv4 = s.hostAddresses.where((a) => a.contains('.') && !a.contains(':'));
    if (ipv4.isNotEmpty) return ipv4.first;
    if (s.hostAddresses.isNotEmpty) return s.hostAddresses.first;
    final h = s.hostname;
    if (h == null || h.isEmpty) return null;
    return h.endsWith('.') ? h.substring(0, h.length - 1) : h;
  }

  void _put(BonsoirService s) {
    final host = _pickHost(s);
    if (host == null) return;
    found.value = [...found.value]
      ..removeWhere((t) => t.name == s.name || t.host == host)
      ..add(DiscoveredTv(name: s.name, host: host, port: s.port));
  }

  Future<void> start() async {
    await stop();
    found.value = [];
    error.value = null;
    unawaited(scanSubnet());
    try {
      final d = BonsoirDiscovery(type: serviceType, printLogs: false);
      _discovery = d;
      await d.initialize();
      _sub = d.eventStream?.listen((event) {
        switch (event) {
          case BonsoirDiscoveryServiceFoundEvent(:final service):
            service.resolve(d.serviceResolver);
          case BonsoirDiscoveryServiceResolvedEvent(:final service):
            _put(service);
          case BonsoirDiscoveryServiceUpdatedEvent(:final service):
            _put(service);
          case BonsoirDiscoveryServiceLostEvent(:final service):
            found.value = [...found.value]
              ..removeWhere((t) => t.name == service.name);
          default:
            break;
        }
      });
      await d.start();
    } catch (e) {
      error.value =
          'Recherche automatique indisponible : ajoute la TV avec son adresse IP.';
    }
  }

  /// Recherche de secours : essaie le port 6466 sur toutes les adresses du Wi‑Fi.
  Future<void> scanSubnet() async {
    _stopScan = false;
    scanning.value = true;
    try {
      final ifaces = await NetworkInterface.list(
          type: InternetAddressType.IPv4, includeLoopback: false);
      final prefixes = <String>{};
      for (final i in ifaces) {
        for (final a in i.addresses) {
          final p = a.address.split('.');
          if (p.length == 4 &&
              (a.address.startsWith('192.168.') ||
                  a.address.startsWith('10.') ||
                  a.address.startsWith('172.'))) {
            prefixes.add('${p[0]}.${p[1]}.${p[2]}.');
          }
        }
      }
      for (final prefix in prefixes) {
        final hosts = [for (var n = 1; n < 255; n++) '$prefix$n'];
        for (var i = 0; i < hosts.length && !_stopScan; i += 48) {
          final batch = hosts.sublist(i, (i + 48).clamp(0, hosts.length).toInt());
          await Future.wait(batch.map(_probe));
        }
      }
    } catch (_) {
    } finally {
      scanning.value = false;
    }
  }

  Future<void> _probe(String ip) async {
    try {
      final s = await Socket.connect(ip, 6466, timeout: const Duration(milliseconds: 700));
      s.destroy();
    } catch (_) {
      return;
    }
    if (found.value.any((t) => t.host == ip)) return;
    final name = await _friendlyName(ip) ?? 'Google TV ($ip)';
    if (found.value.any((t) => t.host == ip)) return;
    found.value = [...found.value, DiscoveredTv(name: name, host: ip, port: 6466)];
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
      final n = j is Map ? j['name'] : null;
      return n is String && n.isNotEmpty ? n : null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> stop() async {
    _stopScan = true;
    await _sub?.cancel();
    _sub = null;
    try {
      await _discovery?.stop();
    } catch (_) {}
    _discovery = null;
  }
}
