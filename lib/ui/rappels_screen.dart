import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import '../services/app_state.dart';
import '../services/i18n.dart';
import '../services/rappels.dart';
import 'i18n_text.dart';
import 'palette.dart';

/// « Préviens-moi » : le nom d'un programme, sa chaîne et son heure.
class RappelsScreen extends StatefulWidget {
  const RappelsScreen({super.key});

  @override
  State<RappelsScreen> createState() => _RappelsScreenState();
}

class _RappelsScreenState extends State<RappelsScreen> {
  final rappels = Rappels.instance;

  @override
  void initState() {
    super.initState();
    rappels.charger();
  }

  static String _repete(int jours) => switch (jours) { 1 => tr('Chaque jour'), 7 => tr('Chaque semaine'), _ => tr('Une fois') };

  Future<void> _ajouter() async {
    final nom = TextEditingController();
    final numero = TextEditingController();
    final t = DateTime.now().add(const Duration(hours: 1));
    var quand = DateTime(t.year, t.month, t.day, t.hour);
    if (!quand.isAfter(DateTime.now())) quand = quand.add(const Duration(hours: 1));
    var jours = 0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refaire) {
          final l = MaterialLocalizations.of(ctx);
          return AlertDialog(
            title: const Text('Nouveau rappel'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(controller: nom, autofocus: true, decoration: InputDecoration(labelText: tr('Nom du programme'))),
                  const SizedBox(height: 8),
                  TextField(
                    controller: numero,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                    decoration: InputDecoration(labelText: tr('Chaîne (facultatif)')),
                  ),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () async {
                          final d = await showDatePicker(
                            context: ctx,
                            initialDate: quand,
                            firstDate: DateTime.now(),
                            lastDate: DateTime.now().add(const Duration(days: 365)),
                          );
                          if (d != null) refaire(() => quand = DateTime(d.year, d.month, d.day, quand.hour, quand.minute));
                        },
                        child: Text(l.formatShortDate(quand)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () async {
                          final h = await showTimePicker(context: ctx, initialTime: TimeOfDay.fromDateTime(quand));
                          if (h != null) refaire(() => quand = DateTime(quand.year, quand.month, quand.day, h.hour, h.minute));
                        },
                        child: Text(l.formatTimeOfDay(TimeOfDay.fromDateTime(quand), alwaysUse24HourFormat: true)),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final j in const [0, 1, 7])
                        ChoiceChip(
                          label: Text(_repete(j)),
                          selected: jours == j,
                          onSelected: (_) => refaire(() => jours = j),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Ajouter')),
            ],
          );
        },
      ),
    );
    if (ok != true || !mounted) return;
    void dire(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
    if (nom.text.trim().isEmpty) return dire('Donne un nom au programme.');
    if (jours == 0 && !quand.isAfter(DateTime.now())) return dire('Cette heure est déjà passée.');
    final n = numero.text.trim();
    var fait = false;
    try {
      fait = await rappels.ajouter(nom: nom.text.trim(), numero: n, quand: quand, jours: jours);
    } catch (_) {}
    if (mounted && !fait) dire('Autorise les notifications de Fremote dans les réglages du téléphone, puis recommence.');
  }

  @override
  Widget build(BuildContext context) {
    final l = MaterialLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Rappels')),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add_alert_outlined),
        label: const Text('Nouveau rappel'),
        onPressed: _ajouter,
      ),
      body: ListenableBuilder(
        listenable: rappels,
        builder: (context, _) {
          if (rappels.liste.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  'Un match, un film, une série : Fremote te prévient à l\'heure, même fermé.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.muted(context)),
                ),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              for (final r in rappels.liste)
                () {
                  final q = r.prochain(DateTime.now()) ?? r.quand;
                  final heure = l.formatTimeOfDay(TimeOfDay.fromDateTime(q), alwaysUse24HourFormat: true);
                  return ListTile(
                    leading: const Icon(Icons.notifications_active_outlined),
                    title: Text(r.nom),
                    subtitle: Text('${l.formatShortDate(q)} · $heure · ${_repete(r.jours)}'),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (r.numero.isNotEmpty)
                        TextButton(
                          onPressed: () => AppState.instance.allerChaine(r.numero),
                          child: Text(r.numero),
                        ),
                      IconButton(
                        tooltip: tr('Supprimer'),
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => rappels.retirer(r),
                      ),
                    ]),
                  );
                }(),
            ],
          );
        },
      ),
    );
  }
}
