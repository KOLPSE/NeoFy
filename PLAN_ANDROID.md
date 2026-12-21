# NeoFy para Android · Reproducción autónoma de bajo consumo

**Prioridad** · Reproducir en el propio teléfono siguiendo la arquitectura de NeoFy Desktop, con el menor consumo posible de RAM, CPU y batería. El teléfono debe funcionar sin la aplicación oficial de Spotify, sin App Remote, sin otro dispositivo Connect y sin un PC que actúe como servidor.

**Sin componentes web en NeoFy** · Flutter dibuja la interfaz y un motor nativo reproduce el audio. Quedan fuera WebView, Custom Tabs, Chromium, JavaScript, cookies del reproductor web y páginas de autenticación alojadas por NeoFy. Las peticiones HTTPS de datos se realizan directamente. La autorización externa puntual que utiliza Desktop se trata aparte en el apartado 2.

**Alcance** · Este documento prepara el desarrollo. Los límites son propuestas de ingeniería, no resultados medidos. Windows y Linux conservan su funcionamiento. La primera prueba de Spotify será privada y con una cuenta Premium de prueba.

## 1. Prueba que decide la viabilidad

En un teléfono Android con Spotify desinstalado, el PC apagado y conexión a Internet, iniciar NeoFy desde una instalación limpia. Autorizar la cuenta de prueba, elegir una pista y escucharla por la salida del propio teléfono. Confirmar que NeoFy es el dispositivo de reproducción activo y que la música continúa al bloquear la pantalla.

1. **Motor y sesión.** Validar primero la compilación Android del motor de Desktop, la primera autorización y la salida de audio. Repetir después de cerrar y abrir NeoFy para verificar la recuperación de sesión.
2. **Uso diario.** Pausar y reanudar desde la pantalla bloqueada, cambiar de pista con auriculares y volver a la aplicación. La posición y la cola deben coincidir sin crear un segundo reproductor. Medir el consumo del conjunto de procesos de NeoFy.

**Criterio de aceptación** · Solo cuenta como éxito escuchar una pista de la cuenta autorizada en el propio móvil. Una prueba con sonido local sirve para aislar fallos de audio. Controlar otro dispositivo o abrir un enlace no supera esta prueba. Si hay un bloqueo, documentar si corresponde a compilación, autorización, catálogo, Connect o salida de audio.

## 2. Arquitectura y exclusión de componentes web

