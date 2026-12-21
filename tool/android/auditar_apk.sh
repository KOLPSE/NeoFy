#!/usr/bin/env bash
# Auditoria A4 del APK de NeoFy Android: bloquea componentes web.
# Uso: tool/android/auditar_apk.sh <apk>   (requiere apkanalyzer en el PATH)
set -euo pipefail
apk="${1:?uso: auditar_apk.sh <apk>}"
fallos=0

manifiesto="$(apkanalyzer manifest print "$apk")"
dex="$(apkanalyzer dex packages "$apk")"

# Actividades/servicios web y paquetes de navegador integrado.
patron_manifiesto='WebViewActivity|CustomTabs|BrowserActivity|androidx.browser'
patron_dex='android\.webkit\.WebView|androidx\.webkit|androidx\.browser|org\.chromium|io\.flutter\.plugins\.webviewflutter|io\.flutter\.plugins\.urllauncher'

if grep -Eq "$patron_manifiesto" <<<"$manifiesto"; then
  echo "FALLO: el manifiesto combinado declara componentes web:"
  grep -E "$patron_manifiesto" <<<"$manifiesto" || true
  fallos=1
fi
if grep -Eq "$patron_dex" <<<"$dex"; then
  echo "AVISO: el DEX contiene clases que coinciden con componentes web."
  echo "Investigar antes de calificarlas como WebView activa (plan A4):"
  grep -E "$patron_dex" <<<"$dex" | head -20 || true
  fallos=1
fi

echo "Tamano del APK: $(stat -c %s "$apk" 2>/dev/null || wc -c <"$apk") bytes"
exit "$fallos"
