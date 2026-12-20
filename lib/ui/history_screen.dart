import 'package:flutter/material.dart' hide Text;

import '../services/cast_service.dart';
import '../services/history_store.dart';
import 'player_screen.dart';
import 'i18n_text.dart';
import '../services/i18n.dart';
import 'palette.dart';

/// Historique et favoris.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key, this.bookmarks = false});
  final bool bookmarks;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final store = HistoryStore.instance;

  @override
  void initState() {
    super.initState();
    store.load();
  }

  IconData _icon(String kind) => switch (kind) {
        'video' => Icons.movie_outlined,
        'audio' => Icons.music_note,
        'photo' => Icons.image_outlined,
        _ => Icons.link,
      };

  Future<void> _replay(HistoryEntry e) async {
    final cast = CastService.instance;
    final yt = e.url != null && (e.url!.contains('youtube.com') || e.url!.contains('youtu.be'));
    if (!yt) {
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PlayerScreen()));
    }
    await cast.replay(e);
  }

  String _date(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(t.day)}/${two(t.month)} ${two(t.hour)}:${two(t.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final list = widget.bookmarks ? store.bookmarks : store.history;
        return Scaffold(
          appBar: AppBar(
            title: Text(widget.bookmarks ? 'Favoris' : 'Historique'),
            actions: [
              if (!widget.bookmarks && list.isNotEmpty)
                IconButton(
                  tooltip: tr('Effacer l\'historique'),
                  icon: const Icon(Icons.delete_sweep_outlined),
                  onPressed: store.clearHistory,
                ),
            ],
          ),
          body: list.isEmpty
              ? Center(
                  child: Text(
                    widget.bookmarks
                        ? 'Aucun favori.\nAjoute-en depuis l\'historique avec l\'étoile.'
                        : 'Rien encore diffusé.',
                    textAlign: TextAlign.center,
                    style:  TextStyle(color: AppColors.muted(context)),
                  ),
                )
              : ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final e = list[i];
                    final starred = store.isBookmarked(e);
                    return ListTile(
                      leading: Icon(_icon(e.kind)),
                      title: Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(e.url ?? _date(e.time),
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: IconButton(
                        icon: Icon(starred ? Icons.star : Icons.star_border,
                            color: starred ? Colors.amber : null),
                        onPressed: () => store.toggleBookmark(e),
                      ),
                      onTap: () => _replay(e),
                    );
                  },
                ),
        );
      },
    );
  }
}
