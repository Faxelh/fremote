import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../services/cast_service.dart';
import 'player_screen.dart';

class _Template {
  const _Template(this.name, this.icon, this.seconds, this.loop, this.shuffle, this.colors);
  final String name;
  final IconData icon;
  final int seconds;
  final bool loop;
  final bool shuffle;
  final List<Color> colors;
}

/// Diffusion créative : 1 à 6 photos ou vidéos en diaporama sur la TV,
/// avec un modèle (rythme, boucle, ordre aléatoire) ou une création perso.
class CreativeScreen extends StatefulWidget {
  const CreativeScreen({super.key});

  @override
  State<CreativeScreen> createState() => _CreativeScreenState();
}

class _CreativeScreenState extends State<CreativeScreen> {
  static const _templates = [
    _Template('Souvenirs', Icons.favorite, 6, true, false, [Color(0xFFFF8A80), Color(0xFFFFC1E3)]),
    _Template('Fête', Icons.celebration, 3, true, true, [Color(0xFFFFB74D), Color(0xFFFF5252)]),
    _Template('Galerie', Icons.photo_library, 8, false, false, [Color(0xFF64B5F6), Color(0xFF9575CD)]),
    _Template('Anniversaire', Icons.cake, 5, true, false, [Color(0xFFBA68C8), Color(0xFF4DD0E1)]),
  ];

  List<PlatformFile> _media = [];
  int _seconds = 5;
  bool _loop = true;
  bool _shuffle = false;
  int? _template;

  Future<void> _pick() async {
    final files = await FilePicker.pickFiles(
      type: FileType.media,
      darwinOptions: const DarwinOptions(
        assetRepresentationMode: DarwinAssetRepresentationMode.compatible,
      ),
    );
    if (files.isEmpty) return;
    final tooMany = files.length + _media.length > 6;
    setState(() {
      _media = [..._media, ...files].take(6).toList();
    });
    if (tooMany && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('6 photos ou vidéos au maximum.')));
    }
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

  Future<void> _start() async {
    final list = [..._media];
    if (_shuffle) list.shuffle();
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PlayerScreen()));
    await CastService.instance
        .castFiles(list, null, autoSlides: true, seconds: _seconds, repeat: _loop);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Diffusion créative')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Choisis un modèle', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          SizedBox(
            height: 110,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _templates.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (context, i) {
                final t = _templates[i];
                final selected = _template == i;
                return GestureDetector(
                  onTap: () => _applyTemplate(i),
                  child: Container(
                    width: 120,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: t.colors),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                          color: selected ? Colors.white : Colors.transparent, width: 3),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(t.icon, color: Colors.white, size: 32),
                        const SizedBox(height: 6),
                        Text(t.name,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                        Text('${t.seconds} s${t.loop ? ' · boucle' : ''}',
                            style: const TextStyle(color: Colors.white70, fontSize: 11)),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 20),
          const Text('Création perso', style: TextStyle(fontWeight: FontWeight.w600)),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Durée par photo'),
            subtitle: Slider(
              value: _seconds.toDouble(),
              min: 2,
              max: 15,
              divisions: 13,
              label: '$_seconds s',
              onChanged: (v) => setState(() {
                _seconds = v.round();
                _template = null;
              }),
            ),
            trailing: Text('$_seconds s'),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Lire en boucle'),
            value: _loop,
            onChanged: (v) => setState(() {
              _loop = v;
              _template = null;
            }),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Ordre aléatoire'),
            value: _shuffle,
            onChanged: (v) => setState(() {
              _shuffle = v;
              _template = null;
            }),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Text('Médias (${_media.length}/6)', style: const TextStyle(fontWeight: FontWeight.w600)),
              const Spacer(),
              TextButton.icon(
                onPressed: _media.length >= 6 ? null : _pick,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: const Text('Ajouter'),
              ),
            ],
          ),
          for (var i = 0; i < _media.length; i++)
            ListTile(
              dense: true,
              leading: Icon(CastService.kindOf(_media[i].name) == MediaKind.video
                  ? Icons.movie_outlined
                  : Icons.image_outlined),
              title: Text(_media[i].name, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => setState(() => _media.removeAt(i)),
              ),
            ),
          if (_media.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text('Sélectionne 1 à 6 photos ou vidéos.',
                  textAlign: TextAlign.center, style: TextStyle(color: Colors.white60)),
            ),
          const SizedBox(height: 16),
          SizedBox(
            height: 50,
            child: FilledButton.icon(
              onPressed: _media.isEmpty ? null : _start,
              icon: const Icon(Icons.play_arrow),
              label: const Text('Lancer sur la TV'),
            ),
          ),
        ],
      ),
    );
  }
}
