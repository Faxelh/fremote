// Tests du protocole (lancés par GitHub Actions).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fremote/protocol/adb.dart';
import 'package:fremote/protocol/autres_systemes.dart';
import 'package:fremote/protocol/autres_tv.dart';
import 'package:fremote/services/confort.dart';
import 'package:fremote/services/invite.dart';
import 'package:fremote/services/qr.dart';
import 'package:fremote/services/rappels.dart';
import 'package:fremote/protocol/der.dart';
import 'package:fremote/protocol/identity.dart';
import 'package:fremote/protocol/pairing.dart';
import 'package:fremote/protocol/proto.dart';
import 'package:fremote/protocol/remote.dart';
import 'package:fremote/protocol/whale_tv.dart';
import 'package:fremote/protocol/keycodes.dart';
import 'package:fremote/services/hors_wifi.dart';
import 'package:fremote/services/nos_applis.dart';
import 'package:fremote/services/nouveautes.dart';
import 'package:fremote/services/recherche_ir.dart';
import 'package:fremote/services/reseau.dart';
import 'package:fremote/services/saisie_mac.dart';
import 'package:fremote/ui/apps_tab.dart';
import 'package:fremote/ui/fiche_tv_screen.dart';
import 'package:fremote/ui/i18n_text.dart';
import 'package:fremote/ui/keyboard_sheet.dart';
import 'package:fremote/ui/marques_screen.dart';
import 'package:fremote/ui/remote_tab.dart';
import 'package:fremote/ui/send_link_screen.dart';
import 'package:fremote/ui/update_ui.dart';
import 'package:fremote/services/updater.dart';
import 'package:pointycastle/export.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Une TV d'essai qui ne réagit qu'à ses propres codes, avec un peu de retard.
class _FausseTv implements EcouteTv {
  _FausseTv({this.plus, this.marche, this.muette = false, this.volume = 20});
  final String? plus;
  final String? marche;
  final bool muette;
  final _retards = <(int, int)>[];
  int _temps = 0;

  @override
  bool connectee = true;
  @override
  bool allumee = true;
  @override
  int volume;
  @override
  int volumeMax = 100;

  void _dans(int ms, int pas) => _retards.add((_temps + ms, pas));

  @override
  Future<bool> infrarouge(String code) async {
    if (code == plus) _dans(250, 1);
    if (code == marche) allumee = false;
    return true;
  }

  @override
  Future<void> touche(int code) async {
    if (!muette) _dans(100, code == TvKey.volumeUp ? 1 : -1);
  }

  @override
  Future<void> attendre(int ms) async {
    _temps += ms;
    for (final r in _retards.where((r) => r.$1 <= _temps).toList()) {
      volume = (volume + r.$2).clamp(0, volumeMax);
      _retards.remove(r);
    }
  }
}

