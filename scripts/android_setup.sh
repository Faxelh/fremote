#!/bin/bash
# Ajoute aux fichiers Gradle générés par `flutter create` ce dont Fremote a besoin.
set -e

# Fichiers d'anciennes versions renommés depuis. Le robot « Déballer le zip »
# copie les fichiers du zip mais ne supprime jamais les anciens : sans ce
# ménage, FRemoteWidget.kt et FremoteWidget.kt déclarent la même classe et
# Kotlin refuse de compiler (« Redeclaration »).
KOTLIN=android/app/src/main/kotlin/com/faxel/fremote
for VIEUX in "$KOTLIN/FRemoteWidget.kt"; do
  if [ -f "$VIEUX" ]; then
    echo "Suppression du fichier obsolète : $VIEUX"
    rm -f "$VIEUX"
  fi
done

APP=android/app/build.gradle.kts
ROOT=android/build.gradle.kts

if ! grep -q 'libadb-android' "$APP"; then
  cat >> "$APP" <<'EOF'

dependencies {
    implementation("androidx.core:core:1.13.1")
    implementation("com.github.MuntashirAkon:libadb-android:3.1.1")
    implementation("org.conscrypt:conscrypt-android:2.5.3")
}

android {
    buildTypes {
        getByName("release") {
            proguardFiles("proguard-rules.pro")
        }
    }
    packaging {
        resources {
            excludes += setOf("META-INF/versions/9/OSGI-INF/MANIFEST.MF", "META-INF/DEPENDENCIES")
        }
    }
}
EOF
fi

if ! grep -q 'jitpack.io' "$ROOT"; then
  cat >> "$ROOT" <<'EOF'

allprojects {
    repositories {
        maven { url = uri("https://jitpack.io") }
    }
}
EOF
fi
echo "Gradle prêt :"
tail -n 25 "$APP"

# Icône de l'application (assets/icon) et dépendances
flutter pub get
dart run flutter_launcher_icons || echo "Icône : génération ignorée"
