// Session de contrôle (port 6466) : touches, texte, volume, lancement d'apps.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'identity.dart';
import 'keycodes.dart';
import 'proto.dart';

// Numéros de champs de RemoteMessage (remotemessage.proto)
const _fConfigure = 1;
const _fSetActive = 2;
const _fError = 3;
const _fPingRequest = 8;
const _fPingResponse = 9;
const _fKeyInject = 10;
const _fImeKeyInject = 20;
const _fImeBatchEdit = 21;
const _fImeShowRequest = 22;
const _fVoiceBegin = 30;
const _fVoicePayload = 31;
const _fVoiceEnd = 32;
const _fStart = 40;
const _fSetVolumeLevel = 50;
const _fAppLink = 90;

class RemoteConnection {
  RemoteConnection({
    required this.host,
    required this.identity,
    this.port = 6466,
  });

  /// PING | KEY | IME | POWER | VOLUME | APP_LINK (la voix passe par l'Assistant Fremote)
  static const features = 1 | 2 | 4 | 32 | 64 | 512;
  static const _voiceFeature = 8;

  /// Nom affiché par la TV pour ce téléphone.
  String deviceName = 'Fremote';
  Completer<int>? _voiceBegin;

  final String host;
  final int port;
  final ClientIdentity identity;

  void Function()? onChanged;
  void Function(Object error)? onClosed;
  void Function()? onImeRequest;

  bool? isOn;
  String currentApp = '';
  int volume = 0;
  int volumeMax = 0;
  bool muted = false;

  /// Texte du champ de saisie actif sur la TV (synchronisé).
  String fieldText = '';
  String fieldLabel = '';
  /// Un champ de saisie est-il ouvert sur la TV, là, maintenant ? Sans lui, Entrée valide ce qui est
  /// sélectionné à l'écran : une recherche tapée sur l'accueil ouvrait l'app en surbrillance.
  bool champOuvert = false;
  int _imeCounter = 0;
  int _fieldCounter = 0;
  bool _hasImeCounter = false;
  bool _hasFieldCounter = false;
  int _activeFeatures = features;

  SecureSocket? _socket;
  final _decoder = FrameDecoder();
  final _ready = Completer<void>();
  Timer? _watchdog;
  DateTime _lastSeen = DateTime.now();
  bool _closed = false;

  Future<void> connect() async {
    _socket = await SecureSocket.connect(
      host,
      port,
      context: identity.securityContext(),
      onBadCertificate: (_) => true,
      timeout: const Duration(seconds: 6),
    );
    _socket!.listen(
      _onData,
      onError: (Object e) => _fail(e),
      onDone: () => _fail(const SocketException('Connexion fermée par la TV')),
      cancelOnError: true,
    );
    _ouverte();
    if (_surveillee) _watchdog = Timer.periodic(const Duration(seconds: 5), (_) {
      if (DateTime.now().difference(_lastSeen) > const Duration(seconds: 20)) {
        _fail(TimeoutException('Plus de réponse de la TV'));
      }
    });
    await _ready.future.timeout(const Duration(seconds: 8));
  }

  /// La version 2 parle en premier ; la version 1 attend notre présentation.
  void _ouverte() {}
  bool get _surveillee => true;

  void _onData(List<int> data) {
    _lastSeen = DateTime.now();
    try {
      for (final raw in _decoder.add(data)) {
        _handle(ProtoMessage.parse(raw));
      }
    } catch (e) {
      _fail(e);
    }
  }

