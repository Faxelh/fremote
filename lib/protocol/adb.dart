// Client ADB réseau (port 5555) en Dart pur : sert à envoyer et installer
// des APK, lister, ouvrir, arrêter et désinstaller les apps de la TV.
// Nécessite d'activer le débogage (Options pour les développeurs) sur la TV.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'der.dart';

class AdbException implements Exception {
  AdbException(this.message);
  final String message;
  @override
  String toString() => message;
}

const _cnxn = 0x4e584e43;
const _auth = 0x48545541;
const _open = 0x4e45504f;
const _okay = 0x59414b4f;
const _clse = 0x45534c43;
const _wrte = 0x45545257;
const _stls = 0x534c5453;

const _authToken = 1;
const _authSignature = 2;
const _authPublicKey = 3;

class _AdbMessage {
  _AdbMessage(this.command, this.arg0, this.arg1, this.data);
  final int command;
  final int arg0;
  final int arg1;
  final Uint8List data;
}

/// Clé RSA utilisée pour l'authentification ADB.
class AdbKey {
  AdbKey({required this.n, required this.e, required this.d});
  final BigInt n;
  final BigInt e;
  final BigInt d;

  static const _sha1Prefix = [
    0x30, 0x21, 0x30, 0x09, 0x06, 0x05, 0x2b, 0x0e, //
    0x03, 0x02, 0x1a, 0x05, 0x00, 0x04, 0x14,
  ];

  int get _k => (n.bitLength + 7) ~/ 8;

  /// Signature PKCS#1 v1.5 du jeton, traité comme un condensé SHA-1 déjà calculé.
  Uint8List signToken(Uint8List token) {
    final k = _k;
    final t = [..._sha1Prefix, ...token];
    final em = Uint8List(k);
    em[0] = 0x00;
    em[1] = 0x01;
    final padEnd = k - t.length - 1;
    for (var i = 2; i < padEnd; i++) {
      em[i] = 0xff;
    }
    em[padEnd] = 0x00;
    em.setRange(padEnd + 1, k, t);
    final s = bytesToBigInt(em).modPow(d, n);
    final raw = bigIntToBytes(s);
    final out = Uint8List(k);
    out.setRange(k - raw.length, k, raw);
    return out;
  }

  /// Clé publique au format attendu par adbd (structure « mincrypt »).
  Uint8List publicKeyPayload(String name) {
    final words = _k ~/ 4;
    final two32 = BigInt.one << 32;
    final n0 = n % two32;
    final n0inv = (two32 - n0.modInverse(two32)) % two32;
    final rr = (BigInt.one << (words * 32 * 2)) % n;
    final b = BytesBuilder();
    void u32(BigInt v) {
      final x = v.toInt();
      b.add([x & 0xff, (x >> 8) & 0xff, (x >> 16) & 0xff, (x >> 24) & 0xff]);
    }

    void bigLe(BigInt v) {
      var x = v;
      for (var i = 0; i < words; i++) {
        u32(x % two32);
        x = x >> 32;
      }
    }

    u32(BigInt.from(words));
    u32(n0inv);
    bigLe(n);
    bigLe(rr);
    u32(e);
    final text = '${base64.encode(b.toBytes())} $name';
    return Uint8List.fromList([...utf8.encode(text), 0]);
  }
}

class AdbStream {
  AdbStream._(this._conn, this.localId);
  final AdbConnection _conn;
  final int localId;
  int remoteId = 0;
  final _opened = Completer<void>();
  final _data = StreamController<Uint8List>();
  Completer<void>? _ack;
  bool closed = false;

  Stream<Uint8List> get data => _data.stream;

  Future<void> write(List<int> bytes) async {
    var offset = 0;
    while (offset < bytes.length) {
      if (closed) throw AdbException('Flux ADB fermé.');
      final end = (offset + _conn.maxData).clamp(0, bytes.length).toInt();
      final ack = Completer<void>();
      _ack = ack;
      _conn._send(_wrte, localId, remoteId, Uint8List.fromList(bytes.sublist(offset, end)));
      await ack.future.timeout(const Duration(seconds: 30));
      offset = end;
    }
  }

  void close() {
    if (closed) return;
    closed = true;
    _conn._send(_clse, localId, remoteId, Uint8List(0));
    _conn._streams.remove(localId);
    if (!_data.isClosed) _data.close();
  }

