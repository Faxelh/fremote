import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/adb_service.dart';
import '../services/app_state.dart';
import '../services/i18n.dart';
import 'i18n_text.dart';
import 'palette.dart';

/// Un service de la TV reconnu à partir d'un lien.
class _Service {
  const _Service(this.nom, this.icone, this.couleur, this.hotes, this.modele);
  final String nom;
  final IconData icone;
  final Color couleur;
  final List<String> hotes;

  /// Modèle de recherche ({q} = le texte), vide si la recherche est impossible.
  final String modele;

  static const tous = <_Service>[
    _Service('YouTube', Icons.smart_display, Color(0xFFFF0000),
        ['youtube.com', 'youtu.be', 'm.youtube.com'],
        'https://www.youtube.com/results?search_query={q}'),
    _Service('Netflix', Icons.movie, Color(0xFFE50914), ['netflix.com'],
        'https://www.netflix.com/search?q={q}'),
    _Service('Prime Video', Icons.live_tv, Color(0xFF00A8E1),
        ['primevideo.com', 'amazon.com', 'amazon.fr'], ''),
    _Service('Disney+', Icons.castle, Color(0xFF113CCF), ['disneyplus.com'], ''),
    _Service('Twitch', Icons.videogame_asset, Color(0xFF9146FF), ['twitch.tv'], ''),
    _Service('Dailymotion', Icons.ondemand_video, Color(0xFF0066DC),
        ['dailymotion.com', 'dai.ly'], ''),
    _Service('Molotov', Icons.tv, Color(0xFF212121), ['molotov.tv'], ''),
    _Service('Spotify', Icons.music_note, Color(0xFF1DB954),
        ['spotify.com', 'open.spotify.com'], ''),
  ];

  static _Service? pour(String lien) {
    final hote = Uri.tryParse(lien)?.host.toLowerCase().replaceFirst('www.', '');
    if (hote == null || hote.isEmpty) return null;
    for (final s in tous) {
      for (final h in s.hotes) {
        if (hote == h || hote.endsWith('.$h') || h.endsWith(hote)) return s;
      }
    }
    return null;
  }
}

/// « Envoyer à la TV » : un lien, une recherche ou du texte partent du
/// téléphone et s'ouvrent directement dans la bonne app de la TV.
/// Remplace la recopie d'écran sur iPhone, qu'Apple n'autorise pas.
class SendLinkScreen extends StatefulWidget {
  const SendLinkScreen({super.key});

  @override
  State<SendLinkScreen> createState() => _SendLinkScreenState();
}

class _SendLinkScreenState extends State<SendLinkScreen> {
  final _champ = TextEditingController();
  final app = AppState.instance;
  final adb = AdbService.instance;
  List<String> _recents = [];
  String? _info;

  @override
  void initState() {
    super.initState();
    _champ.addListener(() => setState(() {}));
    _charger();
  }

  @override
  void dispose() {
    _champ.dispose();
    super.dispose();
  }

