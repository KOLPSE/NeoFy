# Inventario de la última Preview

La comparación entre los árboles de `v1.7.3` y `v1.7.3.136` contiene 307 rutas. Se excluyen los cambios sin efecto en el árbol final. Este inventario refleja la versión publicada antes de las correcciones de la [revisión](../REVISION_PREESTABLE.md).

**A** indica un archivo añadido y **M** uno modificado. Las cifras de líneas son el saldo bruto frente a Stable. Un guion indica un binario. La última columna registra cada publicación en la que cambió la ruta desde el corte publicado anterior. No implica que se conserve cada línea intermedia. Las publicaciones agrupan los cambios desde la anterior, incluidos los de compilaciones sin publicación propia.

| Grupo | Rutas |
| --- | ---: |
| Android · Aplicación y recursos | 48 |
| Android · Motor, integración y compilación nativa | 33 |
| Android · Pruebas | 8 |
| Bibliotecas compartidas y almacenamiento | 20 |
| Configuración, entrega y documentación | 11 |
| Escritorio · Inicio y servicios | 44 |
| Escritorio · Interfaz | 40 |
| Escritorio · Pruebas | 39 |
| Herramientas y procesos auxiliares | 26 |
| Plataformas e instalador | 32 |
| Recursos, fuentes y certificados | 6 |

## Android · Aplicación y recursos

| Ruta | Estado | Líneas añadidas | Líneas retiradas | Cortes con cambios |
| --- | --- | ---: | ---: | --- |
| `apps/neofy_android/.gitignore` | A | 10 | 0 | 120 |
| `apps/neofy_android/analysis_options.yaml` | A | 1 | 0 | 120 |
| `apps/neofy_android/assets/fonts/Figtree-Bold.ttf` | A | - | - | 120 |
| `apps/neofy_android/assets/fonts/Figtree-Medium.ttf` | A | - | - | 120 |
| `apps/neofy_android/assets/fonts/Figtree-Regular.ttf` | A | - | - | 120 |
| `apps/neofy_android/assets/fonts/Figtree-SemiBold.ttf` | A | - | - | 120 |
| `apps/neofy_android/assets/licencias/Figtree.txt` | A | 93 | 0 | 120 |
| `apps/neofy_android/assets/licencias/librespot.txt` | A | 21 | 0 | 120 |
| `apps/neofy_android/assets/neofy.png` | A | - | - | 120 |
| `apps/neofy_android/lib/core/aleatorio.dart` | A | 64 | 0 | 120 |
| `apps/neofy_android/lib/core/almacen.dart` | A | 283 | 0 | 120 |
| `apps/neofy_android/lib/core/auth.dart` | A | 293 | 0 | 120, 123 |
| `apps/neofy_android/lib/core/canal.dart` | A | 47 | 0 | 120 |
| `apps/neofy_android/lib/core/clave.dart` | A | 128 | 0 | 123 |
| `apps/neofy_android/lib/core/despensa.dart` | A | 86 | 0 | 123 |
| `apps/neofy_android/lib/core/gustos.dart` | A | 45 | 0 | 120 |
| `apps/neofy_android/lib/core/idioma.dart` | A | 46 | 0 | 120 |
| `apps/neofy_android/lib/core/inicio_store.dart` | A | 133 | 0 | 120, 122, 123 |
| `apps/neofy_android/lib/core/memoria.dart` | A | 156 | 0 | 122, 123, 125 |
| `apps/neofy_android/lib/core/motor.dart` | A | 387 | 0 | 120, 122, 123 |
| `apps/neofy_android/lib/core/paginador.dart` | A | 124 | 0 | 120, 123 |
| `apps/neofy_android/lib/core/portadas.dart` | A | 95 | 0 | 123 |
| `apps/neofy_android/lib/core/red.dart` | A | 13 | 0 | 123 |
| `apps/neofy_android/lib/core/traducciones.dart` | A | 1020 | 0 | 120, 121, 122, 123 |
| `apps/neofy_android/lib/core/updater.dart` | A | 260 | 0 | 120 |
| `apps/neofy_android/lib/core/version.dart` | A | 7 | 0 | 120, 121, 122, 123, 124, 125, 126, 127, 130, 131, 132, 133, 134, 135, 136 |
| `apps/neofy_android/lib/core/web_api.dart` | A | 1039 | 0 | 120, 121, 123 |
| `apps/neofy_android/lib/main.dart` | A | 19 | 0 | 120, 122 |
| `apps/neofy_android/lib/ui/ajustes.dart` | A | 625 | 0 | 120, 121, 122, 123 |
| `apps/neofy_android/lib/ui/app.dart` | A | 270 | 0 | 120, 123 |
| `apps/neofy_android/lib/ui/biblioteca.dart` | A | 298 | 0 | 120 |
| `apps/neofy_android/lib/ui/buscar.dart` | A | 251 | 0 | 120, 123 |
| `apps/neofy_android/lib/ui/carpetas.dart` | A | 102 | 0 | 120 |
| `apps/neofy_android/lib/ui/clave.dart` | A | 277 | 0 | 123 |
| `apps/neofy_android/lib/ui/cola.dart` | A | 122 | 0 | 120 |
| `apps/neofy_android/lib/ui/coleccion.dart` | A | 629 | 0 | 120, 123 |
| `apps/neofy_android/lib/ui/dispositivos.dart` | A | 122 | 0 | 120 |
| `apps/neofy_android/lib/ui/hoja.dart` | A | 62 | 0 | 120 |
| `apps/neofy_android/lib/ui/home.dart` | A | 238 | 0 | 120, 121, 122 |
| `apps/neofy_android/lib/ui/inicio.dart` | A | 368 | 0 | 120, 123 |
| `apps/neofy_android/lib/ui/letra.dart` | A | 265 | 0 | 120 |
| `apps/neofy_android/lib/ui/login.dart` | A | 155 | 0 | 120, 123 |
| `apps/neofy_android/lib/ui/menu.dart` | A | 312 | 0 | 120, 123 |
| `apps/neofy_android/lib/ui/reproductor.dart` | A | 523 | 0 | 120 |
| `apps/neofy_android/lib/ui/tema.dart` | A | 229 | 0 | 120 |
| `apps/neofy_android/lib/ui/widgets.dart` | A | 991 | 0 | 120, 121, 122, 123, 125 |
| `apps/neofy_android/pubspec.lock` | A | 260 | 0 | 120 |
| `apps/neofy_android/pubspec.yaml` | A | 41 | 0 | 120, 121, 122, 123, 124, 125, 126, 127, 130, 131, 132, 133, 134, 135, 136 |

