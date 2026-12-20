// Diffusion sur la TV : vidéos, musiques, photos du téléphone et liens web.
import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import '../protocol/cast.dart';
import 'app_state.dart';
import 'media_server.dart';

enum MediaKind { video, audio, photo, url }

class CastItem {
  CastItem({required this.title, required this.kind, this.file, this.url});
  final String title;
  final MediaKind kind;
  final File? file;
  final String? url;
}

class CastService extends ChangeNotifier {
  CastService._();
  static final CastService instance = CastService._();

  CastClient? _client;
  String? _host;
  Timer? _poll;
  Timer? _slideshow;

  List<CastItem> queue = [];
  int index = 0;
  String playerState = 'IDLE';
  double position = 0;
  double duration = 0;
  bool busy = false;
  String? error;
  bool slideshow = false;
  DateTime _statusAt = DateTime.now();

  CastItem? get current => queue.isEmpty ? null : queue[index.clamp(0, queue.length - 1).toInt()];
  bool get playing => playerState == 'PLAYING' || playerState == 'BUFFERING';

  /// Position estimée entre deux mises à jour de la TV.
  double get livePosition {
    if (playerState != 'PLAYING') return position;
    final dt = DateTime.now().difference(_statusAt).inMilliseconds / 1000;
    final p = position + dt;
    return duration > 0 ? p.clamp(0, duration).toDouble() : p;
  }

  String _tvHost() {
    final tv = AppState.instance.active;
    if (tv == null) throw CastException('Choisis d\'abord une TV.');
    return tv.host;
  }

  Future<CastClient> _ensure() async {
    final host = _tvHost();
    final c = _client;
    if (c != null && c.isOpen && _host == host && c.transportId != null) return c;
    c?.close();
    final client = CastClient(host);
    client.onMediaStatus = _onStatus;
    client.onClosed = () {
      if (_client == client) {
        _client = null;
        playerState = 'IDLE';
        notifyListeners();
      }
    };
    await client.connect();
    await client.launchMediaReceiver();
    _client = client;
    _host = host;
    return client;
  }

  void _onStatus(Map<String, dynamic> s) {
    final state = s['playerState'] as String? ?? playerState;
    final wasPlaying = playerState == 'PLAYING';
    playerState = state;
    final t = s['currentTime'];
    if (t is num) position = t.toDouble();
    final media = s['media'];
    if (media is Map && media['duration'] is num) {
      duration = (media['duration'] as num).toDouble();
    }
    _statusAt = DateTime.now();
    notifyListeners();
    // Enchaîne automatiquement le morceau / la vidéo suivante.
    if (state == 'IDLE' && s['idleReason'] == 'FINISHED' && wasPlaying) {
      if (index < queue.length - 1 && current?.kind != MediaKind.photo) next();
    }
  }

  Future<void> castFiles(List<PlatformFile> files, MediaKind kind, {int start = 0}) async {
    if (files.isEmpty) return;
    busy = true;
    error = null;
    notifyListeners();
    try {
      final items = <CastItem>[];
      for (final f in files) {
        items.add(CastItem(title: f.name, kind: kind, file: await localCopy(f)));
      }
      queue = items;
      index = start;
      await _playCurrent();
    } catch (e) {
      error = '$e';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// Lien web : les liens YouTube s'ouvrent dans l'app YouTube de la TV,
  /// les autres (mp4, m3u8, mp3…) dans le lecteur Cast.
  Future<bool> castUrl(String url) async {
    final u = url.trim();
    if (u.contains('youtube.com') || u.contains('youtu.be')) {
      await AppState.instance.launch(u);
      return false;
    }
    busy = true;
    error = null;
    notifyListeners();
    try {
      final name = Uri.tryParse(u)?.pathSegments.lastOrNull ?? u;
      final mime = mimeFor(name);
      final kind = mime.startsWith('audio')
          ? MediaKind.audio
          : mime.startsWith('image')
              ? MediaKind.photo
              : MediaKind.url;
      queue = [CastItem(title: name.isEmpty ? u : name, kind: kind, url: u)];
      index = 0;
      await _playCurrent();
      return true;
    } catch (e) {
      error = '$e';
      return true;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> _playCurrent() async {
    final item = current;
    if (item == null) return;
    final client = await _ensure();
    String url;
    String mime;
    if (item.file != null) {
      url = await MediaServer.instance.publish(item.file!, tvHost: _tvHost());
      mime = mimeFor(item.file!.path);
    } else {
      url = item.url!;
      mime = mimeFor(Uri.tryParse(url)?.path ?? url);
      if (mime == 'application/octet-stream') mime = 'video/mp4';
    }
    if (mime == 'application/octet-stream') {
      mime = switch (item.kind) {
        MediaKind.audio => 'audio/mpeg',
        MediaKind.photo => 'image/jpeg',
        _ => 'video/mp4',
      };
    }
    position = 0;
    duration = 0;
    playerState = 'BUFFERING';
    notifyListeners();
    await client.load(
      url: url,
      contentType: mime,
      title: item.title,
      streamType: mime == 'application/x-mpegURL' ? 'LIVE' : 'BUFFERED',
    );
    _startPolling();
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) {
      _client?.refreshStatus().catchError((Object _) {});
    });
  }

  void togglePlay() {
    if (playing) {
      _client?.pause();
    } else {
      _client?.play();
    }
  }

  void seekTo(double seconds) {
    position = seconds;
    _statusAt = DateTime.now();
    _client?.seek(seconds);
    notifyListeners();
  }

  void skip(double delta) {
    final target = (livePosition + delta).clamp(0, duration > 0 ? duration : 1e9).toDouble();
    seekTo(target);
  }

  Future<void> next() async {
    if (index >= queue.length - 1) return;
    index++;
    await _safePlay();
  }

  Future<void> previous() async {
    if (index <= 0) return;
    index--;
    await _safePlay();
  }

  Future<void> playAt(int i) async {
    if (i < 0 || i >= queue.length) return;
    index = i;
    await _safePlay();
  }

  Future<void> _safePlay() async {
    error = null;
    try {
      await _playCurrent();
    } catch (e) {
      error = '$e';
    }
    notifyListeners();
  }

  void toggleSlideshow() {
    slideshow = !slideshow;
    _slideshow?.cancel();
    if (slideshow) {
      _slideshow = Timer.periodic(const Duration(seconds: 6), (_) {
        if (index < queue.length - 1) {
          next();
        } else {
          playAt(0);
        }
      });
    }
    notifyListeners();
  }

  /// Arrête la diffusion et ferme le lecteur sur la TV.
  void stop() {
    _poll?.cancel();
    _slideshow?.cancel();
    slideshow = false;
    _client?.stopMedia();
    _client?.stopApp();
    _client?.close();
    _client = null;
    playerState = 'IDLE';
    queue = [];
    notifyListeners();
  }
}
