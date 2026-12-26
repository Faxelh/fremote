import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:photo_manager/photo_manager.dart';

import '../services/i18n.dart';
import '../services/media_server.dart';
import 'i18n_text.dart';
import 'palette.dart';

enum BrowserTab { videos, images, music, files }

class PickedMedia {
  PickedMedia(this.file, this.name);
  final File file;
  final String name;
}

/// Ouvre la galerie intégrée : tous les fichiers du téléphone sont affichés,
/// on coche ce qu'on veut puis on valide.
Future<List<PickedMedia>?> openMediaBrowser(
  BuildContext context, {
  required String title,
  required String action,
  Set<BrowserTab> tabs = const {BrowserTab.videos, BrowserTab.images, BrowserTab.music},
  BrowserTab? initial,
  int? max,
}) {
  return Navigator.push<List<PickedMedia>>(
    context,
    MaterialPageRoute(
      builder: (_) => MediaBrowserScreen(
        title: title,
        action: action,
        tabs: tabs.toList(),
        initial: initial,
        max: max,
      ),
    ),
  );
}

class MediaBrowserScreen extends StatefulWidget {
  const MediaBrowserScreen({
    super.key,
    required this.title,
    required this.action,
    required this.tabs,
    this.initial,
    this.max,
  });

  final String title;
  final String action;
  final List<BrowserTab> tabs;
  final BrowserTab? initial;
  final int? max;

  @override
  State<MediaBrowserScreen> createState() => _MediaBrowserScreenState();
}

class _MediaBrowserScreenState extends State<MediaBrowserScreen> {
  final Map<String, AssetEntity> _selectedAssets = {};
  final List<PlatformFile> _selectedFiles = [];
  bool _busy = false;
  bool? _allowed;

  int get _count => _selectedAssets.length + _selectedFiles.length;

  @override
  void initState() {
    super.initState();
    if (!Platform.isWindows) _ask();
  }

  Future<void> _ask() async {
    try {
      final ps = await PhotoManager.requestPermissionExtend(
        requestOption: const PermissionRequestOption(
          androidPermission: AndroidPermission(type: RequestType.all, mediaLocation: false),
        ),
      );
      if (mounted) setState(() => _allowed = ps.hasAccess);
    } catch (_) {
      if (mounted) setState(() => _allowed = false);
    }
  }

