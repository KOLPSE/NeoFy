#!/usr/bin/env bash
# Publica el APK de NeoFy Android en la release de GitLab de su version, igual
# que los instaladores de escritorio: paquete generico + enlace `package` en la
# release (el actualizador de la app lee ese enlace `.apk`).
#
# Uso:  GITLAB_APPS_TOKEN=... tool/android/publicar_apk.sh [--ejecutar]
# Sin --ejecutar solo muestra lo que haria. La release (tag) debe existir ya.
set -euo pipefail
raiz="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$raiz"

version="$(sed -n "s/.*kVersion = '\([0-9.]*\)'.*/\1/p" apps/neofy_android/lib/core/version.dart)"
desktop="$(sed -n "s/^const String kVersion = '\([^']*\)';/\1/p" lib/core/app_config.dart | tr -d '\r')"
[ "$version" = "$desktop" ] || { echo "La version de Android ($version) y la de Desktop ($desktop) deben coincidir." >&2; exit 1; }

if [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]{3}$ ]]; then paquete=neofy-preview
elif [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then paquete=neofy
else echo "Version no valida: $version" >&2; exit 1; fi

apk="dist/NeoFy-${version}-android-arm64.apk"
[ -f "$apk" ] || { echo "Falta $apk (ejecuta tool/android/build_apk.sh)." >&2; exit 1; }

api="${CI_API_V4_URL:-http://192.168.1.20:8080/api/v4}"
proyecto=10 # apps/neofy en el GitLab interno
base="https://git.neogex.xyz/api/v4/projects/${proyecto}/packages/generic/${paquete}/${version}"
# La compilacion va en el nombre: Cloudflare hace que el navegador guarde cada
# enlace 4 h, y repetir nombre en una misma version entregaria el APK anterior.
compilacion="$(unzip -p "$apk" lib/arm64-v8a/libapp.so | LC_ALL=C grep -aoE '20[0-9]{6}-[0-9]{4}' | sort -u)"
[[ "$compilacion" =~ ^[0-9]{8}-[0-9]{4}$ ]] || { echo "No se lee la compilacion del APK: '$compilacion'" >&2; exit 1; }
nombre="NeoFy-${version}-android-arm64-${compilacion}.apk"

echo "APK:      $apk ($(stat -c %s "$apk") bytes)"
echo "Paquete:  ${paquete}/${version}/${nombre}"
echo "Release:  v${version} (enlace $base/$nombre)"
[ "${1:-}" = "--ejecutar" ] || { echo "Simulacion: no se ha subido nada. Repite con --ejecutar."; exit 0; }

if [ -z "${GITLAB_APPS_TOKEN:-}" ]; then
  # Sin token: usar la sesion de glab del servidor (GitLab interno).
  export PATH="$HOME/.local/bin:$PATH" GITLAB_HOST="${GITLAB_HOST:-http://192.168.1.20:8080}"
  command -v glab >/dev/null || { echo "Falta GITLAB_APPS_TOKEN o glab autenticado." >&2; exit 1; }
  glab api -X PUT "projects/${proyecto}/packages/generic/${paquete}/${version}/${nombre}" \
    -H "Content-Type: application/octet-stream" --input "$apk" >/dev/null
  echo "Paquete subido."
  previos="$(glab api "projects/${proyecto}/releases/v${version}/assets/links" |
    python3 -c 'import json,sys; [print(l["id"]) for l in json.load(sys.stdin) if "-android-arm64" in l["url"] and l["url"].endswith(".apk")]')"
  for id in $previos; do glab api -X DELETE "projects/${proyecto}/releases/v${version}/assets/links/$id" >/dev/null; done
  glab api -X POST "projects/${proyecto}/releases/v${version}/assets/links" \
    -f "name=Android arm64 ${compilacion} (.apk)" -f "url=${base}/${nombre}" -f "link_type=package" >/dev/null
  echo "Enlace anadido a la release v${version}."
  exit 0
fi

: "${GITLAB_APPS_TOKEN:?Falta GITLAB_APPS_TOKEN}"
curl -fsSL --header "PRIVATE-TOKEN: ${GITLAB_APPS_TOKEN}" --upload-file "$apk" \
  "${api}/projects/${proyecto}/packages/generic/${paquete}/${version}/${nombre}" >/dev/null
echo "Paquete subido."

# Sustituye el enlace anterior del APK si existe, para poder repetir.
previos="$(curl -fsSL --header "PRIVATE-TOKEN: ${GITLAB_APPS_TOKEN}" \
  "${api}/projects/${proyecto}/releases/v${version}/assets/links" |
  python3 -c 'import json,sys; [print(l["id"]) for l in json.load(sys.stdin) if "-android-arm64" in l["url"] and l["url"].endswith(".apk")]')"
for id in $previos; do
  curl -fsSL -X DELETE --header "PRIVATE-TOKEN: ${GITLAB_APPS_TOKEN}" \
    "${api}/projects/${proyecto}/releases/v${version}/assets/links/${id}" >/dev/null
done
curl -fsSL -X POST --header "PRIVATE-TOKEN: ${GITLAB_APPS_TOKEN}" \
  --data-urlencode "name=Android arm64 ${compilacion} (.apk)" --data-urlencode "url=${base}/${nombre}" \
  --data-urlencode "link_type=package" \
  "${api}/projects/${proyecto}/releases/v${version}/assets/links" >/dev/null
echo "Enlace anadido a la release v${version}."