  void _handle(ProtoMessage m) {
    if (m.has(_fConfigure)) {
      final supported = m.msg(_fConfigure)!.intOf(1);
      if (supported != 0) _activeFeatures = features & supported;
      final device = ProtoWriter()
        ..string(1, deviceName)
        ..string(2, 'Faxel')
        ..int32(3, 1)
        ..string(4, '1')
        ..string(5, 'atvremote')
        ..string(6, '1.0.0');
      _send(ProtoWriter()
        ..message(
            _fConfigure,
            ProtoWriter()
              ..int32(1, _activeFeatures)
              ..message(2, device)));
    } else if (m.has(_fSetActive)) {
      _send(ProtoWriter()..message(_fSetActive, ProtoWriter()..int32(1, _activeFeatures)));
      if (!_ready.isCompleted) _ready.complete();
    } else if (m.has(_fPingRequest)) {
      final v = m.msg(_fPingRequest)!.intOf(1);
      _send(ProtoWriter()..message(_fPingResponse, ProtoWriter()..int32(1, v)));
    } else if (m.has(_fImeKeyInject)) {
      final inject = m.msg(_fImeKeyInject)!;
      final app = inject.msg(1);
      final pkg = app?.strOf(12) ?? '';
      // Le service de la télécommande lui-même n'est pas une app ouverte.
      if (pkg.isNotEmpty && pkg != 'com.google.android.tv.remote.service') currentApp = pkg;
      _imeCounter = app?.intOf(1) ?? 0;
      final status = inject.msg(2);
      _fieldCounter = status?.intOf(1) ?? 0;
      champOuvert = _fieldCounter != 0;
      if (status != null) {
        fieldText = status.strOf(2);
        final label = status.strOf(6);
        if (label.isNotEmpty) fieldLabel = label;
      }
      _hasImeCounter = _imeCounter != 0;
      _hasFieldCounter = _fieldCounter != 0;
      onChanged?.call();
    } else if (m.has(_fImeBatchEdit)) {
      final b = m.msg(_fImeBatchEdit)!;
      if (!_hasImeCounter) _imeCounter = b.intOf(1);
      if (!_hasFieldCounter) _fieldCounter = b.intOf(2);
      final edits = b.msgs(3);
      if (edits.isNotEmpty) {
        final obj = edits.last.msg(2);
        if (obj != null) {
          fieldText = obj.strOf(3);
          onChanged?.call();
        }
      }
    } else if (m.has(_fImeShowRequest)) {
      final status = m.msg(_fImeShowRequest)!.msg(2);
      if (status != null) {
        _fieldCounter = status.intOf(1);
        _hasFieldCounter = true;
        champOuvert = true;
        fieldText = status.strOf(2);
        final label = status.strOf(6);
        if (label.isNotEmpty) fieldLabel = label;
      }
      onImeRequest?.call();
    } else if (m.has(_fVoiceBegin)) {
      final id = m.msg(_fVoiceBegin)!.intOf(1);
      final c = _voiceBegin;
      if (c != null && !c.isCompleted) c.complete(id);
    } else if (m.has(_fStart)) {
      isOn = m.msg(_fStart)!.intOf(1) == 1;
      onChanged?.call();
    } else if (m.has(_fSetVolumeLevel)) {
      final v = m.msg(_fSetVolumeLevel)!;
      volumeMax = v.intOf(6);
      volume = v.intOf(7);
      muted = v.intOf(8) == 1;
      onChanged?.call();
    } else if (m.has(_fError)) {
      // La TV signale une erreur sur le dernier message : on l'ignore.
    }
  }

  void _send(ProtoWriter msg) {
    if (_closed) return;
    try {
      _socket?.add(frame(msg.toBytes()));
    } catch (e) {
      _fail(e);
    }
  }

  void sendKey(int keyCode, {int direction = KeyDirection.short}) {
    // Ces touches quittent le champ ; la TV en annoncera un autre s'il y en a un.
    if (keyCode == TvKey.home || keyCode == TvKey.back || keyCode == TvKey.power) champOuvert = false;
    _send(ProtoWriter()
      ..message(
          _fKeyInject,
          ProtoWriter()
            ..int32(1, keyCode)
            ..int32(2, direction)));
  }

  /// Écrit du texte dans le champ actif de la TV (recherche, identifiants…).
  void sendText(String text) {
    if (text.isEmpty) return;
    final value = ProtoWriter()
      ..int32(1, text.length)
      ..int32(2, text.length)
      ..string(3, text);
    final edit = ProtoWriter()
      ..int32(1, 1)
      ..message(2, value);
    _send(ProtoWriter()
      ..message(
          _fImeBatchEdit,
          ProtoWriter()
            ..int32(1, _imeCounter)
            ..int32(2, _fieldCounter)
            ..message(3, edit)));
  }

  /// La TV a signalé un champ de saisie : le texte peut passer par la saisie (IME).
  bool get imeReady => _hasImeCounter || _hasFieldCounter;

  bool get voiceSupported => (_activeFeatures & _voiceFeature) != 0;

  /// Démarre une session vocale (Assistant) : la TV se met à écouter.
  Future<int> startVoice() async {
    if (!voiceSupported) throw StateError('voix non prise en charge');
    final c = Completer<int>();
    _voiceBegin = c;
    sendKey(TvKey.search);
    final id = await c.future.timeout(const Duration(seconds: 3));
    _voiceBegin = null;
    _send(ProtoWriter()..message(_fVoiceBegin, ProtoWriter()..int32(1, id)));
    return id;
  }

