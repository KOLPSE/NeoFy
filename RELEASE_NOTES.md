## Features

- Las animaciones de vistas, listas, paneles y botones comparten tiempos y curvas unificados sin depender de una opción aparte. Respetan el ajuste del sistema para reducir movimiento y se desactivan en modo rendimiento.
- La reproducción de playlists, álbumes y Me gusta empieza tras cargar la primera página de canciones mientras el resto de la cola se completa en segundo plano.
- **NeoFy** es el diseño predeterminado. En Ajustes → Apariencia e idioma puedes seguir el brillo del sistema, cambiar el acento y la densidad o unir los paneles; también siguen disponibles **Reducido** y **Clásico**.
- En **Ajustes → Audio** puedes copiar el diagnóstico de audio, ver cuánto ocupa la caché temporal, elegir un límite de 512 MB a 10 GB y vaciarla.

## Fixes

- En Spotify Free, Crossfade prepara el audio de la siguiente canción en segundo plano y ajusta la mezcla al tiempo restante. Si la pista todavía no está lista, la actual sigue hasta el final. También se aplica Crossfade si tenías AutoMix guardado en Premium.
- Al iniciar sesión con tu Client ID, NeoFy mantiene Spotify Connect si una pista falla al cargar, si vinculas el catálogo web o si Spotify deniega permisos de la app. Puedes consultar los rechazos de clave en Ajustes → Audio.
- Menor consumo de memoria RAM: el panel derecho plegado ya no despierta ni retiene el proceso auxiliar de metadatos, las cabeceras generan el color de portada sin capas de desenfoque fuera de pantalla, las carátulas acotan su resolución en caché y la lista completa de Me gusta libera memoria al salir de esa vista.
- Al cambiar de canción varias veces seguidas, NeoFy da prioridad a la última selección y descarta las peticiones anteriores.
- Los episodios de pódcasts con restricción de reproducción directa se abren desde el contexto de su programa.
