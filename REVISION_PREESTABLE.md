# NeoFy · Revisión previa a Stable

**Decisión posterior a la revisión** · El [plan de la Preview 1.7.3.137](PLAN_PREVIEW_137.md) recoge la validación previa a Stable. AutoMix queda retirado. Las configuraciones antiguas conservan su duración al migrar a Crossfade. Se mantiene pendiente comprobar el arranque en el Samsung Galaxy A54 con la sesión habitual y contrastar las coincidencias dudosas.

## Alcance comprobado

| Referencia | Código privado | Qué representa |
| --- | --- | --- |
| Stable `v1.7.3` | `45a0a7d` | Punto de partida real de los usuarios |
| Preview `v1.7.3.136` | `f3cec85` | Última publicación de escritorio comprobada, pipeline 1175 |
| Android `v1.7.3.126` | APK ARM64 publicado | Último APK encontrado en las publicaciones. No sabemos qué compilación lleva el A54 |
| `revision/prestable-136` | Trabajo de esta revisión | Correcciones posteriores a la .136, sin promoción ni publicación |

Se contrastaron las etiquetas privadas con las publicaciones de [apps/neofy](https://git.neogex.xyz/apps/neofy/-/releases). Hay **30 Previews publicadas** y **89 commits propios** de Preview. Stable tiene un cambio independiente que retira AutoMix. Comparar únicamente desde el ancestro común `70628c6` ocultaría esa diferencia.

El [inventario por archivo](docs/INVENTARIO_PREVIEW_136.md) parte de `git diff --numstat v1.7.3 v1.7.3.136`. De 313 rutas tocadas entre publicaciones quedan **307 distintas** con 212 altas, 95 modificaciones, 107 599 líneas añadidas y 6 203 retiradas. Se excluyen seis rutas cuyo contenido final coincide con Stable. Las compilaciones .101, .105, .109, .110, .116, .128 y .129 carecen de publicación independiente en el listado consultado. Sólo se cuenta su efecto conservado en el siguiente corte publicado.

Se procesaron las 307 rutas y se revisaron las diferencias, pruebas e integraciones por área. Las comprobaciones automáticas incluyeron los 281 textos, 26 binarios, sintaxis de 12 scripts de shell y 12 XML, estructura de recursos y 113 bloques de certificados. Parte del tamaño corresponde a dependencias, fuentes y archivos de bloqueo. El inventario indica procedencia. No certifica una inspección manual de cada línea ni una prueba real de todas las combinaciones de cuenta, sistema y dispositivo.

## Qué queda de cada publicación

Los sufijos corresponden a 1.7.3. El corte se asigna por el árbol de la etiqueta privada. Un APK adjuntado después puede tener otra procedencia.

| Corte | Cambio que llega a la .136 o efecto sustituido | Comprobación o riesgo pendiente |
| --- | --- | --- |
| .100 | AutoMix en Premium, Crossfade de respaldo y empaquetado Linux | Stable lo retiró expresamente. Se retira también en la .137 |
| .102 | Primer diseño Experimental y cierre del temporizador de letras | El diseño evoluciona al actual NeoFy. Probar cambios rápidos de vista |
| .103 | Alineación, tamaños y controles unificados | Revisar escalado y ventanas estrechas |
| .104 | Inicio por secciones, chips, transición de pista y letras a pantalla completa | Comprobar filas vacías, títulos largos y cambio de pista |
| .106 | Sesión Free, reproducción alternativa y tolerancia a 503 de Inicio | Probar caída de una sección, recuperación y cierre de sesión |
| .107 | Consulta alternativa del catálogo ante 403 | No confundir restricciones de cuenta con un fallo temporal |
| .108 | Desbloqueo del acceso WebView2 y arranque Free en Windows | Probar cancelación del navegador y reentrada |
| .111 | Selectores, incorporación con Client ID, instalador y regresiones Free | Revisar instalación encima de Stable y conservación de preferencias |
| .112 | Sólo cambia la versión frente a la .111 | Sin función adicional que anunciar |
| .113 | Barra de reproducción y letras sincronizadas | Revisar tiempos al buscar dentro de la pista |
| .114 | Figtree, búsqueda, componentes del tema, 403 y fechas locales | Revisar traducciones, escala de texto y zona horaria |
| .115 | Raíces TLS, persistencia de sesión web y arranque de audio | Comprobar renovación sin divulgar los datos de sesión |
| .117 | Diseño NeoFy predeterminado, brillo y acento, Reducido, fechas, historial, pódcasts, caché y diagnóstico | Probar la migración de Clásico y el desmontaje de animaciones. La opción de movimiento separada se sustituye en .118 |
| .118 | Curvas de animación comunes, menos memoria en paneles y paso al motor alternativo | Probar navegación rápida, ocultar ventana y volver |
| .119 | Preparación de Crossfade y continuidad de Connect. Primer APK adjunto en el portal | El código de la app móvil entra en la siguiente etiqueta privada. Registrar siempre el commit del APK |
| .120 | Proyecto Android, motor Rust, JNI, acceso, biblioteca, cola, búsqueda, letras, controles y recuperación de audio de escritorio | Validar reconexión con una cuenta real y datos de otra sesión |
| .121 | Transferencia de cola y salida entre dispositivos, segundo plano, diagnóstico y ahorro en Android | Probar con dos dispositivos y pantalla bloqueada |
| .122 | Presupuesto de memoria de 150 MB, limpieza de portadas, Skia y modo rendimiento | Es un objetivo de memoria, no un límite físico garantizado |
| .123 | Client ID propio en Android, caché de listas e imágenes y recuperación de Inicio | Revisar sesión anterior, caché dañada y renovación simultánea |
| .124 | Agrupación de procesos y ayudantes de escritorio | Revisar cierre, volumen y procesos huérfanos en Windows y Linux |
| .125 | Limpieza escalonada de memoria de Android | Validar el coste al terminar de dibujar Inicio en el A54 |
| .126 | Recuperación de audio Linux y diagnóstico de PipeWire y PulseAudio | Último APK del portal. En móvil cambian los números respecto a .125 |
| .127 | Menor latencia y preparación de pistas en el motor alternativo | Comprobar cambio de salida y cancelación de una preparación |
| .130 | Identificación de la verificación de YouTube y acceso por navegador | Distinguir rechazo de acceso de una canción sin coincidencia |
| .131 | Cambio a Free tras rechazo de Connect y renovación web en Windows | Comprobar que conserva biblioteca y sesión al cambiar de modo |
| .132 | Reproductor web integrado como vía alternativa | Verificar cookies, retorno y cierre. La ruta preferida cambia en .133 |
| .133 | Resolución directa de audio con sesión | Probar caducidad y restauración en un entorno autorizado |
| .134 | Preparación por puntero y cola | Comprobar que una petición tardía no desplaza una elección posterior |
| .135 | Canal de YouTube, pistas visibles y prioridad del puntero | Evitar emparejar sólo por título o duración |
| .136 | Descargas de playlists, álbumes y favoritas de escritorio en Free | Revisar ubicación, copias compartidas, cancelación, integridad y fuente |

## Problemas encontrados y correcciones

### Samsung Galaxy A54 · Prioridad de bloqueo

El síntoma comunicado ocurre al ver Inicio con las carátulas cargadas, antes de poder interactuar. Entre .126 y .136 sólo cambian la versión móvil, su manifiesto de dependencias y textos comunes. El motor de YouTube y las descargas de escritorio no se integraron en esa app. La coincidencia temporal con la carga visual es una pista. Sin la traza del Samsung no permite atribuir el cierre a la memoria, al motor nativo ni a una versión concreta.

- Inicio limita a tres las transferencias simultáneas de portadas entre todos los servidores, guarda por bloques, rechaza imágenes de más de 5 MiB y limita ambas dimensiones al decodificar. Una entrada mal formada de la caché deja de impedir el arranque.
- Se comparte la petición simultánea del token, se descartan respuestas de una sesión anterior y se evita forzar una recolección de Java al dibujar. El control de memoria respeta el cierre de la actividad.
- A partir de Android 11 se consulta el motivo de la última salida que informa Android. Si indica cierre de aplicación, fallo nativo, ANR, falta de memoria o ciertas señales, el siguiente Inicio omite la caché anterior y las carátulas. Deslizar hacia abajo vuelve a activarlas. El motivo queda en el registro local como `cierre anterior` cuando está disponible.
- El actualizador ignora publicaciones sin APK y puede consultar páginas anteriores. Esto evita que una entrega exclusiva de escritorio oculte una actualización de Android.

**Prueba de aceptación en el A54** · Actualizar sobre la instalación actual conservando datos. Comprobar un arranque en frío, otro con la caché llena y el regreso desde segundo plano. En cada uno, recorrer Inicio, abrir un álbum, entrar en Biblioteca, volver y abrir Ajustes. Repetir tras bloquear la pantalla y cambiar de red. Si se cierra, anotar Android, One UI, versión y hora, reabrir y consultar Ajustes → Diagnóstico. Recuperar sólo el motivo y la traza de la app, sin tokens ni identificadores personales. Comparar con modo rendimiento antes de atribuir una causa.

### Descargas y elección del audio · Escritorio Free

| Problema | Resultado de la revisión | Cómo verificar |
| --- | --- | --- |
| La música quedaba oculta tras el botón de descarga | Vista **Descargas** con búsqueda, orden, reproducción, tamaño y opción de quitar una copia. En Ajustes se puede ver, abrir o copiar la ruta | Abrir la carpeta desde la vista y copiar la ruta de un archivo desde su menú |
| Una descarga cortada parecía válida | Se comprueban identificador, nombre de archivo, rangos, longitud final y tamaño al cargar el índice. Una fila dañada no oculta las demás | Probar una respuesta parcial, otra con rango incorrecto y dos listas que comparten una pista |
| Una coincidencia de título o duración ocultaba un artista o una versión incorrectos | Se contrastan artista, título, duración, álbum y variantes. Se vuelven a valorar las coincidencias automáticas guardadas al conocer la ficha original | Probar homónimos, intérpretes con nombres parecidos, directos, acústicos, versiones aceleradas y remixes solicitados o ajenos |
| No había forma de corregir el resultado | **⋯ → Elegir en YouTube** admite otro título o canal, muestra candidatos sin duplicados y conserva la selección por URI en el equipo. Se puede deshacer | Cambiar la búsqueda, elegir, reiniciar y volver a la detección automática. Una respuesta anterior no debe reemplazar la selección |
| La copia o la siguiente pista preparada podían seguir apuntando a la fuente anterior | Al cambiar una copia descargada se pide confirmación. Se invalida la preparación y la copia compartida entre listas | Cancelar conserva el archivo. Aceptar exige volver a descargar para guardar la nueva fuente |

En Windows se usa `%APPDATA%\neofy\canciones`. En Linux se usa `$XDG_CONFIG_HOME/neofy/canciones` o `~/.config/neofy/canciones`. El índice antiguo sólo contenía el título y el canal de la fuente. Sin metadatos de Spotify la vista de Descargas puede mostrar esos nombres. No se eliminan en bloque archivos antiguos ni se garantiza la identidad de una grabación sólo por sus metadatos.

### Pódcasts, orden y novedades

- En escritorio Free, **Elegir en YouTube** en la ficha del episodio permite buscar el título del programa, elegir un resultado y reproducirlo después desde la misma ventana. También se puede abrir en Spotify. El emparejamiento automático de canciones se excluye expresamente para evitar que un tráiler o un tema suplanten un episodio. No hay descarga de episodios ni garantía de que el catálogo incluya el programa completo. Premium conserva la reproducción del episodio por Spotify. Android sigue usando su motor Spotify.
- **Últimas primero** invierte la posición de las pistas, con independencia de las fechas, sin editar la lista original. Funciona con la búsqueda y el botón de reproducir. En escritorio se añadió a playlists, álbumes, favoritas y Descargas. En móvil aparece en **Ordenar por**. La lista se completa al ordenar. En Android se conserva el límite de 300 elementos por envío de cola cuando se altera el orden o se filtra.
- La primera apertura tras actualizar muestra hasta tres novedades y tres correcciones de las notas incluidas en la app. Funciona sin red. Se registra la versión tras mostrarla y en Android también la compilación. Se omite al crear un perfil nuevo. En la primera migración de escritorio se detectan los ajustes o credenciales anteriores. Android reconoce además una actualización del paquete aunque nadie haya iniciado sesión.
- El actualizador de escritorio podía considerar que Stable no existía al quedar oculta por 20 Previews. Se comprueba hasta un máximo de diez páginas, respetando el canal y las respuestas canceladas. La consulta del portal localizó Stable 1.7.3 en la segunda página y Preview 1.7.3.136 en la primera.

## Qué se ha comprobado

| Entorno | Qué se ejecutó | Resultado |
| --- | --- | --- |
| Android con Flutter 3.44.6 | Análisis de la app, servicios, límites, pantallas y actualizador | Sin incidencias de análisis. 73 pruebas superadas |
| Motor Rust de Android | Pausa, reintentos, recuperación y cambios de dispositivo | 5 pruebas superadas |
| Motor auxiliar de escritorio en Arch | Lectura local, rangos, mezcla, salida y control de errores | 13 pruebas superadas |
| Arch Linux con Flutter 3.47.9 | Análisis y batería completa de escritorio | Sin incidencias de análisis. 792 pruebas superadas y 7 omitidas |
| Windows con Flutter 3.44.6 | Análisis y batería completa de escritorio | Sin incidencias de análisis. 799 pruebas superadas y una omitida |
| Integridad de los recursos | Cuatro fuentes Figtree, certificados PEM y contenedor del wrapper Gradle | Familias y estilos legibles, 113 certificados procesados, JAR íntegro |
| APK ARM64 privado | Integridad ZIP, auditoría del manifiesto y DEX, firma y alineación de 16 KiB | Superadas. Mismo certificado de firma que la .126. Las tres bibliotecas nativas tienen una alineación de 16 KiB o superior |
| Emulador Android 14 | Actualización del APK firmado .126 al .136 sobre el mismo perfil sin cuenta | Primera apertura con resumen y segunda sin repetirlo. La primera iteración descubrió el caso sin ajustes y se corrigió antes de repetir la prueba |
| Emulador Android 14 con sesión simulada | Inicio con 100 fichas repartidas en diez secciones y portadas locales, desplazamiento, apertura de álbum y Biblioteca | Se mantuvo el mismo proceso, con respuesta a los toques y sin fallo registrado durante el recorrido |

La primera emulación por software en el servidor se detuvo por un fallo de `netd` previo a la app. Sin acceso a KVM allí mediante `sudo -n`, se usó la VM Arch con KVM. Las pruebas firmadas usaron traducción ARM64 sobre x86_64. Para las 100 fichas se usó una compilación aparte x86_64 con el motor nativo y datos simulados sin cuenta. Esta última comprobación cubre cargar, recorrer y abrir pantallas. No reproduce el chip del A54, sus controladores, una cuenta real ni la descarga simultánea de cien imágenes diferentes.

Las pruebas de correspondencia se hicieron con datos ficticios y clientes simulados. Cubren la elección desde los tres puntos, la reproducción de un episodio después de elegirlo, el reinicio, la caché y el descarte de respuestas tardías. Las pruebas de orden cubren 1 000 entradas paginadas en móvil y una lista de 1 600 en escritorio. También se forzó que dos descargas acabaran en orden opuesto y se verificó la secuencia tras reabrir el índice. Las pruebas omitidas por plataforma no cuentan como superadas.

Una segunda ejecución en Windows detectó una carrera al reabrir la caché de direcciones de audio. La prueba dependía de que el disco hubiese terminado después de un plazo fijo y el cierre podía cancelar el guardado pendiente. Las escrituras ahora se encadenan, el cierre espera hasta dos segundos y la prueba espera el fin de cada operación. También se comprueba que las entradas invalidadas desaparecen del archivo.

**APK para repetir la prueba** · `dist/NeoFy-1.7.3.136-revision-android-arm64.apk`, paquete `app.neofy.android`, versión interna `1.7.3.136`, código `10705136`, 23 845 504 bytes. SHA-256 `e52e29136252ac5961001100c30ff1d8f097bb22c008077aa1b5ee85481da359`. La carpeta local `dist/qa` conserva capturas de la prueba. El APK y las capturas quedan fuera de Git. Este artefacto es para validación interna.

## Mejoras propuestas antes y después de Stable

| Prioridad | Acción | Condición de aceptación |
| --- | --- | --- |
| Bloqueante para Android | Comprobar el A54 con la cuenta del usuario, documentar el motivo de salida y revisar cualquier traza nativa | Inicio responde tras cargar imágenes, se puede navegar, bloquear y volver en tres arranques consecutivos |
| Alta para escritorio | Evaluar homónimos, publicaciones con títulos distintos y grabaciones en vivo mediante una selección de ejemplos autorizados | La coincidencia correcta se encuentra o queda pendiente de elección. Nunca se cambia una selección manual en silencio |
| Alta para Stable | Validar Crossfade y el control compartido de Connect | La duración se mantiene con dos dispositivos reales y al cambiar entre Free y Premium |
| Alta para la entrega | Vincular el APK a su commit y hash y probar el actualizador antes de publicar | El artefacto es trazable y el cliente de cada plataforma encuentra su canal incluso tras varias páginas de publicaciones |
| Media | Identificar las descargas antiguas sin ficha y ofrecer verificación o reemplazo con confirmación | Se puede revisar su procedencia sin volver a bajar toda la biblioteca ni perder copias compartidas |
| Media | Destacar la diferencia de duración entre un episodio y los candidatos de YouTube | Un clip de pocos minutos se distingue de una conversación larga antes de elegirlo |
| Media | Probar las colas extensas en Spotify Connect y la continuación móvil más allá de 300 elementos | Reanudar en el siguiente tramo conserva el filtro, la pista y el orden elegidos |
| Mantenimiento | Actualizar Gradle 8.12, AGP 8.9.1 y Kotlin 2.1.0 en un cambio separado | Desaparecen las advertencias de compatibilidad futura que emitió Flutter y sigue funcionando la actualización firmada |

Antes de publicar conviene repetir también la instalación de escritorio sobre Stable, el acceso y renovación de sesión en Windows, la desconexión de PipeWire en Linux, la reproducción con un catálogo autorizado y el retorno desde segundo plano con audio real. Estas comprobaciones no quedan certificadas por la batería automática.
