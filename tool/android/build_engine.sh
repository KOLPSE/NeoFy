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

bin="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin"
export CC_aarch64_linux_android="$bin/aarch64-linux-android26-clang"
export AR_aarch64_linux_android="$bin/llvm-ar"
export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$bin/aarch64-linux-android26-clang"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$T/neofy-android-target}"

cargo build --release --manifest-path "$motor/Cargo.toml" --target aarch64-linux-android
destino="$raiz/apps/neofy_android/android/app/src/main/jniLibs/arm64-v8a"
mkdir -p "$destino"
cp "$CARGO_TARGET_DIR/aarch64-linux-android/release/libneofy_engine.so" "$destino/"
ls -l "$destino/libneofy_engine.so"
