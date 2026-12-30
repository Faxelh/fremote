import 'dart:convert';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/vibre.dart';
import '../services/adb_service.dart';
import '../services/app_state.dart';
import '../services/i18n.dart';
import 'devices_screen.dart';
import 'help_screen.dart';
import 'i18n_text.dart';
import 'palette.dart';

/// Un site ou un service reconnu à partir d'un lien.
class Service {
  const Service(this.nom, this.icone, this.couleur, this.hotes, this.accueil,
      {this.modele = ''});
  final String nom;
  final IconData icone;
  final Color couleur;
  final List<String> hotes;
  final String accueil;

  /// Modèle de recherche ({q} = le texte), vide si la recherche est impossible.
  final String modele;

  static const tous = <Service>[
    Service('YouTube', Icons.smart_display, Color(0xFFFF0000),
        ['youtube.com', 'youtu.be', 'm.youtube.com'], 'https://www.youtube.com',
        modele: 'https://www.youtube.com/results?search_query={q}'),
    Service('Google', Icons.search, Color(0xFF4285F4), ['google.com'],
        'https://www.google.com',
        modele: 'https://www.google.com/search?q={q}'),
    Service('Netflix', Icons.movie, Color(0xFFE50914), ['netflix.com'],
        'https://www.netflix.com',
        modele: 'https://www.netflix.com/search?q={q}'),
    Service('Prime Video', Icons.live_tv, Color(0xFF00A8E1),
        ['primevideo.com', 'amazon.com', 'amazon.fr'], 'https://www.primevideo.com'),
    Service('Disney+', Icons.castle, Color(0xFF113CCF), ['disneyplus.com'],
        'https://www.disneyplus.com'),
    Service('Twitch', Icons.videogame_asset, Color(0xFF9146FF), ['twitch.tv'],
        'https://www.twitch.tv',
        modele: 'https://www.twitch.tv/search?term={q}'),
    Service('Dailymotion', Icons.ondemand_video, Color(0xFF0066DC),
        ['dailymotion.com', 'dai.ly'], 'https://www.dailymotion.com',
        modele: 'https://www.dailymotion.com/search/{q}'),
    Service('Vimeo', Icons.videocam, Color(0xFF1AB7EA), ['vimeo.com'],
        'https://vimeo.com', modele: 'https://vimeo.com/search?q={q}'),
    Service('Molotov', Icons.tv, Color(0xFF2B2B2B), ['molotov.tv'],
        'https://www.molotov.tv'),
    Service('Spotify', Icons.music_note, Color(0xFF1DB954),
        ['spotify.com', 'open.spotify.com'], 'https://open.spotify.com'),
    Service('Deezer', Icons.graphic_eq, Color(0xFFA238FF), ['deezer.com'],
        'https://www.deezer.com'),
    Service('IMDb', Icons.star, Color(0xFFF5C518), ['imdb.com'],
        'https://www.imdb.com',
        modele: 'https://www.imdb.com/find?q={q}'),
    Service('Wikipédia', Icons.menu_book, Color(0xFF6B6B6B), ['wikipedia.org'],
        'https://fr.wikipedia.org',
        modele: 'https://fr.wikipedia.org/w/index.php?search={q}'),
    Service('TikTok', Icons.music_video, Color(0xFF111111), ['tiktok.com'],
        'https://www.tiktok.com'),
    Service('Facebook', Icons.groups, Color(0xFF1877F2),
        ['facebook.com', 'fb.watch'], 'https://www.facebook.com'),
    Service('Canal+', Icons.theaters, Color(0xFF000000), ['canalplus.com'],
        'https://www.canalplus.com'),
  ];

  static Service? pour(String lien) {
    final hote = Uri.tryParse(lien)?.host.toLowerCase().replaceFirst('www.', '');
    if (hote == null || hote.isEmpty) return null;
    for (final s in tous) {
      for (final h in s.hotes) {
        if (hote == h || hote.endsWith('.$h')) return s;
      }
    }
    return null;
  }