  bool _canAdd() {
    final m = widget.max;
    if (m != null && _count >= m) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(trf('{n} éléments au maximum.', {'n': '$m'}))));
      return false;
    }
    return true;
  }

  void _toggle(AssetEntity a) {
    setState(() {
      if (_selectedAssets.containsKey(a.id)) {
        _selectedAssets.remove(a.id);
      } else if (_canAdd()) {
        _selectedAssets[a.id] = a;
      }
    });
  }

  Future<void> _pickFiles(FileType type) async {
    final files = await FilePicker.pickFiles(
      type: type,
      allowedExtensions: type == FileType.custom
          ? const ['mp3', 'm4a', 'aac', 'wav', 'flac', 'ogg', 'opus']
          : null,
    );
    if (files.isEmpty) return;
    setState(() {
      for (final f in files) {
        if (!_canAdd()) break;
        if (!_selectedFiles.any((x) => x.name == f.name)) _selectedFiles.add(f);
      }
    });
  }

  /// Choisir un album entier (toutes ses photos / vidéos d'un coup).
  Future<void> _pickAlbum(RequestType type) async {
    List<AssetPathEntity> albums;
    try {
      albums = await PhotoManager.getAssetPathList(type: type, onlyAll: false);
    } catch (_) {
      return;
    }
    if (!mounted || albums.isEmpty) return;
    final chosen = await showModalBottomSheet<AssetPathEntity>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Albums', style: TextStyle(fontWeight: FontWeight.w600))),
            for (final a in albums)
              ListTile(
                leading: const Icon(Icons.folder_outlined),
                title: Text(a.name),
                onTap: () => Navigator.pop(ctx, a),
              ),
          ],
        ),
      ),
    );
    if (chosen == null) return;
    final count = await chosen.assetCountAsync;
    final left = widget.max == null ? count : (widget.max! - _count);
    if (left <= 0) return;
    final assets = await chosen.getAssetListRange(start: 0, end: count < left ? count : left);
    if (!mounted) return;
    setState(() {
      for (final a in assets) {
        _selectedAssets[a.id] = a;
      }
    });
  }

  Future<void> _done() async {
    setState(() => _busy = true);
    final out = <PickedMedia>[];
    try {
      for (final a in _selectedAssets.values) {
        final f = await a.file ?? await a.originFile;
        if (f == null) continue;
        final t = await a.titleAsync;
        out.add(PickedMedia(f, t.isEmpty ? f.uri.pathSegments.last : t));
      }
      for (final f in _selectedFiles) {
        out.add(PickedMedia(await localCopy(f), f.name));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted) Navigator.pop(context, out);
  }

  String _tabLabel(BrowserTab t) => switch (t) {
        BrowserTab.videos => tr('Vidéos'),
        BrowserTab.images => tr('Images'),
        BrowserTab.music => tr('Musique'),
        BrowserTab.files => tr('Fichiers'),
      };

  Widget _tabBody(BrowserTab t) {
    if (t == BrowserTab.files) {
      return _FilesTab(files: _selectedFiles, onPick: () => _pickFiles(FileType.any),
          onRemove: (f) => setState(() => _selectedFiles.remove(f)));
    }
    if (Platform.isWindows) {
      return _FilesTab(
        files: _selectedFiles,
        hint: 'Choisis des fichiers sur l\'ordinateur.',
        onPick: () => _pickFiles(switch (t) {
          BrowserTab.videos => FileType.video,
          BrowserTab.images => FileType.image,
          _ => FileType.custom,
        }),
        onRemove: (f) => setState(() => _selectedFiles.remove(f)),
      );
    }
    if (t == BrowserTab.music && Platform.isIOS) {
      return _FilesTab(
        files: _selectedFiles,
        hint: 'Choisis ta musique dans l\'app Fichiers ou la bibliothèque.',
        onPick: () async {
          try {
            await _pickFiles(FileType.audio);
          } catch (_) {
            await _pickFiles(FileType.custom);
          }
        },
        onRemove: (f) => setState(() => _selectedFiles.remove(f)),
      );
    }
    if (_allowed == null) return const Center(child: CircularProgressIndicator());
    if (_allowed == false) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_outline, size: 48),
              const SizedBox(height: 12),
              const Text('Autorise Fremote à accéder à tes photos, vidéos et musiques.',
                  textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () async {
                  await PhotoManager.openSetting();
                  await _ask();
                },
                child: const Text('Ouvrir les réglages'),
              ),
            ],
          ),
        ),
      );
    }
    final type = switch (t) {
      BrowserTab.videos => RequestType.video,
      BrowserTab.images => RequestType.image,
      _ => RequestType.audio,
    };
    return Column(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            child: Wrap(
              spacing: 8,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.folder_open, size: 18),
                  label: const Text('Album entier'),
                  onPressed: () => _pickAlbum(type),
                ),
                if (_count > 0)
                  ActionChip(
                    avatar: const Icon(Icons.clear_all, size: 18),
                    label: const Text('Tout décocher'),
                    onPressed: () => setState(_selectedAssets.clear),
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: _AssetGrid(
            key: PageStorageKey(t),
            type: type,
            list: t == BrowserTab.music,
            selected: _selectedAssets,
            onToggle: _toggle,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final initialIndex = widget.initial == null ? 0 : widget.tabs.indexOf(widget.initial!).clamp(0, 9);
    return DefaultTabController(
      length: widget.tabs.length,
      initialIndex: initialIndex.toInt(),
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.title),
          bottom: widget.tabs.length > 1
              ? TabBar(tabs: [for (final t in widget.tabs) Tab(text: _tabLabel(t))])
              : null,
        ),
        body: TabBarView(children: [for (final t in widget.tabs) _tabBody(t)]),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: SizedBox(
              height: 50,
              child: FilledButton.icon(
                onPressed: _count == 0 || _busy ? null : _done,
                icon: _busy
                    ? const SizedBox(
                        width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.check),
                label: Text('${tr(widget.action)} ($_count)'),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AssetGrid extends StatefulWidget {
  const _AssetGrid({
    super.key,
    required this.type,
    required this.list,
    required this.selected,
    required this.onToggle,
  });

  final RequestType type;
  final bool list;
  final Map<String, AssetEntity> selected;
  final void Function(AssetEntity) onToggle;

  @override
  State<_AssetGrid> createState() => _AssetGridState();
}

class _AssetGridState extends State<_AssetGrid> with AutomaticKeepAliveClientMixin {
  static const _pageSize = 120;
  final List<AssetEntity> _assets = [];
  int _page = 0;
  bool _loading = false;
  bool _end = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _more();
  }

  Future<void> _more() async {
    if (_loading || _end) return;
    setState(() => _loading = true);
    try {
      final page = await PhotoManager.getAssetListPaged(
          page: _page, pageCount: _pageSize, type: widget.type);
      _page++;
      _assets.addAll(page);
      if (page.length < _pageSize) _end = true;
    } catch (_) {
      _end = true;
    }
    if (mounted) setState(() => _loading = false);
  }

  String _dur(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_assets.isEmpty) {
      return Center(
        child: _loading ? const CircularProgressIndicator() : const Text('Aucun élément trouvé.'),
      );
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.pixels > n.metrics.maxScrollExtent - 600) _more();
        return false;
      },
      child: widget.list
          ? ListView.builder(
              itemCount: _assets.length,
              itemBuilder: (context, i) {
                final a = _assets[i];
                final sel = widget.selected.containsKey(a.id);
                return ListTile(
                  leading: const Icon(Icons.music_note, color: Colors.pinkAccent),
                  title: Text(a.title ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(_dur(a.duration)),
                  trailing: Icon(sel ? Icons.check_circle : Icons.radio_button_unchecked,
                      color: sel ? Theme.of(context).colorScheme.primary : null),
                  onTap: () => widget.onToggle(a),
                );
              },
            )
          : GridView.builder(
              padding: const EdgeInsets.all(4),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 130,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
              ),
              itemCount: _assets.length,
              itemBuilder: (context, i) {
                final a = _assets[i];
                final sel = widget.selected.containsKey(a.id);
                return GestureDetector(
                  onTap: () => widget.onToggle(a),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _Thumb(asset: a),
                      if (a.type == AssetType.video)
                        Positioned(
                          left: 4,
                          bottom: 4,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            color: Colors.black54,
                            child: Text(_dur(a.duration),
                                style: const TextStyle(fontSize: 11, color: Colors.white)),
                          ),
                        ),
                      if (sel) Container(color: Colors.black38),
                      Positioned(
                        right: 4,
                        top: 4,
                        child: Icon(
                          sel ? Icons.check_circle : Icons.radio_button_unchecked,
                          color: sel ? Theme.of(context).colorScheme.primary : Colors.white70,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.asset});
  final AssetEntity asset;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: asset.thumbnailDataWithSize(const ThumbnailSize.square(240), quality: 80),
      builder: (context, snap) {
        final data = snap.data;
        if (data == null) return Container(color: AppColors.card(context));
        return Image.memory(data, fit: BoxFit.cover, gaplessPlayback: true);
      },
    );
  }
}

class _FilesTab extends StatelessWidget {
  const _FilesTab({
    required this.files,
    required this.onPick,
    required this.onRemove,
    this.hint = 'Choisis les fichiers à envoyer.',
  });

  final List<PlatformFile> files;
  final VoidCallback onPick;
  final void Function(PlatformFile) onRemove;
  final String hint;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(hint, style:  TextStyle(color: AppColors.muted(context))),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: onPick,
          icon: const Icon(Icons.folder_open),
          label: const Text('Parcourir'),
        ),
        const SizedBox(height: 8),
        for (final f in files)
          ListTile(
            leading: Icon(mimeFor(f.name).startsWith('audio')
                ? Icons.music_note
                : Icons.insert_drive_file_outlined),
            title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: IconButton(icon: const Icon(Icons.close), onPressed: () => onRemove(f)),
          ),
      ],
    );
  }
}