## Android · Motor, integración y compilación nativa

| Ruta | Estado | Líneas añadidas | Líneas retiradas | Cortes con cambios |
| --- | --- | ---: | ---: | --- |
| `apps/neofy_android/android/app/build.gradle.kts` | A | 59 | 0 | 120 |
| `apps/neofy_android/android/app/proguard-rules.pro` | A | 3 | 0 | 120 |
| `apps/neofy_android/android/app/src/main/AndroidManifest.xml` | A | 38 | 0 | 120, 122 |
| `apps/neofy_android/android/app/src/main/kotlin/app/neofy/android/AudioService.kt` | A | 415 | 0 | 120, 121 |
| `apps/neofy_android/android/app/src/main/kotlin/app/neofy/android/Instalador.kt` | A | 49 | 0 | 120 |
| `apps/neofy_android/android/app/src/main/kotlin/app/neofy/android/MainActivity.kt` | A | 206 | 0 | 120, 121, 122 |
| `apps/neofy_android/android/app/src/main/kotlin/app/neofy/android/NativeEngine.kt` | A | 159 | 0 | 120, 121 |
| `apps/neofy_android/android/app/src/main/res/drawable/ic_launcher_foreground.xml` | A | 10 | 0 | 120 |
| `apps/neofy_android/android/app/src/main/res/drawable/ic_notificacion.xml` | A | 9 | 0 | 120 |
| `apps/neofy_android/android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml` | A | 6 | 0 | 120 |
| `apps/neofy_android/android/app/src/main/res/values-de/strings.xml` | A | 9 | 0 | 120, 121 |
| `apps/neofy_android/android/app/src/main/res/values-en/strings.xml` | A | 9 | 0 | 120, 121 |
| `apps/neofy_android/android/app/src/main/res/values-fr/strings.xml` | A | 9 | 0 | 120, 121 |
| `apps/neofy_android/android/app/src/main/res/values-it/strings.xml` | A | 9 | 0 | 120, 121 |
| `apps/neofy_android/android/app/src/main/res/values-pt/strings.xml` | A | 9 | 0 | 120, 121 |
| `apps/neofy_android/android/app/src/main/res/values/colors.xml` | A | 5 | 0 | 120 |
| `apps/neofy_android/android/app/src/main/res/values/strings.xml` | A | 9 | 0 | 120, 121 |
| `apps/neofy_android/android/app/src/main/res/values/styles.xml` | A | 9 | 0 | 120 |
| `apps/neofy_android/android/build.gradle.kts` | A | 19 | 0 | 120 |
| `apps/neofy_android/android/gradle.properties` | A | 6 | 0 | 120 |
| `apps/neofy_android/android/gradle/wrapper/gradle-wrapper.jar` | A | - | - | 120 |
| `apps/neofy_android/android/gradle/wrapper/gradle-wrapper.properties` | A | 5 | 0 | 120 |
| `apps/neofy_android/android/gradlew` | A | 160 | 0 | 120 |
| `apps/neofy_android/android/gradlew.bat` | A | 90 | 0 | 120 |
| `apps/neofy_android/android/settings.gradle.kts` | A | 23 | 0 | 120 |
| `apps/neofy_android/engine/.gitignore` | A | 2 | 0 | 120 |
| `apps/neofy_android/engine/Cargo.lock` | A | 3497 | 0 | 120 |
| `apps/neofy_android/engine/Cargo.toml` | A | 33 | 0 | 120 |
| `apps/neofy_android/engine/src/buffer.rs` | A | 82 | 0 | 120 |
| `apps/neofy_android/engine/src/lib.rs` | A | 288 | 0 | 120, 121, 122, 123, 125 |
| `apps/neofy_android/engine/src/reproduccion.rs` | A | 225 | 0 | 120 |
| `apps/neofy_android/engine/src/session.rs` | A | 696 | 0 | 120, 123 |
| `apps/neofy_android/engine/src/sink.rs` | A | 39 | 0 | 120, 121 |