  /// « YouTube.com », « youtube », « netflix.com/title/80057281 » ou n'importe quel site : ce qu'il faut ouvrir
  /// sur la TV. Null pour une vraie recherche (« recette du garba »).
  static ({String nom, String lien})? destination(String texte) {
    final t = texte.trim();
    if (t.isEmpty) return null;
    String net(String x) => x.toLowerCase().replaceAll(RegExp(r'[\s+]'), '');
    for (final s in tous) {
      if (net(s.nom) == net(t)) return (nom: s.nom, lien: s.accueil);
    }
    final sansProtocole = t.replaceFirst(RegExp(r'^https?://', caseSensitive: false), '');
    if (t.contains(RegExp(r'\s')) || !RegExp(r'^[\w-]+(\.[\w-]+)*\.[a-zA-Z]{2,}([/?#].*)?$').hasMatch(sansProtocole)) return null;
    final fin = sansProtocole.indexOf(RegExp('[/?#]'));
    final hote = (fin < 0 ? sansProtocole : sansProtocole.substring(0, fin)).toLowerCase();
    final reste = fin < 0 ? '' : sansProtocole.substring(fin);
    final service = pour('https://$hote');
    if (service != null && (reste.isEmpty || reste == '/')) return (nom: service.nom, lien: service.accueil);
    return (nom: service?.nom ?? hote, lien: 'https://$hote$reste');
  }

  static Service? parNom(String nom) {
    for (final s in tous) {
      if (s.nom == nom) return s;
    }
    return null;
  }
}

/// Un lien envoyé ou mis en favori.
class LienEnvoye {
  LienEnvoye(this.url, this.titre, this.quand);
  final String url;
  final String titre;
  final DateTime quand;

  Map<String, Object> get json =>
      {'u': url, 't': titre, 'q': quand.millisecondsSinceEpoch};

  static LienEnvoye? lire(String brut) {
    try {
      final m = jsonDecode(brut) as Map<String, dynamic>;
      return LienEnvoye(m['u'] as String, (m['t'] as String?) ?? '',
          DateTime.fromMillisecondsSinceEpoch(m['q'] as int));
    } catch (_) {
      return null;
    }
  }

