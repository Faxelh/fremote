// Outils ASN.1 / DER minimaux pour fabriquer et lire des certificats X.509.
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

Uint8List bigIntToBytes(BigInt v) {
  if (v == BigInt.zero) return Uint8List(0);
  var hex = v.toRadixString(16);
  if (hex.length.isOdd) hex = '0$hex';
  return hexToBytes(hex);
}

BigInt bytesToBigInt(List<int> bytes) {
  var r = BigInt.zero;
  for (final b in bytes) {
    r = (r << 8) | BigInt.from(b);
  }
  return r;
}

Uint8List hexToBytes(String hex) {
  if (hex.length.isOdd) hex = '0$hex';
  return Uint8List.fromList([
    for (var i = 0; i < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ]);
}

class Der {
  static const rsaEncryption = [0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01];
  static const sha256WithRsa = [0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x0b];
  static const commonName = [0x55, 0x04, 0x03];

  static List<int> _len(int n) {
    if (n < 0x80) return [n];
    final bytes = <int>[];
    var x = n;
    while (x > 0) {
      bytes.insert(0, x & 0xff);
      x >>= 8;
    }
    return [0x80 | bytes.length, ...bytes];
  }

  static Uint8List tlv(int tag, List<int> content) =>
      Uint8List.fromList([tag, ..._len(content.length), ...content]);

  static Uint8List seq(List<List<int>> items) =>
      tlv(0x30, [for (final i in items) ...i]);

  static Uint8List setOf(List<List<int>> items) =>
      tlv(0x31, [for (final i in items) ...i]);

  static Uint8List integer(BigInt v) {
    List<int> bytes = bigIntToBytes(v);
    if (bytes.isEmpty) bytes = [0];
    if ((bytes[0] & 0x80) != 0) bytes = [0, ...bytes];
    return tlv(0x02, bytes);
  }

  static Uint8List oid(List<int> encoded) => tlv(0x06, encoded);

  static final Uint8List nullValue = Uint8List.fromList([0x05, 0x00]);

  static Uint8List bitString(List<int> content) => tlv(0x03, [0, ...content]);

  static Uint8List octetString(List<int> content) => tlv(0x04, content);

  static Uint8List utf8String(String s) => tlv(0x0c, utf8.encode(s));

  static Uint8List utcTime(DateTime t) {
    final u = t.toUtc();
    String two(int v) => v.toString().padLeft(2, '0');
    final s = '${two(u.year % 100)}${two(u.month)}${two(u.day)}'
        '${two(u.hour)}${two(u.minute)}${two(u.second)}Z';
    return tlv(0x17, ascii.encode(s));
  }

  static Uint8List explicit(int n, List<int> content) => tlv(0xa0 | n, content);
}

class DerNode {
  DerNode(this.tag, this._data, this.start, this.length);

  final int tag;
  final Uint8List _data;
  final int start;
  final int length;

  int get end => start + length;

  Uint8List get content => Uint8List.sublistView(_data, start, end);

  List<DerNode> get children {
    final out = <DerNode>[];
    var p = start;
    while (p < end) {
      final n = DerNode.parseAt(_data, p);
      out.add(n);
      p = n.end;
    }
    return out;
  }

  static DerNode parseAt(Uint8List data, int offset) {
    final tag = data[offset];
    var p = offset + 1;
    var len = data[p++];
    if ((len & 0x80) != 0) {
      final count = len & 0x7f;
      len = 0;
      for (var i = 0; i < count; i++) {
        len = (len << 8) | data[p++];
      }
    }
    if (p + len > data.length) throw const FormatException('DER tronqué');
    return DerNode(tag, data, p, len);
  }
}

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Extrait le module et l'exposant RSA d'un certificat X.509 (DER).
({BigInt modulus, BigInt exponent}) rsaPublicKeyFromCertDer(Uint8List der) {
  final cert = DerNode.parseAt(der, 0);
  final tbs = cert.children.first;
  for (final field in tbs.children) {
    if (field.tag != 0x30) continue;
    final kids = field.children;
    if (kids.length != 2 || kids[0].tag != 0x30 || kids[1].tag != 0x03) {
      continue;
    }
    final alg = kids[0].children;
    if (alg.isEmpty || alg[0].tag != 0x06) continue;
    if (!_sameBytes(alg[0].content, Der.rsaEncryption)) continue;
    final bits = kids[1].content;
    final key = DerNode.parseAt(Uint8List.fromList(bits.sublist(1)), 0);
    final ints = key.children;
    return (
      modulus: bytesToBigInt(ints[0].content),
      exponent: bytesToBigInt(ints[1].content),
    );
  }
  throw const FormatException('Clé publique RSA introuvable dans le certificat');
}

String toPem(String label, List<int> der) {
  final b64 = base64.encode(der);
  final lines = <String>[
    for (var i = 0; i < b64.length; i += 64)
      b64.substring(i, min(i + 64, b64.length)),
  ];
  return '-----BEGIN $label-----\n${lines.join('\n')}\n-----END $label-----\n';
}

Uint8List fromPem(String pem) {
  final body = pem
      .split('\n')
      .where((l) => !l.startsWith('-----'))
      .join()
      .trim();
  return base64.decode(body);
}

/// Lit une clé privée RSA PKCS#8 (PEM « PRIVATE KEY ») : n, e, d.
({BigInt n, BigInt e, BigInt d}) rsaPrivateFromPkcs8Pem(String pem) {
  final der = fromPem(pem);
  final top = DerNode.parseAt(der, 0).children;
  // top[0] = version, top[1] = algorithme, top[2] = OCTET STRING (PKCS#1)
  final pkcs1 = DerNode.parseAt(Uint8List.fromList(top[2].content), 0).children;
  return (
    n: bytesToBigInt(pkcs1[1].content),
    e: bytesToBigInt(pkcs1[2].content),
    d: bytesToBigInt(pkcs1[3].content),
  );
}
