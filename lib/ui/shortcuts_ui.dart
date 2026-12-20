import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import '../protocol/keycodes.dart';
import '../services/adb_service.dart';
import '../services/app_state.dart';
import '../services/i18n.dart';
import '../services/shortcuts.dart';
import 'i18n_text.dart';
import 'palette.dart';

/// Les touches proposées à l'enregistrement, avec leur nom lisible.
const _touchesConnues = <(String, int, IconData)>[
  ('Haut', TvKey.up, Icons.keyboard_arrow_up),
  ('Bas', TvKey.down, Icons.keyboard_arrow_down),
  ('Gauche', TvKey.left, Icons.keyboard_arrow_left),
  ('Droite', TvKey.right, Icons.keyboard_arrow_right),
  ('OK', TvKey.center, Icons.circle_outlined),
  ('Retour', TvKey.back, Icons.arrow_back),
  ('Accueil', TvKey.home, Icons.home),
  ('Menu', TvKey.menu, Icons.menu),
  ('Recherche', TvKey.search, Icons.search),
  ('Lecture', TvKey.playPause, Icons.play_arrow),
  ('Précédent', TvKey.previous, Icons.skip_previous),
  ('Suivant', TvKey.next, Icons.skip_next),
];

String _nomTouche(int code) {
  for (final t in _touchesConnues) {
    if (t.$2 == code) return t.$1;
  }
  return 'Touche $code';
}

IconData _iconeTouche(int code) {
  for (final t in _touchesConnues) {
    if (t.$2 == code) return t.$3;
  }
  return Icons.radio_button_unchecked;
}

/// Bande de petites icônes, une par raccourci, posée au-dessus de la
/// télécommande. Chaque icône déclenche son chemin dans l'app de la TV.
class ShortcutsBar extends StatelessWidget {
  const ShortcutsBar({super.key});