## Android · Pruebas

| Ruta | Estado | Líneas añadidas | Líneas retiradas | Cortes con cambios |
| --- | --- | ---: | ---: | --- |
| `apps/neofy_android/test/clave_test.dart` | A | 236 | 0 | 123 |
| `apps/neofy_android/test/idioma_test.dart` | A | 64 | 0 | 120, 122 |
| `apps/neofy_android/test/limite_test.dart` | A | 162 | 0 | 120, 121, 122 |
| `apps/neofy_android/test/memoria_test.dart` | A | 137 | 0 | 122, 123, 125 |
| `apps/neofy_android/test/nucleo_test.dart` | A | 243 | 0 | 120 |
| `apps/neofy_android/test/pantallas_test.dart` | A | 787 | 0 | 120, 121, 123 |
| `apps/neofy_android/test/portadas_test.dart` | A | 52 | 0 | 123 |
| `apps/neofy_android/test/tema_test.dart` | A | 62 | 0 | 120 |

## Bibliotecas compartidas y almacenamiento

| Ruta | Estado | Líneas añadidas | Líneas retiradas | Cortes con cambios |
| --- | --- | ---: | ---: | --- |
| `packages/flutter_secure_storage_linux/CHANGELOG.md` | A | 65 | 0 | 133 |
| `packages/flutter_secure_storage_linux/LICENSE` | A | 29 | 0 | 133 |
| `packages/flutter_secure_storage_linux/README.md` | A | 130 | 0 | 133 |
| `packages/flutter_secure_storage_linux/linux/CMakeLists.txt` | A | 63 | 0 | 133 |
| `packages/flutter_secure_storage_linux/linux/flutter_secure_storage_linux_plugin.cc` | A | 213 | 0 | 133 |
| `packages/flutter_secure_storage_linux/linux/include/FHashTable.hpp` | A | 34 | 0 | 133 |
| `packages/flutter_secure_storage_linux/linux/include/Secret.hpp` | A | 339 | 0 | 133 |
| `packages/flutter_secure_storage_linux/linux/include/flutter_secure_storage_linux/flutter_secure_storage_linux_plugin.h` | A | 27 | 0 | 133 |
| `packages/flutter_secure_storage_linux/linux/include/json.hpp` | A | 24674 | 0 | 133 |
| `packages/flutter_secure_storage_linux/linux/test/flutter_secure_storage_linux_plugin_test.cc` | A | 230 | 0 | 133 |
| `packages/flutter_secure_storage_linux/pubspec.yaml` | A | 20 | 0 | 133 |
| `packages/neofy_core/lib/comprobar_client_id.dart` | A | 65 | 0 | 123 |
| `packages/neofy_core/lib/idiomas_spotify.dart` | A | 248 | 0 | 120 |
| `packages/neofy_core/lib/letra_sincronizada.dart` | A | 290 | 0 | 120 |
| `packages/neofy_core/lib/lrclib.dart` | A | 193 | 0 | 120 |
| `packages/neofy_core/lib/models.dart` | A | 1254 | 0 | 120 |
| `packages/neofy_core/lib/seleccion_letra.dart` | A | 241 | 0 | 120 |
| `packages/neofy_core/lib/spotify_pathfinder.dart` | A | 2396 | 0 | 120 |
| `packages/neofy_core/lib/traducciones_ui.dart` | A | 1440 | 0 | 120, 132, 133 |
| `packages/neofy_core/pubspec.yaml` | A | 14 | 0 | 120 |

