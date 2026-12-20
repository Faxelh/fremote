#!/bin/bash
# Ajoute aux fichiers Gradle générés par `flutter create` ce dont FRemote a besoin.
set -e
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
