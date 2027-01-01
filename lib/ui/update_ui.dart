import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart' show rootBundle;

import '../services/i18n.dart';
import '../services/nouveautes.dart';
import '../services/updater.dart';
import 'i18n_text.dart';
import 'palette.dart';

const _violet = Color(0xFF6D28D9);

/// Au démarrage : la carte complète la première fois qu'une version sort,
/// puis (après « Plus tard ») une pastille discrète en haut de l'écran.
Future<void> checkForUpdateOnStart(BuildContext context) async {
  final updater = Updater.instance;
  final v = await updater.check();
  if (v == null || await updater.isIgnored(v)) return;
  final attend = await updater.enAttente();
  await Future<void>.delayed(const Duration(milliseconds: 1200));
  if (!context.mounted) return;
  if (attend) {
    _montrerPastille(context, v);
  } else {
    await showUpdateDialog(context, v);
  }
}

Future<void> showUpdateDialog(BuildContext context, AvailableVersion v) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
        fullscreenDialog: true, builder: (_) => UpdatePage(version: v)));

void _montrerPastille(BuildContext context, AvailableVersion v) {
  final calque = Overlay.maybeOf(context);
  if (calque == null) return;
  late final OverlayEntry entree;
  void retirer() {
    if (entree.mounted) entree.remove();
  }

  entree = OverlayEntry(
    builder: (_) => _Pastille(
      texte: trf('Fremote {v} est prête', {'v': v.version}),
      onTap: () {
        retirer();
        if (context.mounted) showUpdateDialog(context, v);
      },
      onFin: retirer,
    ),
  );
  calque.insert(entree);
}

class _Pastille extends StatefulWidget {
  const _Pastille({required this.texte, required this.onTap, required this.onFin});
  final String texte;
  final VoidCallback onTap;
  final VoidCallback onFin;

  @override
  State<_Pastille> createState() => _PastilleState();
}

class _PastilleState extends State<_Pastille> {
  bool _visible = false;
  Timer? _minuterie;

  @override
  void initState() {
    super.initState();
    _minuterie = Timer(const Duration(milliseconds: 300), () {
      setState(() => _visible = true);
      _minuterie = Timer(const Duration(seconds: 9), () {
        setState(() => _visible = false);
        _minuterie = Timer(const Duration(milliseconds: 400), widget.onFin);
      });
    });
  }