## Configuración, entrega y documentación

| Ruta | Estado | Líneas añadidas | Líneas retiradas | Cortes con cambios |
| --- | --- | ---: | ---: | --- |
| `.gitignore` | M | 1 | 0 | 120 |
| `.gitlab-ci.yml` | M | 43 | 0 | 120 |
| `ANDROID_A1_INFORME.md` | A | 55 | 0 | 120 |
| `ANDROID_PRUEBAS.md` | A | 48 | 0 | 120 |
| `ARQUITECTURA.md` | M | 49 | 16 | 124, 126, 132, 133, 134 |
| `PLAN_ANDROID.md` | A | 145 | 0 | 120 |
| `README.md` | M | 5 | 4 | 117 |
| `RELEASE_NOTES.md` | M | 3 | 6 | 100, 102, 103, 104, 106, 107, 108, 111, 113, 114, 115, 117, 118, 119, 120, 121, 122, 123, 124, 125, 126, 127, 130, 131, 132, 133, 134, 135, 136 |
| `analysis_options.yaml` | M | 7 | 0 | 120 |
| `pubspec.lock` | M | 240 | 10 | 119, 120, 133 |
| `pubspec.yaml` | M | 25 | 0 | 106, 114, 115, 120, 133 |

## Escritorio · Inicio y servicios

