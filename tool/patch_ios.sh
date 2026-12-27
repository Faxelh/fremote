#!/bin/bash
# Autorisations iOS de Fremote (Info.plist), lancé par GitHub Actions après `flutter create`.
set -e
PLIST="ios/Runner/Info.plist"
plutil -replace CFBundleDisplayName -string "Fremote" "$PLIST"
plutil -replace NSLocalNetworkUsageDescription -string "Fremote utilise le réseau local pour trouver et contrôler ta Google TV." "$PLIST"
plutil -replace NSBonjourServices -json '["_androidtvremote2._tcp","_googlecast._tcp"]' "$PLIST"
plutil -replace NSPhotoLibraryUsageDescription -string "Fremote affiche tes photos et vidéos pour les diffuser ou les envoyer sur la TV." "$PLIST"
plutil -replace NSAppleMusicUsageDescription -string "Fremote lit ta musique pour la diffuser sur la TV." "$PLIST"
plutil -replace NSMicrophoneUsageDescription -string "Fremote utilise le micro pour tes commandes vocales." "$PLIST"
plutil -replace NSSpeechRecognitionUsageDescription -string "Fremote reconnaît tes commandes vocales pour piloter la TV." "$PLIST"
plutil -replace LSApplicationQueriesSchemes -json '["sidestore","altstore"]' "$PLIST"
plutil -replace NSAppTransportSecurity -json '{"NSAllowsLocalNetworking":true}' "$PLIST"
plutil -replace NSBluetoothAlwaysUsageDescription -string "Fremote utilise le Bluetooth pour commander ta TV comme sa télécommande, même sans Wi-Fi." "$PLIST"
# La TV reste liée quand l'app passe à l'arrière-plan : le bouton Marche répond tout de suite au retour.
plutil -replace UIBackgroundModes -json '["bluetooth-peripheral"]' "$PLIST"
plutil -lint "$PLIST"
# Icônes alternatives : Xcode doit inclure tous les jeux « App Icon » du catalogue.
for CFG in ios/Flutter/Release.xcconfig ios/Flutter/Debug.xcconfig; do
  if [ -f "$CFG" ] && ! grep -q "INCLUDE_ALL_APPICON_ASSETS" "$CFG"; then
    printf '\nASSETCATALOG_COMPILER_INCLUDE_ALL_APPICON_ASSETS = YES\n' >> "$CFG"
  fi
done

echo "Info.plist mis à jour."

# Icône de l'application
flutter pub get
dart run flutter_launcher_icons || echo "Icône : génération ignorée"
