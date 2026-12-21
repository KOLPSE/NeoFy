# NeoFy Android · guia de pruebas

APK: `dist/NeoFy-1.7.3.119-android-arm64.apk` (misma version que Desktop, firmado
con la clave estable de NeoFy Android). Requisitos: Android 8+ (API 26), arm64,
cuenta **Spotify Premium**.

## Instalar

1. Copia el APK al movil y abrelo. Permite "instalar apps desconocidas" para el
   gestor de archivos o el navegador que uses.
2. Abre NeoFy. No necesita la app oficial de Spotify.

## Prueba que decide la viabilidad (plan, apartado 1)

1. **Ajustes → Señal de prueba (440 Hz)**: debe sonar por el altavoz o los
   auriculares. Sirve para aislar fallos de audio. Apagala.
2. **Iniciar sesion con Spotify**: se abre el navegador del sistema; autoriza y
   vuelve a NeoFy (la pagina dira "Ya puedes volver a NeoFy"). Si el navegador no
   te devuelve solo, cambia de app manualmente.
3. **Biblioteca**: abre una playlist y toca una cancion. Debe sonar **en el
   movil**. En Spotify (otro dispositivo) el movil aparece como "NeoFy (modelo)".
4. Bloquea la pantalla: la musica sigue; pausa/siguiente desde la pantalla
   bloqueada y la notificacion; desconecta los auriculares (debe pausar).
5. Cierra NeoFy desde recientes y abrelo: reconecta solo, sin pedir login.
6. **Carpetas**: pulsacion larga sobre una playlist en Biblioteca o Buscar →
   Añadir a carpeta. Funcionan sin red.

## Actualizaciones

Ajustes → Actualizaciones consulta las releases de `git.neogex.xyz/apps/neofy`
(mismo canal Estable/Preview que Desktop). Cuando una release incluya el enlace
`.apk`, aparece "Disponible", se descarga y Android pide confirmar. Para publicar:
`GITLAB_APPS_TOKEN=... tool/android/publicar_apk.sh --ejecutar`.

## Que anotar si falla

Etapa: compilacion / autorizacion / sesion / catalogo / Connect / salida de
audio. En Ajustes, al final, salen las ultimas lineas de error del motor.