Del informe `spotify_technology_stack.md` se adopta la separación entre interfaz, lógica compartida e integración de plataforma. Para NeoFy se propone un solo repositorio, Flutter y Dart para la interfaz, Gradle para Android, Kotlin para el servicio multimedia y Rust para el motor. Usar [canales de Flutter](https://docs.flutter.dev/platform-integration/platform-channels) para comandos y eventos. Mantener el audio fuera de Dart. Prescindir de Compose y Bazel.

### Separar las dependencias desde el primer cambio

- Mantener [lib/main.dart](lib/main.dart#L73) y [pubspec.yaml](pubspec.yaml) para escritorio. Crear la aplicación en `apps/neofy_android/` con `pubspec.yaml`, `lib/main.dart`, pruebas y carpeta `android/` propios. Reemplaza la idea anterior de compilar otro punto de entrada con todas las dependencias del escritorio.
- Crear `packages/neofy_core/` para los modelos y reglas que se puedan extraer con sus pruebas. Empezar por carpetas, referencias de playlist y estado de reproducción. Inyectar almacenamiento y rutas. Mantener el código que importa plugins de escritorio fuera de este paquete. Evitar duplicar el árbol de `lib/`.
- Aislar también las dependencias transitivas. El [archivo de dependencias](pubspec.lock#L360) incluye `url_launcher_android`. El [manifiesto publicado](https://raw.githubusercontent.com/flutter/packages/main/packages/url_launcher/url_launcher_android/android/src/main/AndroidManifest.xml) declara una actividad WebView. Excluirlo del proyecto móvil.
- Excluir `desktop_webview_window`, `webview_flutter`, navegadores integrados, `SpotifyWebAuth`, Pathfinder, traducción en línea y los ejecutables auxiliares. Usar traducciones locales. No importar en bloque [auth.dart](lib/core/auth.dart), [spotify_api.dart](lib/core/spotify_api.dart#L73) ni [el arranque de escritorio](lib/main.dart#L91).
- Reutilizar la lógica de [CarpetasStore](lib/core/carpetas_store.dart#L36) con un directorio privado de Android en lugar de las [rutas de escritorio](lib/core/app_config.dart#L116). Los accesos creados localmente pertenecen al perfil local. Si se incorpora una cuenta verificada, separar sus datos y no vincular automáticamente carpetas de otro perfil.

### Cómo trasladar el reproductor de escritorio

| Función | NeoFy Desktop | Adaptación Android que se probará |
|---|---|---|
| Audio Premium | [LibrespotManager](lib/core/librespot.dart#L195) inicia un ejecutable Rust con Rodio o PulseAudio. | Partir de la [revisión fijada en el proyecto](tool/prepare_librespot.dart#L4). Evaluar [librespot](https://github.com/librespot-org/librespot) como biblioteca nativa para [arm64-v8a](https://developer.android.com/ndk/guides/abis) dentro del APK y una salida de audio Android, inicialmente AudioTrack. Verificar compatibilidad en el teléfono. |
| Control y catálogo | [PlayerController](lib/core/player_state.dart#L31) combina peticiones de control, identificación del dispositivo y estado. | Identificar la instancia local de NeoFy, dirigirle la reproducción y sincronizar mediante eventos del motor. Usar únicamente los datos necesarios y permisos disponibles. Nunca enviar la orden a otro dispositivo por defecto. |
| Controles del sistema | SMTC en Windows y MPRIS en Linux. | Un [MediaSessionService](https://developer.android.com/media/media3/session/background-playback) de Kotlin será dueño del motor. Adaptar su estado a [Media3 Player](https://developer.android.com/media/media3/session/player) mediante SimpleBasePlayer. Una sola salida, sin segundo decodificador. |
| Metadatos | [Proceso auxiliar de escritorio](tool/metadata-sidecar/Cargo.toml). | Empezar por la información disponible en la sesión y la API autorizada. Evitar procesos persistentes, otra sesión de audio o servidores locales para metadatos. |
| Modo alternativo | [Motor Rust con Symphonia](tool/audio-fallback-sidecar/Cargo.toml) y [PlaybackBackend](lib/core/playback_backend.dart#L27). | Evaluar por separado las fuentes autorizadas y la portabilidad de la salida de audio. La prueba Premium no demuestra paridad con Free. |

### Primera autorización y renovación

Desktop tiene dos rutas que hay que verificar de forma independiente. [SpotifyAuth](lib/core/auth.dart#L631) abre un navegador externo para OAuth con PKCE y [librespot](lib/core/librespot.dart#L210) puede pedir su [propia autorización](lib/core/librespot.dart#L292) cuando no tiene sesión. No asumir que un permiso sustituye al otro.

**Supuesto de diseño pendiente de validar** · Para mantener el método de Desktop sin integrar componentes web, evaluar el navegador del sistema como aplicación externa solo cuando sea imprescindible autorizar o renovar el consentimiento. Usar el retorno registrado y admitido por cada flujo. Después del consentimiento, cerrar el navegador y comprobar que la reproducción funciona por sí sola. Proteger los datos de sesión en almacenamiento privado con claves protegidas por Android Keystore. Probar cancelación, caducidad y cierre de sesión desde una instalación limpia, sin copiar credenciales del PC.

Si se exige cero uso de navegador incluso fuera de NeoFy, mantener esa prueba pendiente hasta demostrar una autorización compatible. Los [flujos documentados para acceder a la cuenta](https://developer.spotify.com/personal/documentation/web-api/concepts/authorization) contemplan consentimiento mediante navegador. Una sesión preexistente no valida el primer inicio de sesión.

## 3. Límites iniciales y decisiones si se superan

Validar en un móvil físico de gama modesta, preferiblemente con 4 GB de RAM o menos, y repetir en un segundo modelo antes de distribuir. Mantener el mismo dispositivo de referencia entre versiones. Ajustar los objetivos solo tras revisar las trazas.

| Recurso | Objetivo provisional | Qué cambiar si falla |
|---|---|---|
| Componentes web | 0 en dependencias, APK y flujos de NeoFy | Retirar el módulo o sustituirlo antes de integrar |
| Memoria propia en Carpetas | Mediana de PSS ≤ 80 MiB tras 60 s con 100 accesos locales | Medir primero pantalla vacía, luego listas, portadas y SDK por separado |
| Retención de memoria | Aumento de PSS ≤ 10 MiB tras 20 ciclos de abrir y cerrar una lista y 60 s de reposo frente al primer ciclo ya caliente | Revisar imágenes vivas, rutas retenidas y suscripciones |
| CPU en reposo sin audio | ≤ 1 s de CPU acumulada de NeoFy en 10 min tras detener la reproducción y estabilizar | Eliminar relojes, conexiones y reintentos residuales |
| Pantalla apagada | Sin refrescos de interfaz, descargas de portadas ni sondeos periódicos de estado. Permitir tráfico y trabajo imprescindibles para reproducir | Separar el ciclo de vida de la interfaz del servicio y liberar recursos al detenerlo |
| Energía durante la reproducción | En 30 min con pantalla apagada, sobrecoste mediano de NeoFy completo ≤ 5 % frente al mismo motor en versión mínima | Aislar coste de interfaz y servicios añadidos. Si el ruido impide distinguirlo, repetir y declarar el resultado inconcluso |
| Apertura local | Mediana de arranque en frío hasta primer fotograma ≤ 1,5 s. Carpetas utilizable ≤ 2 s | Aplazar conexión, lectura secundaria y decodificación de portadas |
| Caché de imágenes | Empezar con 6 MiB y 80 entradas en memoria, 1 MiB y 20 en ahorro. Sin caché persistente de portadas en el piloto | Reducir resolución y precarga. No confundir la cuota de caché con la RAM total |
| Tamaño instalado | Registrar el APK por arquitectura y el tamaño instalado desde A1. Investigar cada incremento superior a 1 MiB | Comparar bibliotecas, recursos y dependencias añadidos |

La PSS reparte la memoria compartida entre procesos. Sumar una sola vez todos los procesos de NeoFy, incluidos el motor y el servicio. Registrar por separado RAM en reposo, RAM y CPU con audio activo, picos y cortes de audio. Los 80 MiB corresponden a Carpetas. Establecer el presupuesto de reproducción tras medir el motor en A2. En reproducción, comparar dos compilaciones de NeoFy en ejecuciones separadas. El límite energético mide el coste de añadir funciones al motor básico.

## 4. Trabajo por orden de ejecución

### A1 · Aislar el motor y medir la interfaz mínima

- [ ] Preparar una copia local de trabajo, confirmar la versión Flutter compatible con la integración continua, JDK, SDK Android y dispositivo. Seguir la [guía de Flutter](https://docs.flutter.dev/platform-integration/android/setup). Registrar el resultado inicial de análisis y pruebas de escritorio.
- [ ] Preparar una prueba de compilación con Rust y Android NDK para ARM64. Revisar las dependencias de escritorio, TLS, almacenamiento y salida de audio de la revisión fijada. Probar primero la biblioteca sin efectos ni transiciones. Cargarla desde Kotlin y verificar inicio, parada y liberación de recursos.
- [ ] Crear únicamente el proyecto móvil separado. Definir identificador, firma de pruebas y exclusiones de credenciales. Construir una pantalla vacía sin plugins y medir Flutter por separado. Probar con una carpeta local y 100 accesos ficticios.
- [ ] Conectar el servicio nativo a la salida del dispositivo con una señal de prueba local. Verificar que pausar y destruir la vista Flutter no duplican el motor. Auditar que el APK funciona sin la app oficial ni componentes web.

**Salida** · Informe de compilación, APK de prueba y medidas iniciales. Si falla la compilación de librespot, identificar la dependencia exacta y resolver su adaptación antes de ampliar la interfaz. Si Flutter vacío agota el presupuesto, comparar con una pantalla equivalente en Kotlin y Android Views.

### A2 · Reproducir de forma autónoma en el móvil

- [ ] Probar desde cero la autorización de cuenta y motor. Validar el registro de NeoFy como dispositivo Connect propio y la reproducción de una pista conocida. Si falla, conservar el diagnóstico separado por etapa, sin registrar secretos.
- [ ] Gestionar una sola sesión nativa, una cola y una salida. Usar JNI para el control y los eventos entre Kotlin y Rust. Mantener un búfer de audio acotado y contabilizar interrupciones. No trasladar muestras de audio a Flutter.
- [ ] Sustituir los [sondeos de escritorio](lib/core/player_state.dart#L665) por eventos locales. Mientras la interfaz esté visible, interpolar el progreso como máximo una vez por segundo. Al ocultarse, apagar esa actualización y conservar en el servicio la reproducción activa, la notificación, el foco de audio y los mandos del sistema. Al detenerse, liberar el motor y cancelar tareas pendientes.
- [ ] Probar 30 minutos con la pantalla apagada, pausa, reanudación, salto, llamada entrante, desconexión de auriculares, red interrumpida, retorno a la vista y cierre de sesión. Registrar consumo y cortes. Repetir con la app oficial ausente y sin un equipo auxiliar conectado.

**Salida** · Reproducción real, controlable y medible desde NeoFy. Si la prueba falla, mantener A2 abierta y registrar el bloqueo. Se descarta convertir el piloto en un mando remoto.

### A3 · Biblioteca local y experiencia móvil ligera

- [ ] Incorporar biblioteca y playlists paginadas según los permisos de la cuenta. Añadir carpetas, filtros locales y búsqueda. Conservar los accesos locales sin red. Probar duplicados, páginas incompletas y una lista de 1.000 filas construidas bajo demanda.
- [ ] Implementar Carpetas, Biblioteca y minirreproductor persistente. Abrir la vista ampliada bajo demanda. Conservar filtro y posición con referencias ligeras. Evitar mantener todas las pantallas montadas.
- [ ] Reutilizar el cálculo de [tamaño de miniaturas](lib/ui/art_image.dart#L40) y probar los [límites de caché existentes](lib/core/settings.dart#L227). Decodificar al tamaño de visualización, cargar solo elementos visibles y cancelar solicitudes obsoletas. Ante presión de memoria, liberar imágenes prescindibles y conservar el estado de navegación.
- [ ] En modo ahorro, usar recursos locales sencillos y desactivar fondos animados, desenfoques, extracción de color y animaciones continuas. Conservar atribución, portada y metadatos cuando corresponda. Comprobar texto ampliado, TalkBack, contraste y Atrás.

**Salida** · Abrir una playlist real de una carpeta local, reproducir en NeoFy y volver a la biblioteca sin perder posición. Probar el cambio de cuenta y la recuperación tras la destrucción de la interfaz.

### A4 · Prevenir regresiones

- [ ] Añadir un trabajo Android independiente en [GitLab CI](.gitlab-ci.yml), con un entorno que disponga del SDK. Ejecutar análisis, pruebas, compilación y auditoría del APK. Conservar las pruebas de Windows y Linux y separar los directorios generados por cada aplicación.
- [ ] Revisar dependencias directas y transitivas de Dart y Gradle, manifiesto combinado, clases DEX, bibliotecas y recursos. Bloquear motores, actividades y plugins web. Investigar coincidencias de texto antes de calificarlas como una WebView activa. Probar los casos de error en el dispositivo para descartar aperturas del navegador fuera del consentimiento expresamente iniciado.
- [ ] Adjuntar APK, tabla de mediciones y trazas a la revisión. Revisar licencias y condiciones de [librespot](https://github.com/librespot-org/librespot) y de la [plataforma de Spotify](https://developer.spotify.com/policy) antes de distribuir. Mantener atribución y enlaces aplicables sin depender de la app oficial para reproducir.

**Fuera del primer piloto** · Publicación en tiendas, sincronización entre equipos, descargas de audio, letras externas, mezclas y paridad completa con el modo Free de escritorio.

## 5. Protocolo de medición

Usar una compilación de distribución para las cifras finales y [modo de perfilado de Flutter](https://docs.flutter.dev/perf/ui-performance) para localizar costes. Guardar revisión, teléfono, RAM, Android, versión de Spotify, arquitectura, brillo, red, volumen, salida, temperatura y estado de caché. Evitar cargar el teléfono durante la prueba energética.

| Escenario | Procedimiento |
|---|---|
| Base local | Medir 5 arranques en frío con datos ya preparados. Separar primera instalación. Comparar Flutter vacío con la interfaz funcional con datos locales y el motor detenido. |
| Lista larga | Abrir, desplazar y cerrar la lista 20 veces. Comparar primer ciclo caliente y final tras el mismo reposo. Repetir con ahorro activado. |
| Reproducción visible | Medir el motor básico y NeoFy completo con la misma pista, calidad, volumen, salida, red y brillo. Registrar la PSS total de NeoFy, CPU e interrupciones. |
| Pantalla apagada | Comparar el APK mínimo con el completo reproduciendo la misma secuencia. Alternar el orden. Repetir al menos 3 pares de 30 min. Medir aparte 10 min tras detener el audio. |
| Recuperación | Bloquear, pausar externamente y volver. Probar pérdida de la actividad, permiso rechazado y red caída. Comprobar que no hay páginas integradas, tareas duplicadas ni reproducción automática accidental. |

Usar [dumpsys](https://developer.android.com/tools/dumpsys) para memoria y diagnóstico, trazas de CPU para el tiempo de proceso y [Macrobenchmark](https://developer.android.com/topic/performance/benchmarking/macrobenchmark-metrics) para arranque y energía cuando el equipo lo admita. Calcular el incremento por pareja como `100 × (energía de NeoFy completo − energía del motor básico) / energía del motor básico`. Informar de la mediana y la dispersión. Si no hay medición fiable de energía, usar un medidor externo o dejar el dato pendiente. El porcentaje de batería de la barra de estado por sí solo no valida el límite.

### Comprobaciones previstas desde apps/neofy_android

Tras crear el proyecto, ejecutar estas comprobaciones. Sustituir los marcadores por el identificador y la ruta reales. Para revisar el binario, usar [APK Analyzer](https://developer.android.com/tools/apkanalyzer).

```sh
flutter doctor -v
flutter devices
flutter pub get
flutter pub deps
flutter analyze
flutter test
flutter build apk --release --split-per-abi
apkanalyzer manifest print <apk>
apkanalyzer dex packages <apk>
apkanalyzer files list <apk>
adb shell dumpsys meminfo <paquete>
```

### Registro para cada revisión

| Escenario y versión | PSS total de NeoFy (MiB) | CPU NeoFy (s) | Energía (mWh) | Arranque (ms) | Resultado |
|---|---|---|---|---|---|
| Flutter vacío | — | — | — | — | Pendiente |
| Carpetas sin portadas | — | — | — | — | Pendiente |
| Carpetas con portadas | — | — | — | — | Pendiente |
| NeoFy mínimo con motor, pantalla apagada | — | — | — | — | Pendiente |
| NeoFy completo, pantalla apagada | — | — | — | — | Pendiente |

**Primer entregable de desarrollo** · APK de prueba autónomo con el motor de escritorio adaptado a Android, auditoría de dependencias, resultado de la primera autorización y mediciones de A1 y A2. El plan queda pendiente de implementación y validación en un teléfono físico.
