import 'package:flutter/material.dart' hide Text;

import '../services/cast_service.dart';
import '../services/i18n.dart';
import 'i18n_text.dart';
import 'media_browser.dart';
import 'player_screen.dart';
import 'palette.dart';

class _Template {
  const _Template(this.name, this.icon, this.seconds, this.loop, this.shuffle, this.colors);
  final String name;
  final IconData icon;
  final int seconds;
  final bool loop;
  final bool shuffle;
  final List<Color> colors;
}

/// Diffusion créative : diaporama de photos et vidéos sur la TV,
/// avec un modèle (rythme, boucle, ordre) ou une création perso.
class CreativeScreen extends StatefulWidget {
  const CreativeScreen({super.key});

  @override
  State<CreativeScreen> createState() => _CreativeScreenState();
}

class _CreativeScreenState extends State<CreativeScreen> {
  static const _max = 30;
  static const _templates = [
    _Template('Souvenirs', Icons.favorite, 6, true, false, [Color(0xFFFF8A80), Color(0xFFFFC1E3)]),
    _Template('Fête', Icons.celebration, 3, true, true, [Color(0xFFFFB74D), Color(0xFFFF5252)]),
    _Template('Anniversaire', Icons.cake, 5, true, false, [Color(0xFFBA68C8), Color(0xFF4DD0E1)]),
    _Template('Mariage', Icons.diamond_outlined, 7, true, false, [Color(0xFFF8BBD0), Color(0xFFE1BEE7)]),
    _Template('Voyage', Icons.flight_takeoff, 5, false, false, [Color(0xFF4FC3F7), Color(0xFF81C784)]),
    _Template('Galerie', Icons.photo_library, 8, false, false, [Color(0xFF64B5F6), Color(0xFF9575CD)]),
    _Template('Zen', Icons.spa_outlined, 12, true, false, [Color(0xFF80CBC4), Color(0xFFA5D6A7)]),
    _Template('Rapide', Icons.bolt, 2, true, true, [Color(0xFFFFD54F), Color(0xFFFF8A65)]),
  ];

  final List<PickedMedia> _media = [];
  int _seconds = 5;
  bool _loop = true;
  bool _shuffle = false;
  int? _template;
  int _sort = 0; // 0 ordre choisi, 1 récentes, 2 anciennes, 3 nom
  int _stopAfter = 0; // minutes, 0 = jamais

  static const _sorts = ['Ordre choisi', 'Plus récentes', 'Plus anciennes', 'Par nom'];

  void _applySort(int v) {
    setState(() {
      _sort = v;
      switch (v) {
        case 1:
          _media.sort((a, b) =>
              b.file.lastModifiedSync().compareTo(a.file.lastModifiedSync()));
        case 2:
          _media.sort((a, b) =>
              a.file.lastModifiedSync().compareTo(b.file.lastModifiedSync()));
        case 3:
          _media.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      }
    });
  }

  Future<void> _pick() async {
    final picked = await openMediaBrowser(
      context,
      title: tr('Diffusion créative'),
      action: 'Ajouter',
      tabs: const {BrowserTab.images, BrowserTab.videos},
      max: _max - _media.length,
    );
    if (picked == null || picked.isEmpty) return;
    setState(() => _media.addAll(picked));
  }

  void _applyTemplate(int i) {
    final t = _templates[i];
    setState(() {
      _template = i;
      _seconds = t.seconds;
      _loop = t.loop;
      _shuffle = t.shuffle;
    });
  }

  bool _isVideo(PickedMedia m) => CastService.kindOf(m.file.path) == MediaKind.video;