  /// Audio PCM 16 bits, mono, 8 kHz.
  void sendVoice(int sessionId, List<int> pcm) {
    const maxChunk = 20 * 1024;
    const minChunk = 8 * 1024;
    for (var i = 0; i < pcm.length; i += maxChunk) {
      var part = pcm.sublist(i, (i + maxChunk).clamp(0, pcm.length).toInt());
      if (part.length < minChunk) part = [...part, ...List.filled(minChunk - part.length, 0)];
      _send(ProtoWriter()
        ..message(
            _fVoicePayload,
            ProtoWriter()
              ..int32(1, sessionId)
              ..bytes(2, part)));
    }
  }

  void endVoice(int sessionId) {
    _send(ProtoWriter()..message(_fVoiceEnd, ProtoWriter()..int32(1, sessionId)));
  }

  /// Ouvre une app via un lien (ex. https://www.youtube.com).
  void launch(String link) {
    _send(ProtoWriter()..message(_fAppLink, ProtoWriter()..string(1, link)));
  }

  void _fail(Object error) {
    if (_closed) return;
    _closed = true;
    _watchdog?.cancel();
    try {
      _socket?.destroy();
    } catch (_) {}
    if (!_ready.isCompleted) {
      _ready.completeError(error);
    } else {
      onClosed?.call(error);
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _watchdog?.cancel();
    try {
      _socket?.destroy();
    } catch (_) {}
    if (!_ready.isCompleted) {
      // Évite une erreur non gérée si personne n'attend.
      _ready.future.catchError((_) {});
      _ready.completeError(StateError('fermé'));
    }
  }
}

/// Version 1 du protocole (anciennes box Android TV) : messages de la forme
/// [1, type, longueur sur 2 octets, contenu]. La box ne dit ni son volume, ni
/// l'application ouverte, ni s'il y a un champ de texte : on écrit en touches.
class AncienneConnexion extends RemoteConnection {
  AncienneConnexion({required super.host, required super.identity, super.port});

  static const _present = [
    1, 0, 0, 21, 0, 0, 0, 1, 0, 0, 0, 1, 32, 3, 0, 0, 0, 0, 0, 0, 4, 116, 101, 115, 116, //
  ];
  final List<int> _tampon = [];
  int _compteur = 0;

  static List<int> _entier(int v) => [v >> 24 & 255, v >> 16 & 255, v >> 8 & 255, v & 255];

  /// Une touche enfoncée (0) ou relâchée (1).
  static List<int> touche(int compteur, int action, int code) =>
      [1, 2, 0, 16, 0, 0, 0, 0, ..._entier(compteur), ..._entier(action), ..._entier(code)];

  /// Ouvre un lien : Android en fait une demande « afficher ceci ».
  static List<int> lien(String adresse) {
    final t = utf8.encode('intent:$adresse#Intent;action=android.intent.action.VIEW;end');
    return [1, 16, t.length >> 8 & 255, t.length & 255, ...t];
  }

  @override
  bool get _surveillee => false;

  @override
  void _ouverte() => _ecrire(_present);

  void _ecrire(List<int> octets) {
    if (_closed) return;
    try {
      _socket?.add(octets);
    } catch (e) {
      _fail(e);
    }
  }

  @override
  void _onData(List<int> data) {
    _tampon.addAll(data);
    while (_tampon.length >= 4) {
      if (_tampon[0] != 1) {
        _fail(const FormatException('message inconnu'));
        return;
      }
      final n = _tampon[2] << 8 | _tampon[3];
      if (_tampon.length < 4 + n) return;
      final type = _tampon[1];
      _tampon.removeRange(0, 4 + n);
      if (type == 20) {
        _ecrire(const [1, 21, 0, 0]);
      } else if (type == 7) {
        // Deux autres messages suivent d'habitude ; on ne les attend pas pour toujours.
        Timer(const Duration(milliseconds: 500), _prete);
      } else if (type == 36 || type == 38) {
        _prete();
      }
    }
  }

  void _prete() {
    if (!_closed && !_ready.isCompleted) _ready.complete();
  }

  @override
  void sendKey(int keyCode, {int direction = KeyDirection.short}) {
    if (direction != KeyDirection.endLong) _ecrire(touche(_compteur++, 0, keyCode));
    if (direction != KeyDirection.startLong) _ecrire(touche(_compteur++, 1, keyCode));
  }

  @override
  void sendText(String text) {
    var i = 0;
    for (final rune in text.toLowerCase().runes) {
      final code = TvKey.forChar(String.fromCharCode(rune));
      if (code != null) Timer(Duration(milliseconds: 30 * i++), () => sendKey(code));
    }
  }

  @override
  bool get imeReady => false;

  @override
  bool get voiceSupported => false;

  @override
  void launch(String link) => _ecrire(lien(link));
}
