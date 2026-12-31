// Appairage (port 6467) : la TV affiche un code à 6 caractères hexadécimaux.
// Les box plus anciennes parlent la version 1 : messages JSON précédés de leur
// longueur sur 4 octets, et code à 4 caractères. La version est trouvée seule.
import 'dart:async';
import 'dart:convert';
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

/// Rien n'écoute à la porte d'appairage : TV absente, ou sans service de télécommande.
class TvInjoignable extends PairingException {
  TvInjoignable(super.message);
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
  int longueur = 6,
}) {
  final c = code.trim().toUpperCase();
  if (c.length != longueur || !RegExp(r'^[0-9A-F]+$').hasMatch(c)) {
    throw PairingException(longueur == 4
        ? 'Le code doit faire 4 caractères (0-9, A-F)'
        : 'Le code doit faire 6 caractères (0-9, A-F)');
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

/// Messages de la version 1 : longueur sur 4 octets, puis du JSON.
Uint8List trameAncienne(Map<String, Object?> message) {
  final corps = utf8.encode(jsonEncode(message));
  final n = corps.length;
  return Uint8List.fromList([n >> 24 & 255, n >> 16 & 255, n >> 8 & 255, n & 255, ...corps]);
}

class DecodeurAncien {
  final List<int> _tampon = [];

  List<Map<String, dynamic>> add(List<int> morceau) {
    _tampon.addAll(morceau);
    final lus = <Map<String, dynamic>>[];
    while (_tampon.length >= 4) {
      final n = _tampon[0] << 24 | _tampon[1] << 16 | _tampon[2] << 8 | _tampon[3];
      if (n > 65536) throw const FormatException('longueur invalide');
      if (_tampon.length < 4 + n) break;
      final corps = utf8.decode(_tampon.sublist(4, 4 + n), allowMalformed: true);
      _tampon.removeRange(0, 4 + n);
      if (n > 0) lus.add(Map<String, dynamic>.from(jsonDecode(corps) as Map));
    }
    return lus;
  }
}

class PairingSession {
  PairingSession({
    required this.host,
    required this.identity,
    this.port = 6467,
    this.clientName = 'Fremote',
  });

  final String host;
  final int port;
  final ClientIdentity identity;
  final String clientName;

  SecureSocket? _socket;
  final _decoder = FrameDecoder();
  final _queue = StreamController<ProtoMessage>();
  StreamIterator<ProtoMessage>? _iter;

  /// Vrai si la TV parle la version 1 du protocole (anciennes box Android).
  bool ancien = false;
  int get longueurCode => ancien ? 4 : 6;
  bool _jointe = false;
  bool _comprise = false;

  /// Connexion + échanges jusqu'à l'affichage du code sur la TV. Si la TV ne
  /// comprend pas la version 2, on recommence dans l'ancienne version.
  Future<void> start() async {
    try {
      await _demarrer();
    } on PairingException catch (e) {
      if (!_jointe || _comprise) rethrow;
      await close();
      try {
        await _demarrerAncien();
      } catch (_) {
        await close();
        throw e;
      }
    }
  }

  Future<void> _demarrer() async {
    try {
      _socket = await SecureSocket.connect(
        host,
        port,
        context: identity.securityContext(),
        onBadCertificate: (_) => true,
        timeout: const Duration(seconds: 8),
      );
    } on SocketException {
      throw TvInjoignable(
          'Impossible de joindre la TV ($host). Vérifie qu\'elle est allumée et sur le même Wi‑Fi.');
    }
    _jointe = true;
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
    await _expect(_fRequestAck, attente: 8);
    _comprise = true;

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

  // ---------- Version 1 ----------

  StreamIterator<Map<String, dynamic>>? _anciens;

  Future<void> _demarrerAncien() async {
    // La box referme parfois son service un instant après un message inconnu.
    for (var essai = 0; _socket == null; essai++) {
      await Future<void>.delayed(Duration(milliseconds: 400 + 800 * essai));
      try {
        _socket = await SecureSocket.connect(
          host,
          port,
          context: identity.securityContext(),
          onBadCertificate: (_) => true,
          timeout: const Duration(seconds: 6),
        );
      } on IOException {
        if (essai >= 2) rethrow;
      }
    }
    final decodeur = DecodeurAncien();
    final file = StreamController<Map<String, dynamic>>();
    _socket!.listen(
      (data) {
        try {
          decodeur.add(data).forEach(file.add);
        } catch (e) {
          file.addError(e);
        }
      },
      onError: (Object e) => file.addError(e),
      onDone: () => file.close(),
      cancelOnError: true,
    );
    _anciens = StreamIterator(file.stream);

    const hexa = {'symbol_length': 4, 'type': _encodingHex};
    await _echanger(10, {'service_name': 'androidtvremote', 'client_name': clientName}, 11);
    await _echanger(20, {
      'output_encodings': [hexa],
      'input_encodings': [hexa],
      'preferred_role': _roleInput,
    }, 20);
    await _echanger(30, {'encoding': hexa, 'client_role': _roleInput}, 31);
    ancien = true;
  }

  Future<void> _echanger(int type, Map<String, Object?> contenu, int reponse) async {
    _socket!.add(trameAncienne(
        {'protocol_version': 1, 'payload': contenu, 'type': type, 'status': _statusOk}));
    await _socket!.flush();
    var ok = false;
    try {
      ok = await _anciens!.moveNext().timeout(const Duration(seconds: 12));
    } on TimeoutException {
      throw PairingException('La TV ne répond pas.');
    } catch (e) {
      throw PairingException('Erreur de connexion : $e');
    }
    if (!ok) throw PairingException('La TV a fermé la connexion.');
    final m = _anciens!.current;
    final status = m['status'];
    if (status == _statusBadSecret) throw PairingException('Code refusé par la TV.');
    if (status != _statusOk) throw PairingException('Erreur d\'appairage (statut $status).');
    if (m['type'] != reponse) throw PairingException('Réponse inattendue de la TV.');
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
      longueur: longueurCode,
    );
    if (ancien) {
      await _echanger(40, {'secret': base64.encode(secret)}, 41);
      await close();
      return;
    }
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

  Future<ProtoMessage> _expect(int field, {int attente = 20}) async {
    var ok = false;
    try {
      ok = await _iter!.moveNext().timeout(Duration(seconds: attente));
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
