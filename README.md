# Fremote

Télécommande **Google TV / Android TV** pour **iPhone et Android**, écrite en Flutter par Faxel Kwadio.

Fremote utilise le même protocole que l'app officielle Google TV (*Android TV Remote v2*) : rien à installer sur la TV, pas de mode développeur ni d'ADB.

## Fonctions

- 🔍 **Recherche automatique** des TV sur le Wi‑Fi (ou ajout par adresse IP)
- 🔐 **Appairage sécurisé** : la TV affiche un code à 6 caractères, à taper une seule fois
- 🎮 **Télécommande complète** : croix directionnelle, OK, retour, accueil, Assistant, power, source, réglages, volume, muet, chaînes, lecture, pavé numérique
- ⌨️ **Clavier** : le texte tapé sur le téléphone arrive directement dans le champ de recherche de la TV (YouTube, Netflix…), avec historique
- 👆 **Pavé tactile** : glisser pour naviguer, toucher pour valider, appui long pour maintenir OK
- 📺 **Lanceur d'apps** : YouTube, Netflix, Prime Video, Disney+, Spotify… et tes propres liens
- 📡 **Plusieurs TV** enregistrées, avec bascule rapide
- 🔊 Volume et app en cours affichés en haut de l'écran
- ⚡ **Raccourcis** (appui long sur l'icône) sur iPhone et Android
- 🧩 **Widget d'écran d'accueil Android** (power, volume, muet, lecture, clavier)

### Nouveautés 2.0

- 👆 **Écran tactile** : l'image de la TV sur le téléphone, et le toucher renvoyé aux bonnes coordonnées
- 📦 Installation d'APK en flux, et second chemin d'envoi quand la copie restait bloquée à 0 %

### Nouveautés 1.9.0

- ⚡ **Raccourcis** : une petite icône rejoue un chemin dans une app de la TV — « Reprendre », « Favoris », « Mes téléchargements »…
- 🎬 Enregistrement en naviguant : les appuis partent vers la TV et se gravent dans le raccourci
- 🧩 Ouverture de l'app, appuis, puis saisie de texte, dans le même raccourci

### Nouveautés 1.8.0

- 📺 **Envoyer à la TV** : un lien collé (YouTube, Netflix, Prime, Disney+, Twitch, Vimeo, IMDb…) ouvre la bonne app sur la télé
- 🔖 Historique daté, favoris et grille de sites fréquents modifiable
- ⌨️ Le texte du téléphone s'écrit dans le champ affiché sur la TV

### Nouveautés 1.7.0

- 🍏 **iPhone : boutons de volume → TV** (iOS ne donne pas les touches aux apps : Fremote surveille le volume de sortie et le remet à mi-course)
- 🔁 Compilation : réessai automatique en cas d'erreur réseau Maven

### Nouveautés 1.6

- 🌗 **Thème** sombre / clair / automatique, et **icône de l'app au choix** (6 variantes)
- 🔍 **Recherche des TV** renforcée : mDNS Chromecast, balayage du Wi‑Fi avec progression, adresse IP préremplie et vérifiée
- 🍏 **iPhone** : port 5555 forcé, explications claires ; depuis Android, « Activer l'ADB classique » ouvre l'accès à l'iPhone
- ✨ **Diffusion créative** : album entier en un geste, tri, arrêt automatique
- 🔊 **Volume** : bandeau à l'écran et niveau de la TV dans les Réglages

### Nouveautés 1.5

- 🛠️ Compilation réparée (conflit de dépendances)
- ✏️ Nom unifié : **Fremote**
- 🔊 Boutons de volume du téléphone : interception renforcée, avec affichage du volume de la TV

### Nouveautés 1.4

- 🎨 **Nouvelle icône** et **apparence** réglable : couleur, police, taille du texte
- ⌨️ **Clavier du téléphone synchronisé en direct** avec la TV (AZERTY intégré en option)
- 🔐 **Appairage conservé** : reconnexion automatique, le code n'est redemandé que si la TV refuse vraiment le téléphone
- 🛠️ ADB : plus de chargement infini (connexion unique, délais de garde)

### Nouveautés 1.3

- 🖼️ **Galerie intégrée** : tous les fichiers du téléphone s'affichent, on coche ce qu'on veut (Caster, Transfert, Diffusion créative)
- 📡 **Débogage sans fil** : association par code + port personnalisé pour l'APK, les apps et le transfert
- 🎙️ **Assistant Fremote** : commandes vocales exécutées (ouvrir une app, rechercher sur YouTube/Netflix, volume, chaînes…)
- 🔊 **Boutons de volume du téléphone → TV** (Android)
- ⌨️ **Clavier synchronisé** avec le champ de saisie de la TV
- 📱 **Interface adaptative** (téléphone, tablette, paysage) et pavé numérique visible
- 🔍 **Recherche des TV** par balayage du Wi‑Fi
- 🌍 **Langues** : français, anglais, espagnol, russe, allemand

### Nouveautés 1.2

- 🏠 **Accueil** : lien, recopie d'écran (Android), télécommande, diffusion créative, transfert de fichiers, vidéo / audio / photo, centre d'aide
- 🎙️ **Assistant vocal** : le micro du téléphone est envoyé à la TV
- 🔤 **Clavier fiable** : mode touches (par défaut) ou texte, réglable
- ✨ **Diffusion créative** : 1 à 6 photos/vidéos en diaporama, modèles (Souvenirs, Fête, Galerie, Anniversaire) ou création perso
- 📁 **Transfert de fichiers** vers la TV (Téléchargements › Fremote)
- ⭐ **Historique, favoris, réglages** (nom de l'appareil)

### Nouveautés 1.1

- 🔤 **Clavier AZERTY intégré** : chaque touche part directement sur la TV (majuscules, chiffres, accents é è à ç…)
- 📡 **Caster** : vidéos, musique et photos du téléphone (lecture, pause, avance, file d'attente, diaporama) et **liens** (YouTube s'ouvre dans l'app YouTube, liens mp4/m3u8/mp3 dans le lecteur Cast)
- 📦 **Installer un APK** : envoi du fichier du téléphone vers la TV et installation lancée depuis Fremote
- 🗂️ **Apps de la TV** : liste des apps installées, ouvrir, forcer l'arrêt, désinstaller
- 🔄 **Mises à jour intégrées** : chaque compilation publie l'APK et l'IPA dans *Releases* ; Fremote propose la nouvelle version (Android : installation directe ; iPhone : SideStore/AltStore ou IPA pour Sideloadly)

> L'installation d'APK et la gestion des apps utilisent le débogage ADB de la TV (à activer une fois dans *Options pour les développeurs*). Fremote guide l'activation.

## Structure

```
lib/
  protocol/   proto.dart, der.dart, identity.dart, pairing.dart, remote.dart, keycodes.dart
  services/   app_state.dart, discovery.dart, models.dart
  ui/         home_screen, remote_tab, touchpad_tab, apps_tab, keyboard_sheet,
              devices_screen, pairing_dialog, widgets
android/      manifeste, MainActivity (raccourcis) et widget d'accueil
tool/         patch_ios.sh (autorisations réseau local pour iOS)
.github/workflows/build.yml
```

Les dossiers `android/` et `ios/` sont complétés automatiquement par `flutter create` pendant la compilation sur GitHub Actions.

## Compiler avec GitHub Actions (sans Mac)

Le workflow `.github/workflows/build.yml` compile tout sur GitHub :

- **APK Android** sur Ubuntu, **IPA iOS** (non signée) sur macOS
- à chaque push sur `main`, ou à la main via **Actions › Build Fremote › Run workflow**
- les fichiers sont dans **Artifacts** en bas de la page du build (Fremote-android, Fremote-ios)

**Releases** : chaque compilation publie automatiquement `android-NUMÉRO` (APK) et `ios-NUMÉRO` (IPA), ainsi que la source SideStore/AltStore :
`https://github.com/Faxelh/fremote/releases/download/ios-source/source.json`

Les nouveautés affichées viennent de `NOUVEAUTES.md`.

## Installer

- **Android** : ouvre l'APK sur le téléphone (autorise les sources inconnues).
- **iPhone** : installe `Fremote.ipa` avec **Sideloadly** en le laissant **signer l'app avec ton identifiant Apple** (n'active pas *No‑resign* : l'IPA n'est pas signée). Au premier lancement, accepte l'accès au **réseau local**.

## Première utilisation

1. Le téléphone et la TV doivent être sur le **même Wi‑Fi**.
2. Ouvre Fremote → ta TV apparaît dans « Sur ce Wi‑Fi » (sinon : bouton **Adresse IP**).
3. Tape le code affiché sur la TV → c'est appairé.

## Notes

- Les liens d'apps peuvent varier selon la TV ; tu peux ajouter les tiens (appui long pour retirer).
- Le widget Android ouvre Fremote qui envoie aussitôt la commande. Le widget iPhone viendra dans une prochaine version (il demande une extension WidgetKit).