| Ruta | Estado | Líneas añadidas | Líneas retiradas | Cortes con cambios |
| --- | --- | ---: | ---: | --- |
| `lib/core/acceso_youtube.dart` | A | 18 | 0 | 130, 132, 133 |
| `lib/core/ambito_linux.dart` | A | 64 | 0 | 124 |
| `lib/core/analisis_reproductor.dart` | A | 173 | 0 | 133 |
| `lib/core/app_config.dart` | M | 217 | 9 | 100, 102, 103, 104, 106, 107, 108, 111, 112, 113, 114, 115, 117, 118, 119, 120, 121, 122, 123, 124, 125, 126, 127, 130, 131, 132, 133, 134, 135, 136 |
| `lib/core/audio_con_sesion.dart` | A | 457 | 0 | 133, 134, 135 |
| `lib/core/audio_fallback_sidecar.dart` | A | 533 | 0 | 106, 113, 118, 119, 124, 132, 133 |
| `lib/core/audio_stream_resolver.dart` | A | 904 | 0 | 106, 114, 115, 118, 127, 130, 132, 133, 134, 135 |
| `lib/core/auth.dart` | M | 589 | 35 | 106, 107, 108, 115, 120, 130, 131, 132 |
| `lib/core/certificados_tls.dart` | A | 118 | 0 | 115 |
| `lib/core/comprobar_client_id.dart` | A | 1 | 0 | 111, 123 |
| `lib/core/descargas_free.dart` | A | 404 | 0 | 136 |
| `lib/core/diagnostico_audio.dart` | A | 155 | 0 | 117, 118, 119, 126, 131 |
| `lib/core/discord_rpc.dart` | M | 7 | 1 | 111 |
| `lib/core/home_store.dart` | M | 70 | 11 | 106, 117 |
| `lib/core/idiomas_spotify.dart` | M | 1 | 248 | 120 |
| `lib/core/letras_service.dart` | M | 23 | 127 | 111, 113, 120 |
| `lib/core/librespot.dart` | M | 282 | 47 | 106, 117, 118, 119, 120, 124, 126, 131 |
| `lib/core/liked_store.dart` | M | 77 | 3 | 117, 118, 120 |
| `lib/core/local_fallback_backend.dart` | A | 1315 | 0 | 106, 111, 113, 114, 115, 118, 119, 120, 126, 127, 130, 132, 133, 134, 135, 136 |
| `lib/core/metadata_sidecar.dart` | M | 6 | 4 | 118, 124 |
| `lib/core/models.dart` | M | 1 | 1122 | 102, 106, 111, 114, 117, 120 |
| `lib/core/playback_backend.dart` | A | 108 | 0 | 106, 114, 130, 132, 133 |
| `lib/core/player_state.dart` | M | 1001 | 97 | 102, 106, 108, 113, 114, 117, 118, 119, 120, 121, 126, 130, 131, 132, 133, 136 |
| `lib/core/precarga_pistas.dart` | A | 68 | 0 | 134, 135 |
| `lib/core/prioridad_proceso.dart` | A | 42 | 0 | 117 |
| `lib/core/procesos.dart` | M | 38 | 0 | 124 |
| `lib/core/reloj_posicion.dart` | A | 61 | 0 | 113 |
| `lib/core/resource_monitor.dart` | M | 15 | 2 | 117, 122 |
| `lib/core/seleccion_letra.dart` | A | 2 | 0 | 113, 120 |
| `lib/core/servidor_sonido.dart` | A | 37 | 0 | 126 |
| `lib/core/sesion_youtube.dart` | A | 482 | 0 | 133, 134, 135 |
| `lib/core/settings.dart` | M | 76 | 2 | 102, 117, 118 |
| `lib/core/sincronizacion_voz.dart` | M | 42 | 15 | 114 |
| `lib/core/spotify_api.dart` | M | 1178 | 252 | 102, 106, 107, 108, 111, 114, 117, 119, 120 |
| `lib/core/spotify_pathfinder.dart` | A | 1 | 0 | 107, 108, 111, 114, 117, 120 |
| `lib/core/spotify_web_auth.dart` | A | 852 | 0 | 106, 107, 108, 115, 120, 132 |
| `lib/core/tema_store.dart` | M | 145 | 27 | 117, 118 |
| `lib/core/temas.dart` | M | 139 | 4 | 102, 111, 114, 117, 118, 120 |
| `lib/core/temas_incluidos.dart` | M | 64 | 1 | 102, 113, 114, 117 |
| `lib/core/track_catalog.dart` | A | 105 | 0 | 106, 111, 118 |
| `lib/core/track_matcher.dart` | A | 964 | 0 | 106, 118, 127 |
| `lib/core/traducciones_ui.dart` | M | 2 | 776 | 100, 102, 106, 107, 111, 113, 114, 117, 118, 120 |
| `lib/core/volumen_local.dart` | M | 18 | 2 | 124, 126 |
| `lib/main.dart` | M | 328 | 35 | 106, 107, 108, 115, 117, 118, 119, 120, 122, 124, 126, 131, 132, 133, 134, 135, 136 |

## Escritorio · Interfaz