void main() {
  group('recherche du code infrarouge', () {
    final teles = <Telecommande>[
      for (var i = 0; i < 60; i++) {TvKey.power: 'NEC:$i:1', TvKey.volumeUp: 'NEC:$i:2'},
    ];
    Future<(FinRecherche, List<Telecommande>)> essai(_FausseTv tv) =>
        RechercheIr(tv, teles).lancer((_, __) {});

    test('trouve la bonne télécommande, même volume au maximum', () async {
      for (final depart in [0, 20, 100]) {
        final (fin, l) = await essai(_FausseTv(plus: 'NEC:41:2', volume: depart));
        expect(fin, FinRecherche.trouve);
        expect(l.single[TvKey.power], 'NEC:41:1');
      }
    });
    test('un code qui éteint la TV devient le code d\'allumage', () async {
      final (fin, l) = await essai(_FausseTv(marche: 'NEC:7:2'));
      expect(fin, FinRecherche.eteinte);
      expect(l.first[TvKey.power], 'NEC:7:2');
    });
    test('dit quand rien ne marche ou quand le volume est caché', () async {
      expect((await essai(_FausseTv())).$1, FinRecherche.rien);
      expect((await essai(_FausseTv(muette: true, plus: 'NEC:3:2'))).$1, FinRecherche.sansVolume);
    });
  });

  test('base infrarouge : chaque télécommande sait allumer la TV', () {
    final base = jsonDecode(File('assets/ir/tv.json').readAsStringSync()) as Map;
    final (marques, toutes) = HorsWifi.analyser(base);
    expect(marques.length, greaterThan(100));
    for (final t in [...marques.values.expand((l) => l), ...toutes]) {
      expect(t[TvKey.power], isNotNull);
    }
  });

  test('nos applications : dernier fichier pour cet appareil', () {
    final v = [
      {'name': 'Cinevo iPhone 3', 'assets': [{'name': 'Cinevo.ipa', 'browser_download_url': 'i'}]},
      {'name': 'Cinevo Windows 2', 'assets': [{'name': 'Cinevo-Setup.exe', 'browser_download_url': 'w'}]},
    ];
    expect(NosApplis.derniere(v, '.exe'), ('2', 'w'));
    expect(NosApplis.derniere(v, '.apk'), isNull);
  });

  test('nouveautés : seulement les versions manquantes, bien rangées', () {
    final toutes = Nouveautes.lire(File('NOUVEAUTES.md').readAsStringSync());
    expect(toutes.length, greaterThan(10));
    expect(toutes.every((v) => v.lignes.isNotEmpty), isTrue);
    expect(Nouveautes.depuis(toutes, '2.14.120').last.version, '2.15.0');
    expect(Nouveautes.depuis(toutes, toutes.first.version), isEmpty);
    expect(Nouveautes.genre('Correction : une mise à jour coupée reprend'), Genre.correctif);
    expect(Nouveautes.genre('La croix est plus fluide'), Genre.rapidite);
    expect(Nouveautes.genre('Vote en famille'), Genre.nouveaute);
  });

  test('mise à jour : version gardée entre deux démarrages, empreinte du fichier', () {
    final v = AvailableVersion(
        number: 9, version: '2.16.3', url: 'u', notes: 'n', taille: 5, date: DateTime.utc(2027), empreinte: 'ab');
    final relue = AvailableVersion.deJson(jsonEncode(v.versJson()))!;
    expect((relue.number, relue.version, relue.taille, relue.date, relue.empreinte),
        (9, '2.16.3', 5, DateTime.utc(2027), 'ab'));
    expect(AvailableVersion.deJson('abîmé'), isNull);
    final f = File('${Directory.systemTemp.createTempSync().path}/a')..writeAsStringSync('abc');
    expect(Updater.empreinteDe(f.path),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
  });

  testWidgets('carte de mise à jour et historique, petit et grand écran', (t) async {
    for (final taille in const [Size(320, 568), Size(430, 932), Size(1100, 760)]) {
      t.view.physicalSize = taille;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
          home: LocaleScope(
              child: UpdatePage(
                  version: AvailableVersion(
                      number: 1,
                      version: '99.1.0',
                      url: '',
                      taille: 34000000,
                      date: DateTime.now(),
                      notes: 'Fremote 99.1.0\n- Une nouveauté\n- Correction : un souci')))));
      await t.pump();
      expect(find.text('Fremote 99.1.0'), findsOneWidget);
      expect(find.text('Mettre à jour'), findsOneWidget);
      expect(find.text('Plus tard'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(MaterialApp(home: LocaleScope(child: const UpdateScreen())));
      await t.pump();
      expect(find.text('Rechercher une mise à jour'), findsOneWidget);
      expect(t.takeException(), isNull);
    }
  });

  test('adresse MAC : les « : » se placent seuls', () {
    final f = SaisieMac();
    TextEditingValue v(String t, [int? c]) =>
        TextEditingValue(text: t, selection: TextSelection.collapsed(offset: c ?? t.length));
    var champ = v('');
    for (final c in '7c013ea4caa2ff'.split('')) {
      final i = champ.selection.end;
      champ = f.formatEditUpdate(
          champ, v(champ.text.substring(0, i) + c + champ.text.substring(i), i + 1));
    }
    expect(champ.text, '7C:01:3E:A4:CA:A2');
    expect(f.formatEditUpdate(v('7'), v('7c')).text, '7C:');
    // Tout s'efface en appuyant sur la même touche.
    champ = v('7C:01:');
    for (var i = 0; i < 10 && champ.text.isNotEmpty; i++) {
      final e = champ.selection.end;
      champ = f.formatEditUpdate(champ, v(champ.text.substring(0, e - 1) + champ.text.substring(e), e - 1));
    }
    expect(champ.text, '');
    // Correction au milieu : le curseur reste à sa place.
    champ = f.formatEditUpdate(v('7C:01:3E', 4), v('7C:0901:3E', 5));
    expect(champ.text, '7C:09:01:3E:');
    // Une adresse collée, avec des tirets.
    expect(f.formatEditUpdate(v(''), v('7c-01-3e-a4-ca-a2')).text, '7C:01:3E:A4:CA:A2');
  });

  test('adresse IP : les points se placent seuls', () {
    final f = SaisieIp();
    TextEditingValue v(String t) => TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
    var champ = v('');
    for (final c in '1921681,25'.split('')) {
      champ = f.formatEditUpdate(champ, v(champ.text + c));
    }
    expect(champ.text, '192.168.1.25');
    // Effacer le point ne le fait pas revenir.
    expect(f.formatEditUpdate(v('192.'), v('192')).text, '192');
  });

  test('réveil par le réseau', () {
    expect(HorsWifi.normaliserMac('aa-bb-cc-dd-ee-0f'), 'AA:BB:CC:DD:EE:0F');
    expect(HorsWifi.normaliserMac('aabbcc'), isNull);
    final p = HorsWifi.paquetReveil('AA:BB:CC:DD:EE:0F');
    expect(p.length, 102);
    expect(p.sublist(96), [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0x0F]);
  });

  test('protobuf : aller-retour', () {
    final w = ProtoWriter()
      ..int32(1, 622)
      ..string(3, 'héllo')
      ..message(10, ProtoWriter()..int32(1, 23)..int32(2, 3))
      ..int32(4, -1);
    final m = ProtoMessage.parse(w.toBytes());
    expect(m.intOf(1), 622);
    expect(m.strOf(3), 'héllo');
    expect(m.msg(10)!.intOf(1), 23);
    expect(m.msg(10)!.intOf(2), 3);
    expect(m.intOf(4), -1);
    expect(m.has(99), isFalse);
  });

  test('message vide = champ présent', () {
    final m = ProtoMessage.parse((ProtoWriter()..message(31, ProtoWriter())).toBytes());
    expect(m.has(31), isTrue);
  });

  test('FrameDecoder : messages coupés en morceaux', () {
    final a = frame(Uint8List.fromList(List.filled(200, 7)));
    final b = frame(Uint8List.fromList([1, 2, 3]));
    final all = [...a, ...b];
    final dec = FrameDecoder();
    final out = <Uint8List>[];
    for (var i = 0; i < all.length; i += 13) {
      out.addAll(dec.add(all.sublist(i, i + 13 > all.length ? all.length : i + 13)));
    }
    expect(out.length, 2);
    expect(out[0].length, 200);
    expect(out[1], [1, 2, 3]);
  });

  test('DER : entiers', () {
    expect(Der.integer(BigInt.zero), [0x02, 0x01, 0x00]);
    expect(Der.integer(BigInt.from(128)), [0x02, 0x02, 0x00, 0x80]);
    expect(Der.integer(BigInt.from(65537)), [0x02, 0x03, 0x01, 0x00, 0x01]);
  });

  test('secret d\'appairage : contrôle du premier octet', () {
    final n1 = BigInt.parse('C0FFEE' * 40, radix: 16);
    final n2 = BigInt.parse('BADA55' * 40, radix: 16);
    final e = BigInt.from(65537);
    final bytes = BytesBuilder()
      ..add(bigIntToBytes(n1))
      ..add([1, 0, 1])
      ..add(bigIntToBytes(n2))
      ..add([1, 0, 1])
      ..add([0xAB, 0xCD]);
    final h = SHA256Digest().process(bytes.toBytes());
    final good = '${h[0].toRadixString(16).padLeft(2, '0')}ABCD';
    final secret = computePairingSecret(
      clientModulus: n1, clientExponent: e,
      serverModulus: n2, serverExponent: e, code: good.toLowerCase(),
    );
    expect(secret, h);
    final badPrefix = ((h[0] + 1) % 256).toRadixString(16).padLeft(2, '0');
    expect(
      () => computePairingSecret(
        clientModulus: n1, clientExponent: e,
        serverModulus: n2, serverExponent: e, code: '${badPrefix}ABCD',
      ),
      throwsA(isA<PairingException>()),
    );
  });

  test('certificat client : valide, signé et accepté par TLS', () {
    final id = generateIdentity('Fremote');
    final der = fromPem(id.certPem);
    final key = rsaPublicKeyFromCertDer(der);
    expect(key.exponent, BigInt.from(65537));
    expect(key.modulus.bitLength, 2048);

    // Vérifie la signature du certificat.
    final cert = DerNode.parseAt(der, 0).children;
    final tbsBytes = _rawTlv(der, cert[0]);
    final sig = cert[2].content.sublist(1);
    final verifier = RSASigner(SHA256Digest(), '0609608648016503040201')
      ..init(false, PublicKeyParameter<RSAPublicKey>(RSAPublicKey(key.modulus, key.exponent)));
    expect(verifier.verifySignature(tbsBytes, RSASignature(Uint8List.fromList(sig))), isTrue);

    // BoringSSL (dart:io) doit accepter le certificat et la clé.
    expect(() => id.securityContext(), returnsNormally);

    // ADB : signature du jeton et clé publique au format adbd.
    final priv = rsaPrivateFromPkcs8Pem(id.keyPem);
    expect(priv.n, key.modulus);
    final adbKey = AdbKey(n: priv.n, e: priv.e, d: priv.d);
    final token = Uint8List.fromList(List.generate(20, (i) => i * 7));
    final adbSig = adbKey.signToken(token);
    expect(adbSig.length, 256);
    final em = bigIntToBytes(bytesToBigInt(adbSig).modPow(priv.e, priv.n));
    expect(em.sublist(em.length - 20), token);
    final pub = adbKey.publicKeyPayload('test@fremote');
    final b64 = String.fromCharCodes(pub).split(' ').first;
    expect(base64.decode(b64).length, 524);
  }, timeout: const Timeout(Duration(minutes: 3)));

  /// Une TV d'essai qui parle en WebSocket ; [recu] note tout ce qu'on lui dit.
  Future<HttpServer> fausseTv(void Function(WebSocket, String chemin, String message) repondre,
      {void Function(WebSocket, Uri)? ouverture}) async {
    final serveur = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    serveur.listen((q) async {
      final ws = await WebSocketTransformer.upgrade(q);
      ouverture?.call(ws, q.uri);
      ws.listen((m) => repondre(ws, q.uri.path, '$m'));
    });
    return serveur;
  }

  Future<void> souffler() => Future<void>.delayed(const Duration(milliseconds: 300));

  test('Samsung : accord, jeton gardé, touches, texte et apps', () async {
    final recu = <Map<String, dynamic>>[];
    final adresses = <Uri>[];
    final tv = await fausseTv((ws, _, m) {
      final d = Map<String, dynamic>.from(jsonDecode(m) as Map);
      recu.add(d);
      if ((d['params'] as Map)['event'] == 'ed.installedApp.get') {
        ws.add(jsonEncode({
          'event': 'ed.installedApp.get',
          'data': {'data': [{'appId': '99', 'name': 'Netflix'}, {'appId': '7', 'name': 'YouTube Kids'}]},
        }));
      }
    }, ouverture: (ws, uri) {
      adresses.add(uri);
      ws.add(jsonEncode({'event': 'ms.channel.connect', 'data': {'token': 12345}}));
    });
    final c = SamsungTv(host: '127.0.0.1', port: tv.port);
    await c.associer((_) {}, () async => null);
    expect(c.cle, '12345');
    expect(utf8.decode(base64.decode(adresses.single.queryParameters['name']!)), 'Fremote');
    await souffler();
    expect(c.catalogue.length, 2);
    recu.clear();
    c.sendKey(TvKey.volumeUp);
    c.sendKey(TvKey.digit(5));
    c.sendText('ab');
    c.sendText('c');
    c.sendKey(TvKey.del);
    c.launch('https://www.netflix.com/title');
    c.launch('https://www.youtube.com');
    await souffler();
    final p = recu.map((m) => m['params'] as Map).toList();
    expect(p[0]['DataOfCmd'], 'KEY_VOLUP');
    expect(p[1]['DataOfCmd'], 'KEY_5');
    expect([for (final i in [2, 3, 4]) utf8.decode(base64.decode(p[i]['Cmd'] as String))], ['ab', 'abc', 'ab']);
    expect((p[5]['data'] as Map)['appId'], '99'); // celle que la TV annonce
    expect((p[6]['data'] as Map)['appId'], '111299001912'); // et pas YouTube Kids
    await c.close();
    final d = SamsungTv(host: '127.0.0.1', port: tv.port, cle: c.cle);
    await d.connect();
    expect(adresses.last.queryParameters['token'], '12345');
    Object? perte;
    d.onClosed = (e) => perte = e;
    await tv.close(force: true);
    await d.close();
    await souffler();
    expect(perte, isNull); // fermée par nous : pas d'alerte
  });

  test('LG : accord, clé gardée, touches sur le second canal, volume', () async {
    final boutons = <String>[];
    final demandes = <Map<String, dynamic>>[];
    late HttpServer tv;
    tv = await fausseTv((ws, chemin, m) {
      if (chemin == '/touches') return boutons.add(m);
      final d = Map<String, dynamic>.from(jsonDecode(m) as Map);
      demandes.add(d);
      final uri = '${d['uri'] ?? ''}';
      if (d['type'] == 'register') {
        ws.add(jsonEncode({'type': 'response', 'id': d['id'], 'payload': {'pairingType': 'PROMPT'}}));
        ws.add(jsonEncode({'type': 'registered', 'id': d['id'], 'payload': {'client-key': 'abc'}}));
      } else if (uri.endsWith('getPointerInputSocket')) {
        ws.add(jsonEncode({'type': 'response', 'id': d['id'], 'payload': {'socketPath': 'ws://127.0.0.1:${tv.port}/touches'}}));
      } else if (uri.endsWith('getVolume')) {
        ws.add(jsonEncode({'type': 'response', 'id': d['id'], 'payload': {'volumeStatus': {'volume': 12, 'maxVolume': 100, 'muteStatus': true}}}));
      } else if (uri.endsWith('getinfo')) {
        ws.add(jsonEncode({'type': 'response', 'id': d['id'], 'payload': {'wifiInfo': {'macAddress': 'a8:23:fe:00:11:22'}}}));
      }
    });
    final c = LgTv(host: '127.0.0.1', port: tv.port);
    await c.associer((_) {}, () async => null);
    c.sendKey(TvKey.home);
    c.sendKey(TvKey.digit(3));
    c.sendText('é');
    await souffler();
    expect(c.cle, 'abc');
    expect(boutons, ['type:button\nname:HOME\n\n', 'type:button\nname:3\n\n']);
    expect((c.volume, c.muted, c.macTv), (12, true, 'A8:23:FE:00:11:22'));
    expect((demandes.last['payload'] as Map)['text'], 'é');
    await c.close();
    await tv.close(force: true);
  });

  test('Roku : touches dans l\'ordre, texte, apps et refus expliqué', () async {
    final recu = <String>[];
    var refuse = false;
    final tv = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    tv.listen((q) async {
      if (q.method == 'POST') recu.add(q.uri.toString());
      if (refuse) q.response.statusCode = 403;
      if (q.uri.path == '/query/device-info') {
        q.response.write('<device-info><wifi-mac>d8:31:34:00:11:22</wifi-mac><power-mode>PowerOn</power-mode></device-info>');
      } else if (q.uri.path == '/query/apps') {
        q.response.write('<apps><app id="12" type="appl" version="1">Netflix</app><app id="5">A &amp; B</app></apps>');
      }
      await q.response.close();
    });
    final c = RokuTv(host: '127.0.0.1', port: tv.port);
    await c.associer((_) {}, () async => null);
    await souffler();
    expect(c.catalogue.map((a) => a.nom), ['Netflix', 'A & B']);
    expect(c.macTv, 'D8:31:34:00:11:22');
    c.sendKey(TvKey.up);
    c.sendText('a é');
    c.launch('app:5');
    await souffler();
    expect(recu, ['/keypress/Up', '/keypress/Lit_a', '/keypress/Lit_%20', '/keypress/Lit_%C3%A9', '/launch/5']);
    refuse = true;
    Object? perte;
    c.onClosed = (e) => perte = e;
    c.sendKey(TvKey.up);
    await souffler();
    expect(perte, isA<PairingException>());
    await tv.close(force: true);
  });

  test('QR : identique au modèle relu par un vrai lecteur', () {
    final lignes = qr('http://192.168.1.20:49152/a1b2c3d4e5')
        .map((l) => int.parse(l.map((c) => c ? '1' : '0').join(), radix: 2).toRadixString(16));
    expect(lignes.join(' '),
        '1fc44437f 104888b41 17522215d 17499965d 17499965d 104777341 1fd55557f 1222900 1df111fc4 33bbbc6d 6e777d41 83ddd81a 97666841 1696668e5 bf888c9b 1f1a22ffa 104d11c63 f8fbbc65 19e777c4b 159dddeca 197a6686b 62666869 154c8807f b1a22aaa 127d11ff8 17bbd1f 1fdb7735f 1055ddb1a 175a679fb 174e66a9b 175088391 105a23dfa 1fdd10d23');
  });

  test('invité : secret exigé, seules les touches prévues passent', () async {
    final presses = <int>[];
    final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    s.listen((q) => Invite.instance.repondre(q, 'secret', (t) async => presses.add(t)));
    final client = HttpClient();
    Future<int> appel(String methode, String chemin) async {
      final r = await (await client.openUrl(methode, Uri.parse('http://127.0.0.1:${s.port}$chemin'))).close();
      await r.drain<void>();
      return r.statusCode;
    }

    expect(await appel('GET', '/secret'), 200);
    expect(await appel('POST', '/secret/plus'), 204);
    expect(await appel('POST', '/autre/plus'), 404);
    expect(await appel('POST', '/secret/pirate'), 404);
    expect(await appel('GET', '/secret/marche'), 404);
    expect(presses, [TvKey.volumeUp]);
    expect(Invite.page(), isNot(contains('null')));
    client.close(force: true);
    await s.close(force: true);
  });

  for (final (largeur, hauteur) in const [(320.0, 640.0), (360.0, 780.0), (412.0, 915.0), (900.0, 700.0)]) {
    testWidgets('télécommande complète sans débordement en ${largeur.toInt()} × ${hauteur.toInt()}', (t) async {
      SharedPreferences.setMockInitialValues({});
      t.view.physicalSize = Size(largeur, hauteur);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(home: LocaleScope(child: Scaffold(body: RemoteTab(onKeyboard: () {})))));
      for (final mot in ['Outils', 'Infos', 'Retour', 'Quitter', 'Menu', 'Muet', 'Source']) {
        expect(find.text(mot), findsOneWidget, reason: mot);
      }
      expect(t.takeException(), isNull);
      await t.pumpWidget(MaterialApp(home: LocaleScope(child: const MarquesScreen())));
      expect(find.text('SAMSUNG'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(MaterialApp(home: LocaleScope(child: const Scaffold(body: AppsTab()))));
      expect(find.text('Netflix'), findsNothing); // la liste n'est lue qu'au démarrage de l'app
      expect(find.text('Hulu'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  test('vote : une voix par appareil, le premier en tête gagne', () async {
    final v = Invite.instance;
    v.choix = [for (final n in ['RTI 1', 'Netflix', '<b>NCI</b>']) (nom: n, lancer: () {})];
    expect(v.gagnant, isNull);
    v.voter('a', 1);
    v.voter('b', 0);
    expect(v.gagnant, 0); // égalité : le premier de la liste
    v.voter('b', 1);
    v.voter('b', 9);
    v.voter('c', 0);
    expect((v.gagnant, v.votants, v.voixPour(1)), (1, 3, 2));

    final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    s.listen((q) => v.repondre(q, 'secret', (_) async {}));
    final client = HttpClient();
    Future<String> appel(String methode, String chemin) async {
      final r = await (await client.openUrl(methode, Uri.parse('http://127.0.0.1:${s.port}$chemin'))).close();
      return r.transform(utf8.decoder).join();
    }

    await appel('POST', '/secret/vote/2');
    final etat = jsonDecode(await appel('GET', '/secret/etat')) as Map;
    expect((etat['voix'], etat['moi']).toString(), ([1, 2, 1], 2).toString());
    client.close(force: true);
    await s.close(force: true);
    v.finirVote();
    expect(v.vote, isFalse);
  });

  test('volume maximum : pourcentage et heures de nuit', () {
    int? l(int plafond, bool nuit, int heure, [int max = 60]) =>
        Confort.limite(plafond: plafond, seulementNuit: nuit, max: max, t: DateTime(2026, 12, 30, heure));
    expect([l(0, false, 12), l(30, false, 12), l(30, true, 12), l(30, true, 22), l(30, true, 6), l(30, false, 12, 0)],
        [null, 18, null, 18, 18, null]);
  });

  test('rappels : prochaine sonnerie', () {
    final r = DateTime(2026, 12, 28, 20, 30);
    final t = DateTime(2026, 12, 30, 21);
    Rappel de(int jours) => Rappel(id: 1, nom: 'Match', quand: r, jours: jours);
    expect(de(0).prochain(t), isNull);
    expect(de(0).prochain(DateTime(2026, 12, 28, 20)), r);
    expect(de(1).prochain(t), DateTime(2026, 12, 31, 20, 30));
    expect(de(7).prochain(t), DateTime(2027, 1, 4, 20, 30));
    final lu = Rappel.fromJson(jsonDecode(jsonEncode(de(7))) as Map<String, dynamic>);
    expect((lu.nom, lu.quand, lu.jours), ('Match', r, 7));
  });

  test('photos et vidéos : demande Roku et lecteur Samsung', () async {
    final d = Uri.parse('http://x/${RokuTv.demandeLecture('http://192.168.1.5:80/m/ab/Ma%20vid%C3%A9o.mp4', 'video/mp4', 'Été & mer')}');
    expect(d.path, '/input/15985');
    expect((d.queryParameters['t'], d.queryParameters['u'], d.queryParameters['videoName'], d.queryParameters['videoFormat']),
        ('v', 'http://192.168.1.5:80/m/ab/Ma%20vid%C3%A9o.mp4', 'Été & mer', 'mp4'));

    final recu = <(String?, String)>[];
    var code = 200;
    final tv = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    tv.listen((q) async {
      recu.add((q.headers.value('SOAPACTION'), await utf8.decoder.bind(q).join()));
      q.response.statusCode = code;
      await q.response.close();
    });
    final c = SamsungTv(host: '127.0.0.1', port: 8002)..portDlna = tv.port;
    await c.montrer('http://a/b.jpg?x=1&y=2', 'image/jpeg', 'Moi & <toi>');
    expect(recu.map((r) => r.$1!.split('#').last), ['SetAVTransportURI"', 'Play"']);
    expect(recu.first.$2, contains('<CurrentURI>http://a/b.jpg?x=1&amp;y=2</CurrentURI>'));
    expect(recu.first.$2, contains('Moi &amp;amp; &amp;lt;toi&amp;gt;')); // une fiche XML dans du XML
    expect(recu.first.$2, contains('imageItem.photo'));
    code = 500;
    await expectLater(c.montrer('http://a/b.xyz', 'video/mp4', ''), throwsA(isA<PairingException>()));
    await tv.close(force: true);
  });

  test('clavier : un nom d\'app ou un site s\'ouvre, le reste est une recherche', () {
    String? lien(String t) => Service.destination(t)?.lien;
    for (final t in ['YouTube.com', 'youtube', ' You Tube ', 'www.youtube.com/', 'https://YouTube.com', 'm.youtube.com']) {
      expect(lien(t), 'https://www.youtube.com', reason: t);
    }
    expect(lien('Prime Video'), 'https://www.primevideo.com');
    expect(lien('youtu.be/AbC-1?t=3'), 'https://youtu.be/AbC-1?t=3');
    expect(lien('abidjan.net/sport'), 'https://abidjan.net/sport');
    for (final t in ['', 'recette du garba', 'garba', 'M. Bean', 'saison 1.5', '3.14', 'youtube recette']) {
      expect(lien(t), isNull, reason: t);
    }
  });

  testWidgets('clavier : sans champ ouvert, on demande où chercher au lieu de valider', (t) async {
    late BuildContext ici;
    await t.pumpWidget(MaterialApp(home: LocaleScope(child: Scaffold(body: Builder(builder: (c) {
      ici = c;
      return const SizedBox();
    })))));
    final fini = rechercherSurTv(ici, 'recette du garba');
    await t.pumpAndSettle();
    expect(find.text('YouTube'), findsOneWidget);
    expect(find.text('Netflix'), findsOneWidget);
    await t.tapAt(const Offset(5, 5)); // on ferme sans choisir
    await t.pumpAndSettle();
    expect(await fini, isFalse);
  });

  test('Fire TV : texte sans piège pour la commande', () {
    expect(FireTv.texteSimple('l\'été à Paris'), 'l\'\\\'\'ete%sa%sParis');
    expect(FireTv.texteSimple('été 😀'), 'ete%s');
  });

  test('ancienne box (version 1) : messages exacts', () {
    expect(AncienneConnexion.touche(0, 0, 24), [1, 2, 0, 16, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 24]);
    expect(AncienneConnexion.touche(257, 1, 164), [1, 2, 0, 16, 0, 0, 0, 0, 0, 0, 1, 1, 0, 0, 0, 1, 0, 0, 0, 164]);
    final l = AncienneConnexion.lien('https://www.youtube.com');
    expect(l.length, 4 + (l[2] << 8 | l[3]));
    expect(utf8.decode(l.sublist(4)), 'intent:https://www.youtube.com#Intent;action=android.intent.action.VIEW;end');
    // Des morceaux coupés n'importe où se recollent.
    final d = DecodeurAncien();
    final t = [...trameAncienne({'type': 11, 'status': 200}), ...trameAncienne({'type': 20, 'status': 200})];
    expect(d.add(t.sublist(0, 3)), isEmpty);
    expect(d.add(t.sublist(3, 9)), isEmpty);
    expect(d.add(t.sublist(9)).map((m) => m['type']), [11, 20]);
    expect(() => DecodeurAncien().add([255, 0, 0, 0]), throwsFormatException);
  });

  test('Whale OS : trouvée malgré le double, puis touches, texte, volume et vidéo', () async {
    final tv = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final recus = <String>[];
    var volume = 20;
    tv.listen((r) async {
      final corps = await utf8.decoder.bind(r).join();
      if (r.method == 'GET') {
        r.response.write('<root xmlns="urn:schemas-upnp-org:device-1-0"><device><friendlyName>Salon &amp; TV</friendlyName>'
            '<manufacturer>Zeasn</manufacturer><serviceList>'
            '<service><serviceType>urn:schemas-upnp-org:service:RenderingControl:1</serviceType><controlURL>/son</controlURL></service>'
            '<service><serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType><controlURL>av</controlURL></service>'
            '</serviceList></device></root>');
      } else {
        final action = r.headers.value('soapaction')!.split('#').last.replaceAll('"', '');
        if (action == 'GetVolume') r.response.write('<a><CurrentVolume>$volume</CurrentVolume></a>');
        if (action == 'SetVolume') volume = int.parse(RegExp('<DesiredVolume>([0-9]+)<').firstMatch(corps)!.group(1)!);
        final code = RegExp('keyCode=&quot;(.*?)&quot;').firstMatch(corps)?.group(1);
        recus.add('${r.uri.path} $action${code == null ? '' : ' $code'}');
      }
      await r.response.close();
    });
    // La TV se présente deux fois : d'abord son double, qui ne fait rien.
    final annonce = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    annonce.listen((e) {
      final d = e == RawSocketEvent.read ? annonce.receive() : null;
      if (d == null) return;
      expect(utf8.decode(d.data), startsWith('M-SEARCH * HTTP/1.1'));
      for (final porte in [1393, tv.port]) {
        annonce.send(utf8.encode('HTTP/1.1 200 OK\r\nLOCATION: http://127.0.0.1:$porte/d.xml\r\n\r\n'), d.address, d.port);
      }
    });
    final f = await WhaleTv.chercher(['127.0.0.1'], porte: annonce.port, general: false).first;
    expect((f.nom, f.touches.path, f.son?.path), ('Salon & TV', '/av', '/son'));

    final c = WhaleTv(host: '127.0.0.1', port: 1900, cle: '${f.lieu}');
    await c.connect();
    c
      ..sendKey(TvKey.center)
      ..sendKey(TvKey.home)
      ..sendKey(TvKey.volumeUp)
      ..sendKey(TvKey.volumeUp)
      ..sendText('été');
    for (var i = 0; i < 100 && recus.where((x) => x.contains('setString') || x.endsWith('été')).isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    await c.montrer('http://192.168.1.5/a.mp4', 'video/mp4', 'Essai');
    expect(recus.first, startsWith('/av Seek COMMAND_HEARTBEAT='));
    expect(recus.where((x) => x.contains('TR_KEY')), ['/av Seek TR_KEY_OK', '/av Seek TR_KEY_SMARTTV']);
    expect(volume, 24);
    expect(recus, containsAllInOrder(['/av Seek été', '/av SetAVTransportURI', '/av Play']));
    await c.close();
    annonce.close();
    await tv.close(force: true);
  });

  /// Une TV d'essai : [repondre] reçoit chaque demande et son corps ; `null` répond 404.
  Future<HttpServer> teleHttp(String? Function(HttpRequest, String) repondre) async {
    final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    s.listen((r) async {
      final corps = await utf8.decoder.bind(r).join();
      final rep = repondre(r, corps);
      if (rep == null) r.response.statusCode = 404;
      r.response.write(rep ?? '');
      await r.response.close();
    });
    return s;
  }

  Future<void> attendre(bool Function() pret) async {
    for (var i = 0; i < 150 && !pret(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  test('Philips : reconnue, touches et volume ; celle qui exige un code est écartée', () async {
    final recus = <String>[];
    var ferme = false;
    final s = await teleHttp((r, corps) {
      if (r.uri.path == '/system') return '{"menulanguage":"French","name":"Salon","api_version":{"Major":6,"Minor":1}}';
      if (r.uri.path == '/6/audio/volume') return ferme ? null : '{"muted":false,"current":18,"min":0,"max":60}';
      if (r.uri.path == '/6/input/key') recus.add((jsonDecode(corps) as Map)['key'] as String);
      return '';
    });
    expect((await PhilipsTv.reconnaitre('127.0.0.1', porte: s.port))?.nom, 'Salon');
    final c = PhilipsTv(host: '127.0.0.1', port: s.port);
    await c.connect();
    c
      ..sendKey(TvKey.up)
      ..sendKey(TvKey.digit(7))
      ..sendKey(TvKey.volumeUp);
    await attendre(() => recus.length == 3);
    expect(recus, ['CursorUp', 'Digit7', 'VolumeUp']);
    await attendre(() => c.volume == 18);
    expect((c.volume, c.volumeMax), (18, 60));
    await c.close();
    ferme = true;
    expect(await PhilipsTv.reconnaitre('127.0.0.1', porte: s.port), isNull);
    await s.close(force: true);
  });

  test('Panasonic : touches envoyées ; les modèles à code sont écartés', () async {
    final recus = <String>[];
    var chiffre = '';
    final s = await teleHttp((r, corps) {
      if (r.uri.path == '/nrc/sdd_0.xml') return '<scpd><name>X_SendKey</name>$chiffre</scpd>';
      if (r.uri.path == '/nrc/ddd.xml') return '<root><friendlyName>Viera</friendlyName></root>';
      recus.add(RegExp('<X_KeyEvent>(.*?)</X_KeyEvent>').firstMatch(corps)!.group(1)!);
      return '';
    });
    final c = PanasonicTv(host: '127.0.0.1', port: s.port);
    await c.connect();
    c
      ..sendKey(TvKey.center)
      ..sendKey(TvKey.digit(0))
      ..sendKey(TvKey.power);
    await attendre(() => recus.length == 3);
    expect(recus, ['NRC_ENTER-ONOFF', 'NRC_D0-ONOFF', 'NRC_POWER-ONOFF']);
    await c.close();
    chiffre = '<name>X_GetEncryptSessionId</name>';
    expect(await PanasonicTv.reconnaitre('127.0.0.1', porte: s.port), isNull);
    await s.close(force: true);
  });

  test('Vestel et Kodi : touches, texte, volume et vidéo', () async {
    final v = <String>[];
    final s = await teleHttp((r, corps) {
      v.add('${r.uri.path} ${RegExp("code='([0-9]+)'").firstMatch(corps)?.group(1)}');
      return '';
    });
    final toshiba = VestelTv(host: '127.0.0.1', port: s.port);
    await toshiba.connect();
    toshiba
      ..sendKey(TvKey.volumeUp)
      ..sendKey(TvKey.digit(4));
    await attendre(() => v.length == 2);
    expect(v, ['/apps/SmartCenter 1016', '/apps/SmartCenter 1004']);
    await toshiba.close();
    await s.close(force: true);

    final k = <String>[];
    final kodi = await teleHttp((r, corps) {
      final j = jsonDecode(corps) as Map;
      if (j['method'] == 'JSONRPC.Ping') return '{"result":"pong"}';
      if (j['method'] == 'Application.GetProperties') return '{"result":{"volume":40,"muted":false}}';
      k.add('${j['method']} ${jsonEncode(j['params'])}');
      return '{"result":"OK"}';
    });
    final c = KodiTv(host: '127.0.0.1', port: kodi.port);
    await c.connect();
    c
      ..sendKey(TvKey.center)
      ..sendKey(TvKey.volumeDown)
      ..sendText('été');
    await attendre(() => k.length == 3);
    await c.montrer('http://192.168.1.5/a.mp4', 'video/mp4', 'Essai');
    expect(k, [
      'Input.Select {}', 'Input.ExecuteAction {"action":"volumedown"}', 'Input.SendText {"text":"été","done":false}', //
      'Player.Open {"item":{"file":"http://192.168.1.5/a.mp4"}}',
    ]);
    expect(c.volume, 40);
    await c.close();
    await kodi.close(force: true);
  });

  test('système inconnu : volume et vidéo par le lecteur commun, flèches laissées aux autres voies', () async {
    var volume = 30;
    final actions = <String>[];
    final s = await teleHttp((r, corps) {
      if (r.method == 'GET') {
        return '<root><device><friendlyName>Smart TV Titan</friendlyName><serialNumber>SECRET123</serialNumber><UDN>uuid:42</UDN><serviceList>'
            '<service><serviceType>urn:schemas-upnp-org:service:RenderingControl:1</serviceType><controlURL>/son</controlURL></service>'
            '<service><serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType><controlURL>/av</controlURL></service>'
            '</serviceList></device></root>';
      }
      final action = r.headers.value('soapaction')!.split('#').last.replaceAll('"', '');
      actions.add(action);
      if (action == 'GetVolume') return '<a><CurrentVolume>$volume</CurrentVolume></a>';
      if (action == 'SetVolume') volume = int.parse(RegExp('<DesiredVolume>([0-9]+)<').firstMatch(corps)!.group(1)!);
      return '';
    });
    final c = TvUniverselle(host: '127.0.0.1', port: 1900, cle: 'http://127.0.0.1:${s.port}/d.xml');
    await c.connect();
    expect((c.limitee, c.fiche!.sure, c.fiche!.tele), (true, false, true));
    expect((c.connaitTouche(TvKey.up), c.connaitTouche(TvKey.volumeUp), c.connaitTouche(TvKey.pause)), (false, true, false));
    c
      ..sendKey(TvKey.up)
      ..sendKey(TvKey.volumeUp);
    await c.montrer('http://192.168.1.5/a.mp4', 'video/mp4', 'Essai');
    await attendre(() => volume == 32);
    expect(volume, 32);
    expect(c.connaitTouche(TvKey.pause), isTrue);
    c.sendKey(TvKey.playPause);
    await attendre(() => actions.contains('Pause'));
    expect(actions, containsAllInOrder(['SetAVTransportURI', 'Play', 'Pause']));
    await c.close();

    // La fiche à envoyer ne dit ni le numéro de série, ni l'identifiant, ni l'adresse.
    final annonce = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    annonce.listen((e) {
      final d = e == RawSocketEvent.read ? annonce.receive() : null;
      if (d == null) return;
      annonce.send(utf8.encode('HTTP/1.1 200 OK\r\nSERVER: TitanOS/1.0 127.0.0.1\r\nLOCATION: http://127.0.0.1:${s.port}/d.xml\r\n\r\n'), d.address, d.port);
    });
    final fiche = await FicheInconnue.rediger('127.0.0.1', portes: [s.port], ssdp: annonce.port);
    expect(fiche, allOf(contains('TitanOS'), contains('Smart TV Titan'), contains('${s.port}'), contains('AVTransport')));
    expect(fiche, allOf(isNot(contains('SECRET')), isNot(contains('uuid')), isNot(contains('127.0.0.1'))));
    annonce.close();
    await s.close(force: true);
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('écran « Ma TV n\'est pas dans la liste »', (t) async {
    await t.pumpWidget(MaterialApp(home: LocaleScope(child: const FicheTvScreen(hote: 'abc'))));
    await t.tap(find.text('Lire la fiche de la TV'));
    await t.pump();
    expect(find.text('Tape l\'adresse IP de la TV, par exemple 192.168.1.25.'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  test('Whale OS : une fiche ne peut pas viser un autre appareil', () {
    const xml = '<service><serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType><controlURL>http://10.0.0.9/av</controlURL></service>';
    expect(FicheWhale.lire(xml, Uri.parse('http://10.0.0.2:2026/d.xml')), isNull);
  });

  test('TV injoignable : Fremote distingue ADB ouvert et service manquant', () async {
    final a = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final b = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final ferme = b.port;
    await b.close();
    expect(await Reseau.examiner('127.0.0.1', adb: a.port, autres: [ferme]), EtatTv.adb);
    // Le refus prouve qu'un appareil est là.
    expect(await Reseau.examiner('127.0.0.1', adb: ferme, autres: [ferme]), EtatTv.sansService);
    await a.close();
    final s = PairingSession(host: '127.0.0.1', port: ferme, identity: generateIdentity('Fremote'));
    await expectLater(s.start(), throwsA(isA<TvInjoignable>()));
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('box Android : commandée par ADB, avec le YouTube des TV', () {
    final id = generateIdentity('Fremote');
    final k = rsaPrivateFromPkcs8Pem(id.keyPem);
    final c = AutreTv.creer(MarqueTv.box, host: '127.0.0.1', port: 5555, cleAdb: AdbKey(n: k.n, e: k.e, d: k.d));
    expect(c, isA<BoxAndroid>());
    expect(c.secours['youtube'], 'com.google.android.youtube.tv');
    expect(MarqueTv.lire('box'), MarqueTv.box);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('ancienne box : trouvée toute seule, appairée puis commandée', () async {
    final id = generateIdentity('Fremote');
    final cle = rsaPublicKeyFromCertDer(fromPem(id.certPem));
    // Code affiché par la box : 2 caractères de contrôle, puis « 35 ».
    final attendu = SHA256Digest().process(Uint8List.fromList([
      ...bigIntToBytes(cle.modulus), 1, 0, 1, ...bigIntToBytes(cle.modulus), 1, 0, 1, 0x35, //
    ]));
    final code = '${attendu[0].toRadixString(16).padLeft(2, '0')}35';
    String? secretRecu;

    final appairage = await SecureServerSocket.bind(InternetAddress.loopbackIPv4, 0, id.securityContext());
    appairage.listen((s) {
      final recu = <int>[];
      s.listen((data) {
        recu.addAll(data);
        while (recu.length >= 4) {
          final n = recu[0] << 24 | recu[1] << 16 | recu[2] << 8 | recu[3];
          if (n > 65536) {
            // Un message de la version 2 : la vraie box répond par une erreur en JSON.
            s.add(trameAncienne({'protocol_version': 1, 'status': 400}));
            s.close();
            return;
          }
          if (recu.length < 4 + n) return;
          final m = jsonDecode(utf8.decode(recu.sublist(4, 4 + n))) as Map;
          recu.removeRange(0, 4 + n);
          if (m['type'] == 40) secretRecu = (m['payload'] as Map)['secret'] as String;
          final type = const {10: 11, 20: 20, 30: 31, 40: 41}[m['type']];
          s.add(trameAncienne({'protocol_version': 1, 'payload': <String, Object?>{}, 'type': type, 'status': 200}));
        }
      }, onError: (Object _) {});
    }, onError: (Object _) {});

    final session = PairingSession(host: '127.0.0.1', port: appairage.port, identity: id);
    await session.start();
    expect(session.ancien, isTrue);
    expect(session.longueurCode, 4);
    await expectLater(session.submitCode('${attendu[0] == 0 ? '01' : '00'}35'), throwsA(isA<PairingException>()));
    await session.submitCode(code);
    expect(secretRecu, base64.encode(attendu));
    await appairage.close();

    final touches = <int>[];
    final commande = await SecureServerSocket.bind(InternetAddress.loopbackIPv4, 0, id.securityContext());
    commande.listen((s) {
      var salue = false;
      s.listen((data) {
        if (!salue) {
          salue = true;
          expect(data.sublist(0, 4), [1, 0, 0, 21]);
          s.add([1, 7, 0, 2, 0, 0, 1, 27, 0, 1, 0, 1, 38, 0, 2, 0, 0, 1, 20, 0, 0]);
          return;
        }
        touches.addAll(data);
      }, onError: (Object _) {});
    }, onError: (Object _) {});
    final c = AncienneConnexion(host: '127.0.0.1', port: commande.port, identity: id);
    await c.connect();
    c.sendKey(24);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(touches, [
      1, 21, 0, 0, // réponse au signe de vie
      ...AncienneConnexion.touche(0, 0, 24), ...AncienneConnexion.touche(1, 1, 24), //
    ]);
    await c.close();
    await commande.close();
  }, timeout: const Timeout(Duration(minutes: 3)));
}

/// Octets bruts (en-tête compris) d'un nœud DER.
Uint8List _rawTlv(Uint8List data, DerNode node) {
  var headerLen = 2;
  if (node.length >= 0x80) {
    var n = node.length;
    var count = 0;
    while (n > 0) {
      count++;
      n >>= 8;
    }
    headerLen = 2 + count;
  }
  return Uint8List.fromList(data.sublist(node.start - headerLen, node.end));
}
