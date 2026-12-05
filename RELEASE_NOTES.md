## Features

- Unificado el repositorio público de NeoFy en `git.neogex.xyz/apps/neofy` con ramas separadas para **Estable** (`main`) y **Preview** (`PREVIEW`).
- Añadido **Crossfade** en Ajustes (de 1 a 12 segundos) para mezclar pistas consecutivas de Spotify Premium en el dispositivo NeoFy.
- Retirado el soporte de YouTube Music (`media_kit`, `libmpv` y `yt-dlp`) para ofrecer un cliente más ligero basado en Spotify Connect.

## Fixes

- Actualizado el comprobador de actualizaciones para consultar y filtrar las releases del canal seleccionado directamente desde `apps/neofy`.
- Las preferencias de Crossfade se aplican en caliente al motor de Spotify Connect durante la reproducción y la pista precargada se actualiza cuando cambia la cola.
- Si una configuración previa tenía AutoMix activo desde Preview, el canal estable lo adapta automáticamente a Crossfade conservando la duración elegida.
