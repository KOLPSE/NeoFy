# NeoFy Android · Informe A1 (estado)

Version: 1.7.3.119, la misma que NeoFy Desktop (`kVersion`). La app Android
declara `1.7.3+119` en su propio pubspec.

## Hecho y verificado en el servidor

Toolchain en `/data1/mrp3po/tools` (JDK 17, Android SDK 36, NDK 28.2, Rust con
`aarch64-linux-android`, Flutter 3.44.6). Entorno: `tool/android/entorno.sh`.

- `apps/neofy_android/`: proyecto Flutter separado, sin plugins, ARM64,
  `minSdk 26`, firma de pruebas, `allowBackup=false`.
- **Motor** (`engine/`, Rust, cdylib): compila para `aarch64-linux-android` con
  la revision fijada de librespot (`d36f9f1`, parche y automix incluidos), sin
  rodio ni TLS del sistema (`rustls-tls-webpki-roots`). `libneofy_engine.so`
  ocupa 266 KB. Incluye `AndroidSink` (Sink de librespot hacia un bufer
  acotado de 0,5 s con contador de interrupciones) y una senal de prueba de 440 Hz.
  `tool/android/build_engine.sh`.
- **Servicio nativo** (Kotlin): `AudioService` en primer plano
  (`mediaPlayback`), foco de audio, un unico hilo que lee del motor y escribe en
  AudioTrack; `NativeEngine` por JNI; canal Flutter `neofy/engine`
  (version, iniciar, parar, estado). Destruir la vista no duplica el motor.
- `flutter analyze` sin incidencias y `flutter test` en verde.
- APK `arm64-v8a` release: **14,3 MB** (descarga ~6,4 MB), con
  `--dart-define=NEOFY_PRUEBA_AUDIO=true` para mostrar los botones de prueba.
  `tool/android/build_apk.sh`.
- **Auditoria** (`tool/android/auditar_apk.sh`): sin WebView, Custom Tabs ni
  `url_launcher` en el manifiesto ni en el DEX. Bibliotecas nativas: solo
  `libflutter.so`, `libapp.so` y `libneofy_engine.so`.
- `check:android` en CI (manual, runner `android` aun inexistente).

## Pendiente de A1

- Probar en un telefono fisico: senal de prueba por la salida, bloqueo de
  pantalla, pausar desde la notificacion. No hay `adb` ni dispositivo conectado
  al servidor.
- Medidas del plan (PSS, CPU, arranque, energia) y la tabla de registro.
- Carga de 100 accesos ficticios (`--dart-define=NEOFY_ACCESOS=100`) medida.
- `packages/neofy_core` sin crear.
- Migrar la senal de prueba al `AndroidSink` + sesion librespot (A2).

## A2 (no empezado)

Autorizacion de cuenta (OAuth PKCE con navegador del sistema), sesion y
registro como dispositivo Connect propio, `Player` de librespot con
`AndroidSink`, Media3 `MediaSessionService`, eventos en lugar de sondeos. Exige
telefono fisico y cuenta Premium de prueba.