  Future<void> _charger() async {
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() => _recents = p.getStringList('liensRecents') ?? const []);
    // Le presse-papiers contient souvent le lien qu'on vient de copier.
    final presse = await Clipboard.getData(Clipboard.kTextPlain);
    final texte = presse?.text?.trim() ?? '';
    if (mounted && _champ.text.isEmpty && _estLien(texte)) _champ.text = texte;
  }

  Future<void> _retenir(String lien) async {
    final p = await SharedPreferences.getInstance();
    final liste = [lien, ..._recents.where((l) => l != lien)].take(12).toList();
    await p.setStringList('liensRecents', liste);
    if (mounted) setState(() => _recents = liste);
  }

  bool _estLien(String t) {
    final u = Uri.tryParse(t);
    return u != null && u.hasScheme && u.host.isNotEmpty;
  }

  String get _texte => _champ.text.trim();

  /// Le lien à envoyer : tel quel, ou une recherche sur le service choisi.
  String? _lien({_Service? recherche}) {
    if (_texte.isEmpty) return null;
    if (recherche != null) {
      if (recherche.modele.isEmpty) return null;
      return recherche.modele.replaceAll('{q}', Uri.encodeQueryComponent(_texte));
    }
    if (_estLien(_texte)) return _texte;
    if (_texte.contains('.') && !_texte.contains(' ')) return 'https://$_texte';
    return null;
  }

  Future<void> _envoyer(String lien) async {
    final conn = app.connection;
    if (conn == null && !adb.connected) {
      setState(() => _info = 'Connecte-toi d\'abord à la TV.');
      return;
    }
    setState(() => _info = null);
    try {
      if (conn != null) {
        conn.launch(lien);
      } else {
        await adb.openUrl(lien);
      }
      await _retenir(lien);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Envoyé à la TV.'))));
    } catch (e) {
      if (mounted) setState(() => _info = '$e');
    }
  }

  /// Écrit le texte dans le champ affiché sur la TV (recherche, identifiant…).
  Future<void> _ecrire() async {
    if (_texte.isEmpty) return;
    await app.typeText(_texte);
    if (!mounted) return;
    HapticFeedback.selectionClick();
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr('Texte envoyé à la TV.'))));
  }

  @override
  Widget build(BuildContext context) {
    final service = _estLien(_texte) ? _Service.pour(_texte) : null;
    final lien = _lien();
    final pret = app.connection != null || adb.connected;

    return Scaffold(
      appBar: AppBar(title: const Text('Envoyer à la TV')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Colle un lien, tape une recherche, et la TV ouvre la bonne app. '
            'Pas besoin de taper au clavier sur la télé.',
            style: TextStyle(color: AppColors.muted(context)),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _champ,
            autocorrect: false,
            maxLines: 2,
            minLines: 1,
            decoration: InputDecoration(
              filled: true,
              fillColor: AppColors.field(context),
              border: const OutlineInputBorder(borderSide: BorderSide.none),
              hintText: tr('Lien ou recherche'),
              prefixIcon: Icon(service?.icone ?? Icons.link,
                  color: service?.couleur),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: tr('Coller'),
                    icon: const Icon(Icons.content_paste),
                    onPressed: () async {
                      final p = await Clipboard.getData(Clipboard.kTextPlain);
                      if (p?.text != null) _champ.text = p!.text!.trim();
                    },
                  ),
                  if (_texte.isNotEmpty)
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => _champ.clear(),
                    ),
                ],
              ),
            ),
          ),
          if (service != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(trf('Ce lien s\'ouvrira dans {app} sur la TV.',
                  {'app': service.nom})),
            ),
          if (_info != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_info!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: lien == null || !pret ? null : () => _envoyer(lien),
            icon: const Icon(Icons.open_in_new),
            label: const Text('Ouvrir sur la TV'),
            style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52)),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _texte.isEmpty || app.connection == null ? null : _ecrire,
            icon: const Icon(Icons.keyboard),
            label: const Text('Écrire dans le champ de la TV'),
            style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(52)),
          ),
          if (!pret)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text('Connecte-toi à la TV pour activer ces boutons.',
                  style: TextStyle(color: AppColors.faint(context))),
            ),
          const SizedBox(height: 22),
          const Text('Chercher directement dans une app',
              style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in _Service.tous.where((s) => s.modele.isNotEmpty))
                ActionChip(
                  avatar: Icon(s.icone, size: 18, color: s.couleur),
                  label: Text(s.nom),
                  onPressed: _texte.isEmpty || !pret
                      ? null
                      : () {
                          final l = _lien(recherche: s);
                          if (l != null) _envoyer(l);
                        },
                ),
            ],
          ),
          if (_recents.isNotEmpty) ...[
            const SizedBox(height: 22),
            Row(
              children: [
                const Expanded(
                    child: Text('Envoyés récemment',
                        style: TextStyle(fontWeight: FontWeight.w600))),
                TextButton(
                  onPressed: () async {
                    final p = await SharedPreferences.getInstance();
                    await p.remove('liensRecents');
                    if (mounted) setState(() => _recents = []);
                  },
                  child: const Text('Effacer'),
                ),
              ],
            ),
            for (final l in _recents)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(_Service.pour(l)?.icone ?? Icons.link,
                    color: _Service.pour(l)?.couleur),
                title: Text(l, maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: IconButton(
                  icon: const Icon(Icons.send),
                  onPressed: pret ? () => _envoyer(l) : null,
                ),
                onTap: () => _champ.text = l,
              ),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
