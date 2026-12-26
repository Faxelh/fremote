// Tests du protocole (lancés par GitHub Actions).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fremote/protocol/adb.dart';
import 'package:fremote/protocol/der.dart';
import 'package:fremote/protocol/identity.dart';
import 'package:fremote/protocol/pairing.dart';
import 'package:fremote/protocol/proto.dart';
import 'package:fremote/protocol/keycodes.dart';
import 'package:fremote/services/hors_wifi.dart';
import 'package:fremote/services/nos_applis.dart';
import 'package:pointycastle/export.dart';

void main() {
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