  @override
  void dispose() {
    _minuterie?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 0,
      left: 12,
      right: 12,
      child: SafeArea(
        child: AnimatedSlide(
          offset: _visible ? Offset.zero : const Offset(0, -2),
          duration: const Duration(milliseconds: 300),
          child: Center(
            child: Material(
              elevation: 8,
              color: Colors.transparent,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: Ink(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                      colors: [Theme.of(context).colorScheme.primary, _violet]),
                ),
                child: InkWell(
                  onTap: widget.onTap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.download_rounded, color: Colors.white, size: 18),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(widget.texte,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
                      ),
                      const Icon(Icons.chevron_right_rounded, color: Colors.white, size: 18),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _taille(int octets) => '${(octets / 1e6).toStringAsFixed(octets < 1e7 ? 1 : 0)} Mo';

String _quand(DateTime? date) {
  if (date == null) return '';
  final ici = date.toLocal();
  final auj = DateTime.now();
  final jours = DateTime(auj.year, auj.month, auj.day)
      .difference(DateTime(ici.year, ici.month, ici.day))
      .inHours;
  final n = (jours / 24).round();
  if (n <= 0) return tr('publiée aujourd\'hui');
  if (n == 1) return tr('publiée hier');
  return trf('publiée il y a {n} jours', {'n': '$n'});
}

extension on Genre {
  Color get couleur => switch (this) {
        Genre.nouveaute => const Color(0xFF3B82F6),
        Genre.correctif => const Color(0xFF16A34A),
        Genre.rapidite => const Color(0xFFEA580C),
      };
  IconData get icone => switch (this) {
        Genre.nouveaute => Icons.auto_awesome_rounded,
        Genre.correctif => Icons.build_rounded,
        Genre.rapidite => Icons.bolt_rounded,
      };
  String get titre => switch (this) {
        Genre.nouveaute => 'Nouveautés',
        Genre.correctif => 'Correctifs',
        Genre.rapidite => 'Plus rapide',
      };
}

/// En-tête en dégradé : l'icône, la version et ce qu'il faut savoir.
class _Entete extends StatelessWidget {
  const _Entete({required this.badge, required this.titre, required this.detail});
  final String badge;
  final String titre;
  final String detail;

  @override
  Widget build(BuildContext context) {
    Widget rond(double cote) => Container(
        width: cote,
        height: cote,
        decoration: const BoxDecoration(color: Color(0x17FFFFFF), shape: BoxShape.circle));
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Theme.of(context).colorScheme.primary, _violet],
          ),
        ),
        child: Stack(children: [
          Positioned(top: -80, right: -70, child: rond(220)),
          Positioned(bottom: -60, right: 30, child: rond(120)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 22),
            child: Row(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.asset('assets/icon/icon.png', width: 64, height: 64),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                        color: const Color(0x38FFFFFF), borderRadius: BorderRadius.circular(99)),
                    child: Text(tr(badge).toUpperCase(),
                        style: const TextStyle(
                            color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                  ),
                  const SizedBox(height: 6),
                  Text(titre,
                      maxLines: 2,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          height: 1.2,
                          fontWeight: FontWeight.w900)),
                  const SizedBox(height: 3),
                  Text(detail,
                      style: const TextStyle(color: Color(0xE0FFFFFF), fontSize: 13, height: 1.35)),
                ]),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// « 5 Nouveautés », « 2 Correctifs »… à la ligne plutôt que coupées.
class _Puces extends StatelessWidget {
  const _Puces(this.groupes, {this.extra});
  final Map<Genre, List<String>> groupes;
  final String? extra;

  @override
  Widget build(BuildContext context) {
    Widget puce(Color couleur, String texte, [IconData? icone]) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
              color: couleur.withAlpha(38), borderRadius: BorderRadius.circular(99)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icone != null) ...[
              Icon(icone, color: couleur, size: 15),
              const SizedBox(width: 5),
            ],
            Text(texte,
                style: TextStyle(color: couleur, fontSize: 13, fontWeight: FontWeight.w600)),
          ]),
        );
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final e in groupes.entries)
        puce(e.key.couleur, '${e.value.length} · ${tr(e.key.titre)}', e.key.icone),
      if (extra != null) puce(Colors.grey, extra!),
    ]);
  }
}

/// Les changements par catégorie, avec « Tout voir ».
class _Changements extends StatefulWidget {
  const _Changements(this.groupes);
  final Map<Genre, List<String>> groupes;

  @override
  State<_Changements> createState() => _ChangementsState();
}

class _ChangementsState extends State<_Changements> {
  static const _replie = 4;
  final _ouverts = <Genre>{};

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final e in widget.groupes.entries) ...[
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 4),
          child: Row(children: [
            Icon(e.key.icone, color: e.key.couleur, size: 18),
            const SizedBox(width: 8),
            Text(e.key.titre,
                style: TextStyle(
                    color: e.key.couleur, fontSize: 16, fontWeight: FontWeight.bold)),
          ]),
        ),
        for (final ligne in _ouverts.contains(e.key) ? e.value : e.value.take(_replie))
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 7,
                height: 7,
                margin: const EdgeInsets.only(top: 7, right: 10),
                decoration: BoxDecoration(color: e.key.couleur, shape: BoxShape.circle),
              ),
              Expanded(
                  child: Text(ligne, style: const TextStyle(fontSize: 15, height: 1.35))),
            ]),
          ),
        if (e.value.length > _replie && !_ouverts.contains(e.key))
          TextButton(
            onPressed: () => setState(() => _ouverts.add(e.key)),
            child: Text(trf('Tout voir ({n})', {'n': '${e.value.length}'}),
                style: TextStyle(color: e.key.couleur, fontWeight: FontWeight.w600)),
          ),
      ],
    ]);
  }
}

