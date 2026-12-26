#!/usr/bin/env bash
# Regenera las imágenes del asistente de instalación a partir de assets/neofy.png.
# Requiere ImageMagick 7 (magick). Las imágenes resultantes se versionan: el CI
# no necesita ejecutar esto, solo Inno Setup con los archivos ya generados.
#
#   panel-<ancho>x<alto>.png   panel lateral de bienvenida/final (fondo NeoFy Nocturno)
#   pequena-<lado>.png         logo de la cabecera de las páginas interiores (transparente)
#   panel.bmp / pequena.bmp    respaldo para Inno Setup anterior a 6.5.2 (sin PNG)
set -euo pipefail
cd "$(dirname "$0")"
LOGO=../../assets/neofy.png
FONDO='#090909'
TEXTO='#F7F7F7'
FUENTE=${FUENTE:-Adwaita-Sans-Bold}

# Escalas de DPI que Inno Setup admite: 100, 125, 150, 175, 200, 225, 250 %.
PANELES=(164x314 192x386 246x459 273x556 328x604 355x632 410x797)
PEQUENAS=(55x55 64x68 83x80 92x97 110x106 119x123 138x140)

panel() { # ancho alto salida
  local w=$1 h=$2 out=$3
  local d=$(( w * 58 / 100 ))
  local y=$(( h * 30 / 100 ))
  local ps=$(( w * 19 / 100 ))
  magick -size "${w}x${h}" "xc:${FONDO}" \
    \( "$LOGO" -background none -resize "${d}x${d}" \) \
      -gravity North -geometry "+0+${y}" -composite \
    -font "$FUENTE" -pointsize "$ps" -fill "$TEXTO" -gravity North \
      -annotate "+0+$(( y + d + h * 5 / 100 ))" 'NeoFy' \
    "$out"
}

pequena() { # ancho alto salida fondo
  local w=$1 h=$2 out=$3 fondo=$4
  local d=$(( (w < h ? w : h) * 82 / 100 ))
  magick -size "${w}x${h}" "xc:${fondo}" \
    \( "$LOGO" -background none -resize "${d}x${d}" \) \
      -gravity Center -composite "$out"
}

for t in "${PANELES[@]}"; do panel "${t%x*}" "${t#*x}" "panel-$t.png"; done
for t in "${PEQUENAS[@]}"; do pequena "${t%x*}" "${t#*x}" "pequena-${t%x*}.png" none; done

# Respaldo BMP de 24 bits (Inno Setup < 6.5.2): panel 100 % y logo sobre blanco.
panel 164 314 panel.bmp.png && magick panel.bmp.png BMP3:panel.bmp && rm panel.bmp.png
pequena 55 55 pequena.bmp.png '#FFFFFF' && magick pequena.bmp.png BMP3:pequena.bmp && rm pequena.bmp.png
