<p align="center"><img src="assets/icon/icon.png" width="108" alt="Icône de Fremote"></p>

# Fremote 📺

Télécommande **Google TV / Android TV** pour **iPhone, Android et Windows**, écrite en Flutter par Faxel Kwadio.

| Appareil | Fichier | Installation |
|---|---|---|
| 🍎 iPhone | `Fremote.ipa` | [Avec SideStore](#-iphone) |
| 🤖 Android | `Fremote.apk` | [Directement sur le téléphone](#-android) |
| 🪟 Windows 10 / 11 | `Fremote-Setup.exe` | Lancer le fichier, sans droit d'administrateur |

Tous les fichiers sont dans les [**Releases**](https://github.com/Faxelh/fremote/releases). Fremote s'installe aussi depuis [Cinevo](https://github.com/Faxelh/Cinevo) et [Music](https://github.com/Faxelh/Music), dans **Réglages › Nos applications**.

Fremote parle le même protocole que l'app officielle Google TV (*Android TV Remote v2*). Aucune app à installer sur la télé — mais selon ce que tu veux en faire, deux réglages de la TV sont à activer.

Fremote se sépare en deux moitiés, et il vaut mieux le savoir avant de commencer :

- **Sans rien activer sur la TV** : la télécommande, le clavier, le pavé tactile, les boutons de volume, l'Assistant, l'envoi de liens, le cast des photos, vidéos et musiques, et la diffusion créative. Un code d'appairage à six caractères, une fois, et c'est tout.
- **Avec le mode développeur et le débogage ADB activés sur la TV** : l'écran tactile, l'installation d'APK, la liste des apps installées et le transfert de fichiers. Ces fonctions pilotent la TV plus profondément que ne le permet le protocole de la télécommande. L'activation se fait une seule fois, dans les réglages de la télé, et Fremote explique la marche à suivre.

Tout est gratuit, sans compte, sans publicité et sans abonnement.

---

## ✨ Ce que Fremote sait faire

### Télécommande et saisie

- 🔍 **Trouver la TV** toute seule sur le Wi‑Fi (mDNS Android TV + Chromecast, balayage du réseau), ou par adresse IP
- 🔐 **Appairage** par le code à 6 caractères affiché sur la télé, une seule fois ; la reconnexion est ensuite automatique
- 🎮 **Télécommande complète** : croix directionnelle, OK, retour, accueil, Assistant, allumage, source, réglages, volume, muet, chaînes, lecture, pavé numérique
- ⚡ **Allumer sans Wi‑Fi** (Android) : infrarouge si le téléphone a un émetteur (192 marques, dont 37 où Fremote cherche le bon code parmi une centaine), sinon télécommande Bluetooth à associer une fois. L'allumage par Bluetooth dépend du modèle de TV. Sur iPhone et Android : réveil par le réseau pour les TV qui y restent en veille
- ⌨️ **Clavier** : ce que tu tapes sur le téléphone arrive dans le champ de la TV. Clavier du téléphone ou AZERTY intégré, au choix
- 👆 **Pavé tactile** : glisser pour naviguer, toucher pour valider, appui long pour maintenir OK
- 🔊 **Boutons de volume du téléphone → TV**, sur Android comme sur iPhone
- 📡 **Plusieurs TV** enregistrées, avec bascule rapide, et **« Libérer la TV »** pour passer la main à un autre téléphone
- 🎙️ **Assistant** : la commande est comprise sur le téléphone puis exécutée (ouvrir une app, chercher sur YouTube, volume, chaînes…)

### Envoyer et diffuser

- 📺 **Envoyer à la TV** : colle un lien (YouTube, Netflix, Prime Video, Disney+, Twitch, Dailymotion, Vimeo, IMDb, Molotov, Spotify…) et la bonne app s'ouvre sur la télé. Historique daté, favoris, grille de sites fréquents modifiable
- 🎞️ **Caster** vidéos, musique et photos du téléphone : lecture, pause, avance, file d'attente
- ✨ **Diffusion créative** : diaporamas (Souvenirs, Fête, Galerie, Anniversaire ou modèle perso), album entier en un geste, tri, arrêt automatique
- 🖼️ **Galerie intégrée** : tous les fichiers du téléphone s'affichent, tu coches ce que tu envoies
- 📲 **Recopie de l'écran** du téléphone sur la TV (Android)

### Gérer la TV (demande l'ADB)

- 👆 **Écran tactile** : l'image de la TV s'affiche sur le téléphone et tes touchers sont renvoyés aux bonnes coordonnées. Indispensable pour les apps pensées pour un téléphone, où la croix directionnelle n'atteint pas la moitié des boutons. Pincement pour agrandir, mode plein écran
- 📦 **Installer un APK** depuis le téléphone, en flux direct dans l'installeur de la TV
- 🗂️ **Apps de la TV** : ouvrir, forcer l'arrêt, désinstaller
- 📁 **Transfert de fichiers** vers la TV

### Raccourcis

- ⚡ Une petite icône rejoue un chemin dans une app de la TV : « Reprendre », « Favoris », « Mes téléchargements », « TV en direct »…
- 🎬 Le chemin s'enregistre **en naviguant** : chaque appui part vers la TV et s'ajoute au raccourci, avec son timing
- 🧩 Un raccourci peut ouvrir l'app, rejouer les appuis, puis écrire un texte
- 🐢 Vitesse de rejeu réglable et **rejeu pas à pas** pour voir où un chemin dérape

### Confort

- 🌗 Thème sombre, clair ou comme le téléphone ; couleur, police et taille du texte réglables
- 🎨 Icône de l'app au choix (Original, Nuit, Corail, Forêt, Violet, Minimal)
- 🌍 Français, anglais, espagnol, russe, allemand
- 📱 Interface adaptée au téléphone, à la tablette et au paysage
- 🧩 Widget d'écran d'accueil Android (allumage, volume, muet, lecture, clavier)
- 🔄 **Mises à jour intégrées** : Fremote repère la nouvelle version et l'installe (Android) ou l'ouvre dans SideStore/AltStore (iPhone)

---

## 🚧 Ce que Fremote ne peut pas faire

Autant le dire tout de suite, ces limites ne viennent pas de l'app :

- **iPhone : pas de recopie d'écran vers une Google TV.** Apple n'ouvre pas l'AirPlay à d'autres fabricants. « Envoyer à la TV » remplit ce rôle autrement.
- **iPhone : pas d'appairage ADB sans fil.** Le protocole d'appairage d'Android n'est pas accessible depuis iOS. Il faut l'ADB classique sur le port 5555, à activer une fois depuis un Android (bouton « Activer l'ADB classique »).
- **iPhone : les boutons de volume** ne sont pas donnés aux apps par iOS. Fremote suit le volume de sortie et le ramène à mi‑course pour garder de la marge ; il est remis comme avant quand tu quittes l'app.
- **Une seule télécommande à la fois** sur beaucoup de TV : l'appairage reste valable pour plusieurs téléphones, mais la session de commande est souvent exclusive. Le partage automatique rend la main après une minute sans action et la reprend au premier appui, donc deux téléphones alternent sans rien toucher.
- **Les raccourcis par direction** dépendent du point de départ. Pour les apps dont le contenu bouge, préfère les **cibles** : Fremote lit les noms affichés sur la TV et touche le bon bouton. Quand une app n'expose aucun nom, les directions restent le seul chemin.

---

## 📲 Installer

### 🤖 Android

Télécharge **`Fremote.apk`** depuis la version `android-…` la plus récente des [Releases](https://github.com/Faxelh/fremote/releases), ouvre-le sur le téléphone et autorise les sources inconnues. Les mises à jour suivantes se font depuis l'app.

### 🍎 iPhone

**Le plus simple : SideStore ou AltStore.** Ajoute cette source, puis installe Fremote :

```
https://github.com/Faxelh/fremote/releases/download/ios-source/source.json
```

Pas encore de SideStore ? Le [guide d'installation](https://github.com/Faxelh/Cinevo/blob/main/docs/INSTALLATION-SIDESTORE.md) explique tout, avec un PC Windows.

**Avec un ordinateur** : installe `Fremote.ipa` avec **Sideloadly** en le laissant **signer l'app avec ton identifiant Apple**. N'active pas *No‑resign* : l'IPA publiée n'est pas signée. Avec un identifiant gratuit, l'app est à réinstaller tous les 7 jours.

Au premier lancement, accepte l'accès au **réseau local** : sans lui, Fremote ne voit pas la TV.

## 🚀 Première utilisation

1. Le téléphone et la TV sur le **même Wi‑Fi**.
2. Ouvre Fremote : la TV apparaît dans « Sur ce Wi‑Fi ». Sinon, bouton **Adresse IP**.
3. Tape le code affiché sur la télé. C'est fini, la télécommande marche.

Pour l'écran tactile, l'installation d'APK et le transfert de fichiers : active le **débogage ADB** dans les *Options pour les développeurs* de la TV. Fremote explique la marche à suivre et accepte le débogage sans fil (association par code et port changeant) comme l'ADB classique.

---

## 🔧 Compiler sans Mac, avec GitHub Actions

Les dossiers `android/` et `ios/` ne sont pas dans le dépôt : `flutter create` les reconstruit pendant la compilation.

- `.github/workflows/build.yml` compile l'**APK Android** sur Ubuntu et l'**IPA iOS** (non signée) sur macOS, à chaque push sur `main` ou à la main via **Actions › Build Fremote › Run workflow**.
- La version affichée vient de `pubspec.yaml` et suit `NOUVEAUTES.md`. Le numéro de compilation, lui, augmente toujours : c'est lui qui déclenche la mise à jour dans l'app.
- Chaque compilation publie `android-NUMÉRO` (APK) et `ios-NUMÉRO` (IPA) dans **Releases**, plus la source SideStore/AltStore.
- La clé de signature `android/app/fremote.jks` est fixe, sinon Android refuse la mise à jour (« package en conflit »).
- Si Maven répond « trop de requêtes », la compilation réessaie trois fois. Une vraie erreur de code, elle, échoue tout de suite.

`.github/workflows/unzip.yml` déballe un `Fremote.zip` déposé à la racine, commite le contenu et lance la compilation. `scripts/android_setup.sh` ajoute les dépendances natives et supprime les fichiers d'anciennes versions avant le build.

## 📁 Structure

```
lib/
  protocol/   proto · der · identity · pairing · remote · keycodes   (Android TV Remote v2)
              cast                                                   (Google Cast)
              adb                                                    (ADB en Dart pur, iPhone)
  services/   app_state · discovery · models · updater
              adb_service · cast_service · media_server
              assistant · shortcuts · history_store
              appearance · i18n · i18n_strings
  ui/         home_screen · remote_tab · azerty_tab · keyboard_tab · touchpad_tab · apps_tab
              cast_tab · creative_screen · player_screen · media_browser
              send_link_screen · touch_screen · tv_apps_screen · apk_install · file_transfer_screen
              shortcuts_ui · devices_screen · pairing_dialog · settings_screen · help_screen
              history_screen · update_ui · widgets · palette · i18n_text
android/      AdbBridge.kt (ADB sans fil) · MainActivity.kt · FremoteWidget.kt
ios/          AppDelegate.swift (boutons de volume, icône de l'app)
scripts/      android_setup.sh · sidestore_source.py
tool/         patch_ios.sh
```

## 🧠 Comment ça marche

- **Appairage** : TLS sur le port 6467, certificat client généré sur le téléphone, secret vérifié par SHA‑256.
- **Commandes** : protobuf sur le port 6466, écrit à la main (pas de protoc).
- **Cast** : protocole CASTV2 sur le port 8009, pour les médias et les diaporamas.
- **ADB** : sur Android, libadb‑android et Conscrypt pour le débogage sans fil ; sur iPhone, une implémentation ADB en Dart pur, limitée au port 5555.
- **Traductions** : les textes français servent de clés, `i18n_strings.dart` porte les quatre autres langues.

## 🔢 Historique

Le détail de chaque version est dans [`NOUVEAUTES.md`](NOUVEAUTES.md), que l'app affiche aussi dans l'écran des mises à jour. Les grandes étapes :

| Version | Ce qui est arrivé |
|---|---|
| 1.1 | Clavier AZERTY, cast des médias et des liens, installation d'APK, apps de la TV, mises à jour intégrées |
| 1.2 | Accueil repensé, diffusion créative, transfert de fichiers, historique et favoris |
| 1.3 | Galerie intégrée, débogage sans fil, Assistant qui exécute, boutons de volume, cinq langues |
| 1.4 | Apparence réglable, clavier synchronisé en direct, appairage conservé |
| 1.6 | Thème clair, icône au choix, recherche des TV renforcée |
| 1.7 | Boutons de volume sur iPhone, version alignée sur le changelog |
| 1.8 | Envoyer à la TV : liens, historique daté, favoris, sites fréquents |
| 1.9 | Raccourcis : une icône rejoue un chemin dans une app de la TV |
| 2.0 | Écran tactile, installation d'APK en flux |
| 2.1 | Partage automatique de la TV entre deux téléphones, raccourcis qui visent un bouton par son nom |

## 🧩 Mes autres projets

| Projet | Description | Appareils |
|---|---|---|
| 🎬 [**Cinevo**](https://github.com/Faxelh/Cinevo) | Téléchargement de vidéos et de sons, lecteur avec sous-titres, navigateur intégré | iPhone · Android · Windows |
| 🎶 [**Music**](https://github.com/Faxelh/Music) | Lecteur de musique : bibliothèque, égaliseur, paroles, playlists et mix automatiques | iPhone · Android |
| 💻 [**Nyx Downloader**](https://github.com/Faxelh/Nyx-Downloader-3.0.0) | Téléchargement de vidéos et de sons, avec convertisseur MP3 et MP4 | Windows |

## 👤 Auteur

Créé par **Faxel Kwadio** ([@Faxelh](https://github.com/Faxelh)), développeur autodidacte : je crée des applications utiles pour mon quotidien et celui des autres.

## 📄 Licence

GPL‑3.0.

Les codes infrarouges viennent de [Flipper-IRDB](https://github.com/logickworkshop/Flipper-IRDB) (domaine public, CC0).
