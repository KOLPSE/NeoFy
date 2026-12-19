## Features

- **Tema Experimental completo (Tanda 2 y Olas 1-3):** tipografía libre **Figtree**, botón Inicio circular y buscador de 48 px, rejilla «Explorar todo» de tarjetas de color en Buscar, filtro de Pódcasts y subfiltros «Tuyas» y «De Spotify», orden «Añadidos recientemente», biblioteca colapsada solo con portadas, pantalla de pódcast con cabecera grande y play por episodio, perfil de artista ampliado con biografía al final, portada morada de Me gusta, guardar álbumes desde su página, columna «Fecha de adición», cola con pestañas, secciones en negrita y botón «Borrar cola», menú contextual con «Mostrar créditos», buscador en «Añadir a una playlist» y «Compartir», fila activa sin fondo verde, anillo de foco al navegar con teclado, insignia `E` de contenido explícito y pie del álbum.
- **Tema Experimental (Tanda 1):** nueva barra inferior (play/pausa circular blanco, barra recta con tirador al hover, portada 56 px y botón guardar `+`), biblioteca lateral de 64 px con chips en una fila, cabeceras grandes en playlists y álbumes, filas de 56 px con acciones al hover, álbumes sin miniatura repetida ni columna «Álbum» vacía, modo compacto en la Cola y traducciones actualizadas.
- **Selectores y controles rediseñados:** nuevos selectores unificados con la identidad de NeoFy (`controles_neofy`) en ajustes, idiomas, temas y transiciones.
- **Nuevo onboarding de Client ID:** validación en directo del Client ID y guía integrada en la pantalla de acceso.
- **Instalador Windows renovado:** nueva estética con identidad NeoFy, recursos gráficos adaptados y página propia para configurar el Client ID.

- **Modo Spotify Free y cambio automático sin cortes:** acceso con cuentas Spotify Free mediante inicio de sesión integrado (sin necesidad de Client ID) y nuevo motor de audio ligero para reproducir tu biblioteca cuando Spotify Connect no está disponible, manteniendo intacto el modo oficial para cuentas Premium.

- Añadido el tema seleccionable **NeoFy Experimental** en **Ajustes -> Apariencia e idioma -> Temas** (aislado de `NeoFy Nocturno` y `NeoFy Claro`) con el bloque de 15 mejoras de interfaz y experiencia 1:1.
- **Biblioteca y navegación superior:** Biblioteca unificada con filtros (`Playlists`, `Artistas`, `Álbumes`), búsqueda instantánea, ordenación, vistas (`Lista`, `Compacta`, `Cuadrícula`), elementos fijados, botón `+ Crear` en cabecera, Play al pasar el ratón y botón `Explorar` junto al buscador.
- **Reproducción, cola y atajos:** selector de dispositivos Connect, botón de panel Reproducción actual, indicadores de estado activo, título clicable al álbum, tiempo restante (`-m:ss`), rueda de volumen, cola separada por contexto, atajos completos (`Ctrl+/`) y vista de pantalla completa (`F11` / `Esc`).
- **Listas, inicio, búsqueda, artista e interacciones:** filas interactivas con Play o ecualizador en el índice, filtro y orden local en listas, cabeceras colapsables unificadas (incluido Álbum), Inicio con filtros y cuadrícula `2x4`, Búsqueda con resultado principal/álbumes/historial, perfil de Artista ampliable (5 a 10 populares y filtros de discografía), menús contextuales con clic derecho y arrastrar/soltar nativo.
- **Rediseño 1:1 de Inicio en NeoFy Experimental:** cabecera fija de filtros (`Todo`, `Música`, `Pódcasts`), degradado ambiental superior dinámico al pasar el ratón, rejilla de accesos rápidos `2x4` enriquecida con tus contextos, estanterías con `Mostrar todo`, avatares circulares de artistas y carrusel `Lo que más escuchas`.
- Mantiene **AutoMix** junto a **Crossfade** (hasta 12 segundos) sobre Spotify Connect.

## Fixes