  Future<void> _start({int from = 0}) async {
    final list = [..._media];
    if (_shuffle) list.shuffle();
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PlayerScreen()));
    CastService.instance.armAutoStop(_stopAfter);
    await CastService.instance.castMedia(
      [for (final m in list) (file: m.file, name: m.name)],
      null,
      start: _shuffle ? 0 : from,
      autoSlides: true,
      seconds: _seconds,
      repeat: _loop,
    );
  }

  @override
  Widget build(BuildContext context) {
    final photos = _media.where((m) => !_isVideo(m)).length;
    return Scaffold(
      appBar: AppBar(title: const Text('Diffusion créative')),
      floatingActionButton: _media.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: _start,
              icon: const Icon(Icons.play_arrow),
              label: const Text('Lancer sur la TV'),
            ),
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Modèles', style: TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 108,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _templates.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 10),
                      itemBuilder: (context, i) {
                        final t = _templates[i];
                        final selected = _template == i;
                        return GestureDetector(
                          onTap: () => _applyTemplate(i),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            width: 112,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(colors: t.colors),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                  color: selected ? Colors.white : Colors.transparent, width: 3),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(t.icon, color: Colors.white, size: 30),
                                const SizedBox(height: 6),
                                Text(t.name,
                                    style: const TextStyle(
                                        color: Colors.white, fontWeight: FontWeight.w600)),
                                Text('${t.seconds} s${t.loop ? ' · ∞' : ''}${t.shuffle ? ' · 🔀' : ''}',
                                    style: const TextStyle(color: Colors.white70, fontSize: 11)),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text('Réglages', style: TextStyle(fontWeight: FontWeight.w600)),
                  Row(
                    children: [
                      const Icon(Icons.timer_outlined, size: 20),
                      const SizedBox(width: 8),
                      const Text('Durée par photo'),
                      Expanded(
                        child: Slider(
                          value: _seconds.toDouble(),
                          min: 2,
                          max: 20,
                          divisions: 18,
                          label: '$_seconds s',
                          onChanged: (v) => setState(() {
                            _seconds = v.round();
                            _template = null;
                          }),
                        ),
                      ),
                      Text('$_seconds s'),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilterChip(
                        avatar: const Icon(Icons.repeat, size: 18),
                        label: const Text('Lire en boucle'),
                        selected: _loop,
                        onSelected: (v) => setState(() {
                          _loop = v;
                          _template = null;
                        }),
                      ),
                      FilterChip(
                        avatar: const Icon(Icons.shuffle, size: 18),
                        label: const Text('Ordre aléatoire'),
                        selected: _shuffle,
                        onSelected: (v) => setState(() {
                          _shuffle = v;
                          _template = null;
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Icon(Icons.sort, size: 20),
                      const SizedBox(width: 8),
                      const Text('Ordre'),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButton<int>(
                          isExpanded: true,
                          value: _sort,
                          underline: const SizedBox.shrink(),
                          items: [
                            for (var i = 0; i < _sorts.length; i++)
                              DropdownMenuItem(value: i, child: Text(tr(_sorts[i]))),
                          ],
                          onChanged: (v) => _applySort(v ?? 0),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      const Icon(Icons.timer_off_outlined, size: 20),
                      const SizedBox(width: 8),
                      const Text('Arrêt auto'),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Wrap(
                          spacing: 6,
                          children: [
                            for (final m in const [0, 15, 30, 60])
                              ChoiceChip(
                                label: Text(m == 0 ? tr('Jamais') : '$m min'),
                                selected: _stopAfter == m,
                                onSelected: (_) => setState(() => _stopAfter = m),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Text('${tr('Médias')} (${_media.length}/$_max)',
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      const Spacer(),
                      FilledButton.tonalIcon(
                        onPressed: _media.length >= _max ? null : _pick,
                        icon: const Icon(Icons.add_photo_alternate_outlined),
                        label: const Text('Ajouter'),
                      ),
                    ],
                  ),
                  if (_media.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        trf('Durée estimée des photos : {d} · Glisse pour changer l\'ordre, touche pour démarrer ici.',
                            {'d': '${(photos * _seconds / 60).toStringAsFixed(1)} min'}),
                        style:  TextStyle(fontSize: 12, color: AppColors.muted(context)),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (_media.isEmpty)
             SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Ajoute des photos et des vidéos pour créer ton diaporama.',
                      textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted(context))),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.only(bottom: 96),
              sliver: SliverReorderableList(
                itemCount: _media.length,
                onReorder: (a, b) => setState(() {
                  if (b > a) b--;
                  _media.insert(b, _media.removeAt(a));
                }),
                itemBuilder: (context, i) {
                  final m = _media[i];
                  final video = _isVideo(m);
                  return ReorderableDelayedDragStartListener(
                    key: ValueKey('${m.file.path}#$i'),
                    index: i,
                    child: ListTile(
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          width: 56,
                          height: 56,
                          child: video
                              ? Container(
                                  color: AppColors.key2(context),
                                  child: const Icon(Icons.movie_outlined),
                                )
                              : Image.file(m.file, fit: BoxFit.cover, cacheWidth: 160),
                        ),
                      ),
                      title: Text('${i + 1}. ${m.name}', maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(video ? 'Vidéo' : 'Photo'),
                      onTap: () => _start(from: i),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: () => setState(() => _media.removeAt(i)),
                          ),
                          ReorderableDragStartListener(
                            index: i,
                            child: const Icon(Icons.drag_handle),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
