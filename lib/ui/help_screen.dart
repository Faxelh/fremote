import 'package:flutter/material.dart';

/// Centre d'aide et guide de connexion.
class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  static const _faq = [
    (
      'Connecter ma Google TV',
      '1. Le téléphone et la TV doivent être sur le même Wi‑Fi.\n'
          '2. Menu ⋮ › Mes TV : ta TV apparaît dans « Sur ce Wi‑Fi ». Sinon, ajoute-la avec son adresse IP '
          '(sur la TV : Paramètres › Réseau et Internet › ton Wi‑Fi).\n'
          '3. Tape le code à 6 caractères affiché sur la TV. C\'est fait une seule fois.'
    ),
    (
      'Le clavier ne tape rien',
      'Sélectionne d\'abord un champ de saisie sur la TV (recherche YouTube, Netflix…). '
          'Si des caractères manquent, change le mode du clavier dans Réglages : « Touches » '
          '(par défaut, le plus fiable) ou « Texte ».'
    ),
    (
      'L\'Assistant ne m\'entend pas',
      'Touche le bouton Assistant, parle, puis touche-le de nouveau (ou attends 10 s). '
          'Autorise le micro quand le téléphone le demande. Certaines TV demandent que l\'Assistant Google '
          'soit activé dans leurs paramètres.'
    ),
    (
      'Caster des vidéos, musiques, photos',
      'Onglet Accueil › Caster une vidéo / musique / photo. Le fichier est lu par le Chromecast intégré de la TV '
          'depuis le téléphone : garde FRemote ouvert pendant la lecture. Formats conseillés : MP4 (H.264), MP3, JPEG.'
    ),
    (
      'Caster un lien',
      'Les liens YouTube s\'ouvrent dans l\'app YouTube de la TV. Les liens directs (mp4, m3u8, mp3) sont lus par '
          'le lecteur Cast. Les pages web classiques ne peuvent pas être castées.'
    ),
    (
      'Recopie de l\'écran',
      'Sur Android, le bouton « Recopier l\'écran » ouvre la fonction Caster du téléphone (ou Google Home) : '
          'choisis ta TV dans la liste. Sur iPhone, Apple ne permet pas la recopie vers une Google TV.'
    ),
    (
      'Installer un APK, transférer des fichiers, gérer les apps',
      'Ces fonctions utilisent le débogage ADB de la TV, à activer une fois :\n'
          '1. Paramètres › Système › À propos : clique 7 fois sur « Build ».\n'
          '2. Système › Options pour les développeurs : active « Débogage USB ».\n'
          '3. Dans FRemote, appuie sur Connecter puis accepte « Autoriser le débogage » sur la TV '
          '(coche « Toujours autoriser »).\n'
          'Les fichiers transférés arrivent dans Téléchargements › FRemote.'
    ),
    (
      'Mises à jour',
      'FRemote vérifie chaque jour s\'il existe une nouvelle version (menu ⋮ › Réglages › Mises à jour). '
          'Android : installation directe. iPhone : SideStore / AltStore, ou IPA pour Sideloadly.'
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Centre d\'aide')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          for (final (q, a) in _faq)
            Card(
              child: ExpansionTile(
                title: Text(q, style: const TextStyle(fontWeight: FontWeight.w600)),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [Text(a)],
              ),
            ),
        ],
      ),
    );
  }
}
