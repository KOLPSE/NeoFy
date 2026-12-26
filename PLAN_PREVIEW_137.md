# NeoFy 1.7.3.137 · Plan previo a la última Preview

## Objetivo y límites

Publicar una última Preview para validar los cambios antes de Stable. AutoMix queda retirado tanto en escritorio como en Android. Se mantienen Crossfade y la opción de desactivar las transiciones. Stable 1.7.3, su rama y sus paquetes quedan intactos.

La base es `v1.7.3.136` más los tres commits de [la revisión privada](REVISION_PREESTABLE.md), hasta `c8e491c`. El [inventario](docs/INVENTARIO_PREVIEW_136.md) documenta las 307 rutas con cambios vigentes. Antes de empezar se confirmó que `PREVIEW` seguía en `f3cec85`, que `main` seguía en `45a0a7d` y que no existía una .137 publicada. Se trabajará sobre el árbol aislado y se preservarán los archivos locales del usuario.

## Secuencia de trabajo y aceptación

| Orden | Actuación | Cómo saber que está lista |
| --- | --- | --- |
| 1 | Adaptar la skill NeoMap de Codex al modelo de Antigravity. Revisar la guía, su referencia y el script, sin cambiar Antigravity | Prioriza MCP, identifica el proyecto por su remoto, limita las operaciones a NeoFy, usa la alternativa local si falta el conector y comprueba los resultados |
| 2 | Consultar las tarjetas y peticiones de NeoFy para evitar duplicados. Registrar el trabajo real y reservar el número de versión para la entrega | Sólo la tarea en curso se marca como tal. Se respetan las peticiones y se comprueba al final qué ha quedado publicado |
| 3 | Retirar AutoMix de los selectores y textos de escritorio, tanto en Free como en Premium. Revisar qué llega al motor | Sólo se pueden enviar desactivado o Crossfade. Una configuración antigua con AutoMix pasa a Crossfade sin perder su duración. No se rompe la reproducción normal |
| 4 | Aplicar la misma migración a Android, incluidos los ajustes existentes y su envío al motor nativo | El menú ofrece las dos opciones válidas, los ajustes se pueden volver a guardar y se conserva la duración |
| 5 | Verificar Descargas, la ruta, abrir carpeta, las copias compartidas y los rangos de archivos de escritorio | Las copias válidas sobreviven al reinicio y las descargas paralelas respetan el orden. Corregir una fuente pide confirmación si se va a quitar una copia |
| 6 | Revisar las coincidencias de audio y la elección en los tres puntos de escritorio Free | Se distinguen homónimos y variantes y se puede buscar otro título, fijarlo, reiniciar y restablecer la selección automática |
| 7 | Probar pódcasts por separado | En Free de escritorio sólo se usa YouTube para el episodio elegido expresamente. Premium y Android conservan la ruta de Spotify |
| 8 | Verificar «Últimas primero» al filtrar y reproducir | Se respeta la posición real de la lista, también cuando hay varias páginas y duplicados. El orden de origen queda intacto |
| 9 | Revisar Inicio en Android y el cierre comunicado en el Galaxy A54 | Pruebas de caché, límites, navegación y recuperación. Queda pendiente reproducirlo en el A54 físico con su cuenta. Evitar anunciarlo como resuelto |
| 10 | Preparar notas muy breves por plataforma y comprobar el aviso tras actualizar | El primer arranque de la nueva versión muestra novedades y correcciones una vez, sin exigir conexión. Las instalaciones nuevas siguen su inicio normal |
| 11 | Comprobar actualización, caché de audio y empaquetado | Los canales se detectan aunque cambie la página de resultados. La escritura termina al cerrar y la reapertura no depende de esperas fijas |
| 12 | Numerar la Preview en escritorio y Android, analizar y probar, compilar y auditar el APK ARM64 firmado | La versión coincide en las tres fuentes. La firma permite actualizar sobre la .126 y la .136 privada. Los análisis y las pruebas deben pasar |
| 13 | Avanzar sólo PREVIEW y crear la etiqueta anotada. Esperar las comprobaciones y compilaciones de Arch y Windows | El historial avanza sin sobrescribir trabajo ni reutilizar etiquetas. Se generan el instalador Windows x64 y AppImage x86_64 desde el mismo commit |
| 14 | Publicar sólo en el canal Preview de apps/neofy y adjuntar el APK del mismo código. Comprobar el resultado desde fuera y actualizar NeoMap | Los tres paquetes son accesibles sin sesión y corresponden a la versión esperada. El actualizador ve la .137 y Stable sigue en 1.7.3 |

## Condiciones para frenar y recuperación

- Si aparece una Preview posterior o cambia el remoto antes de integrar, volver a comparar los árboles y ajustar la numeración sin forzar la rama.
- Si fallan las pruebas, el empaquetado, la firma o la descarga pública, identificar el punto de fallo y corregirlo antes de dar la entrega por terminada. Mantener intactas las versiones ya publicadas.
- La Preview es el paso de validación. Para valorar Stable quedan el arranque en el Samsung real, las sesiones Free y Premium con contenido autorizado y el cambio entre dispositivos. No se promociona Stable en esta tarea.
