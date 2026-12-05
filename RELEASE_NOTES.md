## Features

- Alineado NeoFy Preview **1.7.3.100** sobre la base de NeoFy **1.7.3** en el repositorio unificado `git.neogex.xyz/apps/neofy` (rama `PREVIEW`).
- Mantiene **AutoMix** junto a **Crossfade** (hasta 12 segundos) sobre Spotify Connect: AutoMix analiza el ritmo de las pistas para ajustar el solapamiento y usa Crossfade como respaldo cuando el ritmo no coincide.

## Fixes

- Actualizada la receta de empaquetado Linux (`PKGBUILD`) para apuntar al repositorio unificado `apps/neofy` sin dependencias de YouTube Music.
- Incorporada la limpieza de la caché de Cargo en el flujo de recuperación de CI en Windows.
- Las preferencias de transición se aplican en caliente al motor de Spotify Connect y la pista precargada se actualiza al cambiar la cola.
