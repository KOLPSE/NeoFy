# NeoFy Android · Informe A1 (estado)

Version: 1.7.3.119, la misma que NeoFy Desktop (`kVersion`). La app Android
declara `1.7.3+119` en su propio pubspec.

## Hecho (sin compilar)

- `apps/neofy_android/`: proyecto Flutter independiente, sin plugins, ARM64,
  `minSdk 26`, firma de pruebas, `allowBackup=false`. Pantalla vacia, o 100
  accesos ficticios con `--dart-define=NEOFY_ACCESOS=100`.
- El analisis de escritorio excluye `apps/**` y `packages/**`.
- `tool/android/auditar_apk.sh`: bloquea WebView, Custom Tabs y url_launcher en
  manifiesto y DEX.
- `check:android` en GitLab CI, solo manual y `allow_failure`, con runner
  `android` (aun no existe).

## No hecho: bloqueos en esta maquina

Esta maquina no tiene Flutter, JDK, Android SDK/NDK, `adb` ni el target Rust
`aarch64-linux-android` (solo `x86_64-pc-windows-msvc`). Por eso **nada de lo
anterior se ha compilado ni ejecutado**: los ficheros Gradle estan escritos a
mano y hay que validarlos con `flutter create`/`flutter build` y corregir
versiones de AGP, Gradle y Kotlin si hace falta.

Pendiente de A1: compilar librespot (`d36f9f1`) para ARM64 con el NDK, cargarlo
desde Kotlin, servicio nativo con senal de prueba, medidas (PSS, CPU, arranque,
tamano de APK) y la tabla de registro del plan. A2, A3 y `packages/neofy_core`
no se han empezado: A2 exige telefono fisico y cuenta Premium de prueba.
