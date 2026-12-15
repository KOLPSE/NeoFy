#!/usr/bin/env bash

set -euo pipefail

raiz="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
destino="$raiz/tool/librespot-build"
version='0.8.0'
fuente="$(dart "$raiz/tool/prepare_librespot.dart")"
features='rustls-tls-native-roots,pulseaudio-backend'

if [ "${CI:-}" = true ]; then
    cargo test --locked --manifest-path "$fuente/Cargo.toml" -p librespot-playback \
        --lib --no-default-features --features "$features"
fi

echo "Compilando librespot $version..."
CARGO_PROFILE_RELEASE_OPT_LEVEL=z \
CARGO_PROFILE_RELEASE_LTO=thin \
CARGO_PROFILE_RELEASE_STRIP=symbols \
cargo install --path "$fuente" --force \
    --locked \
    --no-default-features \
    --features "$features" \
    --root "$destino"

bin="$destino/bin/librespot"
[ -x "$bin" ] || { echo "La compilacion termino pero no aparece $bin" >&2; exit 1; }
echo "librespot $version listo en $bin ($(du -h "$bin" | cut -f1))"

echo
echo "Compilando el sidecar de metadatos..."
cargo build --release --manifest-path "$raiz/tool/metadata-sidecar/Cargo.toml"

sidecar="$raiz/tool/metadata-sidecar/target/release/metadata-sidecar"
[ -x "$sidecar" ] || { echo "La compilacion termino pero no aparece $sidecar" >&2; exit 1; }
echo "metadata-sidecar listo en $sidecar ($(du -h "$sidecar" | cut -f1))"

echo
echo "Compilando el sidecar de audio fallback..."
cargo build --release --manifest-path "$raiz/tool/audio-fallback-sidecar/Cargo.toml"

fallback="$raiz/tool/audio-fallback-sidecar/target/release/audio-fallback-sidecar"
[ -x "$fallback" ] || { echo "La compilacion termino pero no aparece $fallback" >&2; exit 1; }
echo "audio-fallback-sidecar listo en $fallback ($(du -h "$fallback" | cut -f1))"

echo
echo "Listo. Ahora: flutter build linux --release"
