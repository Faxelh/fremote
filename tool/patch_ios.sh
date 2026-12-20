#!/bin/bash
# Ajoute à Info.plist les autorisations réseau local / Bonjour nécessaires
# pour trouver et contrôler la Google TV. Lancé par GitHub Actions (macOS)
# après `flutter create`.
set -e
PLIST="ios/Runner/Info.plist"

plutil -replace NSLocalNetworkUsageDescription \
  -string "FRemote utilise le réseau local pour trouver et contrôler ta Google TV." "$PLIST"
plutil -replace NSBonjourServices -json '["_androidtvremote2._tcp"]' "$PLIST"
plutil -replace CFBundleDisplayName -string "FRemote" "$PLIST"
plutil -replace NSPhotoLibraryUsageDescription -string "FRemote lit tes photos et vidéos pour les afficher sur la TV." "$PLIST"
plutil -replace NSAppleMusicUsageDescription -string "FRemote lit ta musique pour la diffuser sur la TV." "$PLIST"

plutil -lint "$PLIST"
echo "Info.plist mis à jour."
