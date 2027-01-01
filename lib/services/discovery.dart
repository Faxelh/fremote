// Recherche des TV sur le Wi‑Fi : trois méthodes en parallèle.
//  1. mDNS « _androidtvremote2._tcp » (la télécommande officielle)
//  2. mDNS « _googlecast._tcp » (le Chromecast intégré, souvent plus fiable)
//  3. balayage du Wi‑Fi sur les portes de chaque marque, aussi quand le mDNS est bloqué
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/foundation.dart';

import '../protocol/autres_systemes.dart';
import '../protocol/autres_tv.dart';
import '../protocol/whale_tv.dart';
import 'reseau.dart';

class DiscoveredTv {
  DiscoveredTv({
    required this.name,
    required this.host,
    this.port = 6466,
    this.how = '',
    this.marque = MarqueTv.google,
  });
  final String name;
  final String host;
  final int port;
  final MarqueTv marque;

  /// Comment la TV a été trouvée (affiché sous son nom).
  final String how;
}

class TvDiscovery {
  static const remoteService = '_androidtvremote2._tcp';
  /// Les box plus anciennes s'annoncent sous ce nom.
  static const ancienService = '_androidtvremote._tcp';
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

  void _add(String name, String host, String how, {MarqueTv marque = MarqueTv.google, int port = 6466}) {
    if (host.isEmpty) return;
    final list = [...found.value];
    final i = list.indexWhere((t) => t.host == host);
    // « TV connectée » ne sert que faute de mieux.
    if (i >= 0 && marque == MarqueTv.universelle && list[i].marque != marque) return;
    if (i >= 0 && list[i].marque != marque && (marque == MarqueTv.whale || list[i].marque == MarqueTv.universelle)) {
      // La fiche de la TV est plus sûre qu'une porte ouverte.
      list[i] = DiscoveredTv(name: name, host: host, how: how, marque: marque, port: port);
    } else if (i >= 0) {
      // La télécommande annonce sa vraie porte ; le Chromecast, non.
      if (port != 6466 && marque == MarqueTv.google && list[i].marque == marque && list[i].port != port) {
        list[i] = DiscoveredTv(name: list[i].name, host: host, how: list[i].how, marque: marque, port: port);
        found.value = list;
        return;
      }
      // On garde le nom le plus parlant.
      if (list[i].name.startsWith('Google TV (') && !name.startsWith('Google TV (')) {
        list[i] = DiscoveredTv(name: name, host: host, how: list[i].how, marque: list[i].marque, port: list[i].port);
      } else {
        return;
      }
    } else {
      list.add(DiscoveredTv(name: name, host: host, how: how, marque: marque, port: port));
    }
    found.value = list;
  }

  void _remove(String name) {
    found.value = [...found.value]..removeWhere((t) => t.name == name);
  }