  /// Nom lisible déduit du lien : « youtube.com · watch » plutôt qu'une URL.
  static String titrePour(String url) {
    final u = Uri.tryParse(url);
    if (u == null) return url;
    final service = Service.pour(url);
    final recherche = u.queryParameters['search_query'] ??
        u.queryParameters['q'] ??
        u.queryParameters['term'];
    if (recherche != null && recherche.isNotEmpty) {
      return '${service?.nom ?? u.host} · $recherche';
    }
    final bouts = u.pathSegments.where((s) => s.isNotEmpty).toList();
    final fin = bouts.isEmpty ? '' : ' · ${bouts.last}';
    return '${service?.nom ?? u.host.replaceFirst('www.', '')}$fin';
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
  static const _cleHisto = 'liensHistorique';
  static const _cleFavoris = 'liensFavoris';
  static const _cleSites = 'sitesFrequents';
  static const _sitesParDefaut = [
    'YouTube', 'Google', 'Netflix', 'Prime Video',
    'Twitch', 'Dailymotion', 'IMDb', 'Molotov',
  ];

  final _champ = TextEditingController();
  final app = AppState.instance;
  final adb = AdbService.instance;

  List<LienEnvoye> _histo = [];
  List<LienEnvoye> _favoris = [];
  List<String> _sites = _sitesParDefaut;
  bool _editeSites = false;
  String? _info;

  @override
  void initState() {
    super.initState();
    _champ.addListener(() => setState(() {}));
    app.addListener(_rafraichir);
    adb.addListener(_rafraichir);
    _charger();
  }

  @override
  void dispose() {
    app.removeListener(_rafraichir);
    adb.removeListener(_rafraichir);
    _champ.dispose();
    super.dispose();
  }

  void _rafraichir() {
    if (mounted) setState(() {});
  }

  Future<void> _charger() async {
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _histo = _lireListe(p, _cleHisto);
      _favoris = _lireListe(p, _cleFavoris);
      _sites = p.getStringList(_cleSites) ?? _sitesParDefaut;
    });
    // Le presse-papiers contient souvent le lien qu'on vient de copier.
    final presse = await Clipboard.getData(Clipboard.kTextPlain);
    final texte = presse?.text?.trim() ?? '';
    if (mounted && _champ.text.isEmpty && _estLien(texte)) _champ.text = texte;
  }

  List<LienEnvoye> _lireListe(SharedPreferences p, String cle) =>
      (p.getStringList(cle) ?? const [])
          .map(LienEnvoye.lire)
          .whereType<LienEnvoye>()
          .toList();

  Future<void> _ecrireListe(String cle, List<LienEnvoye> liste) async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList(
        cle, liste.map((e) => jsonEncode(e.json)).toList(growable: false));
  }

  Future<void> _retenir(String lien) async {
    final e = LienEnvoye(lien, LienEnvoye.titrePour(lien), DateTime.now());
    final liste = [e, ..._histo.where((x) => x.url != lien)].take(40).toList();
    await _ecrireListe(_cleHisto, liste);
    if (mounted) setState(() => _histo = liste);
  }

  Future<void> _basculeFavori(String lien) async {
    final deja = _favoris.any((f) => f.url == lien);
    final liste = deja
        ? _favoris.where((f) => f.url != lien).toList()
        : [
            LienEnvoye(lien, LienEnvoye.titrePour(lien), DateTime.now()),
            ..._favoris,
          ];
    await _ecrireListe(_cleFavoris, liste);
    if (!mounted) return;
    setState(() => _favoris = liste);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(tr(deja ? 'Retiré des favoris.' : 'Ajouté aux favoris.'))));
  }

  Future<void> _enregistrerSites(List<String> sites) async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_cleSites, sites);
    if (mounted) setState(() => _sites = sites);
  }

  bool _estLien(String t) {
    final u = Uri.tryParse(t);
    return u != null && u.hasScheme && u.host.isNotEmpty;
  }

  String get _texte => _champ.text.trim();

  bool get _pret => app.connection != null || adb.connected;

  /// Le lien à envoyer : tel quel, ou une recherche sur le service choisi.
  String? _lien({Service? recherche}) {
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
    if (!_pret) {
      setState(() => _info = 'Connecte-toi d\'abord à la TV.');
      return;
    }
    setState(() => _info = null);
    try {
      final conn = app.connection;
      if (conn != null) {
        conn.launch(lien);
      } else {
        await adb.openUrl(lien);
      }
      await _retenir(lien);
      if (!mounted) return;
      Vibre.mediumImpact();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('Envoyé à la TV.'))));
    } catch (e) {
      if (mounted) setState(() => _info = '$e');
    }
  }

  /// Écrit le texte dans le champ affiché sur la TV (recherche, identifiant…).
  Future<void> _ecrire() async {
    if (_texte.isEmpty) return;
    await app.typeText(_texte);
    if (!mounted) return;
    Vibre.selectionClick();
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr('Texte envoyé à la TV.'))));
  }

  String _quand(DateTime d) {
    final j = DateTime.now().difference(d);
    if (j.inMinutes < 1) return tr('à l\'instant');
    if (j.inHours < 1) return trf('il y a {n} min', {'n': '${j.inMinutes}'});
    if (j.inDays < 1) return trf('il y a {n} h', {'n': '${j.inHours}'});
    String d2(int v) => v.toString().padLeft(2, '0');
    return '${d2(d.day)}/${d2(d.month)} ${d2(d.hour)}:${d2(d.minute)}';
  }

  // ---------------------------------------------------------------- feuilles

  void _ouvrirListe(String titre, List<LienEnvoye> liste, String cle) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => StatefulBuilder(
        builder: (ctx, majFeuille) {
          Future<void> retirer(LienEnvoye e) async {
            liste.removeWhere((x) => x.url == e.url);
            await _ecrireListe(cle, liste);
            majFeuille(() {});
            if (mounted) {
              setState(() {
                if (cle == _cleHisto) {
                  _histo = liste;
                } else {
                  _favoris = liste;
                }
              });
            }
          }

          return SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.72,
            child: Column(
              children: [
                ListTile(
                  title: Text(titre,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  trailing: liste.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            liste.clear();
                            await _ecrireListe(cle, liste);
                            majFeuille(() {});
                            if (mounted) {
                              setState(() {
                                if (cle == _cleHisto) {
                                  _histo = [];
                                } else {
                                  _favoris = [];
                                }
                              });
                            }
                          },
                        ),
                ),
                if (liste.isEmpty)
                  Expanded(
                    child: Center(
                      child: Text('Rien pour le moment.',
                          style: TextStyle(color: AppColors.muted(ctx))),
                    ),
                  )
                else
                  Expanded(
                    child: ListView.builder(
                      itemCount: liste.length,
                      itemBuilder: (_, i) {
                        final e = liste[i];
                        final s = Service.pour(e.url);
                        return ListTile(
                          leading: Icon(s?.icone ?? Icons.link, color: s?.couleur),
                          title: Text(e.titre.isEmpty ? e.url : e.titre,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text('${e.url}\n${_quand(e.quand)}',
                              maxLines: 2, overflow: TextOverflow.ellipsis),
                          isThreeLine: true,
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.close),
                                onPressed: () => retirer(e),
                              ),
                              IconButton(
                                icon: const Icon(Icons.send),
                                onPressed: _pret
                                    ? () {
                                        Navigator.pop(ctx);
                                        _envoyer(e.url);
                                      }
                                    : null,
                              ),
                            ],
                          ),
                          onTap: () {
                            _champ.text = e.url;
                            Navigator.pop(ctx);
                          },
                        );
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _ajouterSite() {
    final restants =
        Service.tous.where((s) => !_sites.contains(s.nom)).toList();
    if (restants.isEmpty) return;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: [
          for (final s in restants)
            ListTile(
              leading: Icon(s.icone, color: s.couleur),
              title: Text(s.nom),
              onTap: () {
                Navigator.pop(ctx);
                _enregistrerSites([..._sites, s.nom]);
              },
            ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ écran

  @override
  Widget build(BuildContext context) {
    final service = _estLien(_texte) ? Service.pour(_texte) : null;
    final lien = _lien();
    final favori = lien != null && _favoris.any((f) => f.url == lien);
    final dernier = _histo.isEmpty ? null : _histo.first;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Envoyer à la TV'),
        actions: [
          IconButton(
            tooltip: tr('Appareils'),
            icon: Icon(_pret ? Icons.tv : Icons.tv_off,
                color: _pret ? Theme.of(context).colorScheme.primary : null),
            onPressed: () => Navigator.push(context,
                MaterialPageRoute<void>(builder: (_) => const DevicesScreen())),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          Row(
            children: [
              const Expanded(
                  child: Text('Lien ou recherche',
                      style: TextStyle(fontWeight: FontWeight.w600))),
              IconButton(
                tooltip: tr('Historique'),
                icon: const Icon(Icons.history),
                onPressed: () =>
                    _ouvrirListe(tr('Historique'), [..._histo], _cleHisto),
              ),
              IconButton(
                tooltip: tr('Favoris'),
                icon: Icon(favori ? Icons.bookmark : Icons.bookmark_add_outlined),
                onPressed: lien == null
                    ? () => _ouvrirListe(tr('Favoris'), [..._favoris], _cleFavoris)
                    : () => _basculeFavori(lien),
              ),
            ],
          ),
          TextField(
            controller: _champ,
            autocorrect: false,
            minLines: 1,
            maxLines: 3,
            decoration: InputDecoration(
              filled: true,
              fillColor: AppColors.field(context),
              border: const OutlineInputBorder(borderSide: BorderSide.none),
              hintText: tr('Colle un lien ou tape ce que tu cherches'),
              prefixIcon:
                  Icon(service?.icone ?? Icons.link, color: service?.couleur),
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
                        onPressed: _champ.clear),
                ],
              ),
            ),
          ),
          if (service != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                  trf('Ce lien s\'ouvrira dans {app} sur la TV.',
                      {'app': service.nom}),
                  style: TextStyle(color: AppColors.muted(context))),
            ),
          if (_info != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_info!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: lien == null || !_pret ? null : () => _envoyer(lien),
            icon: const Icon(Icons.open_in_new),
            label: const Text('Ouvrir sur la TV'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _texte.isEmpty || app.connection == null ? null : _ecrire,
            icon: const Icon(Icons.keyboard),
            label: const Text('Écrire dans le champ de la TV'),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          ),
          if (!_pret)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text('Connecte-toi à la TV pour activer ces boutons.',
                  style: TextStyle(color: AppColors.faint(context))),
            ),

          // ---- dernier envoi
          if (dernier != null) ...[
            const SizedBox(height: 22),
            Row(
              children: [
                const Expanded(
                    child: Text('Dernier envoi',
                        style: TextStyle(fontWeight: FontWeight.w600))),
                IconButton(
                  tooltip: tr('Historique'),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    await _ecrireListe(_cleHisto, []);
                    if (mounted) setState(() => _histo = []);
                  },
                ),
              ],
            ),
            Material(
              color: AppColors.card(context),
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: Icon(Service.pour(dernier.url)?.icone ?? Icons.link,
                    size: 34, color: Service.pour(dernier.url)?.couleur),
                title: Text(dernier.titre.isEmpty ? dernier.url : dernier.titre,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${dernier.url}\n${_quand(dernier.quand)}',
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                isThreeLine: true,
                trailing: IconButton(
                  icon: const Icon(Icons.replay),
                  onPressed: _pret ? () => _envoyer(dernier.url) : null,
                ),
                onTap: () => _champ.text = dernier.url,
              ),
            ),
          ],

          // ---- favoris
          if (_favoris.isNotEmpty) ...[
            const SizedBox(height: 22),
            Row(
              children: [
                const Expanded(
                    child: Text('Favoris',
                        style: TextStyle(fontWeight: FontWeight.w600))),
                TextButton(
                  onPressed: () =>
                      _ouvrirListe(tr('Favoris'), [..._favoris], _cleFavoris),
                  child: const Text('Tout voir'),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final f in _favoris.take(6))
                  ActionChip(
                    avatar: Icon(Service.pour(f.url)?.icone ?? Icons.bookmark,
                        size: 18, color: Service.pour(f.url)?.couleur),
                    label: Text(
                        f.titre.length > 24 ? '${f.titre.substring(0, 24)}…' : f.titre),
                    onPressed: _pret ? () => _envoyer(f.url) : null,
                  ),
              ],
            ),
          ],

          // ---- sites fréquents
          const SizedBox(height: 22),
          Row(
            children: [
              const Expanded(
                  child: Text('Sites fréquents',
                      style: TextStyle(fontWeight: FontWeight.w600))),
              IconButton(
                tooltip: tr('Modifier'),
                icon: Icon(_editeSites ? Icons.check : Icons.edit_note),
                onPressed: () => setState(() => _editeSites = !_editeSites),
              ),
            ],
          ),
          Material(
            color: AppColors.card(context),
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: GridView.count(
                crossAxisCount: 4,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                childAspectRatio: 0.82,
                children: [
                  for (final nom in _sites)
                    if (Service.parNom(nom) != null)
                      _Site(
                        service: Service.parNom(nom)!,
                        edite: _editeSites,
                        onTap: _editeSites
                            ? () => _enregistrerSites(
                                _sites.where((x) => x != nom).toList())
                            : (_pret
                                ? () => _envoyer(Service.parNom(nom)!.accueil)
                                : null),
                      ),
                  if (_editeSites)
                    InkWell(
                      onTap: _ajouterSite,
                      borderRadius: BorderRadius.circular(14),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.add, size: 30, color: AppColors.muted(context)),
                          const SizedBox(height: 6),
                          const Text('Ajouter', style: TextStyle(fontSize: 11)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (_editeSites)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Touche un site pour le retirer, puis valide en haut.',
                  style: TextStyle(fontSize: 12, color: AppColors.faint(context))),
            ),

          const SizedBox(height: 20),
          Center(
            child: TextButton.icon(
              icon: const Icon(Icons.help_outline),
              label: const Text('Comment ça marche ?'),
              onPressed: () => Navigator.push(context,
                  MaterialPageRoute<void>(builder: (_) => const HelpScreen())),
            ),
          ),
        ],
      ),
    );
  }
}

class _Site extends StatelessWidget {
  const _Site({required this.service, required this.edite, this.onTap});
  final Service service;
  final bool edite;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: service.couleur.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(service.icone, color: service.couleur, size: 26),
              ),
              if (edite)
                Positioned(
                  right: -6,
                  top: -6,
                  child: CircleAvatar(
                    radius: 9,
                    backgroundColor: Theme.of(context).colorScheme.error,
                    child: const Icon(Icons.remove, size: 13, color: Colors.white),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Text(service.nom,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11)),
          ),
        ],
      ),
    );
  }
}