| Ruta | Estado | Líneas añadidas | Líneas retiradas | Cortes con cambios |
| --- | --- | ---: | ---: | --- |
| `lib/ui/album_screen.dart` | M | 328 | 33 | 102, 113, 114, 117, 118, 136 |
| `lib/ui/art_image.dart` | M | 81 | 2 | 106, 118 |
| `lib/ui/artist_screen.dart` | M | 526 | 50 | 102, 106, 111, 114, 117, 120 |
| `lib/ui/atajos.dart` | M | 446 | 0 | 102 |
| `lib/ui/boton_descarga.dart` | A | 184 | 0 | 136 |
| `lib/ui/botones_transporte.dart` | M | 85 | 2 | 113, 117, 120 |
| `lib/ui/cabecera_coleccion.dart` | M | 786 | 73 | 102, 113, 114, 117, 118, 120 |
| `lib/ui/controles_neofy.dart` | A | 897 | 0 | 111, 117, 118, 120 |
| `lib/ui/controles_reproduccion.dart` | A | 538 | 0 | 103, 113 |
| `lib/ui/corazon_animado.dart` | M | 4 | 3 | 117, 120 |
| `lib/ui/desplegable_en_sitio.dart` | M | 40 | 32 | 114, 117, 120 |
| `lib/ui/fila_biblioteca_spotify.dart` | A | 178 | 0 | 113, 117, 118, 120 |
| `lib/ui/home_screen.dart` | M | 2444 | 305 | 102, 104, 106, 107, 111, 117, 118, 120 |
| `lib/ui/idioma_dialog.dart` | M | 20 | 53 | 111, 117 |
| `lib/ui/inicio_reducido.dart` | A | 140 | 0 | 117 |
| `lib/ui/letra_sincronizada.dart` | M | 2 | 290 | 120 |
| `lib/ui/like_button.dart` | M | 74 | 1 | 113, 120 |
| `lib/ui/liked_screen.dart` | M | 402 | 49 | 102, 103, 107, 111, 113, 114, 117, 118, 136 |
| `lib/ui/linea_de_artistas.dart` | M | 20 | 1 | 114 |
| `lib/ui/login_screen.dart` | M | 633 | 248 | 106, 111, 117, 118, 120 |
| `lib/ui/lyrics_view.dart` | M | 490 | 154 | 102, 106, 111, 113, 114 |
| `lib/ui/menu_contextual.dart` | A | 449 | 0 | 102, 111, 114, 117 |
| `lib/ui/movimiento.dart` | M | 123 | 218 | 117, 118 |
| `lib/ui/now_playing_bar.dart` | M | 692 | 269 | 102, 103, 106, 108, 113, 117, 118, 120, 130, 131, 132, 133 |
| `lib/ui/onda_de_progreso.dart` | M | 97 | 29 | 113, 120 |
| `lib/ui/paneles_neofy.dart` | A | 893 | 0 | 117, 118 |
| `lib/ui/pantalla_completa.dart` | A | 737 | 0 | 102, 103, 106, 113, 117, 118, 120 |
| `lib/ui/playlist_follow_button.dart` | M | 16 | 0 | 113 |
| `lib/ui/playlist_screen.dart` | M | 427 | 76 | 102, 103, 106, 107, 111, 113, 114, 117, 118, 120, 136 |
| `lib/ui/podcast_screen.dart` | M | 275 | 37 | 106, 111, 114, 117, 120 |
| `lib/ui/queue_screen.dart` | M | 423 | 44 | 102, 106, 111, 114, 117, 120 |
| `lib/ui/right_sidebar.dart` | M | 311 | 128 | 102, 106, 113, 114, 117, 118, 120 |
| `lib/ui/search_screen.dart` | M | 738 | 65 | 102, 103, 106, 111, 114, 120 |
| `lib/ui/settings_dialog.dart` | M | 393 | 53 | 111, 117, 126, 132, 133 |
| `lib/ui/shell.dart` | M | 3699 | 532 | 102, 103, 104, 106, 107, 111, 113, 114, 117, 118, 120, 132, 133, 136 |
| `lib/ui/temas_dialog.dart` | M | 226 | 51 | 102, 111, 117, 118 |
| `lib/ui/texto_traducido.dart` | M | 9 | 0 | 106 |
| `lib/ui/tira_horizontal.dart` | M | 145 | 69 | 104, 120 |
| `lib/ui/track_tile.dart` | M | 1353 | 122 | 102, 103, 113, 114, 117, 120, 134 |
| `lib/ui/transiciones_ajustes.dart` | M | 52 | 31 | 100, 111 |

## Escritorio · Pruebas

