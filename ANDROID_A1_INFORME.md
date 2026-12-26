# NeoFy Android · informe de estado

Version 1.7.3.119, la misma que NeoFy Desktop (`apps/neofy_android/lib/core/version.dart`).
Guia de pruebas en el movil: `ANDROID_PRUEBAS.md`.

## Estado por fase

**A1 · motor aislado.** Hecho y verificado en el servidor.
- librespot `d36f9f1` (parche y automix incluidos) compila para `aarch64-linux-android`
  como `libneofy_engine.so` (4,7 MB), sin rodio ni TLS del sistema.
- Salida de audio: `AndroidSink` -> bufer acotado de 0,5 s -> AudioTrack. Contador de cortes.
- APK arm64 release: 22,5 MB, firmado con clave estable, sin WebView ni Custom Tabs
  (`tool/android/auditar_apk.sh`).

**A2 · reproduccion autonoma.** Implementado, **sin probar en un movil ni con cuenta real**.
- Autorizacion: OAuth PKCE en el navegador del sistema (cliente y retorno de librespot,
  `127.0.0.1:8898`), sin WebView. Despues la sesion queda en `files/cred` y reconecta sola.
- Dispositivo Connect propio "NeoFy (modelo)"; las ordenes (cargar, pausa, siguiente, posicion)
  van a la sesion local, nunca a otro dispositivo.
- `AudioService` en primer plano (mediaPlayback), foco de audio, pausa al desconectar
  auriculares, MediaSession y notificacion con controles, liberacion tras 10 min parado.
- Eventos del motor a Dart por EventChannel (sin sondeos); progreso interpolado una vez
  por segundo solo con la vista ampliada abierta.
- Desviacion del plan: MediaSession del framework en lugar de Media3 (menos DEX, misma funcion).

**A3 · experiencia movil.** Implementado, sin probar en movil.
- Carpetas locales (JSON privado, sin red), Biblioteca paginada (playlists y "me gustan"),
  Buscar con espera y descarte de respuestas obsoletas, minirreproductor y vista ampliada
  bajo demanda, cache de imagenes de 6 MiB / 80 entradas, miniaturas decodificadas al
  tamano mostrado, una sola pestana montada.
- Falta el modo ahorro (fondos/animaciones ya inexistentes), pruebas con TalkBack y de
  1.000 filas.

**A4 · regresiones.** Parcial.
- Auditoria de APK y `check:android` en CI (manual; no existe aun un runner `android`).
- `tool/android/publicar_apk.sh` sube el APK al paquete generico y lo enlaza en la release.

## Actualizaciones (misma metodologia que Desktop)

`lib/core/updater.dart` replica `lib/core/updater.dart` de escritorio: consulta
`https://git.neogex.xyz/api/v4/projects/apps%2Fneofy/releases`, elige la release mas
nueva del canal (Estable `X.Y.Z`, Preview `X.Y.Z.NNN`), exige https y host de confianza,
descarga el `.apk` y lo instala con PackageInstaller (Android confirma). El `versionCode`
sale de la version (`X.Y.Z.NNN` -> `((X*100+Y)*100+Z)*1000+NNN`) y sube con cada release.
Las actualizaciones solo se instalan sobre el mismo firmante: la clave esta en
`/data1/mrp3po/tools/neofy-android.jks` (fuera del repo). **Copiala a un sitio seguro:
sin ella no se podra actualizar una instalacion existente.**

## No verificado

Todo lo que exige movil fisico y cuenta Premium: sonido real, login, Connect, pantalla
apagada, llamadas, red cortada, consumo (PSS, CPU, energia, arranque). La API web se
consulta con el token de la sesion de librespot; si Spotify lo limita, habra que pasar a
un Client ID propio como en Desktop. El retorno del navegador es manual si Android mata
el proceso en segundo plano durante la autorizacion.
