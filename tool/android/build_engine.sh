#!/usr/bin/env bash
# Compila el motor (engine/) para arm64-v8a y lo deja en jniLibs.
set -euo pipefail
raiz="$(cd "$(dirname "$0")/../.." && pwd)"
source "$raiz/tool/android/entorno.sh"

fuente="$(dart "$raiz/tool/prepare_librespot.dart" | tail -1)"
fuente="${fuente%/}"
motor="$raiz/apps/neofy_android/engine"

# Copia propia de Android con su parche; la fuente de Desktop no se toca.
parche="$raiz/tool/librespot/android-keymaster.patch"
huella="$(git hash-object --no-filters "$parche" | cut -c1-10)"
android="$(dirname "$fuente")/android-$(basename "$fuente")-$huella"
if [ ! -f "$android/.neofy-android-ready" ]; then
  rm -rf "$android"
  cp -a "$fuente" "$android"
  git -C "$android" apply --whitespace=nowarn "$parche"
  touch "$android/.neofy-android-ready"
fi
ln -sfn "$android" "$motor/librespot-src"

# Versiones de dependencias: las del Cargo.lock de librespot (reproducible).
[ -f "$motor/Cargo.lock" ] || cp "$motor/librespot-src/Cargo.lock" "$motor/Cargo.lock"

# ABI del movil; `x86_64` solo sirve para probar en el emulador (probar_emulador.sh).
abi="${1:-arm64-v8a}"
case "$abi" in
  arm64-v8a) destino_rust=aarch64-linux-android ;;
  x86_64) destino_rust=x86_64-linux-android ;;
  *) echo "ABI no admitida: $abi" >&2; exit 1 ;;
esac
bin="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin"
minuscula="${destino_rust//-/_}"
export "CC_$minuscula=$bin/${destino_rust}26-clang" "AR_$minuscula=$bin/llvm-ar"
export "CARGO_TARGET_${minuscula^^}_LINKER=$bin/${destino_rust}26-clang"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$T/neofy-android-target}"

cargo build --release --manifest-path "$motor/Cargo.toml" --target "$destino_rust"
destino="${NEOFY_JNILIBS:-$raiz/apps/neofy_android/android/app/src/main/jniLibs}/$abi"
mkdir -p "$destino"
cp "$CARGO_TARGET_DIR/$destino_rust/release/libneofy_engine.so" "$destino/"
ls -l "$destino/libneofy_engine.so"
