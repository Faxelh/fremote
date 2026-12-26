import 'dart:io';

import 'package:flutter/material.dart' hide Text;

import '../services/i18n.dart';
import '../services/nos_applis.dart';
import '../services/updater.dart';
import 'i18n_text.dart';
import 'palette.dart';
import 'update_ui.dart';

/// « Nos applications » : les obtenir ou les mettre à jour depuis Fremote.
class NosApplisScreen extends StatefulWidget {
  const NosApplisScreen({super.key});

  @override
  State<NosApplisScreen> createState() => _NosApplisScreenState();
}

class _NosApplisScreenState extends State<NosApplisScreen> {
  final _service = NosApplis.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _service.actualiser());
  }

  Future<void> _obtenir(Appli a) async {
    if (Platform.isIOS) {
      if (await NosApplis.ajouterSource(a) || !mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('SideStore / AltStore introuvable : ouvre la page GitHub.')));
      return;
    }
    final lien = _service.publiees[a.depot]?.$2;
    await NosApplis.ouvrir(lien ?? '${a.page}/releases');
  }

  Widget _carte(Appli a) {
    final ici = a.systemes.contains(NosApplis.systeme);
    final version = a.estFremote ? Updater.currentVersion : _service.publiees[a.depot]?.$1;
    final icone = a.icone;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(13),
                  child: icone != null
                      ? Image.asset(icone, width: 56, height: 56)
                      : Container(
                          width: 56,
                          height: 56,
                          color: const Color(0xFF5856D6),
                          child: const Icon(Icons.download, color: Colors.white),
                        ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(a.nom, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(a.texte, style: TextStyle(color: AppColors.muted(context))),
                      const SizedBox(height: 4),
                      Text(
                        [
                          a.systemes.join(' · '),
                          if (version != null) trf('Version {v}', {'v': version}),
                        ].join('   '),
                        style: TextStyle(fontSize: 12, color: AppColors.faint(context)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (a.estFremote)
                  FilledButton(
                    onPressed: () => Navigator.push(
                        context, MaterialPageRoute<void>(builder: (_) => const UpdateScreen())),
                    child: const Text('Mises à jour'),
                  )
                else if (ici)
                  FilledButton(
                    onPressed: () => _obtenir(a),
                    child: Text(Platform.isIOS ? 'Ajouter à SideStore' : 'Télécharger'),
                  ),
                TextButton(
                  onPressed: () => NosApplis.ouvrir(a.page),
                  child: const Text('Page GitHub'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Nos applications')),
      body: ListenableBuilder(
        listenable: _service,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_service.cherche) const LinearProgressIndicator(),
            for (final a in NosApplis.catalogue) _carte(a),
          ],
        ),
      ),
    );
  }
}