| Ruta | Estado | Líneas añadidas | Líneas retiradas | Cortes con cambios |
| --- | --- | ---: | ---: | --- |
| `test/arranque_503_test.dart` | A | 482 | 0 | 106 |
| `test/art_image_test.dart` | M | 3 | 0 | 118 |
| `test/audio_con_sesion_test.dart` | A | 525 | 0 | 133, 134, 135 |
| `test/certificados_tls_test.dart` | A | 80 | 0 | 115 |
| `test/comprobar_client_id_test.dart` | A | 63 | 0 | 111 |
| `test/control_remoto_test.dart` | A | 100 | 0 | 121 |
| `test/controles_neofy_test.dart` | A | 356 | 0 | 111 |
| `test/core_utils_test.dart` | M | 46 | 0 | 126 |
| `test/descargas_free_test.dart` | A | 215 | 0 | 136 |
| `test/desplegable_en_sitio_test.dart` | M | 4 | 1 | 117 |
| `test/discord_rpc_test.dart` | M | 4 | 4 | 132 |
| `test/dispositivos_connect_test.dart` | A | 119 | 0 | 120 |
| `test/escritorio_free_test.dart` | A | 238 | 0 | 120, 130 |
| `test/experimental_cabecera_test.dart` | A | 879 | 0 | 113 |
| `test/experimental_tanda2_test.dart` | A | 589 | 0 | 114, 117 |
| `test/experimental_ui_test.dart` | A | 3179 | 0 | 102, 103, 104, 106, 113, 114, 117 |
| `test/free_403_pathfinder_test.dart` | A | 2163 | 0 | 107, 108, 111, 114, 119, 130, 131, 132, 133 |
| `test/free_audio_estabilidad_test.dart` | A | 957 | 0 | 115, 118, 119, 120, 126, 127, 130 |
| `test/interfaz_nocturna_test.dart` | M | 1 | 0 | 117 |
| `test/login_screen_test.dart` | M | 162 | 28 | 111 |
| `test/lyrics_view_duracion_test.dart` | A | 325 | 0 | 113 |
| `test/modo_free_test.dart` | A | 2264 | 0 | 106, 111, 113, 119, 126, 131 |
| `test/movimiento_test.dart` | A | 146 | 0 | 118 |
| `test/ola1_neomap_test.dart` | A | 413 | 0 | 114 |
| `test/ola2_neomap_test.dart` | A | 330 | 0 | 114 |
| `test/ola3_neomap_test.dart` | A | 336 | 0 | 114 |
| `test/ola4_neomap_test.dart` | A | 607 | 0 | 117 |
| `test/ola5_ideas_test.dart` | A | 119 | 0 | 117 |
| `test/optimizacion_memoria_test.dart` | M | 196 | 4 | 118 |
| `test/player_wrap_test.dart` | M | 15 | 12 | 120 |
| `test/procesos_agrupados_test.dart` | A | 82 | 0 | 124 |
| `test/regresion_free_test.dart` | A | 1186 | 0 | 111 |
| `test/search_screen_test.dart` | M | 27 | 2 | 111 |
| `test/seleccion_letra_test.dart` | A | 1016 | 0 | 113 |
| `test/sesion_web_persistencia_test.dart` | A | 286 | 0 | 115, 133 |
| `test/soporte/free_web.dart` | A | 123 | 0 | 111 |
| `test/temas_test.dart` | M | 71 | 5 | 102, 117 |
| `test/tope_memoria_test.dart` | A | 32 | 0 | 122 |
| `test/transiciones_spotify_test.dart` | M | 12 | 23 | 100, 111 |

## Herramientas y procesos auxiliares

| Ruta | Estado | Líneas añadidas | Líneas retiradas | Cortes con cambios |
| --- | --- | ---: | ---: | --- |
| `tool/android/auditar_apk.sh` | A | 28 | 0 | 120 |
| `tool/android/build_apk.sh` | A | 27 | 0 | 120 |
| `tool/android/build_engine.sh` | A | 43 | 0 | 120 |
| `tool/android/entorno.sh` | A | 11 | 0 | 120 |
| `tool/android/probar_emulador.sh` | A | 52 | 0 | 120 |
| `tool/android/publicar_apk.sh` | A | 70 | 0 | 120 |
| `tool/audio-fallback-sidecar/Cargo.toml` | A | 35 | 0 | 106, 124 |
| `tool/audio-fallback-sidecar/examples/neofy_respaldo.rs` | A | 9 | 0 | 124 |
| `tool/audio-fallback-sidecar/src/main.rs` | A | 2771 | 0 | 106, 113, 114, 118, 119, 126, 127, 136 |
| `tool/build_appimage.sh` | M | 14 | 5 | 106, 126, 133 |
| `tool/build_installer.ps1` | M | 27 | 8 | 106, 124, 133 |
| `tool/build_librespot.ps1` | M | 48 | 66 | 106, 124 |
| `tool/build_linux_bundle.sh` | M | 8 | 3 | 106, 133 |
| `tool/build_sidecars.sh` | M | 8 | 0 | 106 |
| `tool/fetch_ytdlp.ps1` | A | 28 | 0 | 133 |
| `tool/fetch_ytdlp.sh` | A | 26 | 0 | 133 |
| `tool/galeria_controles.dart` | A | 194 | 0 | 111 |
| `tool/galeria_onboarding.dart` | A | 77 | 0 | 111 |
| `tool/librespot/android-keymaster.patch` | A | 239 | 0 | 120, 123 |
| `tool/librespot/neofy_reproductor.rs` | A | 9 | 0 | 124 |
| `tool/librespot/spotify-transitions.patch` | M | 818 | 30 | 118, 120, 121, 126, 127 |
| `tool/metadata-sidecar/Cargo.toml` | M | 5 | 0 | 124 |
| `tool/metadata-sidecar/examples/neofy_metadatos.rs` | A | 9 | 0 | 124 |
| `tool/metadata-sidecar/src/main.rs` | M | 56 | 8 | 117, 118 |
| `tool/preparar_reto.dart` | A | 35 | 0 | 133 |
| `tool/prepare_arch_ci.sh` | M | 4 | 1 | 106, 117, 133 |

