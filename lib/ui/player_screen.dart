import 'dart:async';

import 'package:flutter/material.dart' hide Text;

import '../protocol/keycodes.dart';
import '../services/app_state.dart';
import '../services/cast_service.dart';
import 'i18n_text.dart';
import '../services/i18n.dart';
import 'palette.dart';

String _fmt(double s) {
  final t = s.isFinite ? s.round() : 0;
  final h = t ~/ 3600;
  final m = (t % 3600) ~/ 60;
  final sec = (t % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$sec' : '$m:$sec';
}

/// Lecteur : contrôle de ce qui est diffusé sur la TV.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  final cast = CastService.instance;
  Timer? _tick;
  double? _dragging;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted && cast.playing) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: cast,
      builder: (context, _) {
        final item = cast.current;
        final isPhoto = item?.kind == MediaKind.photo;
        final scheme = Theme.of(context).colorScheme;
        final tvName = AppState.instance.active?.name ?? 'TV';
        final pos = _dragging ?? cast.livePosition;
        final icon = switch (item?.kind) {
          MediaKind.audio => Icons.music_note,
          MediaKind.photo => Icons.photo,
          _ => Icons.movie,
        };
        return Scaffold(
          appBar: AppBar(
            title: const Text('Lecture sur la TV'),
            actions: [
              IconButton(
                tooltip: tr('Arrêter la diffusion'),
                icon: const Icon(Icons.stop_circle_outlined),
                onPressed: () {
                  cast.stop();
                  Navigator.pop(context);
                },
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Row(
                children: [
                  const Icon(Icons.tv, size: 18),
                  const SizedBox(width: 8),
                  Text(tvName),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      cast.busy
                          ? 'Préparation…'
                          : switch (cast.playerState) {
                              'PLAYING' => '● En lecture',
                              'PAUSED' => 'En pause',
                              'BUFFERING' => 'Chargement…',
                              _ => 'Arrêté',
                            },
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              AspectRatio(
                aspectRatio: 16 / 10,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [scheme.primaryContainer, AppColors.card(context)],
                    ),
                  ),
                  child: Center(
                    child: cast.busy
                        ? const CircularProgressIndicator()
                        : Icon(icon, size: 84, color: Colors.white70),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(item?.title ?? 'Rien en cours',
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              if (cast.queue.length > 1)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('${cast.index + 1} / ${cast.queue.length}',
                      textAlign: TextAlign.center,
                      style:  TextStyle(color: AppColors.muted(context))),
                ),
              if (cast.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(cast.error!,
                      textAlign: TextAlign.center, style: TextStyle(color: scheme.error)),
                ),
              const SizedBox(height: 12),
              if (!isPhoto) ...[
                Slider(
                  value: cast.duration > 0 ? pos.clamp(0, cast.duration).toDouble() : 0,
                  max: cast.duration > 0 ? cast.duration : 1,
                  onChanged: cast.duration > 0 ? (v) => setState(() => _dragging = v) : null,
                  onChangeEnd: (v) {
                    cast.seekTo(v);
                    setState(() => _dragging = null);
                  },
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [Text(_fmt(pos)), Text(_fmt(cast.duration))],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  IconButton(
                    iconSize: 34,
                    onPressed: cast.index > 0 ? cast.previous : null,
                    icon: const Icon(Icons.skip_previous),
                  ),
                  if (!isPhoto)
                    IconButton(
                      iconSize: 32,
                      onPressed: () => cast.skip(-10),
                      icon: const Icon(Icons.replay_10),
                    ),
                  if (isPhoto)
                    IconButton.filledTonal(
                      iconSize: 36,
                      onPressed: cast.toggleSlideshow,
                      icon: Icon(cast.slideshow ? Icons.pause : Icons.slideshow),
                    )
                  else
                    IconButton.filled(
                      iconSize: 44,
                      onPressed: cast.togglePlay,
                      icon: Icon(cast.playing ? Icons.pause : Icons.play_arrow),
                    ),
                  if (!isPhoto)
                    IconButton(
                      iconSize: 32,
                      onPressed: () => cast.skip(10),
                      icon: const Icon(Icons.forward_10),
                    ),
                  IconButton(
                    iconSize: 34,
                    onPressed: cast.index < cast.queue.length - 1 ? cast.next : null,
                    icon: const Icon(Icons.skip_next),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton.filledTonal(
                    onPressed: () => AppState.instance.sendKey(TvKey.volumeDown),
                    icon: const Icon(Icons.volume_down),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    onPressed: () => AppState.instance.sendKey(TvKey.mute),
                    icon: const Icon(Icons.volume_off),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    onPressed: () => AppState.instance.sendKey(TvKey.volumeUp),
                    icon: const Icon(Icons.volume_up),
                  ),
                ],
              ),
              if (cast.queue.length > 1) ...[
                const SizedBox(height: 20),
                const Text('File d\'attente', style: TextStyle(fontWeight: FontWeight.w600)),
                for (var i = 0; i < cast.queue.length; i++)
                  ListTile(
                    dense: true,
                    selected: i == cast.index,
                    leading: Icon(i == cast.index ? Icons.equalizer : icon),
                    title: Text(cast.queue[i].title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: () => cast.playAt(i),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }
}
