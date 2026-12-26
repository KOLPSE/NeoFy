#!/usr/bin/env bash
# Descarga yt-dlp, QuickJS-NG y el solucionador de retos para el paquete Linux.
set -euo pipefail

raiz="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
destino="$raiz/tool/ytdlp-build/bin"
mkdir -p "$destino"

bajar() {
  echo "Descargando $2 ..."
  curl -fsSL --retry 3 --connect-timeout 20 --max-time 300 -o "$destino/$1" "$2"
  [ -s "$destino/$1" ] || { echo "Falta $1 en $destino" >&2; exit 1; }
}

ytdlp='https://github.com/yt-dlp/yt-dlp/releases/latest/download'
bajar SHA2-256SUMS "$ytdlp/SHA2-256SUMS"
bajar yt-dlp "$ytdlp/yt-dlp_linux"
suma="$(awk '$2 == "yt-dlp_linux" { print $1 }' "$destino/SHA2-256SUMS")"
[ -n "$suma" ] && echo "$suma  $destino/yt-dlp" | sha256sum -c --quiet
rm -f "$destino/SHA2-256SUMS"

bajar qjs 'https://github.com/quickjs-ng/quickjs/releases/latest/download/qjs-linux-x86_64'
chmod +x "$destino/yt-dlp" "$destino/qjs"
for js in yt.solver.lib.min.js yt.solver.core.min.js; do
  bajar "$js" "https://github.com/yt-dlp/ejs/releases/latest/download/$js"
done