  void _remoteClosed() {
    if (closed) return;
    closed = true;
    if (!_opened.isCompleted) {
      _opened.completeError(AdbException('Service refusé par la TV.'));
    }
    final ack = _ack;
    if (ack != null && !ack.isCompleted) {
      ack.completeError(AdbException('Flux fermé par la TV.'));
    }
    if (!_data.isClosed) _data.close();
  }
}

class AdbConnection {
  AdbConnection(this.host, this.key, {this.port = 5555});

  final String host;
  final int port;
  final AdbKey key;

  Socket? _socket;
  final List<int> _buf = [];
  final Map<int, AdbStream> _streams = {};
  int _nextId = 1;
  int maxData = 4096;
  bool _closed = false;
  bool _sentPublicKey = false;
  final _connected = Completer<void>();

  /// Appelé quand la TV doit afficher « Autoriser le débogage ? ».
  void Function()? onAuthorizationNeeded;
  void Function()? onClosed;

  bool get isOpen => !_closed && _connected.isCompleted;

  Future<void> connect() async {
    try {
      _socket = await Socket.connect(host, port, timeout: const Duration(seconds: 5));
    } on SocketException {
      throw AdbException(
          'Débogage ADB inaccessible sur la TV (port $port). Active-le dans les Options pour les développeurs.');
    }
    _socket!.setOption(SocketOption.tcpNoDelay, true);
    _socket!.listen(_onData,
        onError: (Object _) => close(), onDone: close, cancelOnError: true);
    _send(_cnxn, 0x01000000, 256 * 1024, Uint8List.fromList(utf8.encode('host::\u0000')));
    // Laisse le temps d'accepter la demande sur la TV.
    await _connected.future.timeout(const Duration(seconds: 60), onTimeout: () {
      throw AdbException('Pas de réponse : accepte « Autoriser le débogage » sur la TV.');
    });
  }

  void _send(int command, int arg0, int arg1, Uint8List data) {
    if (_closed || _socket == null) return;
    var sum = 0;
    for (final b in data) {
      sum = (sum + b) & 0xffffffff;
    }
    final h = ByteData(24)
      ..setUint32(0, command, Endian.little)
      ..setUint32(4, arg0 & 0xffffffff, Endian.little)
      ..setUint32(8, arg1 & 0xffffffff, Endian.little)
      ..setUint32(12, data.length, Endian.little)
      ..setUint32(16, sum, Endian.little)
      ..setUint32(20, command ^ 0xffffffff, Endian.little);
    try {
      _socket!.add(h.buffer.asUint8List());
      if (data.isNotEmpty) _socket!.add(data);
    } catch (_) {
      close();
    }
  }

  void _onData(List<int> chunk) {
    _buf.addAll(chunk);
    while (_buf.length >= 24) {
      final h = ByteData.sublistView(Uint8List.fromList(_buf.sublist(0, 24)));
      final len = h.getUint32(12, Endian.little);
      if (_buf.length < 24 + len) break;
      final msg = _AdbMessage(
        h.getUint32(0, Endian.little),
        h.getUint32(4, Endian.little),
        h.getUint32(8, Endian.little),
        Uint8List.fromList(_buf.sublist(24, 24 + len)),
      );
      _buf.removeRange(0, 24 + len);
      _handle(msg);
    }
  }

  void _handle(_AdbMessage m) {
    switch (m.command) {
      case _auth:
        if (m.arg0 != _authToken) return;
        if (!_sentPublicKey && !_triedSignature) {
          _triedSignature = true;
          _send(_auth, _authSignature, 0, key.signToken(m.data));
        } else if (!_sentPublicKey) {
          _sentPublicKey = true;
          onAuthorizationNeeded?.call();
          _send(_auth, _authPublicKey, 0, key.publicKeyPayload('fremote@phone'));
        }
      case _stls:
        // Débogage sans fil (TLS) : non pris en charge par ce client.
        if (!_connected.isCompleted) {
          _connected.future.catchError((_) {});
          _connected.completeError(AdbException(
              'Ce port utilise le débogage sans fil (TLS), disponible depuis Android uniquement.'));
        }
        close();
      case _cnxn:
        maxData = m.arg1 > 0 ? m.arg1.clamp(1024, 256 * 1024).toInt() : 4096;
        if (!_connected.isCompleted) _connected.complete();
      case _okay:
        final s = _streams[m.arg1];
        if (s == null) return;
        if (!s._opened.isCompleted) {
          s.remoteId = m.arg0;
          s._opened.complete();
        } else {
          final ack = s._ack;
          if (ack != null && !ack.isCompleted) ack.complete();
        }
      case _wrte:
        final s = _streams[m.arg1];
        _send(_okay, m.arg1, m.arg0, Uint8List(0));
        if (s != null && !s._data.isClosed) s._data.add(m.data);
      case _clse:
        final s = _streams.remove(m.arg1);
        if (s != null) {
          if (s.remoteId != 0) _send(_clse, s.localId, s.remoteId, Uint8List(0));
          s._remoteClosed();
        }
    }
  }

