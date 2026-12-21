#!/usr/bin/env bash
# Analisis, pruebas y APK arm64 de NeoFy Android. Requiere build_engine.sh antes.
set -euo pipefail
raiz="$(cd "$(dirname "$0")/../.." && pwd)"
source "$raiz/tool/android/entorno.sh"
cd "$raiz/apps/neofy_android"
flutter pub get
flutter analyze
flutter test
flutter build apk --release --split-per-abi --target-platform android-arm64 "$@"
ls -l build/app/outputs/flutter-apk/*.apk