- **Certificados raíz incluidos para nuevas instalaciones:** incorpora el paquete oficial de raíces de Mozilla junto al almacén del sistema (sin relajar la verificación TLS) para corregir `CERTIFICATE_VERIFY_FAILED` al iniciar sesión y conectar con `accounts.spotify.com` y `open.spotify.com` en Windows recién instalado.
- **Sesión persistente en Spotify Free:** evita cerrar la sesión al arrancar cuando `/api/token` devuelve un fallo temporal y el respaldo antiguo `/get_access_token` responde 403, espera unos instantes a que WebView2 entregue la cookie `sp_dc` antes de cerrar la ventana de acceso y guarda `tokens.json` de forma atómica y serializada.
- **Estabilidad y arranque en Spotify Free:** corrige la lectura de `visitorData` codificado (`%3D`) desde YouTube, arranca el motor de audio en paralelo con la resolución de pista, detiene los saltos en cadena con un aviso claro cuando YouTube pide verificación de bot y limita a 3 los saltos seguidos si no hay fuente.
- **Recuperación ante HTTP 403 en Spotify Free:** el sidecar Rust clasifica los rechazos 403 en la lectura inicial como `http_403` y el selector de audio excluye al cliente fallido, aplica enfriamiento tras dos rechazos seguidos y rota hacia `yt-dlp` u otro respaldo sin entrar en bucle.
- **Ajustes de letras sincronizadas:** compensación automática de duración en YouTube Music para modo Free (>2 s sin parpadeo y aviso de sincronización por voz), ajuste fino manual de ±0,5 s por canción y motor (`Alt+[` / `Alt+]`), y límite de saltos en sincronización por voz.
- **Ajustes rápidos de UI:** ocultado el icono de duración en cabecera cuando la lista pasa a modo compacto (<420 px), truncado con puntos suspensivos de artistas largos en la barra inferior de los temas clásicos y tooltip `Show all` corregido en inglés.
- **Letras sincronizadas más fiables:** filtro ±3 s y consenso por primer verso entre `/api/get-cached` y `/api/search`, compensación de latencia de salida en modo Free (sidecar Rust), estabilidad sin saltos atrás en Premium y aviso traducible en pantalla y panel lateral cuando se descarta una letra desincronizada.
- **9 correcciones para cuentas Spotify Free:** contador real de canciones en playlists, creación/seguimiento/baja de playlists, navegación correcta en «Ir al álbum» y listas >500 temas, ficha de artista completa, separación de «Vuelve a escuchar» y duraciones en Inicio, Top 50 en Buscar, reproducción y descripción completa de pódcasts, detección de cuentas Premium en inicio web y traducciones de avisos Free.

- **Inicio de sesión web Spotify Free en Windows WebView2:** lectura directa de cookies evitando el bloqueo en «Conectando...», captura autenticada de sesión web con refresco TOTP y prevención del arranque/banner de `librespot` en cuentas Free o sin perfil Premium.

- **Corrección de error `403` en cuentas Spotify Free:** soporte automático mediante sesión web para cargar Inicio, biblioteca, playlists, «Me gusta», álbumes, artistas y búsqueda sin afectar a cuentas Premium, con acción **Conectar sesión web** en la interfaz.

- **Inicio sin errores 503:** unificado el refresco de sesión, añadidos reintentos automáticos ante errores temporales de red o servidor y carga independiente por secciones con botón de reintento y recarga desde el icono de Inicio.
- Traducido y actualizado el texto de ayuda del campo Client ID en la pantalla de acceso y el instalador para reflejar que es opcional en cuentas Free.

- Centrados los controles de reproducción en la barra inferior (`3 : 4 : 3` en **NeoFy Experimental**) y alineados en la esquina superior derecha los botones de Pantalla Completa.
- Unificados los controles de reproducción, el orden de listas y los indicadores compartidos para evitar duplicados e iconos repetidos.
- Respeta el **Modo rendimiento** limitando animaciones, degradados y efectos de Pantalla Completa para conservar el consumo reducido de memoria.
- Mantiene intactos los temas estables `NeoFy Nocturno` y `NeoFy Claro` mientras no se seleccione **NeoFy Experimental**.
- Incorporadas pruebas dedicadas (`experimental_ui_test.dart`) para cubrir atajos, interacciones y vistas experimentales.
