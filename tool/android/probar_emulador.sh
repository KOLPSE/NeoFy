#!/usr/bin/env bash
# Instala y abre NeoFy en un emulador x86_64 para comprobar el lado nativo
# (Kotlin, JNI y servicio). Sin cuenta: llega hasta la pantalla de acceso.
#   probar_emulador.sh compilar   motor y APK x86_64
#   probar_emulador.sh arrancar   emulador sin pantalla (deja el proceso vivo)
#   probar_emulador.sh probar     instala, abre y comprueba
set -euo pipefail
raiz="$(cd "$(dirname "$0")/../.." && pwd)"
source "$raiz/tool/android/entorno.sh"
export ANDROID_AVD_HOME="$T/avd"
imagen='system-images;android-34;google_apis;x86_64'
app=app.neofy.android
nativas="$raiz/apps/neofy_android/android/app/src/main/jniLibs/x86_64"

case "${1:-}" in
  compilar)
    # La libreria x86_64 no puede quedarse: acabaria en otros APK.
    trap 'rm -rf "$nativas"' EXIT
    "$raiz/tool/android/build_engine.sh" x86_64
    cd "$raiz/apps/neofy_android"
    flutter build apk --release --split-per-abi --target-platform android-x64
    ;;
  arrancar)
    mkdir -p "$ANDROID_AVD_HOME"
    [ -d "$ANDROID_AVD_HOME/neofy.avd" ] || echo no | avdmanager create avd -n neofy -k "$imagen" -d pixel_5
    acel=on
    if [ ! -w /dev/kvm ]; then
      acel=off
      export ANDROID_I_WANT_MY_TCG=yes
    fi
    nohup setsid nice -n 10 "$ANDROID_HOME/emulator/emulator" -avd neofy -no-window -no-audio \
      -no-boot-anim -no-snapshot -accel "$acel" -gpu swiftshader_indirect -memory 2560 -cores 4 \
      -no-metrics > "$T/emu.log" 2>&1 < /dev/null &
    timeout 300 adb wait-for-device
    if [ "$acel" = off ]; then
      # Sin KVM Android tarda tanto que su vigilante lo reinicia en bucle.
      adb root; sleep 3; timeout 60 adb wait-for-device
      adb shell 'stop; setprop ro.hw_timeout_multiplier 30; start'
    fi
    until [ "$(timeout 10 adb shell getprop sys.boot_completed | tr -d '\r')" = 1 ]; do sleep 5; done
    ;;
  probar)
    adb install -r "$raiz/apps/neofy_android/build/app/outputs/flutter-apk/app-x86_64-release.apk"
    adb logcat -c
    adb shell am start -W -n "$app/.MainActivity"
    sleep 20
    adb shell pidof "$app" >/dev/null || { echo "NeoFy se ha cerrado" >&2; adb logcat -d -b crash | tail -40; exit 1; }
    adb exec-out screencap -p > "$T/emulador.png"
    echo "NeoFy abierto. Captura: $T/emulador.png"
    ;;
  *) echo "uso: $0 compilar|arrancar|probar" >&2; exit 1 ;;
esac