/// La carte complète d'une nouvelle version.
class UpdatePage extends StatelessWidget {
  const UpdatePage({super.key, required this.version});
  final AvailableVersion version;

  void _dire(BuildContext context, String texte) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texte)));
  }

  Future<void> _installer(BuildContext context) async {
    final updater = Updater.instance;
    if (Platform.isIOS) {
      if (!await updater.installerIphone(version) && context.mounted) {
        _dire(context, 'SideStore / AltStore introuvable : télécharge l\'IPA.');
      }
      return;
    }
    try {
      if (!await updater.installer(version) && context.mounted) {
        _dire(context,
            'Autorise Fremote à installer des applis, puis appuie de nouveau sur Mettre à jour.');
      }
    } catch (_) {
      if (context.mounted) {
        _dire(context,
            'La mise à jour n\'a pas pu être téléchargée. Vérifie la connexion, puis réessaie.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final updater = Updater.instance;
    final nouvelles = Nouveautes.depuis(Nouveautes.lire(version.notes), Updater.currentVersion);
    final groupes = Nouveautes.ranger(nouvelles);
    final gris = TextStyle(color: AppColors.muted(context), fontSize: 13);
    final detail = [
      trf('tu as la {v}', {'v': Updater.currentVersion}),
      _quand(version.date),
      if (version.taille > 0) _taille(version.taille),
    ].where((t) => t.isNotEmpty).join(' · ');
    return ListenableBuilder(
      listenable: updater,
      builder: (context, _) {
        final occupe = updater.downloading;
        final part = updater.downloadProgress;
        return PopScope(
          canPop: !occupe,
          child: Scaffold(
            body: SafeArea(
              child: Column(children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(18),
                    children: [
                      _Entete(
                          badge: 'Nouvelle version',
                          titre: 'Fremote ${version.version}',
                          detail: detail),
                      const SizedBox(height: 14),
                      _Puces(groupes,
                          extra: nouvelles.length > 1
                              ? trf('{n} versions d\'un coup', {'n': '${nouvelles.length}'})
                              : null),
                      if (groupes.isEmpty)
                        Text('Améliorations et corrections.', style: gris)
                      else
                        _Changements(groupes),
                      const SizedBox(height: 18),
                      Row(children: [
                        Icon(Icons.lock_rounded, size: 15, color: AppColors.muted(context)),
                        const SizedBox(width: 6),
                        Expanded(
                            child: Text('Tes TV, tes apps et tes réglages sont gardés.',
                                style: gris)),
                      ]),
                      if (Platform.isIOS)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                              'Mettre à jour ouvre SideStore ou AltStore, qui fait le reste. Sinon, télécharge l\'IPA et installe-la avec iLoader ou Sideloadly.',
                              style: gris),
                        ),
                    ],
                  ),
                ),
                Container(
                  color: AppColors.field(context),
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (occupe) ...[
                      ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(value: part, minHeight: 6)),
                      const SizedBox(height: 6),
                      Text(
                          part == null
                              ? 'Ouverture de l\'installateur…'
                              : version.taille > 0
                                  ? '${_taille((part * version.taille).round())} / ${_taille(version.taille)}'
                                  : '${(part * 100).round()} %',
                          style: gris),
                      const SizedBox(height: 8),
                    ],
                    FilledButton(
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                      onPressed: occupe ? null : () => _installer(context),
                      child: const Text('Mettre à jour',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    ),
                    Wrap(alignment: WrapAlignment.spaceBetween, children: [
                      TextButton(
                        onPressed: occupe
                            ? null
                            : () {
                                updater.ignore(version);
                                Navigator.pop(context);
                              },
                        child: Text('Ignorer cette version', style: gris),
                      ),
                      if (Platform.isIOS)
                        TextButton(
                          onPressed: () => updater.openDownload(version),
                          child: const Text('Télécharger l\'IPA'),
                        ),
                      TextButton(
                        onPressed: occupe
                            ? null
                            : () {
                                updater.plusTard();
                                Navigator.pop(context);
                              },
                        child: const Text('Plus tard',
                            style: TextStyle(fontWeight: FontWeight.w600)),
                      ),
                    ]),
                  ]),
                ),
              ]),
            ),
          ),
        );
      },
    );
  }
}

