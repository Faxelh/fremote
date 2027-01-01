import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import '../protocol/autres_systemes.dart';
import '../services/discovery.dart';
import '../services/i18n.dart';
import '../services/reseau.dart';
import '../services/saisie_mac.dart';
import 'i18n_text.dart';
import 'palette.dart';

/// « Ma TV n'est pas dans la liste » : ce que la TV dit d'elle‑même, à copier et à envoyer.
class FicheTvScreen extends StatefulWidget {
  const FicheTvScreen({super.key, this.hote});
  final String? hote;

  @override
  State<FicheTvScreen> createState() => _FicheTvScreenState();
}

class _FicheTvScreenState extends State<FicheTvScreen> {
  final _ip = TextEditingController();
  String? _fiche;
  bool _cherche = false;

  @override
  void initState() {
    super.initState();
    _ip.text = widget.hote ?? '';
    if (widget.hote == null) {
      TvDiscovery.localPrefixes().then((p) {
        if (mounted && _ip.text.isEmpty && p.isNotEmpty) _ip.text = p.first;
      });
    }
  }

  @override
  void dispose() {
    _ip.dispose();
    super.dispose();
  }

  Future<void> _examiner() async {
    final hote = _ip.text.trim().replaceAll(RegExp(r'^\.+|\.+$'), '');
    if (!RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(hote)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Tape l\'adresse IP de la TV, par exemple 192.168.1.25.')));
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _cherche = true;
      _fiche = null;
    });
    String fiche;
    try {
      await Reseau.versTv();
      fiche = await FicheInconnue.rediger(hote);
    } catch (e) {
      fiche = '$e';
    }
    if (mounted) {
      setState(() {
        _cherche = false;
        _fiche = fiche;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Ma TV n\'est pas dans la liste')),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text('Fremote peut demander à la TV comment elle se présente sur le Wi‑Fi. Copie le résultat et envoie‑le au développeur : il sert à ajouter son système.',
                style: TextStyle(fontSize: 15)),
            const SizedBox(height: 8),
            Text('La fiche ne contient ni numéro de série, ni adresse MAC, ni adresse de ton réseau. Rien n\'est envoyé tout seul.',
                style: TextStyle(fontSize: 13, color: AppColors.muted(context))),
            const SizedBox(height: 16),
            TextField(
              controller: _ip,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [SaisieIp()],
              decoration: InputDecoration(labelText: tr('Adresse IP (ex. 192.168.1.25)'), border: const OutlineInputBorder()),
              onSubmitted: (_) => _examiner(),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _cherche ? null : _examiner,
              icon: _cherche
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.search),
              label: Text(_cherche ? 'Lecture de la TV…' : 'Lire la fiche de la TV'),
            ),
            if (_fiche case final fiche?) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: AppColors.card(context), borderRadius: BorderRadius.circular(16)),
                child: SelectableText(fiche, style: const TextStyle(fontSize: 12.5, height: 1.4)),
              ),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: fiche));
                  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Fiche copiée.')));
                },
                icon: const Icon(Icons.copy),
                label: const Text('Copier la fiche'),
              ),
            ],
          ],
        ),
      );
}
