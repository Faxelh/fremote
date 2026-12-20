// Certificat client auto-signé utilisé pour l'appairage et la connexion TLS.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import 'der.dart';

class ClientIdentity {
  ClientIdentity({required this.certPem, required this.keyPem});

  final String certPem;
  final String keyPem;

  SecurityContext securityContext() {
    final ctx = SecurityContext(withTrustedRoots: false);
    ctx.useCertificateChainBytes(utf8.encode(certPem));
    ctx.usePrivateKeyBytes(utf8.encode(keyPem));
    return ctx;
  }

  Map<String, dynamic> toJson() => {'cert': certPem, 'key': keyPem};

  static ClientIdentity fromJson(Map<String, dynamic> j) =>
      ClientIdentity(certPem: j['cert'] as String, keyPem: j['key'] as String);
}

/// Génère une paire RSA 2048 bits + un certificat X.509 v3 auto-signé.
/// Lent en Dart pur : à appeler via `compute()`.
ClientIdentity generateIdentity(String commonName) {
  final secure = Random.secure();
  final seed = Uint8List.fromList(List.generate(32, (_) => secure.nextInt(256)));
  final random = FortunaRandom()..seed(KeyParameter(seed));

  final generator = RSAKeyGenerator()
    ..init(ParametersWithRandom(
      RSAKeyGeneratorParameters(BigInt.from(65537), 2048, 32),
      random,
    ));
  final pair = generator.generateKeyPair();
  final pub = pair.publicKey as RSAPublicKey;
  final priv = pair.privateKey as RSAPrivateKey;

  final n = pub.modulus!;
  final e = BigInt.from(65537);
  final d = priv.privateExponent!;
  final p = priv.p!;
  final q = priv.q!;

  final algorithm = Der.seq([Der.oid(Der.sha256WithRsa), Der.nullValue]);
  final name = Der.seq([
    Der.setOf([
      Der.seq([Der.oid(Der.commonName), Der.utf8String(commonName)]),
    ]),
  ]);
  final now = DateTime.now().toUtc();
  final validity = Der.seq([
    Der.utcTime(now.subtract(const Duration(days: 1))),
    Der.utcTime(now.add(const Duration(days: 3650))),
  ]);
  final spki = Der.seq([
    Der.seq([Der.oid(Der.rsaEncryption), Der.nullValue]),
    Der.bitString(Der.seq([Der.integer(n), Der.integer(e)])),
  ]);
  final serialBytes = List.generate(8, (_) => secure.nextInt(256));
  serialBytes[0] = (serialBytes[0] & 0x7f) | 0x01;
  final serial = bytesToBigInt(serialBytes);

  final tbs = Der.seq([
    Der.explicit(0, Der.integer(BigInt.two)),
    Der.integer(serial),
    algorithm,
    name,
    validity,
    name,
    spki,
    // Extensions : basicConstraints CA:TRUE (comme androidtvremote2)
    Der.explicit(
      3,
      Der.seq([
        Der.seq([
          Der.oid(const [0x55, 0x1d, 0x13]),
          Der.octetString(Der.seq([
            [0x01, 0x01, 0xff],
          ])),
        ]),
      ]),
    ),
  ]);

  final signer = RSASigner(SHA256Digest(), '0609608648016503040201')
    ..init(true, PrivateKeyParameter<RSAPrivateKey>(priv));
  final signature = signer.generateSignature(tbs).bytes;
  final cert = Der.seq([tbs, algorithm, Der.bitString(signature)]);

  final one = BigInt.one;
  final pkcs1 = Der.seq([
    Der.integer(BigInt.zero),
    Der.integer(n),
    Der.integer(e),
    Der.integer(d),
    Der.integer(p),
    Der.integer(q),
    Der.integer(d % (p - one)),
    Der.integer(d % (q - one)),
    Der.integer(q.modInverse(p)),
  ]);
  final pkcs8 = Der.seq([
    Der.integer(BigInt.zero),
    Der.seq([Der.oid(Der.rsaEncryption), Der.nullValue]),
    Der.octetString(pkcs1),
  ]);

  return ClientIdentity(
    certPem: toPem('CERTIFICATE', cert),
    keyPem: toPem('PRIVATE KEY', pkcs8),
  );
}
