import 'package:flutter/material.dart' hide Text;
import 'i18n_text.dart';

/// Centre d'aide et guide de connexion.
class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  static const _faq = [
    (
      'Connecter ma Google TV',
      '1. Le téléphone et la TV doivent être sur le même Wi‑Fi.\n'
          '2. Menu ⋮ › Mes TV : Fremote cherche les TV sur le Wi‑Fi (cela peut prendre 20 secondes). '
          'Sinon, ajoute-la avec son adresse IP (sur la TV : Paramètres › Réseau et Internet › ton Wi‑Fi).\n'
          '3. Tape le code à 6 caractères affiché sur la TV. C\'est fait une seule fois.'
    ),
    (
      'Allumer la TV sans Wi‑Fi',
      'Réglages › Allumer sans Wi‑Fi › Associer à la TV. Sur la TV, ouvre Paramètres › Télécommandes et accessoires › Associer un accessoire, puis choisis Fremote ou le nom de ton téléphone. À faire une fois ; ensuite la TV répond en Bluetooth. Selon le modèle, l\'allumage depuis la veille peut demander une à deux secondes.',
    ),
    (
      'Le clavier ne tape rien',
      'Sélectionne d\'abord un champ de saisie sur la TV (recherche YouTube, Netflix…). Le texte du champ de la TV '
          's\'affiche en haut du clavier. Si des caractères manquent, change le mode du clavier dans Réglages.'
    ),
    (
      'Utiliser l\'Assistant',
      'Touche Assistant et dis ta commande : « ouvre Netflix », « ouvre YouTube et va sur la chaîne de H5 », '
          '« cherche Avatar sur Netflix », « monte le volume », « pause », « chaîne 5 », « accueil ». '
          'Autorise le micro et la reconnaissance vocale la première fois.'
    ),
    (
      'Caster des vidéos, musiques, photos',
      'Accueil › Vidéo / Audio / Photo : tous les fichiers du téléphone s\'affichent, coche ceux que tu veux puis Caster. '
          'Garde Fremote ouvert pendant la lecture. Formats conseillés : MP4 (H.264), MP3, JPEG.'
    ),
    (
      'Caster un lien',
      'Les liens YouTube s\'ouvrent dans l\'app YouTube de la TV. Les liens directs (mp4, m3u8, mp3) sont lus par '
          'le lecteur Cast. Les pages web classiques ne peuvent pas être castées.'
    ),
    (
      'Recopie de l\'écran',
      'Sur Android, Accueil › Recopier l\'écran › Ouvrir la recopie, puis choisis ta TV. '
          'Pour arrêter : notification « Caster » › Déconnecter. Sur iPhone, Apple ne permet pas la recopie vers une Google TV.'
    ),
    (
      'Installer un APK, transférer des fichiers, gérer les apps',
      'Ces fonctions utilisent le débogage de la TV, à activer une fois :\n'
          '1. Paramètres › Système › À propos : clique 7 fois sur « Build ».\n'
          '2. Options pour les développeurs : active « Débogage USB » puis « Débogage sans fil ».\n'
          '3. Dans « Débogage sans fil », choisis « Associer l\'appareil avec un code d\'association ».\n'
          '4. Dans Fremote (Apps de la TV) : « Associer avec un code », recopie l\'adresse, le port et le code.\n'
          '5. Indique ensuite le port de connexion affiché sous « Adresse IP et port » (ex. 35449), puis Connecter.\n'
          'Les fichiers transférés arrivent dans Téléchargements › Fremote.'
    ),
    (
      'Clavier de l\'ordinateur (Windows)',
      'Onglet Remote ouvert : flèches pour naviguer, Entrée pour OK, Échap pour Retour, Début pour Accueil, '
          'Espace pour lecture / pause, + et − pour le volume, M pour muet, P pour allumer, '
          'Page haut / Page bas pour les chaînes, et les chiffres.'
    ),
    (
      'Volume avec les boutons du téléphone',
      'Sur Android, les boutons de volume du téléphone règlent le volume de la TV quand Fremote est ouvert '
          '(désactivable dans Réglages).'
    ),
    (
      'Mises à jour',
      'Fremote vérifie chaque jour s\'il existe une nouvelle version (menu ⋮ › Réglages › Mises à jour). '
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