/// Écran « Mises à jour » : la version installée, la recherche et l'historique.
class UpdateScreen extends StatefulWidget {
  const UpdateScreen({super.key});

  @override
  State<UpdateScreen> createState() => _UpdateScreenState();
}

class _UpdateScreenState extends State<UpdateScreen> {
  List<VersionNotes> _historique = const [];

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    try {
      final texte = await rootBundle.loadString('NOUVEAUTES.md');
      if (mounted) setState(() => _historique = Nouveautes.lire(texte));
    } catch (_) {
      // Sans historique, la page reste utile.
    }
  }

  Future<void> _chercher() async {
    final v = await Updater.instance.check(force: true);
    if (v != null && mounted) await showUpdateDialog(context, v);
  }

  @override
  Widget build(BuildContext context) {
    final updater = Updater.instance;
    final gris = TextStyle(color: AppColors.muted(context), fontSize: 13);
    return Scaffold(
      appBar: AppBar(title: const Text('Mises à jour')),
      body: ListenableBuilder(
        listenable: updater,
        builder: (context, _) {
          final v = updater.available;
          return ListView(
            padding: const EdgeInsets.all(18),
            children: [
              _Entete(
                badge: v != null
                    ? 'Nouvelle version'
                    : updater.checked && updater.error == null
                        ? 'À jour'
                        : 'Version installée',
                titre: 'Fremote ${v?.version ?? Updater.currentVersion}',
                detail: v != null
                    ? [
                        trf('tu as la {v}', {'v': Updater.currentVersion}),
                        _quand(v.date),
                      ].where((t) => t.isNotEmpty).join(' · ')
                    : Updater.auteur,
              ),
              const SizedBox(height: 14),
              if (updater.error != null && !updater.checking)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text('Vérification impossible. Regarde la connexion, puis réessaie.',
                      style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                onPressed: updater.checking
                    ? null
                    : v != null
                        ? () => showUpdateDialog(context, v)
                        : _chercher,
                icon: updater.checking
                    ? const SizedBox(
                        width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : Icon(v != null ? Icons.download_rounded : Icons.refresh_rounded),
                label: Text(v != null ? 'Mettre à jour' : 'Rechercher une mise à jour'),
              ),
              if (Platform.isIOS)
                TextButton.icon(
                  onPressed: updater.openInSideStore,
                  icon: const Icon(Icons.storefront_outlined),
                  label: const Text('Ajouter la source à SideStore'),
                ),
              TextButton.icon(
                onPressed: updater.openReleases,
                icon: const Icon(Icons.open_in_new_rounded),
                label: const Text('Toutes les versions (GitHub)'),
              ),
              if (_historique.isNotEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 12, bottom: 8),
                  child: Text('Historique',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                ),
              for (final h in _historique)
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: ExpansionTile(
                    key: ValueKey(h.version),
                    initiallyExpanded: h == _historique.first,
                    shape: const Border(),
                    title: Text('Fremote ${h.version}',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(trf('{n} changement(s)', {'n': '${h.lignes.length}'}),
                        style: gris),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    children: [_Changements(Nouveautes.ranger([h]))],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
