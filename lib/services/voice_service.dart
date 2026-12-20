// Assistant vocal : le micro du téléphone est envoyé à la TV
// (PCM 16 bits mono 8 kHz), comme le bouton micro de la vraie télécommande.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:record/record.dart';

import 'app_state.dart';

class VoiceService extends ChangeNotifier {
  VoiceService._();
  static final VoiceService instance = VoiceService._();

  final AudioRecorder _rec = AudioRecorder();
  bool listening = false;
  bool starting = false;
  String? error;
  int? _session;
  StreamSubscription<Uint8List>? _sub;
  final List<int> _raw = [];
  final BytesBuilder _out = BytesBuilder();
  Timer? _auto;

  Future<void> toggle() => listening ? stop() : start();

  Future<void> start() async {
    if (listening || starting) return;
    starting = true;
    error = null;
    notifyListeners();
    try {
      final app = AppState.instance;
      if (!await app.connect()) throw StateError('TV non connectée');
      final conn = app.connection!;
      if (!await _rec.hasPermission()) {
        throw StateError('Autorise l\'accès au micro pour parler à l\'Assistant.');
      }
      try {
        _session = await conn.startVoice();
      } catch (_) {
        throw StateError('L\'Assistant vocal ne répond pas sur cette TV.');
      }
      final stream = await _rec.startStream(const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
      ));
      _raw.clear();
      _out.clear();
      _sub = stream.listen((data) {
        _raw.addAll(data);
        final usable = _raw.length - (_raw.length % 4);
        final bd = ByteData.sublistView(Uint8List.fromList(_raw.sublist(0, usable)));
        // 16 kHz -> 8 kHz : moyenne de deux échantillons.
        for (var i = 0; i + 3 < usable; i += 4) {
          final a = bd.getInt16(i, Endian.little);
          final b = bd.getInt16(i + 2, Endian.little);
          final v = (a + b) ~/ 2;
          _out.add([v & 0xff, (v >> 8) & 0xff]);
        }
        _raw.removeRange(0, usable);
        if (_out.length >= 8192 && _session != null) {
          app.connection?.sendVoice(_session!, _out.takeBytes());
        }
      });
      listening = true;
      _auto = Timer(const Duration(seconds: 10), stop);
    } catch (e) {
      error = e is StateError ? e.message : '$e';
      _session = null;
    } finally {
      starting = false;
      notifyListeners();
    }
  }

  Future<void> stop() async {
    if (!listening) return;
    _auto?.cancel();
    listening = false;
    notifyListeners();
    try {
      await _rec.stop();
    } catch (_) {}
    await _sub?.cancel();
    _sub = null;
    final conn = AppState.instance.connection;
    final id = _session;
    if (conn != null && id != null) {
      if (_out.length > 0) conn.sendVoice(id, _out.takeBytes());
      conn.endVoice(id);
    }
    _session = null;
  }
}
