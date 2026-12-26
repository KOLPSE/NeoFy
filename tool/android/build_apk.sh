#!/usr/bin/env bash
# Analisis, pruebas y APK arm64 de NeoFy Android. Requiere build_engine.sh antes.
# La version sale de apps/neofy_android/lib/core/version.dart (kVersion).
set -euo pipefail
raiz="$(cd "$(dirname "$0")/../.." && pwd)"
source "$raiz/tool/android/entorno.sh"
cd "$raiz/apps/neofy_android"

version="$(sed -n "s/.*kVersion = '\([0-9.]*\)'.*/\1/p" lib/core/version.dart)"
IFS=. read -r M m p b _ <<<"${version}.0.0"
# versionCode creciente: X.Y.Z -> ...000 (estable) y X.Y.Z.NNN -> ...NNN (preview).
codigo=$(( ((M * 100 + m) * 100 + p) * 1000 + 10#${b:-0} ))

# Firma de las versiones: la clave vive fuera del repositorio.
export NEOFY_ANDROID_KEY_PROPERTIES="${NEOFY_ANDROID_KEY_PROPERTIES:-$T/neofy-android-key.properties}"
[ -f "$NEOFY_ANDROID_KEY_PROPERTIES" ] || echo "AVISO: sin clave de firma; el APK no servira para actualizar." >&2

flutter pub get
flutter analyze
flutter test
flutter build apk --release --split-per-abi --target-platform android-arm64 \
  --build-name="$version" --build-number="$codigo" \
  --dart-define=NEOFY_COMPILACION="$(date -u +%Y%m%d-%H%M)" "$@"
apk=build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
mkdir -p "$raiz/dist"
cp "$apk" "$raiz/dist/NeoFy-$version-android-arm64.apk"
ls -l "$raiz/dist/NeoFy-$version-android-arm64.apk"
