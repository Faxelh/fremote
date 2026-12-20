// Client Google Cast (CASTV2) minimal : la Google TV embarque un Chromecast
// (port 8009). On lance le lecteur multimédia par défaut et on lui envoie
// des liens (fichiers servis par le téléphone, ou URL web).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'proto.dart';

class CastException implements Exception {
  CastException(this.message);
  final String message;
  @override
  String toString() => message;
}

class CastClient {
  CastClient(this.host, {this.port = 8009});

  static const defaultMediaReceiver = 'CC1AD845';
  static const _nsConnection = 'urn:x-cast:com.google.cast.tp.connection';
  static const _nsHeartbeat = 'urn:x-cast:com.google.cast.tp.heartbeat';
  static const _nsReceiver = 'urn:x-cast:com.google.cast.receiver';
  static const _nsMedia = 'urn:x-cast:com.google.cast.media';
  static const _sender = 'sender-fremote';

  final String host;
  final int port;

  SecureSocket? _socket;
  final List<int> _buf = [];
  int _requestId = 1;
  final Map<int, Completer<Map<String, dynamic>>> _pending = {};
  Timer? _heartbeat;
  bool _closed = false;

  String? transportId;
  String? sessionId;
  int? mediaSessionId;

  void Function(Map<String, dynamic> status)? onMediaStatus;
  void Function()? onClosed;

  bool get isOpen => !_closed && _socket != null;

  Future<void> connect() async {
    try {
      _socket = await SecureSocket.connect(
        host,
        port,
        onBadCertificate: (_) => true,
        timeout: const Duration(seconds: 6),
      );
    } on SocketException {
      throw CastException(
          'La fonction Cast de la TV ne répond pas (port 8009). Vérifie que « Chromecast intégré » est actif.');
    }
    _socket!.listen(
      _onData,
      onError: (Object _) => close(),
      onDone: close,
      cancelOnError: true,
    );
    _send(_nsConnection, 'receiver-0', {'type': 'CONNECT'});
    _heartbeat = Timer.periodic(const Duration(seconds: 5), (_) {
      _send(_nsHeartbeat, 'receiver-0', {'type': 'PING'});
    });
  }

