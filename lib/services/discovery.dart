// Recherche des Google TV sur le Wi‑Fi (mDNS / Bonjour), via bonsoir 7.
import 'dart:async';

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
      ..removeWhere((t) => t.name == s.name)
      ..add(DiscoveredTv(name: s.name, host: host, port: s.port));
  }

  Future<void> start() async {
    await stop();
    found.value = [];
    error.value = null;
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

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    try {
      await _discovery?.stop();
    } catch (_) {}
    _discovery = null;
  }
}
