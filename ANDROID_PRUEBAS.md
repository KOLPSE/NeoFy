# NeoFy Android · guia de pruebas

APK: `dist/NeoFy-<version>-android-arm64.apk`, firmado con la clave estable de
NeoFy Android. Requisitos: Android 8+ (API 26), arm64 y cuenta **Spotify
Premium**. No necesita la app oficial de Spotify.

## Automaticas

- `tool/android/build_apk.sh`: analisis, pruebas y APK.
- `(cd apps/neofy_android/engine && cargo test --lib)`: lo que recuerda el motor.
- `tool/android/auditar_apk.sh <apk>`: permisos, WebView y tamaño.
- `tool/android/probar_emulador.sh`: instala y abre la app en un emulador x86_64.
  En neoserver va sin KVM: tarda unos minutos en arrancar.
- `NEOFY_CAPTURAS=<carpeta> flutter test test/pantallas_test.dart`: un PNG de
  cada pantalla.

## En un movil de verdad

El emulador no tiene cuenta ni altavoz: esto solo se puede comprobar a mano.

1. **Ajustes → Diagnostico → Señal de prueba**: suena por altavoz y auriculares.
2. **Iniciar sesion**: se autoriza en el navegador y se vuelve a NeoFy.
3. **Reproducir** una playlist, un album, un artista, «Canciones que te gustan»
   y un episodio de podcast.
4. **Pantalla bloqueada** durante varias canciones: sigue sonando y los mandos de
   la notificacion responden. Al desconectar los auriculares, se pausa.
5. **Quitar el wifi** con musica sonando: aparece el aviso y sigue sola al volver
   la red. Repetir pasando de wifi a datos.
6. **Cerrar la app** y abrirla: lo ultimo aparece en pausa, por donde iba.
7. **Dispositivos**: pasar la musica al PC y traerla de vuelta.
8. **Calidad y transiciones**: cambiarlas con musica sonando; no debe perderse la
   cancion ni la posicion.
9. **Temporizador**: 15 minutos con la pantalla apagada, y «Al terminar lo que
   suena».
10. **Playlists**: crear una, añadir y quitar canciones, cambiar el nombre y
    eliminarla. Comprobarlo en otro dispositivo.
11. **Consumo**: Ajustes → Diagnostico → Consumo, tocar, escuchar media hora con
    la pantalla apagada y volver a tocar.

## Actualizaciones

Ajustes → Actualizaciones consulta las releases de `git.neogex.xyz/apps/neofy`
(mismos canales que Desktop). Para publicar:
`GITLAB_APPS_TOKEN=... tool/android/publicar_apk.sh --ejecutar`.

## Que anotar si falla

Que se estaba haciendo y las ultimas lineas de Ajustes → Diagnostico.