  /// Lance (ou rejoint) le lecteur multimédia par défaut.
  Future<void> launchMediaReceiver() async {
    var status = await _request(_nsReceiver, 'receiver-0',
        {'type': 'LAUNCH', 'appId': defaultMediaReceiver});
    for (var i = 0; i < 10 && !_findApp(status); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 700));
      status = await _request(_nsReceiver, 'receiver-0', {'type': 'GET_STATUS'});
    }
    if (transportId == null) {
      throw CastException('Impossible de lancer le lecteur sur la TV.');
    }
    _send(_nsConnection, transportId!, {'type': 'CONNECT'});
  }

  bool _findApp(Map<String, dynamic> msg) {
    final apps = (msg['status'] as Map?)?['applications'] as List?;
    if (apps == null) return false;
    for (final a in apps) {
      if (a is Map && a['appId'] == defaultMediaReceiver) {
        transportId = a['transportId'] as String?;
        sessionId = a['sessionId'] as String?;
        return transportId != null;
      }
    }
    transportId = null;
    sessionId = null;
    return false;
  }

  Future<Map<String, dynamic>> load({
    required String url,
    required String contentType,
    required String title,
    String streamType = 'BUFFERED',
  }) async {
    final media = {
      'contentId': url,
      'contentType': contentType,
      'streamType': streamType,
      'metadata': {'metadataType': 0, 'title': title},
    };
    final res = await _request(_nsMedia, transportId!, {
      'type': 'LOAD',
      'media': media,
      'autoplay': true,
      'currentTime': 0,
    });
    final type = res['type'];
    if (type == 'LOAD_FAILED' || type == 'LOAD_CANCELLED' || type == 'INVALID_REQUEST') {
      throw CastException('La TV n\'a pas pu lire ce fichier (format non pris en charge ?).');
    }
    _readMediaStatus(res);
    return res;
  }

  void play() => _mediaCommand('PLAY');
  void pause() => _mediaCommand('PAUSE');
  void stopMedia() => _mediaCommand('STOP');
  void seek(double seconds) => _mediaCommand('SEEK', {'currentTime': seconds});

  Future<void> refreshStatus() async {
    if (transportId == null) return;
    final res = await _request(_nsMedia, transportId!, {'type': 'GET_STATUS'});
    _readMediaStatus(res);
  }

  /// Ferme le lecteur sur la TV.
  void stopApp() {
    if (sessionId != null) {
      _send(_nsReceiver, 'receiver-0', {
        'type': 'STOP',
        'sessionId': sessionId,
        'requestId': _requestId++,
      });
    }
  }

  void _mediaCommand(String type, [Map<String, dynamic> extra = const {}]) {
    final id = mediaSessionId;
    final dest = transportId;
    if (id == null || dest == null) return;
    _send(_nsMedia, dest, {
      'type': type,
      'mediaSessionId': id,
      'requestId': _requestId++,
      ...extra,
    });
  }

  void _readMediaStatus(Map<String, dynamic> msg) {
    if (msg['type'] != 'MEDIA_STATUS') return;
    final list = msg['status'] as List?;
    if (list == null || list.isEmpty) {
      onMediaStatus?.call({'playerState': 'IDLE'});
      return;
    }
    final s = Map<String, dynamic>.from(list.first as Map);
    final id = s['mediaSessionId'];
    if (id is int) mediaSessionId = id;
    onMediaStatus?.call(s);
  }

  Future<Map<String, dynamic>> _request(
      String ns, String dest, Map<String, dynamic> payload) {
    final id = _requestId++;
    final c = Completer<Map<String, dynamic>>();
    _pending[id] = c;
    _send(ns, dest, {...payload, 'requestId': id});
    return c.future.timeout(const Duration(seconds: 20), onTimeout: () {
      _pending.remove(id);
      throw CastException('La TV ne répond pas.');
    });
  }

  void _send(String ns, String dest, Map<String, dynamic> payload) {
    if (_closed || _socket == null) return;
    final msg = ProtoWriter()
      ..int32(1, 0)
      ..string(2, _sender)
      ..string(3, dest)
      ..string(4, ns)
      ..int32(5, 0)
      ..string(6, jsonEncode(payload));
    final body = msg.toBytes();
    final header = ByteData(4)..setUint32(0, body.length);
    try {
      _socket!.add(header.buffer.asUint8List());
      _socket!.add(body);
    } catch (_) {
      close();
    }
  }

  void _onData(List<int> data) {
    _buf.addAll(data);
    while (_buf.length >= 4) {
      final len = (_buf[0] << 24) | (_buf[1] << 16) | (_buf[2] << 8) | _buf[3];
      if (_buf.length < 4 + len) break;
      final raw = Uint8List.fromList(_buf.sublist(4, 4 + len));
      _buf.removeRange(0, 4 + len);
      try {
        _handle(ProtoMessage.parse(raw));
      } catch (_) {}
    }
  }

  void _handle(ProtoMessage m) {
    final ns = m.strOf(4);
    final source = m.strOf(2);
    final text = m.strOf(6);
    if (text.isEmpty) return;
    final decoded = jsonDecode(text);
    if (decoded is! Map) return;
    final payload = Map<String, dynamic>.from(decoded);
    final type = payload['type'];

    if (ns == _nsHeartbeat && type == 'PING') {
      _send(_nsHeartbeat, source, {'type': 'PONG'});
      return;
    }
    if (ns == _nsConnection && type == 'CLOSE' && source == transportId) {
      transportId = null;
      mediaSessionId = null;
      onMediaStatus?.call({'playerState': 'IDLE', 'idleReason': 'CLOSED'});
      return;
    }
    final rid = payload['requestId'];
    if (rid is int && rid != 0) {
      final c = _pending.remove(rid);
      if (c != null && !c.isCompleted) {
        c.complete(payload);
        return;
      }
    }
    if (ns == _nsMedia) _readMediaStatus(payload);
    if (ns == _nsReceiver && type == 'RECEIVER_STATUS') {
      final had = transportId;
      _findApp(payload);
      if (had != null && transportId == null) mediaSessionId = null;
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _heartbeat?.cancel();
    for (final c in _pending.values) {
      if (!c.isCompleted) c.completeError(CastException('Connexion Cast fermée.'));
    }
    _pending.clear();
    try {
      _socket?.destroy();
    } catch (_) {}
    onClosed?.call();
  }
}
