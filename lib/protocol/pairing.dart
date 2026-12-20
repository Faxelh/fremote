// Appairage (port 6467) : la TV affiche un code à 6 caractères hexadécimaux.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import 'der.dart';
import 'identity.dart';
import 'proto.dart';

class PairingException implements Exception {
  PairingException(this.message);
  final String message;
  @override
  String toString() => message;
}

// Numéros de champs de PairingMessage (polo.proto)
const _fProtocolVersion = 1;
const _fStatus = 2;
const _fRequest = 10;
const _fRequestAck = 11;
const _fOption = 20;
const _fConfiguration = 30;
const _fConfigurationAck = 31;
const _fSecret = 40;
const _fSecretAck = 41;

const _statusOk = 200;
const _statusBadSecret = 402;
const _encodingHex = 3;
const _roleInput = 1;

Uint8List _exponentBytes(BigInt e) {
  var hex = '0${e.toRadixString(16)}';
  if (hex.length.isOdd) hex = '0$hex';
  return hexToBytes(hex);
}

/// Calcule le secret attendu par la TV à partir des deux clés publiques
/// et du code affiché. Lève [PairingException] si le code est faux.
Uint8List computePairingSecret({
  required BigInt clientModulus,
  required BigInt clientExponent,
  required BigInt serverModulus,
  required BigInt serverExponent,
  required String code,
}) {
  final c = code.trim().toUpperCase();
  if (!RegExp(r'^[0-9A-F]{6}$').hasMatch(c)) {
    throw PairingException('Le code doit faire 6 caractères (0-9, A-F)');
  }
  final b = BytesBuilder()
    ..add(bigIntToBytes(clientModulus))
    ..add(_exponentBytes(clientExponent))
    ..add(bigIntToBytes(serverModulus))
    ..add(_exponentBytes(serverExponent))
    ..add(hexToBytes(c.substring(2)));
  final hash = SHA256Digest().process(b.toBytes());
  if (hash[0] != int.parse(c.substring(0, 2), radix: 16)) {
    throw PairingException('Code incorrect, vérifie ce qui est affiché sur la TV');
  }
  return hash;
}

class PairingSession {
  PairingSession({
    required this.host,
    required this.identity,
    this.port = 6467,
    this.clientName = 'FRemote',
  });

  final String host;
  final int port;
  final ClientIdentity identity;
  final String clientName;

  SecureSocket? _socket;
  final _decoder = FrameDecoder();
  final _queue = StreamController<ProtoMessage>();
  StreamIterator<ProtoMessage>? _iter;

  /// Connexion + échanges jusqu'à l'affichage du code sur la TV.
  Future<void> start() async {
    try {
      _socket = await SecureSocket.connect(
        host,
        port,
        context: identity.securityContext(),
        onBadCertificate: (_) => true,
        timeout: const Duration(seconds: 8),
      );
    } on SocketException {
      throw PairingException(
          'Impossible de joindre la TV ($host). Vérifie qu\'elle est allumée et sur le même Wi‑Fi.');
    }
    _socket!.listen(
      (data) {
        try {
          for (final raw in _decoder.add(data)) {
            _queue.add(ProtoMessage.parse(raw));
          }
        } catch (e) {
          _queue.addError(e);
        }
      },
      onError: (Object e) => _queue.addError(e),
      onDone: () => _queue.close(),
      cancelOnError: true,
    );
    _iter = StreamIterator(_queue.stream);

    await _send(ProtoWriter()
      ..message(
          _fRequest,
          ProtoWriter()
            ..string(1, 'atvremote')
            ..string(2, clientName)));
    await _expect(_fRequestAck);

    final encoding = ProtoWriter()
      ..int32(1, _encodingHex)
      ..int32(2, 6);
    await _send(ProtoWriter()
      ..message(
          _fOption,
          ProtoWriter()
            ..message(1, encoding)
            ..int32(3, _roleInput)));
    await _expect(_fOption);

    await _send(ProtoWriter()
      ..message(
          _fConfiguration,
          ProtoWriter()
            ..message(1, encoding)
            ..int32(2, _roleInput)));
    await _expect(_fConfigurationAck);
  }

  /// Envoie le code tapé par l'utilisateur.
  Future<void> submitCode(String code) async {
    final socket = _socket;
    final peer = socket?.peerCertificate;
    if (socket == null || peer == null) {
      throw PairingException('Connexion d\'appairage fermée, recommence.');
    }
    final server = rsaPublicKeyFromCertDer(peer.der);
    final client = rsaPublicKeyFromCertDer(fromPem(identity.certPem));
    final secret = computePairingSecret(
      clientModulus: client.modulus,
      clientExponent: client.exponent,
      serverModulus: server.modulus,
      serverExponent: server.exponent,
      code: code,
    );
    await _send(ProtoWriter()..message(_fSecret, ProtoWriter()..bytes(1, secret)));
    await _expect(_fSecretAck);
    await close();
  }

  Future<void> _send(ProtoWriter body) async {
    final msg = ProtoWriter()
      ..int32(_fProtocolVersion, 2)
      ..int32(_fStatus, _statusOk);
    final bytes = BytesBuilder()
      ..add(msg.toBytes())
      ..add(body.toBytes());
    _socket!.add(frame(bytes.toBytes()));
    await _socket!.flush();
  }

  Future<ProtoMessage> _expect(int field) async {
    var ok = false;
    try {
      ok = await _iter!.moveNext().timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw PairingException('La TV ne répond pas.');
    } catch (e) {
      throw PairingException('Erreur de connexion : $e');
    }
    if (!ok) throw PairingException('La TV a fermé la connexion.');
    final m = _iter!.current;
    final status = m.intOf(_fStatus);
    if (status == _statusBadSecret) {
      throw PairingException('Code refusé par la TV.');
    }
    if (status != _statusOk) {
      throw PairingException('Erreur d\'appairage (statut $status).');
    }
    if (!m.has(field)) throw PairingException('Réponse inattendue de la TV.');
    return m;
  }

  Future<void> close() async {
    try {
      _socket?.destroy();
    } catch (_) {}
    _socket = null;
  }
}
