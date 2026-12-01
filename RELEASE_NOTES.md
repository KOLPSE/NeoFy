## Features

- Añadido **Crossfade** a la reproducción libre mediante YouTube. La siguiente canción se prepara por adelantado y el volumen de ambas pistas se combina con una curva de potencia constante.
- Añadido **AutoMix**, que puede alinear el ritmo, la tonalidad y las frases con FFmpeg disponible. Cuando falta un análisis válido, usa la duración de Crossfade. Las pistas consecutivas de un álbum con audio continuo pasan de una a otra al final de la pista.
- Añadido un selector de transiciones en **Ajustes** y en **Cola → A continuación**, con una duración de Crossfade de 1 a 12 segundos. Las preferencias se guardan y se aplican al momento.

## Fixes

- Cambiar de canción, de cola o de posición descarta la transición preparada. Pausar detiene ambas pistas durante el solapamiento.
- Retirada la opción de enviar reportes a NeoReport desde Ajustes.