## Plataformas e instalador

| Ruta | Estado | Líneas añadidas | Líneas retiradas | Cortes con cambios |
| --- | --- | ---: | ---: | --- |
| `installer/assets/generar_imagenes.sh` | A | 46 | 0 | 111 |
| `installer/assets/panel-164x314.png` | A | - | - | 111 |
| `installer/assets/panel-192x386.png` | A | - | - | 111 |
| `installer/assets/panel-246x459.png` | A | - | - | 111 |
| `installer/assets/panel-273x556.png` | A | - | - | 111 |
| `installer/assets/panel-328x604.png` | A | - | - | 111 |
| `installer/assets/panel-355x632.png` | A | - | - | 111 |
| `installer/assets/panel-410x797.png` | A | - | - | 111 |
| `installer/assets/panel.bmp` | A | - | - | 111 |
| `installer/assets/pequena-110.png` | A | - | - | 111 |
| `installer/assets/pequena-119.png` | A | - | - | 111 |
| `installer/assets/pequena-138.png` | A | - | - | 111 |
| `installer/assets/pequena-55.png` | A | - | - | 111 |
| `installer/assets/pequena-64.png` | A | - | - | 111 |
| `installer/assets/pequena-83.png` | A | - | - | 111 |
| `installer/assets/pequena-92.png` | A | - | - | 111 |
| `installer/assets/pequena.bmp` | A | - | - | 111 |
| `installer/neofy.iss` | M | 388 | 69 | 106, 111, 120, 124, 133 |
| `linux/CMakeLists.txt` | M | 31 | 0 | 106, 133 |
| `linux/flutter/generated_plugin_registrant.cc` | M | 8 | 0 | 119, 133 |
| `linux/flutter/generated_plugins.cmake` | M | 3 | 0 | 119, 133 |
| `linux/packaging/PKGBUILD` | M | 6 | 2 | 100, 102, 103, 106 |
| `linux/packaging/PRUEBAS.md` | M | 3 | 0 | 126 |
| `linux/packaging/xyz.neogex.neofy.desktop` | M | 12 | 2 | 120 |
| `windows/CMakeLists.txt` | M | 42 | 24 | 106, 124, 133 |
| `windows/runner/CMakeLists.txt` | M | 1 | 0 | 124 |
| `windows/runner/flutter_window.cpp` | M | 2 | 1 | 124 |
| `windows/runner/main.cpp` | M | 7 | 0 | 124, 132, 133 |
| `windows/runner/proceso_auxiliar.cpp` | A | 87 | 0 | 124 |
| `windows/runner/proceso_auxiliar.h` | A | 13 | 0 | 124 |
| `windows/runner/volumen_sesion.cpp` | M | 8 | 27 | 124 |
| `windows/runner/volumen_sesion.h` | M | 3 | 2 | 124 |

## Recursos, fuentes y certificados

| Ruta | Estado | Líneas añadidas | Líneas retiradas | Cortes con cambios |
| --- | --- | ---: | ---: | --- |
| `assets/certs/cacert.pem` | A | 2859 | 0 | 115 |
| `assets/fonts/Figtree-Bold.ttf` | A | - | - | 114 |
| `assets/fonts/Figtree-Medium.ttf` | A | - | - | 114 |
| `assets/fonts/Figtree-Regular.ttf` | A | - | - | 114 |
| `assets/fonts/Figtree-SemiBold.ttf` | A | - | - | 114 |
| `assets/fonts/OFL-Figtree.txt` | A | 93 | 0 | 114 |
