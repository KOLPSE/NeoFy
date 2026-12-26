<p align="center">
  <img src="assets/neofy.png" width="128" alt="NeoFy">
</p>

<h1 align="center">NeoFy</h1>

<p align="center">
  Cliente de Spotify nativo para Windows, Linux y Android hecho con Flutter y <code>librespot</code>.<br>
  En torno a <b>150 MB</b> de RAM en uso normal, o por debajo de <b>100 MB</b> en modo rendimiento.
</p>

---

> Proyecto independiente sin afiliación con Spotify AB. Usa la Web API pública de Spotify.
>
> Con **Spotify Premium** el audio llega por Spotify Connect. Sin Premium, NeoFy
> busca cada canción en YouTube y la reproduce en la propia app.

## Cómo funciona

Spotify solo permite reproducir audio en aplicaciones de terceros mediante un SDK basado en
navegador embebido. Para evitar ese consumo de memoria, NeoFy separa el audio del control:

- **Audio (Premium)**: [`librespot`](https://github.com/librespot-org/librespot) implementa
  el protocolo abierto de Spotify Connect y registra el equipo como un dispositivo llamado
  `NeoFy`.
- **Audio (sin Premium, escritorio)**: NeoFy empareja cada canción con YouTube Music por
  artista, título, versión y duración. Si falla, puedes corregirla con **⋯ → Elegir en YouTube**.
- **Interfaz y control**: la Web API oficial con OAuth PKCE gestiona biblioteca, búsqueda,
  playlists y reproducción sobre ese dispositivo (compatible también con Stream Deck o
  cualquier cliente que use la API de Spotify).

## Funciones

- **Portada y catálogo**: inicio con historial reciente, temas más escuchados y artistas,
  biblioteca, «Canciones que te gustan», búsqueda paginada, álbumes, pódcasts y cola de
  reproducción.
- **Descargas sin Premium**: guarda playlists, álbumes y favoritas en el equipo o en el móvil y
  consúltalas en Descargas.
- **Conectar el móvil**: en **Ajustes → Conectar el móvil**, un código QR pasa a NeoFy para Android
  tus cuentas de Spotify y YouTube Music, o solo la que falte. Viajan cifradas por la red local y el
  código sirve una vez durante dos minutos.
- **Playlists y carpetas**: creación, edición, seguimiento y organización en carpetas.
- **Reproducción**: aleatorio inteligente y reanudación de la última pista al abrir la app.
- **Letras sincronizadas**: resaltado por líneas o por palabras, ajuste manual de desfase por
  canción y sincronización adaptativa mediante detección de voz.
- En **Ajustes → Apariencia e idioma** puedes elegir NeoFy, Reducido o Clásico.
  El brillo puede ser claro, oscuro o automático. El acento y la densidad se guardan
  por separado. Reducido deja la cola en el centro y carga solo el historial en Inicio.
- **Modo Fluido** anima las portadas y señala los cambios de Me gusta y la cola.
  Respeta la preferencia del sistema para reducir el movimiento y se pausa en modo rendimiento.
- **Modo rendimiento**: sustituye las carátulas por mosaicos de color generados y reduce el
  uso de RAM por debajo de 100 MB sin afectar al audio.
- **Integración con el escritorio**: teclas multimedia globales, bandeja del sistema, SMTC en
  Windows, MPRIS en Linux y Discord Rich Presence opcional.
- **Idioma**: traducción de la interfaz al idioma configurado.
- **Actualizaciones**: en Windows comprueba y descarga las nuevas versiones desde
  [`git.neogex.xyz/apps/neofy`](https://git.neogex.xyz/apps/neofy/-/releases) en un clic
  desde Ajustes, conservando sesión y ajustes, y permite cambiar en cualquier momento al
  canal **Preview** (rama `PREVIEW` en [`git.neogex.xyz/apps/neofy`](https://git.neogex.xyz/apps/neofy/-/releases)).
  En Linux avisa de la nueva versión para actualizar el paquete.

## Instalación

### Windows

Descarga el instalador (`NeoFy-x.y.z-windows-x64.exe`) desde la sección
[Releases](https://git.neogex.xyz/apps/neofy/-/releases). Incluye la aplicación,
`librespot` y `metadata-sidecar`, y se instala por usuario sin permisos de
administrador.

### Linux

La distribución soportada oficialmente en Linux es **Arch** (y derivadas como Manjaro o
EndeavourOS). Para otras distribuciones se puede [compilar desde el código](#compilar-desde-el-código).

Descarga el **AppImage x86_64** desde [Releases](https://git.neogex.xyz/apps/neofy/-/releases).
Marca el archivo como ejecutable y ábrelo desde tu sesión de escritorio.

> En **GNOME** hace falta la extensión de AppIndicator para ver el icono en la bandeja. Sin
> bandeja disponible, cerrar la ventana cierra la aplicación.

### Configuración inicial (una sola vez)

El Modo Desarrollo de Spotify limita cada aplicación a 25 usuarios autorizados por su creador,
por lo que cada usuario crea su propio Client ID gratuito (en Windows se pide en el instalador
y en Linux al iniciar la aplicación por primera vez):

1. Entra en [developer.spotify.com/dashboard](https://developer.spotify.com/dashboard), crea
   una aplicación y marca **Web API**.
2. Añade exactamente este **Redirect URI** (Spotify exige `127.0.0.1` literal, sin `localhost`
   ni barra final):
   ```
   http://127.0.0.1:8898/callback
   ```
3. Copia el **Client ID** en el instalador o en la pantalla inicial de NeoFy.

Para instalaciones desatendidas en Windows:
`NeoFy-x.y.z-windows-x64.exe /SILENT /CLIENTID=tu-id`.

La primera conexión abre el navegador dos veces (una para OAuth de la Web API y otra para el
inicio de sesión de `librespot`) y ambos tokens quedan guardados localmente.

## Limitaciones de la API de Spotify

| Limitación | Detalle |
|---|---|
| Cuenta **Premium** para Spotify Connect | La API reserva el control de reproducción para cuentas Premium. |
| Playlists ajenas | La Web API devuelve 403 al leer sus pistas; NeoFy las resuelve mediante `metadata-sidecar` sobre `librespot`. |
| Búsqueda paginada de 10 en 10 | Se amplía con «Ver más». |
| Sin Daily Mix ni Radar de novedades | Spotify no expone las listas personalizadas por usuario en la Web API. |
| Cuota diaria | Si se alcanza el límite de peticiones (`429`), NeoFy detiene los reintentos y muestra la hora de recuperación. |

## Compilar desde el código

### Windows

Requiere Flutter, Rust/Cargo, Inno Setup 6 y Visual Studio con herramientas de compilación C++:

```powershell
powershell -ExecutionPolicy Bypass -File tool\build_librespot.ps1   # sidecars, primera vez
flutter build windows --release
powershell -ExecutionPolicy Bypass -File tool\build_installer.ps1
```

### Linux

Dependencias en Arch:

```bash
sudo pacman -S --needed base-devel clang cmake ninja pkgconf \
                        gtk3 libayatana-appindicator libpulse openssl rust
```

En Debian/Ubuntu usa los equivalentes `-dev` (`clang cmake ninja-build pkg-config libgtk-3-dev libayatana-appindicator3-dev libpulse-dev libssl-dev`).

```bash
./tool/build_sidecars.sh        # sidecars, primera vez
flutter build linux --release
./tool/build_linux_bundle.sh    # genera dist/NeoFy-x.y.z-linux-x86_64.tar.gz
```

```bash
flutter analyze
flutter test
```

Los detalles técnicos y trampas verificadas de la API están documentados en
[`ARQUITECTURA.md`](ARQUITECTURA.md).

## Licencia

MIT. Ver [LICENSE](LICENSE).
