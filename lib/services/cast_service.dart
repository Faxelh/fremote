// Diffusion sur la TV : vidéos, musiques, photos du téléphone et liens web.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../protocol/autres_tv.dart';
import '../protocol/cast.dart';
import 'app_state.dart';
import 'history_store.dart';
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
  Timer? _autoStop;

  /// Arrêt automatique du diaporama (0 = jamais), en minutes.
  int stopAfterMinutes = 0;

  List<CastItem> queue = [];
  int index = 0;
  String playerState = 'IDLE';
  double position = 0;
  double duration = 0;
  bool busy = false;
  String? error;
  bool slideshow = false;
  int slideSeconds = 6;
  bool loop = false;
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
    if (state == 'IDLE' && s['idleReason'] == 'FINISHED' && wasPlaying &&
        current?.kind != MediaKind.photo) {
      if (index < queue.length - 1) {
        next();
      } else if (loop) {
        playAt(0);
      }
    }
  }

  static MediaKind kindOf(String name) {
    final m = mimeFor(name);
    if (m.startsWith('audio')) return MediaKind.audio;
    if (m.startsWith('image')) return MediaKind.photo;
    return MediaKind.video;
  }

  /// [kind] null = deviné d'après chaque fichier (diaporama créatif).
  Future<void> castMedia(List<({File file, String name})> files, MediaKind? kind,
      {int start = 0, bool autoSlides = false, int seconds = 6, bool repeat = false}) async {
    if (files.isEmpty) return;
    busy = true;
    error = null;
    notifyListeners();
    try {
      final items = <CastItem>[];
      for (final f in files) {
        final k = kind ?? kindOf(f.file.path);
        final local = f.file;
        items.add(CastItem(title: f.name, kind: k, file: local));
        unawaited(HistoryStore.instance.add(HistoryEntry(
            title: f.name, kind: k.name, path: local.path, time: DateTime.now())));
      }
      queue = items;
      index = start;
      loop = repeat;
      slideSeconds = seconds;
      _setSlideshow(autoSlides);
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
      unawaited(HistoryStore.instance.add(
          HistoryEntry(title: 'YouTube', kind: 'url', url: u, time: DateTime.now())));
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
      unawaited(HistoryStore.instance.add(HistoryEntry(
          title: name.isEmpty ? u : name, kind: 'url', url: u, time: DateTime.now())));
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

  /// Samsung, LG, Roku et Fire TV ont leur propre lecteur ; les autres passent par Cast.
  Future<AutreTv?> _autreTv() async {
    final app = AppState.instance;
    if (!const {MarqueTv.samsung, MarqueTv.lg, MarqueTv.roku, MarqueTv.fire, MarqueTv.box, MarqueTv.whale}.contains(app.active?.marque)) return null;
    if (!app.connected && !await app.connect()) throw CastException('TV non connectée');
    final c = app.connection;
    return c is AutreTv ? c : null;
  }

  AutreTv? get _directe {
    final c = AppState.instance.connection;
    return _client == null && c is AutreTv && c is! VizioTv ? c : null;
  }

  Future<void> _playCurrent() async {
    final item = current;
    if (item == null) return;
    final autre = await _autreTv();
    final client = autre == null ? await _ensure() : null;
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
    if (autre != null) {
      try {
        await autre.montrer(url, mime, item.title);
      } catch (_) {
        playerState = 'IDLE';
        rethrow;
      }
      // Ces TV ne disent pas où elles en sont : Fremote suit sa propre montre.
      playerState = 'PLAYING';
      _statusAt = DateTime.now();
      notifyListeners();
      return;
    }
    await client!.load(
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
    final autre = _directe;
    if (autre != null) {
      autre.lecteur(playing ? 'pause' : 'lire');
      position = livePosition;
      _statusAt = DateTime.now();
      playerState = playing ? 'PAUSED' : 'PLAYING';
      notifyListeners();
      return;
    }
    if (playing) {
      _client?.pause();
    } else {
      _client?.play();
    }
  }

  void seekTo(double seconds) {
    if (_directe != null) return; // ces TV gardent leur propre barre de lecture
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
    _setSlideshow(!slideshow);
    notifyListeners();
  }

  int _elapsed = 0;

  void armAutoStop(int minutes) {
    stopAfterMinutes = minutes;
    _autoStop?.cancel();
    if (minutes > 0) {
      _autoStop = Timer(Duration(minutes: minutes), stop);
    }
    notifyListeners();
  }

  void _setSlideshow(bool on) {
    slideshow = on;
    _slideshow?.cancel();
    _elapsed = 0;
    if (!on) return;
    _slideshow = Timer.periodic(const Duration(seconds: 1), (_) {
      // Les vidéos passent à la suite toutes seules quand elles sont finies.
      if (current?.kind != MediaKind.photo || busy) return;
      _elapsed++;
      if (_elapsed < slideSeconds) return;
      _elapsed = 0;
      if (index < queue.length - 1) {
        next();
      } else if (loop) {
        playAt(0);
      } else {
        _slideshow?.cancel();
        slideshow = false;
        notifyListeners();
      }
    });
  }

  /// Rejoue une entrée de l'historique ou des favoris.
  Future<bool> replay(HistoryEntry e) async {
    if (e.url != null) return castUrl(e.url!);
    final path = e.path;
    if (path == null || !File(path).existsSync()) {
      error = 'Fichier introuvable : choisis-le de nouveau.';
      notifyListeners();
      return false;
    }
    final kind = MediaKind.values.firstWhere((k) => k.name == e.kind, orElse: () => MediaKind.video);
    queue = [CastItem(title: e.title, kind: kind, file: File(path))];
    index = 0;
    await _safePlay();
    return true;
  }

  /// Arrête la diffusion et ferme le lecteur sur la TV.
  void stop() {
    _poll?.cancel();
    _slideshow?.cancel();
    _autoStop?.cancel();
    slideshow = false;
    if (queue.isNotEmpty) _directe?.lecteur('stop');
    _client?.stopMedia();
    _client?.stopApp();
    _client?.close();
    _client = null;
    playerState = 'IDLE';
    queue = [];
    notifyListeners();
  }
}