  @override
  Widget build(BuildContext context) {
    final store = Raccourcis.instance;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        return SizedBox(
          height: 74,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            children: [
              for (final r in store.liste)
                _Pastille(
                  icone: r.iconeData,
                  couleur: r.couleurData,
                  nom: store.enCours == r.id && store.total > 0
                      ? '${store.etape}/${store.total}'
                      : r.nom,
                  actif: store.enCours == r.id,
                  onTap: () => store.jouer(r),
                  onLongPress: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                          builder: (_) => ShortcutEditScreen(raccourci: r))),
                ),
              _Pastille(
                icone: store.liste.isEmpty ? Icons.bolt : Icons.add,
                couleur: AppColors.muted(context),
                nom: store.liste.isEmpty ? tr('Raccourcis') : tr('Ajouter'),
                onTap: () => Navigator.push(context,
                    MaterialPageRoute<void>(builder: (_) => const ShortcutsScreen())),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Pastille extends StatelessWidget {
  const _Pastille({
    required this.icone,
    required this.couleur,
    required this.nom,
    required this.onTap,
    this.onLongPress,
    this.actif = false,
  });

  final IconData icone;
  final Color couleur;
  final String nom;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool actif;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          width: 62,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: couleur.withValues(alpha: actif ? 0.42 : 0.16),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: actif
                    ? Padding(
                        padding: const EdgeInsets.all(12),
                        child: CircularProgressIndicator(
                            strokeWidth: 2.4, color: couleur),
                      )
                    : Icon(icone, color: couleur, size: 23),
              ),
              const SizedBox(height: 4),
              Text(nom,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 10.5)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Liste des raccourcis : créer, modifier, réordonner, supprimer.
class ShortcutsScreen extends StatelessWidget {
  const ShortcutsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = Raccourcis.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('Raccourcis')),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('Nouveau'),
        onPressed: () => _choisirModele(context),
      ),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          if (store.liste.isEmpty) {
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const SizedBox(height: 20),
                Icon(Icons.bolt, size: 56, color: AppColors.muted(context)),
                const SizedBox(height: 12),
                const Text(
                  'Une icône, un chemin',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 10),
                Text(
                  'Dans les apps de la TV, « Reprendre », « Favoris » ou « Mes téléchargements » '
                  'demandent toujours la même suite d\'appuis. Enregistre-la une fois : '
                  'elle devient une petite icône sur la télécommande.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.muted(context)),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('Créer mon premier raccourci'),
                  onPressed: () => _choisirModele(context),
                  style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52)),
                ),
              ],
            );
          }
          return ReorderableListView(
            padding: const EdgeInsets.only(bottom: 96),
            onReorder: (de, vers) =>
                store.deplacer(de, vers > de ? vers - 1 : vers),
            children: [
              for (final r in store.liste)
                ListTile(
                  key: ValueKey(r.id),
                  leading: CircleAvatar(
                    backgroundColor: r.couleurData.withValues(alpha: 0.18),
                    child: Icon(r.iconeData, color: r.couleurData),
                  ),
                  title: Text(r.nom),
                  subtitle: Text(_resume(r), maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: tr('Essayer'),
                        icon: const Icon(Icons.play_circle_outline),
                        onPressed: () => store.jouer(r),
                      ),
                      const Icon(Icons.drag_handle),
                    ],
                  ),
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                          builder: (_) => ShortcutEditScreen(raccourci: r))),
                ),
            ],
          );
        },
      ),
    );
  }

  static String _resume(Raccourci r) {
    final bouts = <String>[];
    if (r.app.isNotEmpty) bouts.add(r.app.startsWith('http') ? r.app : r.app);
    if (r.touches.isNotEmpty) {
      bouts.add(r.touches.map(_nomTouche).join(' › '));
    }
    if (r.texte.isNotEmpty) bouts.add('« ${r.texte} »');
    return bouts.isEmpty ? tr('Rien d\'enregistré') : bouts.join(' · ');
  }

  static void _choisirModele(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SizedBox(
        height: MediaQuery.of(ctx).size.height * 0.68,
        child: ListView(
          children: [
            ListTile(
              title: const Text('Partir d\'un modèle',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text('Le nom et l\'icône sont prêts, tu n\'enregistres que le chemin.'),
            ),
            for (final m in Raccourcis.modeles)
              ListTile(
                leading: CircleAvatar(
                  backgroundColor:
                      Raccourcis.couleurs[m.couleur].withValues(alpha: 0.18),
                  child: Icon(Raccourcis.icones[m.icone],
                      color: Raccourcis.couleurs[m.couleur]),
                ),
                title: Text(m.nom),
                onTap: () {
                  Navigator.pop(ctx);
                  Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => ShortcutEditScreen(
                        raccourci: Raccourci(
                          id: Raccourcis.instance.nouvelId,
                          nom: m.nom,
                          icone: m.icone,
                          couleur: m.couleur,
                        ),
                        nouveau: true,
                      ),
                    ),
                  );
                },
              ),
            const Divider(),
            ListTile(
              leading: const CircleAvatar(child: Icon(Icons.edit)),
              title: const Text('Vide, à remplir moi-même'),
              onTap: () {
                Navigator.pop(ctx);
                Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => ShortcutEditScreen(
                      raccourci: Raccourci(
                          id: Raccourcis.instance.nouvelId, nom: ''),
                      nouveau: true,
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }
}

/// Création et modification d'un raccourci, avec enregistrement des appuis.
class ShortcutEditScreen extends StatefulWidget {
  const ShortcutEditScreen({super.key, required this.raccourci, this.nouveau = false});
  final Raccourci raccourci;
  final bool nouveau;

  @override
  State<ShortcutEditScreen> createState() => _ShortcutEditScreenState();
}

class _ShortcutEditScreenState extends State<ShortcutEditScreen> {
  late Raccourci r = widget.raccourci.copie();
  late final _nom = TextEditingController(text: r.nom);
  late final _texte = TextEditingController(text: r.texte);
  final app = AppState.instance;
  final adb = AdbService.instance;

  bool _enregistre = false;
  DateTime _dernier = DateTime.now();

  /// Position dans le rejeu pas à pas.
  int _pas = 0;

  /// Le bouton segmenté n'accepte que ses propres valeurs : on prend la
  /// plus proche de celle enregistrée.
  static double _vitesseProche(double v) {
    const choix = [0.6, 1.0, 1.8, 3.0];
    var meilleur = choix.first;
    for (final c in choix) {
      if ((c - v).abs() < (meilleur - v).abs()) meilleur = c;
    }
    return meilleur;
  }

  void _pasAPas() {
    if (r.touches.isEmpty) return;
    if (_pas >= r.touches.length) _pas = 0;
    app.sendKey(r.touches[_pas]);
    HapticFeedback.selectionClick();
    setState(() => _pas = _pas + 1 >= r.touches.length ? 0 : _pas + 1);
  }

  @override
  void dispose() {
    _nom.dispose();
    _texte.dispose();
    super.dispose();
  }

  void _appui(int code) {
    HapticFeedback.selectionClick();
    // L'appui part vraiment vers la TV : on enregistre en naviguant.
    app.sendKey(code);
    if (!_enregistre) return;
    final maintenant = DateTime.now();
    final ecart = maintenant.difference(_dernier).inMilliseconds;
    _dernier = maintenant;
    setState(() {
      r.touches.add(code);
      r.pauses.add(r.touches.length == 1 ? 300 : ecart.clamp(150, 5000));
    });
  }

  Future<void> _enregistrer() async {
    r.nom = _nom.text.trim().isEmpty ? tr('Raccourci') : _nom.text.trim();
    r.texte = _texte.text.trim();
    await Raccourcis.instance.remplacer(r);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final pret = app.connection != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.nouveau ? tr('Nouveau raccourci') : tr('Modifier')),
        actions: [
          if (!widget.nouveau)
            IconButton(
              tooltip: tr('Supprimer'),
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                await Raccourcis.instance.retirer(r.id);
                if (context.mounted) Navigator.pop(context);
              },
            ),
          TextButton(onPressed: _enregistrer, child: const Text('Enregistrer')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          TextField(
            controller: _nom,
            decoration: InputDecoration(
              labelText: tr('Nom'),
              filled: true,
              fillColor: AppColors.field(context),
              border: const OutlineInputBorder(borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 18),
          const Text('Icône', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < Raccourcis.icones.length; i++)
                InkWell(
                  onTap: () => setState(() => r.icone = i),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: r.icone == i
                          ? r.couleurData.withValues(alpha: 0.3)
                          : AppColors.key(context),
                      borderRadius: BorderRadius.circular(12),
                      border: r.icone == i
                          ? Border.all(color: r.couleurData, width: 2)
                          : null,
                    ),
                    child: Icon(Raccourcis.icones[i], size: 22),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          const Text('Couleur', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 0; i < Raccourcis.couleurs.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: InkWell(
                    onTap: () => setState(() => r.couleur = i),
                    customBorder: const CircleBorder(),
                    child: CircleAvatar(
                      radius: 16,
                      backgroundColor: Raccourcis.couleurs[i],
                      child: r.couleur == i
                          ? const Icon(Icons.check, size: 17, color: Colors.white)
                          : null,
                    ),
                  ),
                ),
            ],
          ),

          const SizedBox(height: 20),
          const Text('Ouvrir d\'abord (optionnel)',
              style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text(
            'Utile quand le chemin se trouve dans une app précise. Sans ADB, '
            'lance l\'app à la main avant d\'enregistrer.',
            style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(r.app.isEmpty ? tr('Aucune app') : r.app,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              if (r.app.isNotEmpty)
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => r.app = ''),
                ),
              TextButton(
                onPressed: adb.apps.isEmpty ? null : _choisirApp,
                child: Text(adb.apps.isEmpty ? tr('ADB requis') : tr('Choisir')),
              ),
            ],
          ),

          const SizedBox(height: 20),
          Row(
            children: [
              const Expanded(
                  child: Text('Chemin enregistré',
                      style: TextStyle(fontWeight: FontWeight.w600))),
              if (r.touches.isNotEmpty)
                TextButton(
                  onPressed: () => setState(() {
                    r.touches.clear();
                    r.pauses.clear();
                  }),
                  child: const Text('Effacer'),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (r.touches.isEmpty)
            Text('Rien pour le moment.',
                style: TextStyle(color: AppColors.faint(context)))
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var i = 0; i < r.touches.length; i++)
                  InputChip(
                    avatar: Icon(_iconeTouche(r.touches[i]), size: 16),
                    label: Text('${i + 1}. ${_nomTouche(r.touches[i])}'),
                    tooltip: tr('Toucher pour répéter cette étape'),
                    onPressed: () => setState(() {
                      r.touches.insert(i + 1, r.touches[i]);
                      r.pauses.insert(
                          i + 1, i < r.pauses.length ? r.pauses[i] : 300);
                    }),
                    onDeleted: () => setState(() {
                      r.touches.removeAt(i);
                      if (i < r.pauses.length) r.pauses.removeAt(i);
                    }),
                  ),
              ],
            ),

          if (r.touches.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                  'Touche une étape pour la répéter (pour traverser un menu), la croix pour l\'enlever.',
                  style: TextStyle(fontSize: 12, color: AppColors.faint(context))),
            ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: pret
                ? () => setState(() {
                      _enregistre = !_enregistre;
                      _dernier = DateTime.now();
                    })
                : null,
            icon: Icon(_enregistre ? Icons.stop : Icons.fiber_manual_record),
            label: Text(_enregistre ? tr('Arrêter l\'enregistrement') : tr('Enregistrer mes appuis')),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              backgroundColor: _enregistre ? Theme.of(context).colorScheme.error : null,
            ),
          ),
          if (!pret)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Connecte-toi à la TV pour enregistrer le chemin.',
                  style: TextStyle(color: AppColors.faint(context))),
            ),
          const SizedBox(height: 10),
          Text(
            _enregistre
                ? 'Navigue avec les touches ci-dessous : chaque appui part vers la TV et s\'ajoute au chemin.'
                : 'Touche « Enregistrer mes appuis », puis refais le chemin sur la TV.',
            style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
          ),
          const SizedBox(height: 12),
          Material(
            color: AppColors.card(context),
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  for (final t in _touchesConnues)
                    SizedBox(
                      width: 72,
                      child: OutlinedButton(
                        onPressed: pret ? () => _appui(t.$2) : null,
                        style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 10)),
                        child: Column(
                          children: [
                            Icon(t.$3, size: 20),
                            const SizedBox(height: 2),
                            Text(t.$1,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 10)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 20),
          TextField(
            controller: _texte,
            decoration: InputDecoration(
              labelText: tr('Texte à écrire à la fin (optionnel)'),
              hintText: tr('Par exemple le titre à chercher'),
              filled: true,
              fillColor: AppColors.field(context),
              border: const OutlineInputBorder(borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              const Expanded(child: Text('Attente après l\'ouverture de l\'app')),
              Text('${(r.attente / 1000).toStringAsFixed(1)} s'),
            ],
          ),
          Slider(
            value: r.attente.toDouble(),
            min: 500,
            max: 10000,
            divisions: 19,
            onChanged: (v) => setState(() => r.attente = v.round()),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              const Expanded(
                  child: Text('Cibles (plus fiable que les directions)',
                      style: TextStyle(fontWeight: FontWeight.w600))),
              IconButton(
                tooltip: tr('Ajouter une cible'),
                icon: const Icon(Icons.add_circle_outline),
                onPressed: adb.connected ? _ajouterCible : null,
              ),
            ],
          ),
          Text(
            adb.connected
                ? 'Une cible, c\'est le nom d\'un bouton affiché sur la TV. Fremote le '
                    'retrouve où qu\'il soit, même si la grille a changé depuis.'
                : 'Une cible, c\'est le nom d\'un bouton affiché sur la TV. Il faut l\'ADB '
                    'connecté pour lire les noms et pour les toucher.',
            style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
          ),
          const SizedBox(height: 8),
          if (r.cibles.isEmpty)
            Text('Aucune cible.',
                style: TextStyle(color: AppColors.faint(context)))
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var i = 0; i < r.cibles.length; i++)
                  Chip(
                    avatar: const Icon(Icons.my_location, size: 16),
                    label: Text(r.cibles[i]),
                    onDeleted: () => setState(() => r.cibles.removeAt(i)),
                  ),
              ],
            ),

          const SizedBox(height: 18),
          const Text('Vitesse de rejeu', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text(
            'Certaines apps déplacent le curseur lentement. Au moindre doute, ralentis.',
            style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
          ),
          const SizedBox(height: 8),
          SegmentedButton<double>(
            segments: const [
              ButtonSegment(value: 0.6, label: Text('Rapide')),
              ButtonSegment(value: 1.0, label: Text('Normal')),
              ButtonSegment(value: 1.8, label: Text('Lent')),
              ButtonSegment(value: 3.0, label: Text('Très lent')),
            ],
            selected: {_vitesseProche(r.vitesse)},
            onSelectionChanged: (v) => setState(() => r.vitesse = v.first),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: r.touches.isEmpty || !pret ? null : _pasAPas,
                  icon: const Icon(Icons.skip_next),
                  label: Text(_pas >= r.touches.length
                      ? tr('Pas à pas')
                      : trf('Étape {n}', {'n': '${_pas + 1}'})),
                  style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(50)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: r.touches.isEmpty && r.app.isEmpty
                      ? null
                      : () => Raccourcis.instance.jouer(r),
                  icon: const Icon(Icons.play_circle_outline),
                  label: const Text('Tout rejouer'),
                  style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(50)),
                ),
              ),
            ],
          ),
          if (r.touches.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _pas >= r.touches.length
                    ? tr('Pas à pas : envoie une étape à la fois pour voir où le chemin dérape.')
                    : trf('Prochaine étape : {t}',
                        {'t': _nomTouche(r.touches[_pas])}),
                style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
              ),
            ),
        ],
      ),
    );
  }

  /// Liste ce qui est affiché sur la TV pour choisir un bouton par son nom.
  Future<void> _ajouterCible() async {
    final saisie = TextEditingController();
    List<({String nom, int x, int y})>? elements;
    String? souci;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, maj) {
          Future<void> lire() async {
            maj(() {
              souci = null;
              elements = null;
            });
            try {
              final e = await adb.uiElements();
              maj(() => elements = e);
            } catch (err) {
              maj(() => souci = '$err');
            }
          }

          if (elements == null && souci == null) lire();
          return SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.75,
            child: Column(
              children: [
                ListTile(
                  title: const Text('Ce qui est affiché sur la TV',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  trailing: IconButton(
                      icon: const Icon(Icons.refresh), onPressed: lire),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextField(
                    controller: saisie,
                    decoration: InputDecoration(
                      hintText: tr('… ou tape le nom du bouton'),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.add),
                        onPressed: () {
                          final v = saisie.text.trim();
                          if (v.isEmpty) return;
                          setState(() => r.cibles.add(v));
                          Navigator.pop(ctx);
                        },
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                if (souci != null)
                  Expanded(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(souci!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: Theme.of(ctx).colorScheme.error)),
                      ),
                    ),
                  )
                else if (elements == null)
                  const Expanded(child: Center(child: CircularProgressIndicator()))
                else if (elements!.isEmpty)
                  Expanded(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'Cette app ne donne aucun nom de bouton. Reste sur les '
                          'directions enregistrées pour elle.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: AppColors.muted(ctx)),
                        ),
                      ),
                    ),
                  )
                else
                  Expanded(
                    child: ListView.builder(
                      itemCount: elements!.length,
                      itemBuilder: (_, i) {
                        final e = elements![i];
                        return ListTile(
                          dense: true,
                          leading: const Icon(Icons.my_location, size: 20),
                          title: Text(e.nom),
                          onTap: () {
                            setState(() => r.cibles.add(e.nom));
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
    saisie.dispose();
  }

  void _choisirApp() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SizedBox(
        height: MediaQuery.of(ctx).size.height * 0.7,
        child: ListView.builder(
          itemCount: adb.apps.length,
          itemBuilder: (_, i) {
            final a = adb.apps[i];
            return ListTile(
              title: Text(a.label),
              subtitle: Text(a.package, maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () {
                setState(() => r.app = a.package);
                Navigator.pop(ctx);
              },
            );
          },
        ),
      ),
    );
  }
}