  static int _porte(String type, BonsoirService s) => type != castService && s.port > 1023 && s.port < 65535 ? s.port : 6466;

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
            if (host != null) _add(service.name, host, how, port: _porte(type, service));
          case BonsoirDiscoveryServiceUpdatedEvent(:final service):
            final host = _pickHost(service);
            if (host != null) _add(service.name, host, how, port: _porte(type, service));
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
    await Reseau.versTv();
    unawaited(_listen(remoteService, 'télécommande'));
    // L'iPhone n'écoute que les noms déclarés dans l'app.
    if (!Platform.isIOS) unawaited(_listen(ancienService, 'télécommande'));
    unawaited(_listen(castService, 'Chromecast'));
    unawaited(scanSubnet());
  }

  /// Balayage du Wi‑Fi : essaie les portes de chaque marque sur toutes les adresses
  /// du réseau (16 à la fois : l'iPhone limite le nombre de connexions ouvertes).
  Future<void> scanSubnet() async {
    _stopScan = false;
    progress.value = 0;
    try {
      final prefixes = await localPrefixes();
      if (prefixes.isEmpty) {
        error.value = 'Téléphone hors Wi‑Fi : connecte-le au même réseau que la TV.';
        return;
      }
      unawaited(_whale(prefixes));
      var done = 0;
      final total = prefixes.length * 254;
      for (final prefix in prefixes) {
        final hosts = [for (var n = 1; n < 255; n++) '$prefix$n'];
        for (var i = 0; i < hosts.length && !_stopScan; i += 16) {
          final batch = hosts.sublist(i, (i + 16).clamp(0, hosts.length).toInt());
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

  Future<void> _whale(List<String> prefixes) async {
    try {
      await for (final f in WhaleTv.chercher([for (final p in prefixes) for (var n = 1; n < 255; n++) '$p$n'], toutes: true)) {
        if (_stopScan) return;
        final m = f.sure ? MarqueTv.whale : MarqueTv.universelle;
        _add(f.nom, f.lieu.host, m.nom, marque: m, port: m.port);
      }
    } catch (_) {}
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
    if (found.value.any((t) => t.host == ip && t.marque != MarqueTv.universelle)) return;
    _running++;
    try {
      final tv = await _reconnaitre(ip, 650);
      if (tv != null) _add(tv.name, ip, tv.how, marque: tv.marque, port: tv.port);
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

  /// Quelle TV répond à cette adresse ? Chaque marque ouvre ses propres portes.
  static Future<DiscoveredTv?> _reconnaitre(String ip, int ms) async {
    const portes = [6466, 8002, 8001, 3001, 3000, 8060, 7345, 5555, 8009, 1925, 55000, 56789, 8080];
    final reponses = await Future.wait(portes.map((p) => _open(ip, p, ms)));
    final ouvertes = {for (var i = 0; i < portes.length; i++) if (reponses[i]) portes[i]};
    if (ouvertes.isEmpty) return null;
    DiscoveredTv tv(MarqueTv m, int port, String? nom) =>
        DiscoveredTv(name: nom ?? '${m.nom} ($ip)', host: ip, port: port, how: m.nom, marque: m);
    if (ouvertes.contains(6466)) {
      return DiscoveredTv(name: await _friendlyName(ip) ?? 'Google TV ($ip)', host: ip, how: 'trouvée sur le Wi‑Fi');
    }
    if (ouvertes.contains(8001) || ouvertes.contains(8002)) {
      final corps = await _page('http://$ip:8001/api/v2/');
      if (corps != null && corps.contains('Samsung')) {
        String? nom;
        try {
          nom = (jsonDecode(corps) as Map)['name'] as String?;
        } catch (_) {}
        return tv(MarqueTv.samsung, ouvertes.contains(8002) ? 8002 : 8001, nom?.replaceFirst('[TV] ', ''));
      }
    }
    if (ouvertes.contains(8060)) {
      final corps = await _page('http://$ip:8060/query/device-info');
      if (corps != null && corps.contains('device-info')) {
        return tv(MarqueTv.roku, 8060, RokuTv.balise(corps, 'user-device-name') ?? RokuTv.balise(corps, 'friendly-device-name'));
      }
    }
    if (ouvertes.contains(3001)) return tv(MarqueTv.lg, 3001, null);
    if (ouvertes.contains(3000) && (await _page('http://$ip:3000/'))?.trim() == 'Hello world') return tv(MarqueTv.lg, 3000, null);
    if (ouvertes.contains(7345)) return tv(MarqueTv.vizio, 7345, null);
    if (ouvertes.contains(1925)) {
      final p = await PhilipsTv.reconnaitre(ip);
      if (p != null) return tv(MarqueTv.philips, 1925, p.nom);
    }
    if (ouvertes.contains(55000)) {
      final nom = await PanasonicTv.reconnaitre(ip);
      if (nom != null) return tv(MarqueTv.panasonic, 55000, nom);
    }
    if (ouvertes.contains(56789)) return tv(MarqueTv.vestel, 56789, null);
    if (ouvertes.contains(8080) && await KodiTv.reconnaitre(ip) != null) return tv(MarqueTv.kodi, 8080, null);
    if (ouvertes.contains(5555)) return tv(MarqueTv.fire, 5555, null);
    if (ouvertes.contains(8009)) {
      return DiscoveredTv(name: await _friendlyName(ip) ?? 'Google TV ($ip)', host: ip, how: 'Chromecast');
    }
    return null;
  }

  static Future<String?> _page(String adresse) async {
    final client = HttpClient()..connectionTimeout = const Duration(milliseconds: 1500);
    try {
      final r = await (await client.getUrl(Uri.parse(adresse))).close().timeout(const Duration(seconds: 2));
      return await r.transform(utf8.decoder).join().timeout(const Duration(seconds: 2));
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Vérifie une adresse saisie à la main et renvoie la TV si elle répond.
  static Future<DiscoveredTv?> check(String ip) async {
    await Reseau.versTv();
    final whale = WhaleTv.trouver(ip);
    final tv = await _reconnaitre(ip, 2500);
    if (tv != null && tv.marque != MarqueTv.fire && tv.how != 'Chromecast') return tv;
    final f = await whale;
    if (f == null && tv == null) {
      // Aucun système connu : reste ce que toutes les TV connectées partagent.
      final essai = TvUniverselle(host: ip, port: MarqueTv.universelle.port);
      await Future.wait([essai.trouverLecteur(), essai.chercherApps()]);
      await essai.close();
      if (essai.fiche == null && essai.apps == null) return null;
      return DiscoveredTv(name: essai.fiche?.nom ?? 'TV ($ip)', host: ip, port: MarqueTv.universelle.port,
          how: MarqueTv.universelle.nom, marque: MarqueTv.universelle);
    }
    return f == null ? tv : DiscoveredTv(name: f.nom, host: ip, port: MarqueTv.whale.port, how: MarqueTv.whale.nom, marque: MarqueTv.whale);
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
