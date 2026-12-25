#!/usr/bin/env bash
# Compila el bundle Linux (sidecars + Flutter) y genera el AppImage x86_64.
set -euo pipefail

raiz="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$raiz"

version="$(sed -n "s/^const String kVersion = '\([^']*\)';/\1/p" lib/core/app_config.dart | tr -d '\r')"
[ -n "$version" ] || { echo "No encuentro kVersion en lib/core/app_config.dart" >&2; exit 1; }
echo "NeoFy $version"

librespot='tool/librespot-build/bin/librespot'
sidecar='tool/metadata-sidecar/target/release/metadata-sidecar'
fallback='tool/audio-fallback-sidecar/target/release/audio-fallback-sidecar'
bash ./tool/build_sidecars.sh
for bin in "$librespot" "$sidecar" "$fallback"; do
  [ -x "$bin" ] || { echo "Falta $bin tras compilar sidecars." >&2; exit 1; }
done

bash tool/fetch_ytdlp.sh
flutter pub get
# Si YouTube no responde, la app lo analiza por su cuenta la primera vez.
dart run tool/preparar_reto.dart || echo 'AVISO: el paquete no incluye el reproductor analizado' >&2
flutter build linux --release

bundle='build/linux/x64/release/bundle'
for bin in neofy librespot metadata-sidecar audio-fallback-sidecar yt-dlp qjs; do
  [ -x "$bundle/$bin" ] || { echo "El bundle no trae $bin" >&2; exit 1; }
done

cache="${APPIMAGE_TOOL_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/neofy-appimage}"
mkdir -p "$cache" dist

appimagetool="$cache/appimagetool-x86_64.AppImage"
if [ ! -x "$appimagetool" ]; then
  url='https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage'
  echo "Descargando appimagetool desde $url ..."
  curl -fsSL --retry 3 -o "$appimagetool" "$url"
  chmod +x "$appimagetool"
fi

appdir="$PWD/dist/NeoFy.AppDir"
rm -rf "$appdir"
mkdir -p "$appdir/usr/lib" "$appdir/usr/share/icons/hicolor/256x256/apps"

cp -a "$bundle/." "$appdir/"
obsoletos=(lib/libmedia_kit_libs_linux_plugin.so)
for obsoleto in "${obsoletos[@]}"; do
  rm -f -- "$appdir/$obsoleto"
done
cp LICENSE "$appdir/"
cp tool/librespot/LICENSE "$appdir/LICENSE-librespot"

epoxy="$(ldconfig -p | awk '/libepoxy\.so\.0 / {path=$NF} END {print path}')"
if [ -n "$epoxy" ] && [ -f "$epoxy" ]; then
  cp -L "$epoxy" "$appdir/usr/lib/$(basename "$epoxy")"
  if [ ! -e "$appdir/usr/lib/libepoxy.so.0" ]; then
    ln -s "$(basename "$epoxy")" "$appdir/usr/lib/libepoxy.so.0"
  fi
fi

cp linux/packaging/icons/256x256/neofy.png "$appdir/neofy.png"
cp linux/packaging/icons/256x256/neofy.png \
  "$appdir/usr/share/icons/hicolor/256x256/apps/neofy.png"
sed 's|^Exec=.*|Exec=neofy|' linux/packaging/xyz.neogex.neofy.desktop \
  > "$appdir/xyz.neogex.neofy.desktop"

cat > "$appdir/AppRun" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
HERE="$(dirname "$(readlink -f "$0")")"
# Sin dos puntos al final: una entrada vacía es la carpeta actual.
export LD_LIBRARY_PATH="$HERE/usr/lib:$HERE/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export PATH="$HERE:${PATH:-}"
exec "$HERE/neofy" "$@"
EOF
chmod +x "$appdir/AppRun"

salida="dist/NeoFy-$version-linux-x86_64.AppImage"
rm -f "$salida"
ARCH=x86_64 "$appimagetool" --appimage-extract-and-run "$appdir" "$salida"
chmod +x "$salida"
rm -rf "$appdir"

# Comprueba el archivo distribuible sin depender de FUSE.
verificacion="$(mktemp -d "$raiz/dist/.appimage-check.XXXXXXXX")"
trap 'rm -rf -- "$verificacion"' EXIT
(
  cd "$verificacion"
  "$raiz/$salida" --appimage-extract >/dev/null
  app='squashfs-root'
  test -x "$app/AppRun"
  test -x "$app/neofy"
  test -x "$app/librespot"
  test -x "$app/metadata-sidecar"
  test -x "$app/audio-fallback-sidecar"
  "$app/yt-dlp" --version >/dev/null
  "$app/qjs" --version >/dev/null
  test -s "$app/yt.solver.core.min.js"
  cmp "$app/LICENSE-librespot" "$raiz/tool/librespot/LICENSE"
  for obsoleto in "${obsoletos[@]}"; do
    test ! -e "$app/$obsoleto" || { echo "Componente obsoleto en el AppImage: $obsoleto" >&2; exit 1; }
  done
  for f in data/icudtl.dat lib/libapp.so lib/libflutter_linux_gtk.so; do
    test -f "$app/$f" || { echo "Falta $f en el AppImage" >&2; exit 1; }
  done
  bibliotecas="$(LD_LIBRARY_PATH="$app/usr/lib:$app/lib" ldd \
    "$app/neofy" "$app/librespot" "$app/metadata-sidecar" "$app/audio-fallback-sidecar" \
    "$app/lib/"*.so)"
  if grep 'not found' <<< "$bibliotecas"; then
    echo 'Faltan bibliotecas para ejecutar AppImage.' >&2
    exit 1
  fi
  if [ "${CI:-}" = true ]; then
    mkdir -m 700 home runtime
    estado=0
    HOME="$PWD/home" XDG_CONFIG_HOME="$PWD/home/config" XDG_CACHE_HOME="$PWD/home/cache" \
      XDG_RUNTIME_DIR="$PWD/runtime" LIBGL_ALWAYS_SOFTWARE=1 \
      timeout --kill-after=5s 15s dbus-run-session -- \
      xvfb-run -a -s '-screen 0 1280x720x24' "$app/AppRun" \
      > arranque.log 2>&1 || estado=$?
    if [ "$estado" -ne 124 ]; then
      cat arranque.log >&2
      echo "Falló el arranque del AppImage (estado $estado)." >&2
      exit 1
    fi
    echo 'Arranque del AppImage verificado en pantalla virtual.'
  fi
)

echo
echo "AppImage listo: $salida ($(du -h "$salida" | cut -f1))"
echo "sha256: $(sha256sum "$salida" | cut -d' ' -f1)"