  bool _triedSignature = false;

  Future<AdbStream> openStream(String service) async {
    if (!isOpen) throw AdbException('Non connecté à la TV.');
    final s = AdbStream._(this, _nextId++);
    _streams[s.localId] = s;
    _send(_open, s.localId, 0, Uint8List.fromList(utf8.encode('$service\u0000')));
    await s._opened.future.timeout(const Duration(seconds: 15));
    return s;
  }

  /// Lance une commande shell et renvoie sa sortie.
  Future<String> shell(String command, {Duration timeout = const Duration(seconds: 60)}) async {
    final s = await openStream('shell:$command');
    final out = BytesBuilder();
    await s.data.forEach(out.add).timeout(timeout, onTimeout: () => s.close());
    return utf8.decode(out.toBytes(), allowMalformed: true);
  }

  /// Copie un fichier sur la TV (protocole « sync »).
  Future<void> push(File file, String remotePath,
      {void Function(double progress)? onProgress}) async {
    final s = await openStream('sync:');
    final responses = StreamIterator(s.data);
    final pending = <int>[];

    Future<Uint8List> readExact(int n) async {
      while (pending.length < n) {
        if (!await responses.moveNext().timeout(const Duration(seconds: 120))) {
          throw AdbException('Transfert interrompu par la TV.');
        }
        pending.addAll(responses.current);
      }
      final out = Uint8List.fromList(pending.sublist(0, n));
      pending.removeRange(0, n);
      return out;
    }

    Uint8List header(String id, int value) {
      final b = ByteData(8);
      final idBytes = ascii.encode(id);
      for (var i = 0; i < 4; i++) {
        b.setUint8(i, idBytes[i]);
      }
      b.setUint32(4, value, Endian.little);
      return b.buffer.asUint8List();
    }

    final spec = utf8.encode('$remotePath,33188'); // 0644
    await s.write([...header('SEND', spec.length), ...spec]);

    final total = await file.length();
    var sent = 0;
    final chunkMax = (s._conn.maxData - 8).clamp(1024, 64 * 1024).toInt();
    final reader = file.openRead();
    final carry = <int>[];
    await for (final part in reader) {
      carry.addAll(part);
      while (carry.length >= chunkMax) {
        final chunk = carry.sublist(0, chunkMax);
        carry.removeRange(0, chunkMax);
        await s.write([...header('DATA', chunk.length), ...chunk]);
        sent += chunk.length;
        onProgress?.call(sent / total);
      }
    }
    if (carry.isNotEmpty) {
      await s.write([...header('DATA', carry.length), ...carry]);
      sent += carry.length;
      onProgress?.call(sent / total);
    }
    final mtime = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await s.write(header('DONE', mtime));

    final res = await readExact(8);
    final id = ascii.decode(res.sublist(0, 4), allowInvalid: true);
    if (id == 'FAIL') {
      final len = ByteData.sublistView(res).getUint32(4, Endian.little);
      final msg = utf8.decode(await readExact(len), allowMalformed: true);
      s.close();
      throw AdbException('Copie refusée : $msg');
    }
    await s.write(header('QUIT', 0));
    s.close();
  }

  void close() {
    if (_closed) return;
    _closed = true;
    for (final s in _streams.values.toList()) {
      s._remoteClosed();
    }
    _streams.clear();
    try {
      _socket?.destroy();
    } catch (_) {}
    if (!_connected.isCompleted) {
      _connected.future.catchError((_) {});
      _connected.completeError(AdbException('Connexion ADB fermée par la TV.'));
    }
    onClosed?.call();
  }
}
