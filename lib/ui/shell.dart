import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:window_manager/window_manager.dart';

import '../core/app_config.dart';
import '../core/artistas_favoritos_store.dart';
import '../core/auth.dart';
import '../core/carpetas_store.dart';
import '../core/followed_playlists_store.dart';
import '../core/home_store.dart';
import '../core/letras_service.dart';
import '../core/librespot.dart';
import '../core/liked_store.dart';
import '../core/metadata_sidecar.dart';
import '../core/models.dart';
import '../core/player_state.dart';
import '../core/resource_monitor.dart';
import '../core/settings.dart';
import '../core/tema_store.dart';
import '../core/temas.dart';
import '../core/temporizador_apagado.dart';
import '../core/updater.dart';
import '../core/spotify_api.dart';
import 'album_screen.dart';
import 'art_image.dart';
import 'atajos.dart';
import 'boton_descarga.dart';
import 'cristal.dart';
import 'desplegable_en_sitio.dart';
import 'descargas_screen.dart';
import 'botones_transporte.dart' show estiloBotonBarraSpotify;
import 'fila_biblioteca_spotify.dart';
import 'paneles_neofy.dart';
import 'movimiento.dart';
import 'artist_screen.dart';
import 'home_screen.dart';
import 'inicio_reducido.dart';
import 'liked_screen.dart';
import 'lyrics_view.dart';
import 'now_playing_bar.dart';
import 'idioma_dialog.dart';
import 'menu_contextual.dart';
import 'pantalla_completa.dart';
import 'settings_dialog.dart';
import 'temas_dialog.dart';
import 'transiciones_ajustes.dart';
import 'playlist_screen.dart';
import 'podcast_screen.dart';
import 'queue_screen.dart';
import 'right_sidebar.dart';
import 'search_screen.dart';
import 'texto_traducido.dart';
import 'track_tile.dart' show PillDeArrastre;

enum _View {
  home,
  search,
  queue,
  liked,
  descargas,
  playlist,
  artist,
  album,
  podcasts,
  podcast,
  settings,
  account,
}

typedef _Ruta = ({
  _View view,
  Playlist? playlist,
  Artist? artist,
  Album? album,
  Artist? albumOrigin,
  Podcast? podcast,
});

const double kAnchoMinSidebarIzq = 200;
const double kAnchoMaxSidebarIzq = 420;
const double kAnchoMinSidebarDer = 260;
const double kAnchoMaxSidebarDer = 480;
const double kAnchoDefectoSidebarDer = 312;
const double kAnchoMinCentro = 360;

bool hayQuePedirMas({
  required bool quedanPaginas,
  required bool cargando,
  required bool hayError,
  required bool desborda,
  required bool seccionAbierta,
}) {
  if (!quedanPaginas || cargando || hayError) return false;
  if (!seccionAbierta) return false;
  return !desborda;
}


class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.api,
    required this.auth,
    required this.player,
    required this.librespot,
    required this.sidecar,
    required this.likes,
    required this.followed,
    required this.favoritos,
    required this.home,
    required this.carpetas,
    required this.ram,
    required this.settings,
    required this.temas,
    required this.updater,
    required this.onSalirParaActualizar,
    required this.onReiniciarAudio,
    required this.onLogout,
    required this.onReauth,
    this.onConectarWebCatalogo,
  });

  final SpotifyApi api;
  final SpotifyAuth auth;
  final PlayerController player;
  final LikedStore likes;
  final FollowedPlaylistsStore followed;
  final ArtistasFavoritosStore favoritos;
  final HomeStore home;
  final CarpetasStore carpetas;
  final ResourceMonitor ram;
  final Settings settings;
  final TemaStore temas;
  final Updater updater;

  final Future<void> Function() onSalirParaActualizar;

  final Future<void> Function() onReiniciarAudio;
  final LibrespotManager librespot;
  final MetadataSidecar sidecar;
  final Future<void> Function() onLogout;
  final Future<void> Function() onReauth;
  final Future<void> Function()? onConectarWebCatalogo;


  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final _scroll = ScrollController();
  final List<Playlist> _playlists = [];
  final _busqueda = TextEditingController();
  final _focoBusqueda = FocusNode();
  final _focoCuenta = FocusNode();
  final _historial = <_Ruta>[];
  final _adelante = <_Ruta>[];
  Timer? _liberarLikesTrasSalir;
  bool _colaAbierta = false;
  bool _letraAbierta = false;
  bool _pantallaCompleta = false;
  bool _sidebarDerechoExpandido = false;
  bool _sidebarDerechoAbiertoEnEstrecho = false;
  double? _anchoIzqDrag;
  double? _anchoDerDrag;
  late final LetrasService _letras = LetrasService();
  late final TemporizadorApagado _temporizador = TemporizadorApagado(
    widget.player,
  );

  _View _view = _View.home;
  Playlist? _selected;

  Artist? _artista;
  Album? _album;
  Artist? _artistaOrigenAlbum;
  Podcast? _podcast;
  bool _loading = false;
  bool _hasMore = true;
  bool _playlistsExpanded = true;
  bool _artistasExpanded = true;
  String? _error;

  final Set<String> _carpetasPlegadas = {};

  final List<Album> _albumesBiblioteca = [];
  bool _cargandoAlbumes = false;
  String? _errorAlbumes;
  bool _albumesCargados = false;
  String _filtroBiblioteca = 'todos';
  bool _busquedaBibliotecaAbierta = false;
  final TextEditingController _busquedaBiblioteca = TextEditingController();

  int _offset = 0;
  int _revisionBiblioteca = 0;
  late Listenable _escuchaSidebar;
  bool _estabaReqWebCatalog = false;
  bool _conectandoWeb = false;
  bool _suprimirAutoRecargaWeb = false;

  @override
  void initState() {
    super.initState();
    _estabaReqWebCatalog = widget.auth.webCatalogRequired.value;
    widget.auth.webCatalogRequired.addListener(_onCambioWebCatalogRequired);
    widget.player.episodioRestringido.addListener(_onEpisodioRestringido);
    _escuchaSidebar = Listenable.merge([
      widget.carpetas,
      widget.favoritos,
      widget.settings,
      widget.likes,
      widget.auth.webCatalogRequired,
    ]);
    _scroll.addListener(_onScroll);
    unawaited(_loadMore());
    if (widget.favoritos.canRead &&
        !widget.favoritos.cargado &&
        !widget.favoritos.cargando) {
      unawaited(widget.favoritos.cargar());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (EstiloNeoFy.de(context).esExperimental && !EstiloNeoFy.de(context).esReducido &&
        widget.auth.hasScope(kScopeLibraryRead) &&
        !_albumesCargados &&
        !_cargandoAlbumes) {
      unawaited(_cargarAlbumesBiblioteca());
    }
  }

  Future<void> _cargarAlbumesBiblioteca() async {
    if (_cargandoAlbumes) return;
    final revision = _revisionBiblioteca;
    _cargandoAlbumes = true;
    _errorAlbumes = null;
    if (mounted) setState(() {});
    try {
      final pagina = await widget.api.myAlbums(limit: 50);
      if (!mounted || revision != _revisionBiblioteca) return;
      setState(() {
        _albumesBiblioteca
          ..clear()
          ..addAll(pagina.items);
        _albumesCargados = true;
      });
    } catch (e) {
      // Se guarda para ofrecer «Conectar sesión web» si fue un 403 (Free).
      if (revision == _revisionBiblioteca) _errorAlbumes = '$e';
    } finally {
      if (mounted && revision == _revisionBiblioteca) {
        setState(() => _cargandoAlbumes = false);
      }
    }
  }

  void _cambiarFiltroBiblioteca(String filtro) {
    setState(() {
      if (filtro.startsWith('playlists:')) {
        _filtroBiblioteca =
            _filtroBiblioteca == filtro ? 'playlists' : filtro;
      } else if (filtro == 'playlists' &&
          _filtroBiblioteca.startsWith('playlists:')) {
        _filtroBiblioteca = 'playlists';
      } else {
        _filtroBiblioteca = _filtroBiblioteca == filtro ? 'todos' : filtro;
      }
    });
    if (_filtroBiblioteca == 'albumes' && !_albumesCargados) {
      unawaited(_cargarAlbumesBiblioteca());
    }
  }

  void _onCambioWebCatalogRequired() {
    final ahora = widget.auth.webCatalogRequired.value;
    if (_suprimirAutoRecargaWeb) {
      _estabaReqWebCatalog = ahora;
      return;
    }
    if (_estabaReqWebCatalog && !ahora) {
      _estabaReqWebCatalog = false;
      _recargarBibliotecaDesdeCero();
    } else {
      _estabaReqWebCatalog = ahora;
    }
  }

  void _recargarBibliotecaDesdeCero() {
    if (!mounted) return;
    setState(() {
      _revisionBiblioteca++;
      _loading = false;
      _cargandoAlbumes = false;
      _playlists.clear();
      _offset = 0;
      _hasMore = true;
      _error = null;
      _albumesBiblioteca.clear();
      _albumesCargados = false;
    });
    unawaited(_loadMore());
    unawaited(_cargarAlbumesBiblioteca());
  }

  Future<void> _conectarYRecargarCatalogo() async {
    final cb = widget.onConectarWebCatalogo;
    if (cb == null || _conectandoWeb) return;
    setState(() => _conectandoWeb = true);
    _suprimirAutoRecargaWeb = true;
    try {
      await cb();
      _estabaReqWebCatalog = widget.auth.webCatalogRequired.value;
      _recargarBibliotecaDesdeCero();
    } finally {
      _suprimirAutoRecargaWeb = false;
      if (mounted) setState(() => _conectandoWeb = false);
    }
  }

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.auth != widget.auth) {
      oldWidget.auth.webCatalogRequired.removeListener(_onCambioWebCatalogRequired);
      _estabaReqWebCatalog = widget.auth.webCatalogRequired.value;
      widget.auth.webCatalogRequired.addListener(_onCambioWebCatalogRequired);
    }
    if (oldWidget.carpetas != widget.carpetas ||
        oldWidget.favoritos != widget.favoritos ||
        oldWidget.settings != widget.settings ||
        oldWidget.likes != widget.likes ||
        oldWidget.auth != widget.auth) {
      _escuchaSidebar = Listenable.merge([
        widget.carpetas,
        widget.favoritos,
        widget.settings,
        widget.likes,
        widget.auth.webCatalogRequired,
      ]);
    }
  }

  @override
  void dispose() {
    widget.auth.webCatalogRequired.removeListener(_onCambioWebCatalogRequired);
    widget.player.episodioRestringido.removeListener(_onEpisodioRestringido);
    if (_pantallaCompleta &&
        !kIsWeb &&
        !Platform.environment.containsKey('FLUTTER_TEST')) {
      unawaited(windowManager.setFullScreen(false).catchError((_) {}));
    }
    _liberarLikesTrasSalir?.cancel();
    _scroll.dispose();
    _busqueda.dispose();
    _busquedaBiblioteca.dispose();
    _focoBusqueda.dispose();
    _focoCuenta.dispose();
    _letras.dispose();
    _temporizador.dispose();
    super.dispose();
  }

  _Ruta get _ruta => (
    view: _view,
    playlist: _selected,
    artist: _artista,
    album: _album,
    albumOrigin: _artistaOrigenAlbum,
    podcast: _podcast,
  );

  void _mostrar(_Ruta ruta) {
    final saliendoDeLikes = _view == _View.liked && ruta.view != _View.liked;
    _view = ruta.view;
    _selected = ruta.playlist;
    _artista = ruta.artist;
    _album = ruta.album;
    _artistaOrigenAlbum = ruta.albumOrigin;
    _podcast = ruta.podcast;
    _letraAbierta = false;
    _pantallaCompleta = false;
    _sidebarDerechoExpandido = false;
    if (ruta.view == _View.liked) {
      _liberarLikesTrasSalir?.cancel();
      _liberarLikesTrasSalir = null;
    } else if (saliendoDeLikes) {
      _liberarLikesTrasSalir?.cancel();
      _liberarLikesTrasSalir = Timer(const Duration(seconds: 15), () {
        _liberarLikesTrasSalir = null;
        if (mounted && _view != _View.liked) {
          widget.likes.liberarMemoriaDeBiblioteca();
        }
      });
    }
  }

  void _navegar(
    _View vista, {
    Playlist? playlist,
    Artist? artist,
    Album? album,
    Artist? albumOrigin,
    Podcast? podcast,
  }) {
    final ruta = (
      view: vista,
      playlist: playlist,
      artist: artist,
      album: album,
      albumOrigin: albumOrigin,
      podcast: podcast,
    );
    final mismaRuta = _ruta == ruta;
    if (mismaRuta) {
      if (vista == _View.home && EstiloNeoFy.de(context).esReducido) {
        unawaited(widget.home.cargarRecientes(forzar: true));
      } else if (vista == _View.home &&
          (widget.home.error != null ||
              (!widget.home.cargado && !widget.home.cargando) ||
              widget.home.cargaIncompleta)) {
        unawaited(widget.home.cargar(forzar: true));
      }
      if (!_letraAbierta) return;
    }
    setState(() {
      if (!mismaRuta) {
        _historial.add(_ruta);
        if (_historial.length > 15) {
          _historial.removeRange(0, _historial.length - 15);
        }
        _adelante.clear();
      }
      _mostrar(ruta);
    });
  }

  void _recorrer(List<_Ruta> origen, List<_Ruta> destino) {
    setState(() {
      destino.add(_ruta);
      _mostrar(origen.removeLast());
    });
  }

  void _onScroll() {
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 200) {
      unawaited(_loadMore());
    }
  }

  void _revisarSiCargarMas() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final conScroll = _scroll.hasClients && _scroll.position.maxScrollExtent > 0;
      if (!hayQuePedirMas(
        quedanPaginas: _hasMore,
        cargando: _loading,
        hayError: _error != null,
        desborda: conScroll,
        seccionAbierta: _playlistsExpanded,
      )) {
        return;
      }
      unawaited(_loadMore());
    });
  }

  Future<void> _loadMore() async {
    if (_loading || !_hasMore) return;
    final revision = _revisionBiblioteca;
    setState(() => _loading = true);
    try {
      final page = await widget.api.myPlaylists(limit: 50, offset: _offset);
      if (!mounted || revision != _revisionBiblioteca) return;
      setState(() {
        final ids = _playlists.map((p) => p.id).toSet();
        _playlists.addAll(page.items.where((p) => p.id.isNotEmpty && ids.add(p.id)));
        _offset += page.rawCount;
        _hasMore = page.hasMore && page.rawCount > 0;
        _error = null;
      });
      widget.followed.seedFollowed(page.items.map((p) => p.id));
    } catch (e) {
      if (mounted && revision == _revisionBiblioteca) setState(() => _error = '$e');
    } finally {
      if (mounted && revision == _revisionBiblioteca) setState(() => _loading = false);
    }
  }

  Future<void> _crearPlaylist() async {
    final nombre = await _pedirNombre(context);
    if (nombre == null || nombre.trim().isEmpty) return;
    try {
      final pl = await widget.api.createPlaylist(nombre.trim());
      if (!mounted) return;
      setState(() {
        _playlists.insert(0, pl);
        _offset++;
        _view = _View.playlist;
        _selected = pl;
      });
    } catch (e) {
      _avisar('No se pudo crear: $e');
    }
  }

  Future<void> _borrarPlaylist(Playlist pl) async {
    try {
      await widget.api.unfollowPlaylist(pl.id);
      if (!mounted) return;
      setState(() {
        _playlists.removeWhere((p) => p.id == pl.id);
        if (_offset > 0) _offset--;
        if (_selected?.id == pl.id) {
          _selected = null;
          _view = _View.home;
        }
      });
      await widget.carpetas.quitarPlaylist(pl.id);
    } catch (e) {
      _avisar('No se pudo quitar: $e');
    }
  }

  void _alCambiarSeguimiento(Playlist pl, bool ahoraSeguida) {
    setState(() {
      if (ahoraSeguida) {
        if (!_playlists.any((p) => p.id == pl.id)) {
          _playlists.insert(0, pl);
          _offset++;
        }
      } else {
        _playlists.removeWhere((p) => p.id == pl.id);
        if (_offset > 0) _offset--;
        if (_selected?.id == pl.id) {
          _selected = null;
          _view = _View.home;
        }
      }
    });
  }

  Future<String?> _pedirNombre(
    BuildContext context, {
    String titulo = 'Nueva playlist',
    String etiqueta = 'Nombre',
    String boton = 'Crear',
    String pista = 'Mi playlist',
    String inicial = '',
  }) {
    return mostrarPanelNeoFy<String>(
      context: context,
      key: const ValueKey('panel-pedir-nombre'),
      titulo: titulo,
      ancho: 380,
      contenido: (ctx) => _DialogoNombre(
        etiqueta: etiqueta,
        boton: boton,
        pista: pista,
        inicial: inicial,
      ),
    );
  }

  Future<void> _crearCarpeta() async {
    final nombre = await _pedirNombre(
      context,
      titulo: 'Nueva carpeta',
      etiqueta: 'Nombre de la carpeta',
      pista: 'Mi carpeta',
    );
    if (nombre == null || nombre.trim().isEmpty) return;
    await widget.carpetas.crearCarpeta(nombre.trim());
  }

  Future<void> _renombrarCarpeta(Carpeta carpeta) async {
    final nombre = await _pedirNombre(
      context,
      titulo: 'Renombrar carpeta',
      etiqueta: 'Nombre de la carpeta',
      boton: 'Guardar',
      pista: 'Mi carpeta',
      inicial: carpeta.nombre,
    );
    if (nombre == null || nombre.trim().isEmpty) return;
    await widget.carpetas.renombrarCarpeta(carpeta.id, nombre.trim());
  }

  Future<void> _borrarCarpeta(Carpeta carpeta) async {
    _carpetasPlegadas.remove(carpeta.id);
    await widget.carpetas.borrarCarpeta(carpeta.id);
  }

  Future<void> _moverPlaylist(Playlist pl) async {
    const fuera = '__fuera__';
    final carpetas = widget.carpetas.carpetas;
    final actual = widget.carpetas.carpetaDe(pl.id);
    final elegida = await mostrarPanelNeoFy<String>(
      context: context,
      key: const ValueKey('panel-mover-a-carpeta'),
      titulo: 'Mover a carpeta',
      subtitulo: Text(pl.name),
      ancho: 340,
      contenido: (ctx) => ListaMenuNeoFy<String>(
        onElegir: (v) => Navigator.of(ctx).pop(v),
        entradas: [
          for (final c in carpetas)
            EntradaMenuNeoFy<String>(
              valor: c.id,
              texto: c.nombre,
              traducir: false,
              marcada: c.id == actual?.id,
            ),
          EntradaMenuNeoFy<String>(
            valor: fuera,
            texto: 'Fuera de cualquier carpeta',
            separadorAntes: carpetas.isNotEmpty,
            marcada: actual == null,
          ),
        ],
      ),
    );
    if (elegida == null) return;
    await widget.carpetas.moverPlaylist(pl.id, elegida == fuera ? null : elegida);
  }

  /// Spotify no deja sonar el episodio aquí ni dentro de su programa: se
  /// explica el motivo y se ofrece abrirlo en la app oficial.
  void _onEpisodioRestringido() {
    final uri = widget.player.episodioRestringido.value;
    if (uri == null || !mounted) return;
    unawaited(() async {
      final texto = await traducirTexto(
        context,
        PlayerController.avisoEpisodioRestringido,
      );
      if (!mounted) return;
      final accion = textoFijoVisible(context, 'Abrir en Spotify');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const ValueKey('aviso-episodio-restringido'),
          content: Text(texto),
          duration: const Duration(seconds: 8),
          action: SnackBarAction(
            label: accion,
            onPressed: () => unawaited(_abrirEpisodioEnSpotify(uri)),
          ),
        ),
      );
    }());
  }

  Future<void> _abrirEpisodioEnSpotify(String uri) async {
    try {
      if (await launchUrl(Uri.parse(uri), mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (_) {
      // Sin el protocolo spotify: registrado se prueba el enlace web.
    }
    final id = uri.split(':').last;
    await launchUrl(
      Uri.parse('https://open.spotify.com/episode/$id'),
      mode: LaunchMode.externalApplication,
    );
  }

  void _avisar(String mensaje) {
    if (!mounted) return;
    unawaited(() async {
      final t = await traducirTexto(context, mensaje);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t), duration: const Duration(seconds: 3)),
      );
    }());
  }

  @override
  Widget build(BuildContext context) {
    _revisarSiCargarMas();
    return _scaffold(context);
  }

  void _enfocarBusqueda() {
    if (_pantallaCompleta) _alternarPantallaCompleta(false);
    if (_view != _View.search && _view != _View.podcasts) {
      _navegar(_View.search);
    }
    if (_letraAbierta) _cerrarLetra();
    _focoBusqueda.requestFocus();
    if (_busqueda.text.isNotEmpty) {
      _busqueda.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _busqueda.text.length,
      );
    }
  }

  void _saltarRelativo(int deltaMs) {
    final track = widget.player.state.track;
    final duracion = track?.durationMs ?? 0;
    if (track == null || duracion <= 0) return;
    final destino = (widget.player.progressMs.value + deltaMs).clamp(0, duracion);
    unawaited(widget.player.seek(destino));
  }

  void _ajustarVolumen(int delta) {
    if (!widget.player.puedeReproducir) return;
    final nuevo = (widget.player.volumeShown + delta).clamp(0, 100);
    widget.player.previsualizarVolumen(nuevo);
    unawaited(widget.player.setVolume(nuevo));
  }

  void _alternarMeGustaActual() {
    final track = widget.player.state.track;
    if (track == null || track.isEpisode || track.uri.isEmpty) return;
    unawaited(
      widget.likes.toggle(track.uri, pista: track).catchError((_) {}),
    );
  }

  Widget _scaffold(BuildContext context) {
    final estilo = EstiloNeoFy.de(context);
    final hayCristal = estilo.hayCristal;
    final unidos = estilo.panelesUnidos;
    final nocturno = estilo.usaInterfazNocturna;
    final colores = Theme.of(context).colorScheme;
    return AtajosDeEscritorio(
      activo: estilo.esExperimental,
      acciones: AccionesAtajos(
        onPlayPause: () => unawaited(widget.player.togglePlay()),
        onNext: () => unawaited(widget.player.next()),
        onPrevious: () => unawaited(widget.player.previous()),
        onSeekDeltaMs: _saltarRelativo,
        onVolumeDelta: _ajustarVolumen,
        onMute: () => unawaited(widget.player.alternarMute()),
        onShuffle: () => unawaited(
          widget.player.ciclarModoAleatorio(
            likes: widget.likes,
            home: widget.home,
          ),
        ),
        onRepeat: () => unawaited(widget.player.cycleRepeat()),
        onBack: () {
          if (_historial.isNotEmpty) _recorrer(_historial, _adelante);
        },
        onForward: () {
          if (_adelante.isNotEmpty) _recorrer(_adelante, _historial);
        },
        onFocusSearch: _enfocarBusqueda,
        onNewPlaylist: () => unawaited(_crearPlaylist()),
        onToggleLike: _alternarMeGustaActual,
        onShowShortcuts: () => unawaited(mostrarDialogoAtajos(context)),
        onToggleFullscreen: () => _alternarPantallaCompleta(),
        onEscape: () {
          if (!_pantallaCompleta) return false;
          _alternarPantallaCompleta(false);
          return true;
        },
      ),
      child: Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if ((event.buttons & kBackMouseButton) != 0) {
          if (_historial.isNotEmpty) _recorrer(_historial, _adelante);
        } else if ((event.buttons & kForwardMouseButton) != 0) {
          if (_adelante.isNotEmpty) _recorrer(_adelante, _historial);
        }
      },
      child: Scaffold(
        body: AnimatedBuilder(
          animation: widget.settings,
          builder: (context, _) {
            final trackActual = widget.player.state.track;
            final contextoActual = _contextoActual(
              widget.player.state.contextUri,
              trackActual,
            );
            return Stack(
              fit: StackFit.expand,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
              final enColumna = constraints.maxWidth >= 980;
              final reducido = estilo.esReducido;
              final enModoCola = !reducido && _colaAbierta;
              final expandido = !reducido && _sidebarDerechoExpandido;
              final plegado = reducido || expandido
                  ? true
                  : enColumna
                  ? (widget.settings.sidebarDerechoPlegado && !enModoCola)
                  : (!enModoCola && !_sidebarDerechoAbiertoEnEstrecho);
              final panelDerechoAbierto =
                  !enModoCola && (expandido || !plegado);

              return Column(
                children: [
                  if (nocturno) _barraSuperior(context),
                  Expanded(
                    child: Builder(
                      builder: (context) {
                  final flotandoEnEstrecho = !enColumna && !plegado && !expandido;

                  final izqPlegado = widget.settings.sidebarPlegado;
                  final derVisibleEnColumna = !reducido && !expandido && !flotandoEnEstrecho;
                  final derExpandido = derVisibleEnColumna && !plegado;

                  final anchoIzqDefecto = reducido ? 224.0 : estilo.esExperimental
                      ? 280.0
                      : nocturno
                      ? (constraints.maxWidth * .17)
                            .clamp(_Sidebar.anchoExpandido, 320.0)
                      : _Sidebar.anchoExpandido;
                  final anchoIzqBase = _anchoIzqDrag ??
                      widget.settings.anchoSidebarIzquierdo ??
                      anchoIzqDefecto;
                  final anchoDerBase = _anchoDerDrag ??
                      widget.settings.anchoSidebarDerecho ??
                      kAnchoDefectoSidebarDer;

                  final anchoDerReserva = derVisibleEnColumna
                      ? (plegado
                          ? 24.0 + 8.0
                          : anchoDerBase.clamp(
                                  kAnchoMinSidebarDer, kAnchoMaxSidebarDer) +
                              8.0)
                      : 0.0;
                  final maxIzqDisponible = math.max(
                    kAnchoMinSidebarIzq,
                    math.min(
                      kAnchoMaxSidebarIzq,
                      constraints.maxWidth - kAnchoMinCentro - anchoDerReserva - 24.0,
                    ),
                  );
                  final anchoIzqEfectivo = anchoIzqBase.clamp(
                    kAnchoMinSidebarIzq,
                    maxIzqDisponible,
                  );

                  final izqReserva =
                      (izqPlegado ? _Sidebar.anchoRail : anchoIzqEfectivo) + 8.0;
                  final maxDerDisponible = math.max(
                    kAnchoMinSidebarDer,
                    math.min(
                      kAnchoMaxSidebarDer,
                      constraints.maxWidth - kAnchoMinCentro - izqReserva - 24.0,
                    ),
                  );
                  final anchoDerEfectivo = derExpandido
                      ? anchoDerBase.clamp(kAnchoMinSidebarDer, maxDerDisponible)
                      : kAnchoDefectoSidebarDer;

                  final contenido = ColoredBox(
                    color: unidos ? colores.surfaceContainer : Colors.transparent,
                    child: Padding(
                    padding: unidos ? EdgeInsets.zero : estilo.esExperimental
                        ? const EdgeInsets.fromLTRB(8, 0, 8, 8)
                        : (nocturno
                              ? const EdgeInsets.fromLTRB(8, 4, 8, 6)
                              : EdgeInsets.zero),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _panelLateral(
                          hayCristal,
                          AnimatedBuilder(
                            animation: _escuchaSidebar,
                            builder: (context, _) =>
                                _SelectorDeReproductor<(String?, bool, bool)>(
                              player: widget.player,
                              selector: (p) =>
                                  (p.state.contextUri, p.state.isPlaying, p.descargas != null),
                              builder: (context, estadoRepro) {
                                final (playingContextUri, isPlaying, _) =
                                    estadoRepro;
                                return _Sidebar(
                                    playlists: _playlists,
                                    carpetas: widget.carpetas.carpetas,
                                    carpetasPlegadas: _carpetasPlegadas,
                                    scroll: _scroll,
                                    loading: _loading,
                                    error: _error,
                                    webCatalogRequired:
                                        widget.auth.webCatalogRequired.value,
                                    conectandoWeb: _conectandoWeb,
                                    onConectarWebCatalogo:
                                        widget.onConectarWebCatalogo != null
                                            ? _conectarYRecargarCatalogo
                                            : null,
                                    onReintentarPlaylists:
                                        _recargarBibliotecaDesdeCero,
                                    view: _view,
                                    selected: _selected,
                                    expanded: _playlistsExpanded,
                                    artistasFavoritos: widget.favoritos.artistas,
                                    artistasPuedeLeer: widget.favoritos.canRead,
                                    artistasCargando: widget.favoritos.cargando,
                                    artistasError: widget.favoritos.error,
                                    errorAlbumes: _errorAlbumes,
                                    onReautorizarArtistas: widget.onReauth,
                                    onReintentarArtistas: () => unawaited(
                                      widget.favoritos.cargar(forzar: true),
                                    ),
                                    artistasExpanded: _artistasExpanded,
                                    artistaSeleccionado: _view == _View.artist
                                        ? _artista
                                        : null,
                                    albumesBiblioteca: _albumesBiblioteca,
                                    cargandoAlbumes: _cargandoAlbumes,
                                    albumSeleccionado: _view == _View.album
                                        ? _album
                                        : null,
                                    filtroBiblioteca: _filtroBiblioteca,
                                    busquedaBibliotecaAbierta:
                                        _busquedaBibliotecaAbierta,
                                    busquedaBibliotecaCtrl: _busquedaBiblioteca,
                                    onCambiarFiltroBiblioteca:
                                        _cambiarFiltroBiblioteca,
                                    onLimpiarFiltroBiblioteca: () => setState(
                                      () => _filtroBiblioteca = 'todos',
                                    ),
                                    onToggleBusquedaBiblioteca: () => setState(
                                      () {
                                        _busquedaBibliotecaAbierta =
                                            !_busquedaBibliotecaAbierta;
                                        if (!_busquedaBibliotecaAbierta) {
                                          _busquedaBiblioteca.clear();
                                        }
                                      },
                                    ),
                                    onSelectAlbum: _abrirAlbum,
                                    likes: widget.likes,
                                    playingContextUri: playingContextUri,
                                    isPlaying: isPlaying,
                                    player: widget.player,
                                    plegado: izqPlegado,
                                    anchoExpandidoPersonalizado: anchoIzqEfectivo,
                                    sidebarExpandido:
                                        anchoIzqEfectivo >=
                                            kAnchoMaxSidebarIzq - 24,
                                    onToggleExpandirSidebar: () {
                                      final yaAncho =
                                          anchoIzqEfectivo >=
                                              kAnchoMaxSidebarIzq - 24;
                                      unawaited(
                                        widget.settings
                                            .setAnchoSidebarIzquierdo(
                                              yaAncho
                                                  ? null
                                                  : kAnchoMaxSidebarIzq,
                                            ),
                                      );
                                    },
                                    onTogglePlegado: () => unawaited(
                                      widget.settings.setSidebarPlegado(
                                        !widget.settings.sidebarPlegado,
                                      ),
                                    ),
                                    onToggleExpanded: () => setState(
                                      () => _playlistsExpanded =
                                          !_playlistsExpanded,
                                    ),
                                    onToggleArtistas: () => setState(
                                      () =>
                                          _artistasExpanded = !_artistasExpanded,
                                    ),
                                    onSelectArtista: _abrirArtista,
                                    onToggleCarpeta: (id) => setState(() {
                                      if (!_carpetasPlegadas.add(id)) {
                                        _carpetasPlegadas.remove(id);
                                      }
                                    }),
                                    onSelectView: _navegar,
                                    onSelectPlaylist: (pl) =>
                                        _navegar(_View.playlist, playlist: pl),
                                    onLogout: widget.onLogout,
                                    onCreatePlaylist: _crearPlaylist,
                                    onCreateCarpeta: _crearCarpeta,
                                    onDeletePlaylist: _borrarPlaylist,
                                    onRenombrarCarpeta: _renombrarCarpeta,
                                    onBorrarCarpeta: _borrarCarpeta,
                                    onMoverPlaylist: _moverPlaylist,
                                    ram: widget.ram,
                                    settings: widget.settings,
                                    temas: widget.temas,
                                    updater: widget.updater,
                                    onSalirParaActualizar:
                                        widget.onSalirParaActualizar,
                                    onReiniciarAudio: widget.onReiniciarAudio,
                                    onSoltarPistaEnPlaylist:
                                        _soltarPistaEnPlaylist,
                                    onSoltarPistaEnMeGusta:
                                        _soltarPistaEnMeGusta,
                                    onMoverPlaylistACarpeta:
                                        _moverPlaylistACarpeta,
                                  );
                              },
                            ),
                          ),
                        ),
                        if (!izqPlegado)
                          _SeparadorRedimensionable(
                            key: const ValueKey('separador-sidebar-izq'),
                            ancho: unidos ? 4 : nocturno ? 8 : 6,
                            lineaVisible: unidos || (!nocturno && !hayCristal),
                            onDragStart: () => setState(
                              () => _anchoIzqDrag = anchoIzqEfectivo,
                            ),
                            onDragUpdate: (dx) => setState(() {
                              final base = _anchoIzqDrag ?? anchoIzqEfectivo;
                              _anchoIzqDrag = (base + dx).clamp(
                                kAnchoMinSidebarIzq,
                                maxIzqDisponible,
                              );
                            }),
                            onDragEnd: () {
                              final valor = _anchoIzqDrag;
                              setState(() => _anchoIzqDrag = null);
                              if (valor != null) {
                                unawaited(
                                  widget.settings.setAnchoSidebarIzquierdo(
                                    valor,
                                  ),
                                );
                              }
                            },
                            onDoubleTap: () {
                              setState(() => _anchoIzqDrag = null);
                              unawaited(
                                widget.settings.setAnchoSidebarIzquierdo(null),
                              );
                            },
                          )
                        else if (nocturno && !unidos)
                          const SizedBox(width: 8)
                        else if (!hayCristal)
                          const VerticalDivider(width: 1),
                        Expanded(
                          key: const ValueKey('contenido'),
                          child: Material(
                            type: nocturno
                                ? MaterialType.canvas
                                : MaterialType.transparency,
                            color: nocturno ? colores.surfaceContainer : null,
                            shape: nocturno
                                ? RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(
                                      estilo.radioPanel,
                                    ),
                                  )
                                : null,
                            clipBehavior: nocturno ? Clip.antiAlias : Clip.none,
                            child: Builder(
                              builder: (context) {
                                final claveVista = ValueKey<String>(
                                  'vista|${expandido ? 'der' : _letraAbierta && nocturno ? 'letra' : _view.name}|${_selected?.id ?? ''}|${_artista?.id ?? ''}|${_album?.id ?? ''}|${_podcast?.id ?? ''}',
                                );
                                final contenidoVista = KeyedSubtree(
                                  key: claveVista,
                                  child: expandido
                                      ? _panelDerecho(
                                          plegado: false,
                                          expandido: true,
                                          enColumna: enColumna,
                                          anchoCompacto: anchoDerEfectivo,
                                        )
                                      : _letraAbierta && nocturno
                                      ? ValueListenableBuilder<String?>(
                                          valueListenable:
                                              widget.player.currentUri,
                                          builder: (context, _, _) {
                                            final track =
                                                widget.player.state.track;
                                            if (track == null ||
                                                track.isEpisode) {
                                              return Center(
                                                child: TextButton(
                                                  onPressed: _cerrarLetra,
                                                  child: const T(
                                                    'Volver al contenido',
                                                  ),
                                                ),
                                              );
                                            }
                                            return LyricsView(
                                              key: ValueKey(track.uri),
                                              track: track,
                                              player: widget.player,
                                              letrasService: _letras,
                                              onClose: _cerrarLetra,
                                            );
                                          },
                                        )
                                      : _content(nocturno),
                                );
                                final duracion = duracionNeoFy(
                                  context,
                                  kDuracionVista,
                                );
                                if (duracion == Duration.zero) {
                                  return contenidoVista;
                                }
                                return AnimatedSwitcher(
                                  duration: duracion,
                                  reverseDuration: kDuracionFeedback,
                                  switchInCurve: kCurvaNeoFy,
                                  switchOutCurve: Curves.easeIn,
                                  layoutBuilder: (actual, anteriores) => Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      for (final viejo in anteriores)
                                        IgnorePointer(child: viejo),
                                      ?actual,
                                    ],
                                  ),
                                  transitionBuilder: (child, anim) {
                                    final entrando = child.key == claveVista;
                                    final fade = FadeTransition(
                                      opacity: anim,
                                      child: child,
                                    );
                                    if (!entrando) return fade;
                                    return SlideTransition(
                                      position: Tween<Offset>(
                                        begin: const Offset(0, 0.014),
                                        end: Offset.zero,
                                      ).animate(anim),
                                      child: fade,
                                    );
                                  },
                                  child: contenidoVista,
                                );
                              },
                            ),
                          ),
                        ),
                        if (derVisibleEnColumna) ...[
                          if (derExpandido)
                            _SeparadorRedimensionable(
                              key: const ValueKey('separador-sidebar-der'),
                              ancho: unidos ? 4 : nocturno ? 8 : 6,
                              lineaVisible: unidos || (!nocturno && !hayCristal),
                              onDragStart: () => setState(
                                () => _anchoDerDrag = anchoDerEfectivo,
                              ),
                              onDragUpdate: (dx) => setState(() {
                                final base = _anchoDerDrag ?? anchoDerEfectivo;
                                _anchoDerDrag = (base - dx).clamp(
                                  kAnchoMinSidebarDer,
                                  maxDerDisponible,
                                );
                              }),
                              onDragEnd: () {
                                final valor = _anchoDerDrag;
                                setState(() => _anchoDerDrag = null);
                                if (valor != null) {
                                  unawaited(
                                    widget.settings.setAnchoSidebarDerecho(
                                      valor,
                                    ),
                                  );
                                }
                              },
                              onDoubleTap: () {
                                setState(() => _anchoDerDrag = null);
                                unawaited(
                                  widget.settings.setAnchoSidebarDerecho(null),
                                );
                              },
                            )
                          else if (nocturno && !unidos)
                            const SizedBox(width: 8)
                          else if (!hayCristal)
                            const VerticalDivider(width: 1),
                          _panelDerecho(
                            plegado: plegado,
                            expandido: false,
                            enColumna: enColumna,
                            anchoCompacto: anchoDerEfectivo,
                          ),
                        ],
                      ],
                    ),
                  ));
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      contenido,
                      if (flotandoEnEstrecho)
                        Align(
                          alignment: Alignment.centerRight,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(begin: .06, end: 0),
                              duration: _duracionPanel(context),
                              curve: kCurvaNeoFy,
                              builder: (context, offset, child) =>
                                  FractionalTranslation(
                                    translation: Offset(offset, 0),
                                    child: child,
                                  ),
                              child: Material(
                                elevation: 6,
                                borderRadius: BorderRadius.circular(estilo.radio),
                                clipBehavior: Clip.antiAlias,
                                child: _panelDerecho(
                                  plegado: false,
                                  expandido: false,
                                  enColumna: false,
                                  anchoCompacto: kAnchoDefectoSidebarDer,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                      },
                    ),
                  ),
                  if (!hayCristal && !nocturno) const Divider(height: 1),
                  _panelInferior(
                    hayCristal,
                    NowPlayingBar(
                      player: widget.player,
                      librespot: widget.librespot,
                      onRecuperarEquipo: widget.onReiniciarAudio,
                      likes: widget.likes,
                      home: widget.home,
                      onAbrirArtista: _abrirArtista,
                      onAbrirAlbumDePista: (t) => unawaited(_abrirAlbumDePista(t)),
                      colaAbierta: reducido ? _view == _View.queue : _colaAbierta,
                      letraAbierta: _letraAbierta,
                      panelDerechoAbierto: panelDerechoAbierto,
                      pantallaCompletaAbierta: _pantallaCompleta,
                      onCola: reducido ? () {
                        if (_view == _View.queue && _historial.isNotEmpty) {
                          _recorrer(_historial, _adelante);
                        } else {
                          _navegar(_View.queue);
                        }
                      } : nocturno ? _alternarCola : null,
                      onLetra: nocturno
                          ? () => setState(() => _letraAbierta = !_letraAbierta)
                          : null,
                      onPanelDerecho: nocturno && !reducido
                          ? () => _alternarPanelDerecho(enColumna)
                          : null,
                      onPantallaCompleta:
                          nocturno ? () => _alternarPantallaCompleta() : null,
                    ),
                  ),
                ],
              );
            },
          ),
                Positioned.fill(
                  child: IgnorePointer(
                    ignoring: !(estilo.esExperimental && _pantallaCompleta),
                    child: AnimatedSwitcher(
                      duration: duracionNeoFy(context, kDuracionVista),
                      reverseDuration: duracionNeoFy(context, kDuracionPanel),
                      switchInCurve: kCurvaNeoFy,
                      switchOutCurve: Curves.easeIn,
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, 0.025),
                            end: Offset.zero,
                          ).animate(anim),
                          child: child,
                        ),
                      ),
                      child: estilo.esExperimental && _pantallaCompleta
                          ? PantallaCompletaNowPlaying(
                              key: const ValueKey('pantalla-completa-activa'),
                              player: widget.player,
                              likes: widget.likes,
                              home: widget.home,
                              letrasService: _letras,
                              contextoTitulo: contextoActual.titulo,
                              onAbrirContexto: contextoActual.onTap == null
                                  ? null
                                  : () {
                                      _alternarPantallaCompleta(false);
                                      contextoActual.onTap!();
                                    },
                              onAbrirArtista: (a) {
                                _alternarPantallaCompleta(false);
                                _abrirArtista(a);
                              },
                              onAbrirAlbumDePista: (t) {
                                _alternarPantallaCompleta(false);
                                unawaited(_abrirAlbumDePista(t));
                              },
                              onCerrar: () => _alternarPantallaCompleta(false),
                            )
                          : const SizedBox.shrink(
                              key: ValueKey('pantalla-completa-inactiva'),
                            ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
      ),
    );
  }

  void _alternarPanelDerecho(bool enColumna) {
    if (_colaAbierta) {
      setState(() {
        _colaAbierta = false;
        _sidebarDerechoExpandido = false;
        if (!enColumna) _sidebarDerechoAbiertoEnEstrecho = true;
      });
      if (enColumna && widget.settings.sidebarDerechoPlegado) {
        unawaited(widget.settings.setSidebarDerechoPlegado(false));
      }
      return;
    }
    if (_sidebarDerechoExpandido) {
      setState(() => _sidebarDerechoExpandido = false);
      return;
    }
    if (enColumna) {
      unawaited(
        widget.settings.setSidebarDerechoPlegado(
          !widget.settings.sidebarDerechoPlegado,
        ),
      );
    } else {
      setState(
        () => _sidebarDerechoAbiertoEnEstrecho =
            !_sidebarDerechoAbiertoEnEstrecho,
      );
    }
  }

  Duration _duracionPanel(BuildContext context) =>
      duracionNeoFy(context, kDuracionVista);

  void _alternarCola() => setState(() {
    _colaAbierta = !_colaAbierta;
    if (_colaAbierta) {
      _sidebarDerechoExpandido = false;
    }
  });

  void _cerrarLetra() => setState(() => _letraAbierta = false);

  void _alternarPantallaCompleta([bool? forzar]) {
    if (!EstiloNeoFy.de(context).esExperimental && (forzar ?? true)) return;
    final nuevo = forzar ?? !_pantallaCompleta;
    if (nuevo == _pantallaCompleta) return;
    setState(() => _pantallaCompleta = nuevo);
    if (!kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST')) {
      unawaited(windowManager.setFullScreen(nuevo).catchError((_) {}));
    }
  }

  /// Spotify web no manda el total de pistas en la biblioteca: se completa
  /// al abrir la lista y se refleja en la barra lateral.
  void _alConocerTotalPlaylist(Playlist playlist, int total) {
    if (!mounted) return;
    setState(() {
      final idx = _playlists.indexWhere((p) => p.id == playlist.id);
      if (idx >= 0) _playlists[idx] = _playlists[idx].conTotal(total);
      if (_selected?.id == playlist.id) _selected = _selected!.conTotal(total);
    });
  }

  Future<void> _soltarPistaEnPlaylist(Track pista, Playlist playlist) async {
    if (pista.uri.isEmpty) return;
    try {
      await widget.api.addToPlaylist(playlist.id, [pista.uri]);
      if (!mounted) return;
      setState(() {
        final idx = _playlists.indexWhere((p) => p.id == playlist.id);
        if (idx >= 0) {
          final pl = _playlists[idx];
          _playlists[idx] = Playlist(
            id: pl.id,
            uri: pl.uri,
            name: pl.name,
            owner: pl.owner,
            ownerId: pl.ownerId,
            art: pl.art,
            trackCount: pl.trackCount + 1,
          );
          if (_selected?.id == pl.id) {
            _selected = _playlists[idx];
          }
        }
      });
      _avisar('Añadida «${pista.name}» a «${playlist.name}»');
    } catch (e) {
      _avisar('No se pudo añadir: $e');
    }
  }

  Future<void> _soltarPistaEnMeGusta(Track pista) async {
    if (pista.uri.isEmpty || pista.isEpisode) return;
    try {
      if (widget.likes.isSaved(pista.uri) == true) {
        _avisar('«${pista.name}» ya está en Canciones que te gustan');
        return;
      }
      await widget.likes.toggle(pista.uri, pista: pista);
      if (mounted) {
        _avisar('Añadida «${pista.name}» a Canciones que te gustan');
      }
    } catch (e) {
      _avisar('No se pudo guardar: $e');
    }
  }

  Future<void> _moverPlaylistACarpeta(Playlist pl, Carpeta? carpeta) async {
    await widget.carpetas.moverPlaylist(pl.id, carpeta?.id);
    if (!mounted) return;
    if (carpeta != null && _carpetasPlegadas.contains(carpeta.id)) {
      setState(() => _carpetasPlegadas.remove(carpeta.id));
    }
    _avisar(
      carpeta == null
          ? '«${pl.name}» sacada de la carpeta'
          : '«${pl.name}» movida a «${carpeta.nombre}»',
    );
  }

  ({String titulo, VoidCallback? onTap}) _contextoActual(
    String? playingContextUri,
    Track? track,
  ) {
    final uri = playingContextUri ?? '';
    if (uri.contains(':collection')) {
      return (
        titulo: 'Canciones que te gustan',
        onTap: () => _navegar(_View.liked),
      );
    }
    if (uri.startsWith('spotify:playlist:')) {
      final pid = idDeSpotify(uri);
      for (final pl in _playlists) {
        if (pl.id == pid || pl.uri == uri) {
          return (
            titulo: pl.name,
            onTap: () => _navegar(_View.playlist, playlist: pl),
          );
        }
      }
      return (titulo: 'Playlist', onTap: null);
    }
    if (uri.startsWith('spotify:album:') && track != null) {
      return (
        titulo: track.album.isNotEmpty ? track.album : 'Álbum',
        onTap: () => _abrirAlbum(
          Album(
            id: idDeSpotify(uri),
            uri: uri,
            name: track.album.isNotEmpty ? track.album : 'Álbum',
            artists: track.artists,
            listaDeArtistas: track.listaDeArtistas,
            art: track.artMedium ?? track.artSmall,
          ),
        ),
      );
    }
    if (uri.startsWith('spotify:artist:') && track != null) {
      final a = track.listaDeArtistas.firstOrNull;
      return (
        titulo: a?.name ?? track.artists,
        onTap: a != null ? () => _abrirArtista(a.comoArtista) : null,
      );
    }
    if (track != null &&
        !track.isEpisode &&
        track.uri.isNotEmpty &&
        widget.likes.isSaved(track.uri) == true) {
      return (
        titulo: 'Canciones que te gustan',
        onTap: () => _navegar(_View.liked),
      );
    }
    return (titulo: 'Reproduciendo', onTap: null);
  }

  Widget _panelDerecho({
    required bool plegado,
    required bool expandido,
    required bool enColumna,
    required double anchoCompacto,
  }) {
    return AnimatedBuilder(
      animation: Listenable.merge([widget.player, widget.likes]),
      builder: (context, _) {
        final ctx = _contextoActual(
          widget.player.contextUri,
          widget.player.state.track,
        );
        return RightSidebar(
          api: widget.api,
          player: widget.player,
          likes: widget.likes,
          favoritos: widget.favoritos,
          sidecar: widget.sidecar,
          letras: _letras,
          temporizador: _temporizador,
          playlists: _playlists,
          home: widget.home,
          plegado: plegado,
          expandido: expandido,
          mostrarCola: _colaAbierta,
          anchoCompacto: anchoCompacto,
          contextoTitulo: ctx.titulo,
          onAbrirContexto: ctx.onTap,
          onTogglePlegado: () {
            if (_colaAbierta) {
              setState(() {
                _colaAbierta = false;
                _sidebarDerechoAbiertoEnEstrecho = false;
              });
            }
            if (enColumna) {
              unawaited(
                widget.settings.setSidebarDerechoPlegado(!plegado),
              );
            } else {
              setState(
                () => _sidebarDerechoAbiertoEnEstrecho = plegado,
              );
            }
          },
          onToggleExpandido: () => setState(() {
            _sidebarDerechoExpandido = !_sidebarDerechoExpandido;
            _colaAbierta = false;
            if (_sidebarDerechoExpandido) {
              _letraAbierta = false;
            }
          }),
          onAbrirCola: () => setState(() {
            _colaAbierta = true;
            _sidebarDerechoExpandido = false;
            if (!enColumna) _sidebarDerechoAbiertoEnEstrecho = true;
          }),
          onCerrarCola: () => setState(() {
            _colaAbierta = false;
            if (!enColumna) _sidebarDerechoAbiertoEnEstrecho = false;
          }),
          onAbrirLetraCompleta: () => setState(() {
            _sidebarDerechoExpandido = false;
            _letraAbierta = true;
          }),
          onAbrirArtista: (a) {
            setState(() => _sidebarDerechoExpandido = false);
            _abrirArtista(a);
          },
          onAbrirAlbum: (a) {
            setState(() => _sidebarDerechoExpandido = false);
            _abrirAlbum(a);
          },
          onAbrirAlbumDePista: (p) {
            setState(() => _sidebarDerechoExpandido = false);
            _abrirAlbumDePista(p);
          },
        );
      },
    );
  }

  Widget _barraSuperior(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;

    return Material(
      color: colores.surface,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: LayoutBuilder(builder: (context, caja) {
          final lado = ((caja.maxWidth - 296) / 2).clamp(164.0, 382.0);
          return Row(
          children: [
            SizedBox(width: lado, child: Row(children: [
            if (lado >= 206) ...[
            Image.asset(
              'assets/neofy.png',
              width: 24,
              height: 24,
              cacheWidth: (24 * MediaQuery.devicePixelRatioOf(context)).round(),
              cacheHeight: (24 * MediaQuery.devicePixelRatioOf(context)).round(),
              excludeFromSemantics: true,
            ),
            const SizedBox(width: 8),
            ],
            Expanded(child: ValueListenableBuilder<bool>(
              valueListenable: modoPreview,
              builder: (context, enPreview, _) => Text(
                lado < 374 ? 'NeoFy' : nombreVentanaNeoFy(preview: enPreview),
                style: tema.textTheme.titleLarge,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            )),
            const SizedBox(width: 6),
            if (EstiloNeoFy.de(context).esExperimental) ...[
              IconButton(
                tooltip: textoFijoVisible(context, 'Atrás'),
                onPressed: _historial.isEmpty
                    ? null
                    : () => _recorrer(_historial, _adelante),
                iconSize: 18,
                style: IconButton.styleFrom(
                  minimumSize: const Size.square(32),
                  fixedSize: const Size.square(32),
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: colores.surfaceContainerHigh,
                  disabledBackgroundColor: colores.surfaceContainerHigh
                      .withValues(alpha: 0.45),
                  foregroundColor: colores.onSurface,
                  disabledForegroundColor: colores.onSurfaceVariant.withValues(
                    alpha: 0.45,
                  ),
                  shape: const CircleBorder(),
                ),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: textoFijoVisible(context, 'Adelante'),
                onPressed: _adelante.isEmpty
                    ? null
                    : () => _recorrer(_adelante, _historial),
                iconSize: 18,
                style: IconButton.styleFrom(
                  minimumSize: const Size.square(32),
                  fixedSize: const Size.square(32),
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: colores.surfaceContainerHigh,
                  disabledBackgroundColor: colores.surfaceContainerHigh
                      .withValues(alpha: 0.45),
                  foregroundColor: colores.onSurface,
                  disabledForegroundColor: colores.onSurfaceVariant.withValues(
                    alpha: 0.45,
                  ),
                  shape: const CircleBorder(),
                ),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
              const SizedBox(width: 10),
              IconButton(
                tooltip: textoFijoVisible(context, 'Inicio'),
                isSelected: _view == _View.home && !_letraAbierta,
                onPressed: () => _navegar(_View.home),
                iconSize: 24,
                style: IconButton.styleFrom(
                  minimumSize: const Size.square(48),
                  fixedSize: const Size.square(48),
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: colores.surfaceContainerHigh,
                  foregroundColor: colores.onSurfaceVariant,
                  hoverColor: colores.onSurface.withValues(alpha: 0.08),
                  shape: const CircleBorder(),
                ),
                icon: const Icon(Icons.home_outlined),
                selectedIcon: Icon(
                  Icons.home_rounded,
                  color: colores.onSurface,
                ),
              ),
            ] else ...[
              IconButton(
                tooltip: textoFijoVisible(context, 'Atrás'),
                onPressed: _historial.isEmpty
                    ? null
                    : () => _recorrer(_historial, _adelante),
                icon: const Icon(Icons.arrow_back),
              ),
              IconButton(
                tooltip: textoFijoVisible(context, 'Adelante'),
                onPressed: _adelante.isEmpty
                    ? null
                    : () => _recorrer(_adelante, _historial),
                icon: const Icon(Icons.arrow_forward),
              ),
              IconButton(
                tooltip: textoFijoVisible(context, 'Inicio'),
                isSelected: _view == _View.home && !_letraAbierta,
                onPressed: () => _navegar(_View.home),
                icon: const Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home_rounded, color: colores.primary),
              ),
            ],
            ])),
            const SizedBox(width: 12),
            Expanded(
              child: Align(
                alignment: Alignment.center,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _busqueda,
                    builder: (context, value, _) {
                      final exp = EstiloNeoFy.de(context).esExperimental;
                      final campo = TextField(
                        controller: _busqueda,
                        focusNode: _focoBusqueda,
                        style: exp
                            ? tema.textTheme.bodyLarge?.copyWith(fontSize: 15)
                            : null,
                        onTap: () {
                          if (_view != _View.podcasts) _navegar(_View.search);
                          if (_letraAbierta) _cerrarLetra();
                        },
                        onChanged: (_) {
                          if (_view != _View.podcasts) _navegar(_View.search);
                        },
                        decoration: InputDecoration(
                          hintText: textoFijoVisible(
                            context,
                            caja.maxWidth < 1040 ? 'Buscar' : 'Buscar música y pódcasts',
                          ),
                          isDense: !exp,
                          contentPadding: exp
                              ? const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                )
                              : null,
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: exp
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (value.text.isNotEmpty)
                                      IconButton(
                                        tooltip: textoFijoVisible(
                                          context,
                                          'Borrar búsqueda',
                                        ),
                                        onPressed: _busqueda.clear,
                                        icon: const Icon(Icons.clear),
                                      ),
                                    Container(
                                      width: 1,
                                      height: 18,
                                      color: colores.outlineVariant,
                                    ),
                                    IconButton(
                                      tooltip: textoFijoVisible(
                                        context,
                                        'Explorar',
                                      ),
                                      isSelected: _view == _View.search &&
                                          value.text.isEmpty &&
                                          !_letraAbierta,
                                      onPressed: () {
                                        _busqueda.clear();
                                        if (_letraAbierta) _cerrarLetra();
                                        _navegar(_View.search);
                                      },
                                      icon: const Icon(Icons.explore_outlined),
                                      selectedIcon: Icon(
                                        Icons.explore,
                                        color: colores.onSurface,
                                      ),
                                    ),
                                  ],
                                )
                              : (value.text.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: textoFijoVisible(
                                        context,
                                        'Borrar búsqueda',
                                      ),
                                      onPressed: _busqueda.clear,
                                      icon: const Icon(Icons.clear),
                                    )),
                          filled: true,
                          fillColor: colores.surfaceContainerHigh,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide.none,
                          ),
                          focusedBorder: exp
                              ? OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(24),
                                  borderSide: BorderSide(
                                    color: colores.onSurface,
                                    width: 2,
                                  ),
                                )
                              : null,
                        ),
                      );
                      return exp ? SizedBox(height: 48, child: campo) : campo;
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(width: lado, child: Align(
              alignment: AlignmentDirectional.centerEnd, child: _menuCuenta())),
          ],
        );
        }),
      ),
    );
  }

  Widget _menuCuenta() {
    const anchoMenu = 256.0;
    const anchoBoton = 68.0;
    const altoBoton = 44.0;
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    final animar = !MediaQuery.disableAnimationsOf(context);
    final estiloOpcion = MenuItemButton.styleFrom(
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    );
    return _SelectorDeReproductor<String>(
      player: widget.player,
      selector: (p) => p.currentDisplayName?.trim() ?? '',
      builder: (context, nombre) {
        final iconoCuenta = nombre.isEmpty
            ? const Icon(Icons.person_outline, size: 19)
            : Text(nombre.characters.first.toUpperCase());
        return MenuAnchor(
          childFocusNode: _focoCuenta,
          animated: animar,
          consumeOutsideTap: true,
          style: MenuStyle(
            minimumSize: const WidgetStatePropertyAll(Size(anchoMenu, 0)),
            maximumSize: const WidgetStatePropertyAll(
              Size(anchoMenu, double.infinity),
            ),
            padding: const WidgetStatePropertyAll(EdgeInsets.all(8)),
            backgroundColor: WidgetStatePropertyAll(
              colores.surfaceContainerHigh,
            ),
            surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
            elevation: const WidgetStatePropertyAll(10),
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: colores.outlineVariant),
              ),
            ),
          ),
          menuChildren: [
            Container(
              width: anchoMenu - 16,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: colores.primaryContainer,
                    foregroundColor: colores.onPrimaryContainer,
                    child: iconoCuenta,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (nombre.isNotEmpty)
                          Text(
                            nombre,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tema.textTheme.titleSmall,
                          ),
                        T(
                          'Cuenta de Spotify',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tema.textTheme.bodySmall?.copyWith(
                            color: colores.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 10, indent: 10, endIndent: 10),
            MenuItemButton(
              style: estiloOpcion,
              leadingIcon: const Icon(Icons.person_outline, size: 19),
              onPressed: () => _navegar(_View.account),
              child: const T('Cuenta'),
            ),
            MenuItemButton(
              style: estiloOpcion,
              leadingIcon: const Icon(Icons.settings_outlined, size: 19),
              onPressed: () => _navegar(_View.settings),
              child: const T('Ajustes'),
            ),
            if (EstiloNeoFy.de(context).esExperimental)
              MenuItemButton(
                style: estiloOpcion,
                leadingIcon: const Icon(Icons.keyboard_outlined, size: 19),
                trailingIcon: Text(
                  'Ctrl+/',
                  style: tema.textTheme.labelSmall?.copyWith(
                    color: colores.onSurfaceVariant,
                  ),
                ),
                onPressed: () => unawaited(mostrarDialogoAtajos(context)),
                child: const T('Atajos de teclado'),
              ),
            const Divider(height: 10, indent: 10, endIndent: 10),
            MenuItemButton(
              style: estiloOpcion,
              leadingIcon: const Icon(Icons.logout_rounded, size: 19),
              onPressed: () => unawaited(widget.onLogout()),
              child: const T('Cerrar sesión'),
            ),
          ],
          builder: (context, control, _) {
            final abierto = control.isOpen;
            return Tooltip(
              message: 'Cuenta de Spotify',
              child: Semantics(
                expanded: abierto,
                child: TextButton(
                  focusNode: _focoCuenta,
                  style: TextButton.styleFrom(
                    fixedSize: const Size(anchoBoton, altoBoton),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: EdgeInsets.zero,
                    backgroundColor: abierto
                        ? colores.surfaceContainerHigh
                        : null,
                    foregroundColor: colores.onSurfaceVariant,
                  ),
                  onPressed: () {
                    if (control.isOpen) {
                      control.close();
                    } else {
                      final ltr =
                          Directionality.of(context) == TextDirection.ltr;
                      control.open(
                        position: Offset(
                          ltr ? anchoBoton - anchoMenu : 0,
                          altoBoton + 6,
                        ),
                      );
                    }
                  },
                  child: ExcludeSemantics(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        CircleAvatar(
                          radius: 15,
                          backgroundColor: colores.primaryContainer,
                          foregroundColor: colores.onPrimaryContainer,
                          child: iconoCuenta,
                        ),
                        const SizedBox(width: 3),
                        Icon(
                          abierto ? Icons.expand_less : Icons.expand_more,
                          size: 16,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _panelLateral(bool hayCristal, Widget hijo) {
    // Altura infinita (acotada por el Row con stretch): el Column del
    // sidebar reparte el hueco y Ajustes/Salir quedan pegados al now playing.
    // No usar SizedBox.expand: el Row no es flex y el panel se comería el
    // contenido. El ancho lo pone el cajón (244 / 72). El cristal va
    // *dentro* del cajón, a 244 fijos, para no recrear el BackdropFilter
    // en cada fotograma del pliegue.
    final lleno = SizedBox(height: double.infinity, child: hijo);
    if (hayCristal) return lleno;
    final estilo = EstiloNeoFy.de(context);
    final colores = Theme.of(context).colorScheme;
    return Material(
      color: colores.surfaceContainer,
      shape: estilo.usaInterfazNocturna
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(estilo.radioPanel),
            )
          : null,
      clipBehavior: estilo.usaInterfazNocturna ? Clip.antiAlias : Clip.none,
      child: lleno,
    );
  }

  Widget _panelInferior(bool hayCristal, Widget hijo) {
    if (!hayCristal) return hijo;
    return PanelDeCristal(
      margen: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      child: hijo,
    );
  }

  Widget _content(bool nocturno) {
    switch (_view) {
      case _View.settings:
        return _SelectorDeReproductor<
            ({bool isPremium, bool puedeReproducir, bool free, bool youtube})>(
          player: widget.player,
          selector: (p) => (
            isPremium: p.isPremium,
            puedeReproducir: p.puedeReproducir,
            free: p.enModoFallback,
            youtube: p.sesionYouTubeActiva,
          ),
          builder: (context, datos) {
            return PanelAjustes(
              monitor: widget.ram,
              settings: widget.settings,
              updater: widget.updater,
              onSalirParaActualizar: widget.onSalirParaActualizar,
              enPagina: true,
              onCuenta: () => _navegar(_View.account),
              apariencia: [
                BotonDeTemas(temas: widget.temas, settings: widget.settings),
                BotonDeIdioma(settings: widget.settings),
              ],
              audio: [
                if (datos.isPremium)
                  CalidadDeAudio(
                    settings: widget.settings,
                    onReiniciar: widget.onReiniciarAudio,
                  ),
                if (datos.puedeReproducir) ...[
                  ConfiguracionDeTransiciones(
                    settings: widget.settings,
                    admiteAutomix: datos.isPremium,
                  ),
                  if (datos.free)
                    CuentaDeYouTube(
                      activa: datos.youtube,
                      onIniciar: widget.player.iniciarSesionYouTube,
                      onCerrar: widget.player.cerrarSesionYouTube,
                    ),
                  if (widget.player.descargas case final descargas?)
                    EspacioDeDescargas(descargas: descargas),
                  ReiniciarAudioDeNeoFy(onReiniciar: widget.onReiniciarAudio),
                  if (datos.isPremium)
                    CacheDeAudio(
                      settings: widget.settings,
                      onReiniciar: widget.onReiniciarAudio,
                      onVaciar: widget.librespot.vaciarCacheAudio,
                    ),
                  if (datos.isPremium)
                    DiagnosticoDeAudio(
                      settings: widget.settings,
                      librespot: widget.librespot,
                      errorReproductor: widget.player.lastError,
                    ),
                ],
              ],
            );
          },
        );
      case _View.account:
        return _cuenta();
      case _View.home:
        if (EstiloNeoFy.de(context).esReducido) {
          return InicioReducido(
            home: widget.home,
            likes: widget.likes,
            player: widget.player,
            onAbrirLiked: () => _navegar(_View.liked),
            onAbrirAlbum: _abrirAlbumDePista,
            onArtista: _abrirArtista,
            onBuscar: _enfocarBusqueda,
          );
        }
        return HomeScreen(
          home: widget.home,
          player: widget.player,
          likes: widget.likes,
          playlists: _playlists,
          albumesBiblioteca: _albumesBiblioteca,
          onReauth: widget.onReauth,
          onConectarWebCatalogo: widget.onConectarWebCatalogo != null
              ? _conectarYRecargarCatalogo
              : null,
          onAbrirArtista: _abrirArtista,
          onAbrirAlbum: _abrirAlbum,
          onAbrirAlbumDePista: _abrirAlbumDePista,
          onAbrirPlaylist: (pl) => _navegar(_View.playlist, playlist: pl),
          onAbrirLiked: () => _navegar(_View.liked),
          onAbrirPodcasts: () => _navegar(_View.podcasts),
        );
      case _View.search:
      case _View.podcasts:
        return SearchScreen(
          key: ValueKey(_view),
          api: widget.api,
          player: widget.player,
          playlists: _playlists,
          likes: widget.likes,
          followed: widget.followed,
          favoritos: widget.favoritos,
          sidecar: widget.sidecar,
          localeEfectivo: widget.settings.localeEfectivo,
          settings: widget.settings,
          autofocus: !nocturno,
          busquedaGlobal: nocturno ? _busqueda : null,
          filtroInicial: _view == _View.podcasts ? SearchFilter.podcasts : null,
          onAbrirPodcast: (podcast) =>
              _navegar(_View.podcast, podcast: podcast),
          onAbrirPlaylist: (pl) => _navegar(_View.playlist, playlist: pl),
          onAbrirArtista: _abrirArtista,
          onAbrirAlbum: _abrirAlbum,
          onAbrirAlbumDePista: _abrirAlbumDePista,
          onCambioSeguimiento: _alCambiarSeguimiento,
        );
      case _View.queue:
        final ctx = _contextoActual(
          widget.player.contextUri,
          widget.player.state.track,
        );
        return QueueScreen(
          api: widget.api,
          player: widget.player,
          likes: widget.likes,
          home: widget.home,
          playlists: _playlists,
          contextoTitulo: ctx.titulo,
          onAbrirArtista: _abrirArtista,
          onAbrirAlbumDePista: _abrirAlbumDePista,
        );
      case _View.podcast:
        final podcast = _podcast;
        if (podcast == null) return const SizedBox.shrink();
        return PodcastScreen(
          key: ValueKey(podcast.id),
          podcast: podcast,
          api: widget.api,
          player: widget.player,
        );
      case _View.descargas:
        return DescargasScreen(player: widget.player, likes: widget.likes);
      case _View.liked:
        return LikedScreen(
          api: widget.api,
          auth: widget.auth,
          player: widget.player,
          playlists: _playlists,
          likes: widget.likes,
          onReauth: widget.onReauth,
          onConectarWebCatalogo: widget.onConectarWebCatalogo != null
              ? _conectarYRecargarCatalogo
              : null,
          onAbrirArtista: _abrirArtista,
          onAbrirAlbumDePista: _abrirAlbumDePista,
        );
      case _View.playlist:
        final pl = _selected;
        if (pl == null) return const SizedBox.shrink();
        return PlaylistScreen(
          key: ValueKey(pl.id),
          api: widget.api,
          player: widget.player,
          sidecar: widget.sidecar,
          playlist: pl,
          likes: widget.likes,
          followed: widget.followed,
          onCambioSeguimiento: _alCambiarSeguimiento,
          onTotalConocido: _alConocerTotalPlaylist,
          onAbrirArtista: _abrirArtista,
          onAbrirAlbumDePista: _abrirAlbumDePista,
        );
      case _View.artist:
        final a = _artista;
        if (a == null) return const SizedBox.shrink();
        return ArtistScreen(
          key: ValueKey(a.id),
          api: widget.api,
          player: widget.player,
          likes: widget.likes,
          favoritos: widget.favoritos,
          artist: a,
          sidecar: widget.sidecar,
          onAbrirAlbum: (a) => _abrirAlbum(a, desdeArtista: _artista),
          onAbrirAlbumDePista: _abrirAlbumDePista,
          onAbrirPlaylist: (pl) => _navegar(_View.playlist, playlist: pl),
          onAbrirArtista: _abrirArtista,
        );
      case _View.album:
        final disco = _album;
        if (disco == null) return const SizedBox.shrink();
        return AlbumScreen(
          key: ValueKey(disco.id),
          api: widget.api,
          player: widget.player,
          likes: widget.likes,
          favoritos: widget.favoritos,
          album: disco,
          sidecar: widget.sidecar,
          artistaOrigen: _artistaOrigenAlbum,
          onAbrirArtista: _abrirArtista,
        );
    }
  }

  Widget _cuenta() {
    final theme = Theme.of(context);
    return _SelectorDeReproductor<(String, bool, bool)>(
      player: widget.player,
      selector: (p) => (
        p.currentDisplayName?.trim() ?? '',
        p.premiumChecked,
        p.isPremium,
      ),
      builder: (context, datos) {
        final (nombre, premiumChecked, isPremium) = datos;
        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            T('Cuenta de Spotify', style: theme.textTheme.headlineMedium),
            const SizedBox(height: 20),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const CircleAvatar(child: Icon(Icons.person_outline)),
              title: nombre.isEmpty
                  ? const T('Sesión conectada')
                  : Text(nombre),
              subtitle: T(
                premiumChecked
                    ? isPremium
                          ? 'Spotify Premium'
                          : 'Spotify Free'
                    : 'Plan no disponible desde la API de Spotify',
              ),
            ),
            const Divider(),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.open_in_new),
              title: const T('Gestionar cuenta en Spotify'),
              onTap: () async {
                final abierta = await launchUrl(
                  Uri.https('www.spotify.com', '/account/overview/'),
                  mode: LaunchMode.externalApplication,
                );
                if (!abierta) _avisar('No se pudo abrir la cuenta de Spotify.');
              },
            ),
          ],
        );
      },
    );
  }

  void _abrirArtista(Artist a) {
    _navegar(_View.artist, artist: a);
  }

  void _abrirAlbum(Album a, {Artist? desdeArtista}) {
    _navegar(_View.album, album: a, albumOrigin: desdeArtista);
  }

  Future<void> _abrirAlbumDePista(Track track) async {
    if (!track.uri.startsWith('spotify:track:')) return;
    final ctxActual = widget.player.state.contextUri;
    if (ctxActual != null && ctxActual.startsWith('spotify:album:')) {
      _abrirAlbum(
        Album(
          id: idDeSpotify(ctxActual),
          uri: ctxActual,
          name: track.album.isNotEmpty ? track.album : 'Álbum',
          artists: track.artists,
          listaDeArtistas: track.listaDeArtistas,
          art: track.artMedium ?? track.artSmall,
        ),
      );
      return;
    }
    try {
      final ctx = await widget.api.contextoDePista(track.uri);
      if (!mounted || ctx == null) return;
      _abrirAlbum(
        Album(
          id: idDeSpotify(ctx.album),
          uri: ctx.album,
          name: track.album.isNotEmpty ? track.album : 'Álbum',
          artists: track.artists,
          listaDeArtistas: track.listaDeArtistas,
          art: track.artMedium ?? track.artSmall,
        ),
      );
    } catch (e) {
      _avisar('No se pudo abrir el álbum: $e');
    }
  }
}

/// Cajón que anima el ancho entre expandido y rail.
///
/// Nocturno revela el contenido conforme gana ancho. El cristal conserva
/// el rail durante el movimiento para evitar animar el BackdropFilter.
class _CajonLateral extends StatefulWidget {
  const _CajonLateral({
    required this.plegado,
    required this.anchoExpandido,
    required this.expandidoBuilder,
    required this.railBuilder,
    this.cabecera,
  });

  final bool plegado;
  final double anchoExpandido;
  final WidgetBuilder expandidoBuilder;
  final WidgetBuilder railBuilder;
  final Widget? cabecera;

  @override
  State<_CajonLateral> createState() => _CajonLateralState();
}

class _CajonLateralState extends State<_CajonLateral>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ancho;
  final _claveRail = GlobalKey();

  static const _margenCristal = EdgeInsets.fromLTRB(10, 10, 0, 10);

  double get _destino =>
      widget.plegado ? _Sidebar.anchoRail : widget.anchoExpandido;

  @override
  void initState() {
    super.initState();
    _ancho = AnimationController.unbounded(
      vsync: this,
      value: _destino,
    );
  }

  @override
  void didUpdateWidget(_CajonLateral old) {
    super.didUpdateWidget(old);
    if (old.plegado != widget.plegado ||
        (!widget.plegado && _ancho.isAnimating &&
            old.anchoExpandido != widget.anchoExpandido)) {
      _asentar();
      return;
    }
    // Un hot reload a mitad del pliegue dejaba el expandido a 72 px.
    if (!_ancho.isAnimating && (_ancho.value - _destino).abs() > 0.5) {
      _ancho.value = _destino;
    }
  }

  void _asentar() {
    if (!permitirMovimiento(context)) {
      _ancho.value = _destino;
      return;
    }
    unawaited(
      _ancho.animateTo(
        _destino,
        duration: widget.plegado ? kDuracionPanel : kDuracionVista,
        curve: kCurvaNeoFy,
      ),
    );
  }

  @override
  void dispose() {
    _ancho.dispose();
    super.dispose();
  }

  Widget _railColumna(BuildContext context) => SizedBox(
        width: _Sidebar.anchoRail,
        height: double.infinity,
        child: KeyedSubtree(key: _claveRail, child: widget.railBuilder(context)),
      );

  Widget _revelarBiblioteca(
    BuildContext context,
    double ancho,
    Widget cabecera,
  ) {
    final revelado = ((ancho - _Sidebar.anchoRail - 8) / 68).clamp(0.0, 1.0);
    return SizedBox(
      width: ancho,
      child: ClipRect(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            cabecera,
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (revelado < 1)
                    _capaBiblioteca(
                      key: const ValueKey('rail'),
                      ancho: _Sidebar.anchoRail,
                      opacidad: 1 - revelado,
                      interactiva: revelado < .5,
                      hijo: widget.railBuilder(context),
                    ),
                  if (revelado > 0)
                    _capaBiblioteca(
                      key: const ValueKey('lista'),
                      ancho: widget.anchoExpandido,
                      opacidad: revelado,
                      interactiva: revelado >= .5,
                      hijo: widget.expandidoBuilder(context),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _capaBiblioteca({
    required Key key,
    required double ancho,
    required double opacidad,
    required bool interactiva,
    required Widget hijo,
  }) {
    return OverflowBox(
      key: key,
      alignment: AlignmentDirectional.topStart,
      minWidth: ancho,
      maxWidth: ancho,
      child: IgnorePointer(
        ignoring: !interactiva,
        child: ExcludeFocus(
          excluding: !interactiva,
          child: ExcludeSemantics(
            excluding: !interactiva,
            child: Opacity(
              opacity: opacidad,
              child: RepaintBoundary(child: hijo),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cristal = EstiloNeoFy.de(context).hayCristal;
    return AnimatedBuilder(
      animation: _ancho,
      builder: (context, _) {
        final w = (_ancho.isAnimating ? _ancho.value : _destino)
            .clamp(_Sidebar.anchoRail, widget.anchoExpandido);
        final cabecera = widget.cabecera;
        if (cabecera != null) {
          return _revelarBiblioteca(context, w, cabecera);
        }
        final pintarRail = widget.plegado || _ancho.isAnimating;

        Widget interior;
        if (pintarRail) {
          interior = Align(
            alignment: Alignment.topLeft,
            child: _railColumna(context),
          );
          if (!widget.plegado) {
            interior = Stack(
              fit: StackFit.expand,
              children: [
                interior,
                TickerMode(
                  enabled: false,
                  child: Offstage(
                    child: OverflowBox(
                      alignment: Alignment.topLeft,
                      minWidth: widget.anchoExpandido,
                      maxWidth: widget.anchoExpandido,
                      child: widget.expandidoBuilder(context),
                    ),
                  ),
                ),
              ],
            );
          }
        } else {
          interior = RepaintBoundary(child: widget.expandidoBuilder(context));
        }

        if (!cristal) {
          return SizedBox(
            width: w,
            child: ClipRect(child: interior),
          );
        }

        final anchoCristal = _ancho.isAnimating
            ? widget.anchoExpandido
            : (pintarRail ? _Sidebar.anchoRail : widget.anchoExpandido);
        return SizedBox(
          width: _margenCristal.horizontal + w,
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.topLeft,
              minWidth: _margenCristal.horizontal + anchoCristal,
              maxWidth: _margenCristal.horizontal + anchoCristal,
              child: PanelDeCristal(
                margen: _margenCristal,
                child: SizedBox(
                  width: anchoCristal,
                  height: double.infinity,
                  child: interior,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Filtra notificaciones del reproductor para reconstruir solo cuando cambia
/// el subconjunto de estado realmente usado por el subárbol.
class _SelectorDeReproductor<V> extends StatefulWidget {
  const _SelectorDeReproductor({
    required this.player,
    required this.selector,
    required this.builder,
  });

  final PlayerController player;
  final V Function(PlayerController player) selector;
  final Widget Function(BuildContext context, V valor) builder;

  @override
  State<_SelectorDeReproductor<V>> createState() =>
      _SelectorDeReproductorState<V>();
}

class _SelectorDeReproductorState<V> extends State<_SelectorDeReproductor<V>> {
  late V _valor;

  @override
  void initState() {
    super.initState();
    _valor = widget.selector(widget.player);
    widget.player.addListener(_alReproductor);
  }

  @override
  void didUpdateWidget(covariant _SelectorDeReproductor<V> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      oldWidget.player.removeListener(_alReproductor);
      widget.player.addListener(_alReproductor);
    }
    _valor = widget.selector(widget.player);
  }

  @override
  void dispose() {
    widget.player.removeListener(_alReproductor);
    super.dispose();
  }

  void _alReproductor() {
    final siguiente = widget.selector(widget.player);
    if (siguiente == _valor) return;
    _valor = siguiente;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _valor);
}

/// Campo y botones del panel de «Nueva playlist» / «Renombrar carpeta».
/// El título lo pinta el panel propio ([mostrarPanelNeoFy]).
class _DialogoNombre extends StatefulWidget {
  const _DialogoNombre({
    required this.etiqueta,
    required this.boton,
    required this.pista,
    required this.inicial,
  });

  final String etiqueta;
  final String boton;
  final String pista;
  final String inicial;

  @override
  State<_DialogoNombre> createState() => _DialogoNombreState();
}

class _DialogoNombreState extends State<_DialogoNombre> {
  bool _vacio = false;
  void _confirmar() {
    final nombre = _controlador.text.trim();
    if (nombre.isEmpty) {
      setState(() => _vacio = true);
      return;
    }
    Navigator.of(context).pop(nombre);
  }

  late final TextEditingController _controlador =
      TextEditingController(text: widget.inicial);

  @override
  void dispose() {
    _controlador.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _controlador,
          autofocus: true,
          onChanged: (v) {
            if (_vacio && v.trim().isNotEmpty) setState(() => _vacio = false);
          },
          decoration: InputDecoration(
            labelText: textoFijoVisible(context, widget.etiqueta),
            hintText: widget.pista,
            errorText: !_vacio
                ? null
                : textoFijoVisible(context, 'Escribe un nombre.'),
          ),
          onSubmitted: (_) => _confirmar(),
        ),
        const SizedBox(height: 20),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          children: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: T('Cancelar'),
            ),
            FilledButton(
              onPressed: _confirmar,
              child: T(widget.boton),
            ),
          ],
        ),
      ],
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.playlists,
    required this.carpetas,
    required this.carpetasPlegadas,
    required this.scroll,
    required this.loading,
    required this.error,
    this.webCatalogRequired = false,
    this.conectandoWeb = false,
    this.onConectarWebCatalogo,
    this.onReintentarPlaylists,
    required this.view,
    required this.selected,
    required this.expanded,
    required this.artistasFavoritos,
    required this.artistasPuedeLeer,
    required this.artistasCargando,
    required this.artistasError,
    required this.errorAlbumes,
    required this.onReautorizarArtistas,
    required this.onReintentarArtistas,
    required this.artistasExpanded,
    required this.artistaSeleccionado,
    required this.albumesBiblioteca,
    required this.cargandoAlbumes,
    required this.albumSeleccionado,
    required this.filtroBiblioteca,
    required this.busquedaBibliotecaAbierta,
    required this.busquedaBibliotecaCtrl,
    required this.onCambiarFiltroBiblioteca,
    required this.onLimpiarFiltroBiblioteca,
    required this.onToggleBusquedaBiblioteca,
    required this.onSelectAlbum,
    required this.likes,
    required this.playingContextUri,
    required this.isPlaying,
    required this.player,
    required this.plegado,
    required this.anchoExpandidoPersonalizado,
    this.sidebarExpandido = false,
    this.onToggleExpandirSidebar,
    required this.onTogglePlegado,
    required this.onToggleExpanded,
    required this.onToggleArtistas,
    required this.onSelectArtista,
    required this.onToggleCarpeta,
    required this.onSelectView,
    required this.onSelectPlaylist,
    required this.onLogout,
    required this.onCreatePlaylist,
    required this.onCreateCarpeta,
    required this.onDeletePlaylist,
    required this.onRenombrarCarpeta,
    required this.onBorrarCarpeta,
    required this.onMoverPlaylist,
    required this.ram,
    required this.settings,
    required this.temas,
    required this.updater,
    required this.onSalirParaActualizar,
    required this.onReiniciarAudio,
    this.onSoltarPistaEnPlaylist,
    this.onSoltarPistaEnMeGusta,
    this.onMoverPlaylistACarpeta,
  });

  static const double anchoExpandido = 244;
  static const double anchoRail = 72;

  final List<Playlist> playlists;
  final List<Carpeta> carpetas;
  final Set<String> carpetasPlegadas;
  final ScrollController scroll;
  final bool loading;
  final String? error;
  final bool webCatalogRequired;
  final bool conectandoWeb;
  final Future<void> Function()? onConectarWebCatalogo;
  final VoidCallback? onReintentarPlaylists;

  bool get _esErrorWeb403 {
    if (webCatalogRequired) return true;
    return _esError403(error);
  }
  final _View view;
  final Playlist? selected;
  final bool expanded;
  final List<Artist> artistasFavoritos;
  final bool artistasPuedeLeer;
  final bool artistasCargando;
  final String? artistasError;
  final String? errorAlbumes;
  final Future<void> Function() onReautorizarArtistas;
  final VoidCallback onReintentarArtistas;
  final bool artistasExpanded;
  final Artist? artistaSeleccionado;
  final List<Album> albumesBiblioteca;
  final bool cargandoAlbumes;
  final Album? albumSeleccionado;
  final String filtroBiblioteca;
  final bool busquedaBibliotecaAbierta;
  final TextEditingController busquedaBibliotecaCtrl;
  final ValueChanged<String> onCambiarFiltroBiblioteca;
  final VoidCallback onLimpiarFiltroBiblioteca;
  final VoidCallback onToggleBusquedaBiblioteca;
  final void Function(Album) onSelectAlbum;
  final LikedStore likes;
  final String? playingContextUri;
  final bool isPlaying;
  final PlayerController player;
  final bool plegado;
  final double anchoExpandidoPersonalizado;
  final bool sidebarExpandido;
  final VoidCallback? onToggleExpandirSidebar;
  final VoidCallback onTogglePlegado;
  final VoidCallback onToggleExpanded;
  final VoidCallback onToggleArtistas;
  final void Function(Artist) onSelectArtista;
  final void Function(String carpetaId) onToggleCarpeta;
  final void Function(_View) onSelectView;
  final void Function(Playlist) onSelectPlaylist;
  final Future<void> Function() onLogout;
  final Future<void> Function() onCreatePlaylist;
  final Future<void> Function() onCreateCarpeta;
  final Future<void> Function(Playlist) onDeletePlaylist;
  final Future<void> Function(Carpeta) onRenombrarCarpeta;
  final Future<void> Function(Carpeta) onBorrarCarpeta;
  final Future<void> Function(Playlist) onMoverPlaylist;
  final ResourceMonitor ram;
  final Settings settings;
  final TemaStore temas;
  final Updater updater;
  final Future<void> Function() onSalirParaActualizar;
  final Future<void> Function() onReiniciarAudio;
  final Future<void> Function(Track pista, Playlist playlist)?
  onSoltarPistaEnPlaylist;
  final Future<void> Function(Track pista)? onSoltarPistaEnMeGusta;
  final Future<void> Function(Playlist playlist, Carpeta? carpeta)?
  onMoverPlaylistACarpeta;


  Playlist? get _playing {
    final uri = playingContextUri;
    if (uri == null) return null;
    for (final pl in playlists) {
      if (pl.uri == uri) return pl;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final nocturno = EstiloNeoFy.de(context).usaInterfazNocturna;
    return _CajonLateral(
      plegado: plegado,
      anchoExpandido: anchoExpandidoPersonalizado,
      expandidoBuilder: _contenidoExpandido,
      railBuilder: _contenidoRail,
      cabecera: nocturno ? _cabeceraBiblioteca(context) : null,
    );
  }

  Widget _cabeceraBiblioteca(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    final experimental = EstiloNeoFy.de(context).esExperimental;
    final contenido = SizedBox(
      height: 60,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: LayoutBuilder(
          builder: (context, espacio) {
            final opacidadTexto = ((espacio.maxWidth - 44) / 80).clamp(0.0, 1.0);
            final mostrarCrear = experimental && espacio.maxWidth >= 170;
            final mostrarExpandir = experimental &&
                !plegado &&
                onToggleExpandirSidebar != null &&
                espacio.maxWidth >= 210;
            return Row(
              children: [
                Semantics(
                  expanded: !plegado,
                  child: experimental
                      ? IconButton(
                          tooltip: textoFijoVisible(
                            context,
                            plegado
                                ? 'Expandir barra lateral'
                                : 'Contraer barra lateral',
                          ),
                          onPressed: onTogglePlegado,
                          iconSize: 22,
                          style: estiloBotonBarraSpotify(colores),
                          icon: Icon(
                            plegado
                                ? Icons.library_books_outlined
                                : Icons.library_books_rounded,
                          ),
                        )
                      : IconButton.filledTonal(
                    tooltip: textoFijoVisible(
                      context,
                      plegado
                          ? 'Expandir barra lateral'
                          : 'Contraer barra lateral',
                    ),
                    onPressed: onTogglePlegado,
                    icon: Icon(
                      plegado
                          ? Icons.last_page_rounded
                          : Icons.first_page_rounded,
                      size: 22,
                    ),
                    style: IconButton.styleFrom(
                      minimumSize: const Size.square(44),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: EdgeInsets.zero,
                      backgroundColor: colores.surfaceContainerHigh,
                      foregroundColor: colores.onSurface,
                      shape: RoundedRectangleBorder(
                        side: BorderSide(color: colores.outlineVariant),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
                if (espacio.maxWidth > 44) ...[
                  Expanded(
                    child: Padding(
                      padding: EdgeInsetsDirectional.only(
                        start: experimental ? 8 : 12,
                      ),
                      child: Opacity(
                        opacity: opacidadTexto,
                        child: T(
                          experimental ? 'Tu biblioteca' : 'Biblioteca',
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          style: experimental
                              ? tema.textTheme.titleMedium?.copyWith(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: colores.onSurfaceVariant,
                                )
                              : tema.textTheme.titleMedium,
                        ),
                      ),
                    ),
                  ),
                ],
                if (mostrarCrear)
                  Opacity(
                    opacity: ((espacio.maxWidth - 170) / 36).clamp(0.0, 1.0),
                    child: Tooltip(
                      message: textoFijoVisible(
                        context,
                        'Crear playlist o carpeta',
                      ),
                      child: _BotonMenuNeoFy<String>(
                        key: const ValueKey('boton-crear-biblioteca'),
                        mostrarIconos: true,
                        entradas: const [
                          EntradaMenuNeoFy(
                            valor: 'playlist',
                            texto: 'Nueva playlist',
                            icono: Icons.playlist_add,
                          ),
                          EntradaMenuNeoFy(
                            valor: 'carpeta',
                            texto: 'Nueva carpeta',
                            icono: Icons.create_new_folder_outlined,
                          ),
                        ],
                        onElegir: (opcion) {
                          if (opcion == 'playlist') {
                            unawaited(onCreatePlaylist());
                          } else if (opcion == 'carpeta') {
                            unawaited(onCreateCarpeta());
                          }
                        },
                        child: SizedBox.square(
                          dimension: 32,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: colores.onSurface.withValues(alpha: 0.07),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.add,
                              size: 20,
                              color: colores.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (mostrarExpandir) ...[
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: textoFijoVisible(
                      context,
                      sidebarExpandido
                          ? 'Reducir biblioteca'
                          : 'Expandir biblioteca',
                    ),
                    onPressed: onToggleExpandirSidebar,
                    iconSize: 18,
                    style: IconButton.styleFrom(
                      minimumSize: const Size.square(32),
                      fixedSize: const Size.square(32),
                      padding: EdgeInsets.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      foregroundColor: colores.onSurfaceVariant,
                      hoverColor: colores.onSurface.withValues(alpha: 0.08),
                      shape: const CircleBorder(),
                    ),
                    icon: Icon(
                      sidebarExpandido
                          ? Icons.arrow_back_rounded
                          : Icons.arrow_forward_rounded,
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
    if (!experimental) return contenido;
    return DragTarget<Playlist>(
      onWillAcceptWithDetails: (d) =>
          carpetas.any((c) => c.playlistIds.contains(d.data.id)),
      onAcceptWithDetails: (d) =>
          unawaited(onMoverPlaylistACarpeta?.call(d.data, null)),
      builder: (context, candidatos, _) => _envolverDropVisual(
        context: context,
        activo: candidatos.isNotEmpty,
        child: contenido,
      ),
    );
  }

  void _abrirAjustes(BuildContext context) {
    unawaited(
      mostrarAjustes(
        context,
        monitor: ram,
        settings: settings,
        updater: updater,
        onSalirParaActualizar: onSalirParaActualizar,
        apariencia: [
          BotonDeTemas(temas: temas, settings: settings),
          BotonDeIdioma(settings: settings),
        ],
        audio: [
          if (player.puedeReproducir) ...[
            ConfiguracionDeTransiciones(
              settings: settings,
              admiteAutomix: player.isPremium,
            ),
            if (player.descargas case final descargas?)
              EspacioDeDescargas(descargas: descargas),
            ReiniciarAudioDeNeoFy(onReiniciar: onReiniciarAudio),
          ],
        ],
      ),
    );
  }

  /// Las playlists en lista plana, en el mismo orden que el panel: primero
  /// las de las carpetas y luego las sueltas. Es lo que ve el rail.
  List<Playlist> _playlistsPlanas() {
    final porId = {for (final pl in playlists) pl.id: pl};
    final enCarpeta = <String>{for (final c in carpetas) ...c.playlistIds};
    return [
      for (final c in carpetas)
        for (final id in c.playlistIds) ?porId[id],
      for (final pl in playlists)
        if (!enCarpeta.contains(pl.id)) pl,
    ];
  }

  Widget _contenidoExpandido(BuildContext context) {
    final theme = Theme.of(context);
    final estilo = EstiloNeoFy.de(context);
    final nocturno = estilo.usaInterfazNocturna;
    final experimental = estilo.esExperimental;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!nocturno)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 16, 8, 8),
            child: Tooltip(
              message: 'Contraer barra lateral',
              child: Pulsable(
                escalaPulsada: 0.98,
                child: InkWell(
                  mouseCursor: WidgetStateMouseCursor.clickable,
                  onTap: onTogglePlegado,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Image.asset(
                          'assets/neofy.png',
                          width: 24,
                          height: 24,
                          cacheWidth:
                              (24 * MediaQuery.devicePixelRatioOf(context))
                                  .round(),
                          cacheHeight:
                              (24 * MediaQuery.devicePixelRatioOf(context))
                                  .round(),
                          excludeFromSemantics: true,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ValueListenableBuilder<bool>(
                            valueListenable: modoPreview,
                            builder: (context, enPreview, _) => Text(
                              nombreVentanaNeoFy(preview: enPreview),
                              style: theme.textTheme.titleSmall,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (player.descargas != null)
          _NavTile(
            icon: Icons.download_done_rounded,
            label: 'Descargas',
            selected: view == _View.descargas,
            onTap: () => onSelectView(_View.descargas),
          ),
        if (!experimental) ...[
          if (!nocturno) ...[
            _NavTile(
              icon: Icons.home,
              label: 'Inicio',
              selected: view == _View.home,
              onTap: () => onSelectView(_View.home),
            ),
            _NavTile(
              icon: Icons.search,
              label: 'Buscar',
              selected: view == _View.search,
              onTap: () => onSelectView(_View.search),
            ),
          ],
          _NavTile(
            icon: Icons.favorite,
            label: 'Canciones que te gustan',
            selected: view == _View.liked,
            onTap: () => onSelectView(_View.liked),
          ),
          if (nocturno)
            _NavTile(
              icon: Icons.podcasts_outlined,
              label: 'Pódcasts',
              selected: view == _View.podcasts || view == _View.podcast,
              onTap: () => onSelectView(_View.podcasts),
            ),
          if (!nocturno)
            _NavTile(
              icon: Icons.queue_music,
              label: 'Cola',
              selected: view == _View.queue,
              onTap: () => onSelectView(_View.queue),
            ),
          const SizedBox(height: 8),
          Expanded(child: _zonaDeListas(context)),
        ] else
          Expanded(child: _zonaBibliotecaUnificada(context)),
        if (!nocturno) ...[
          const SizedBox(height: 4),
          Divider(
            height: 1,
            thickness: 1,
            indent: 16,
            endIndent: 16,
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.45),
          ),
          const SizedBox(height: 4),
          _NavTile(
            icon: Icons.tune,
            label: 'Ajustes',
            selected: false,
            onTap: () => _abrirAjustes(context),
          ),
          _NavTile(
            icon: Icons.logout,
            label: 'Salir',
            selected: false,
            onTap: () => unawaited(onLogout()),
          ),
        ],
        const SizedBox(height: 8),
      ],
    );
  }

  void _reproducirLiked() {
    final uid = player.currentUserId;
    if (playingContextUri?.contains(':collection') == true) {
      unawaited(player.togglePlay());
    } else if (uid != null && uid.isNotEmpty) {
      unawaited(player.playContext(SpotifyApi.likedContextUri(uid)));
    } else if (likes.biblioteca.isNotEmpty) {
      unawaited(
        player.playLista([for (final t in likes.biblioteca.take(100)) t.uri]),
      );
    } else {
      onSelectView(_View.liked);
    }
  }

  Widget _zonaBibliotecaUnificada(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    final orden = settings.bibliotecaOrden;
    final reducido = EstiloNeoFy.de(context).esReducido;
    final vista = reducido ? 'compacta' : settings.bibliotecaVista;
    final experimental = EstiloNeoFy.de(context).esExperimental;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (experimental && !reducido)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  if (filtroBiblioteca != 'todos') ...[
                    Tooltip(
                      message: textoFijoVisible(context, 'Mostrar todo'),
                      child: InkWell(
                        mouseCursor: WidgetStateMouseCursor.clickable,
                        onTap: onLimpiarFiltroBiblioteca,
                        customBorder: const CircleBorder(),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: colores.onSurface.withValues(alpha: 0.07),
                            shape: BoxShape.circle,
                          ),
                          child: const SizedBox.square(
                            dimension: 32,
                            child: Icon(Icons.close, size: 16),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  if (filtroBiblioteca == 'todos' ||
                      filtroBiblioteca == 'playlists' ||
                      filtroBiblioteca.startsWith('playlists:')) ...[
                    _ChipFiltroBiblioteca(
                      etiqueta: 'Playlists',
                      activo: filtroBiblioteca == 'playlists' ||
                          filtroBiblioteca.startsWith('playlists:'),
                      onTap: () => onCambiarFiltroBiblioteca('playlists'),
                    ),
                    const SizedBox(width: 6),
                  ],
                  if (filtroBiblioteca == 'playlists' ||
                      filtroBiblioteca.startsWith('playlists:')) ...[
                    _ChipFiltroBiblioteca(
                      etiqueta: 'Tuyas',
                      activo: filtroBiblioteca == 'playlists:tuyas',
                      onTap: () => onCambiarFiltroBiblioteca('playlists:tuyas'),
                    ),
                    const SizedBox(width: 6),
                    _ChipFiltroBiblioteca(
                      etiqueta: 'De Spotify',
                      activo: filtroBiblioteca == 'playlists:spotify',
                      onTap: () =>
                          onCambiarFiltroBiblioteca('playlists:spotify'),
                    ),
                  ],
                  if (filtroBiblioteca == 'todos' ||
                      filtroBiblioteca == 'podcasts') ...[
                    _ChipFiltroBiblioteca(
                      etiqueta: 'Pódcasts',
                      activo: filtroBiblioteca == 'podcasts',
                      onTap: () => onCambiarFiltroBiblioteca('podcasts'),
                    ),
                    if (filtroBiblioteca == 'todos') const SizedBox(width: 6),
                  ],
                  if (filtroBiblioteca == 'todos' ||
                      filtroBiblioteca == 'artistas') ...[
                    _ChipFiltroBiblioteca(
                      etiqueta: 'Artistas',
                      activo: filtroBiblioteca == 'artistas',
                      onTap: () => onCambiarFiltroBiblioteca('artistas'),
                    ),
                    if (filtroBiblioteca == 'todos') const SizedBox(width: 6),
                  ],
                  if (filtroBiblioteca == 'todos' ||
                      filtroBiblioteca == 'albumes')
                    _ChipFiltroBiblioteca(
                      etiqueta: 'Álbumes',
                      activo: filtroBiblioteca == 'albumes',
                      onTap: () => onCambiarFiltroBiblioteca('albumes'),
                    ),
                ],
              ),
            ),
          )
        else if (!reducido)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 2, 10, 6),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (filtroBiblioteca != 'todos')
                  Tooltip(
                    message: textoFijoVisible(context, 'Mostrar todo'),
                    child: InkWell(
                      mouseCursor: WidgetStateMouseCursor.clickable,
                      onTap: onLimpiarFiltroBiblioteca,
                      customBorder: const CircleBorder(),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colores.surfaceContainerHigh,
                          shape: BoxShape.circle,
                        ),
                        child: const SizedBox.square(
                          dimension: 26,
                          child: Icon(Icons.close, size: 14),
                        ),
                      ),
                    ),
                  ),
                _ChipFiltroBiblioteca(
                  etiqueta: 'Playlists',
                  activo: filtroBiblioteca == 'playlists',
                  onTap: () => onCambiarFiltroBiblioteca('playlists'),
                ),
                _ChipFiltroBiblioteca(
                  etiqueta: 'Artistas',
                  activo: filtroBiblioteca == 'artistas',
                  onTap: () => onCambiarFiltroBiblioteca('artistas'),
                ),
                _ChipFiltroBiblioteca(
                  etiqueta: 'Álbumes',
                  activo: filtroBiblioteca == 'albumes',
                  onTap: () => onCambiarFiltroBiblioteca('albumes'),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
          child: Row(
            children: [
              if (busquedaBibliotecaAbierta)
                Expanded(
                  flex: 4,
                  child: SizedBox(
                    height: 32,
                    child: TextField(
                      controller: busquedaBibliotecaCtrl,
                      autofocus: true,
                      style: tema.textTheme.bodySmall,
                      decoration: InputDecoration(
                        hintText: 'Buscar en Tu Biblioteca',
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 6),
                        prefixIcon: const Icon(Icons.search, size: 16),
                        suffixIcon: IconButton(
                          tooltip: 'Cerrar búsqueda de biblioteca',
                          iconSize: 15,
                          padding: EdgeInsets.zero,
                          onPressed: onToggleBusquedaBiblioteca,
                          icon: const Icon(Icons.close),
                        ),
                        filled: true,
                        fillColor: colores.surfaceContainerHigh,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                )
              else ...[
                IconButton(
                  tooltip: 'Buscar en Tu Biblioteca',
                  iconSize: 18,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                  onPressed: onToggleBusquedaBiblioteca,
                  icon: const Icon(Icons.search),
                ),
              ],
              const SizedBox(width: 6),
              Expanded(
                child: Align(alignment: AlignmentDirectional.centerEnd, child: _BotonMenuNeoFy<String>(
                key: const ValueKey('boton-orden-vista-biblioteca'),
                tooltip: 'Orden y vista',
                ancho: 220,
                onElegir: (v) {
                  if (v.startsWith('orden:')) {
                    unawaited(settings.setBibliotecaOrden(v.substring(6)));
                  } else if (v.startsWith('vista:')) {
                    unawaited(settings.setBibliotecaVista(v.substring(6)));
                  }
                },
                entradas: [
                  const EntradaMenuNeoFy.cabecera('Ordenar por'),
                  EntradaMenuNeoFy(
                    valor: 'orden:recientes',
                    texto: 'Recientes',
                    marcada: orden == 'recientes',
                  ),
                  if (experimental)
                    EntradaMenuNeoFy(
                      valor: 'orden:anadidos',
                      texto: 'Añadidos recientemente',
                      marcada: orden == 'anadidos',
                    ),
                  EntradaMenuNeoFy(
                    valor: 'orden:alfabetico',
                    texto: 'Alfabético',
                    marcada: orden == 'alfabetico',
                  ),
                  EntradaMenuNeoFy(
                    valor: 'orden:creador',
                    texto: 'Creador',
                    marcada: orden == 'creador',
                  ),
                  if (!reducido) ...[
                  const EntradaMenuNeoFy.cabecera(
                    'Ver como',
                    separadorAntes: true,
                  ),
                  EntradaMenuNeoFy(
                    valor: 'vista:lista',
                    texto: 'Lista',
                    marcada: vista == 'lista',
                  ),
                  EntradaMenuNeoFy(
                    valor: 'vista:compacta',
                    texto: 'Compacta',
                    marcada: vista == 'compacta',
                  ),
                  EntradaMenuNeoFy(
                    valor: 'vista:cuadricula',
                    texto: 'Cuadrícula',
                    marcada: vista == 'cuadricula',
                  ),
                  ],
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!busquedaBibliotecaAbierta) ...[
                        Flexible(child: T(
                          switch (orden) {
                            'anadidos' => 'Añadidos recientemente',
                            'alfabetico' => 'Alfabético',
                            'creador' => 'Creador',
                            _ => 'Recientes',
                          },
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: (experimental
                                  ? tema.textTheme.bodyMedium?.copyWith(
                                      fontSize: 14,
                                    )
                                  : tema.textTheme.labelSmall)
                              ?.copyWith(color: colores.onSurfaceVariant),
                        )),
                        const SizedBox(width: 4),
                      ],
                      Icon(
                        Icons.sort,
                        size: experimental ? 18 : 17,
                        color: colores.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ))),
            ],
          ),
        ),
        if (onConectarWebCatalogo != null &&
            ((_esErrorWeb403 && playlists.isEmpty) ||
                (filtroBiblioteca == 'albumes' &&
                    _esError403(errorAlbumes)) ||
                (filtroBiblioteca == 'artistas' &&
                    _esError403(artistasError))))
          _TarjetaConectarWeb(
            conectando: conectandoWeb,
            onConectar: () => unawaited(onConectarWebCatalogo!()),
          )
        else if (error != null &&
            playlists.isEmpty &&
            filtroBiblioteca == 'todos')
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  error!,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: tema.textTheme.bodySmall?.copyWith(
                    color: colores.error,
                  ),
                ),
                if (onReintentarPlaylists != null)
                  TextButton(
                    onPressed: onReintentarPlaylists,
                    child: const T('Reintentar'),
                  ),
              ],
            ),
          ),
        Expanded(
          child: ValueListenableBuilder<TextEditingValue>(
            valueListenable: busquedaBibliotecaCtrl,
            builder: (context, valor, _) {
              final q = valor.text.trim().toLowerCase();
              final entradas = _construirEntradasBiblioteca(
                q: q,
                orden: orden,
                vista: vista,
                reducido: reducido,
              );
              if (entradas.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: T(
                      filtroBiblioteca == 'albumes' && cargandoAlbumes
                          ? 'Cargando álbumes…'
                          : q.isNotEmpty
                          ? 'Sin resultados en Tu Biblioteca.'
                          : 'No hay elementos en esta sección.',
                      textAlign: TextAlign.center,
                      style: tema.textTheme.bodySmall?.copyWith(
                        color: colores.onSurfaceVariant,
                      ),
                    ),
                  ),
                );
              }
              if (vista == 'cuadricula') {
                return LayoutBuilder(
                  builder: (context, c) => GridView.builder(
                    padding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: c.maxWidth >= 300 ? 3 : 2,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 0.76,
                    ),
                    itemCount: entradas.length,
                    itemBuilder: (context, i) => _tarjetaCuadriculaBib(
                      context,
                      entradas[i],
                    ),
                  ),
                );
              }
              return ListView.builder(
                key: const PageStorageKey('biblioteca-unificada'),
                controller: scroll,
                addAutomaticKeepAlives: false,
                itemCount: entradas.length + (loading ? 1 : 0),
                itemBuilder: (context, i) {
                  if (i >= entradas.length) {
                    return const Padding(
                      padding: EdgeInsets.all(12),
                      child: Center(
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    );
                  }
                  final e = entradas[i];
                  if (vista == 'compacta') {
                    return _filaCompactaBib(context, e);
                  }
                  return _filaListaBib(context, e);
                },
              );
            },
          ),
        ),
      ],
    );
  }

  List<_EntradaBib> _construirEntradasBiblioteca({
    required String q,
    required String orden,
    required String vista,
    bool reducido = false,
  }) {
    final filtro = reducido ? 'todos' : filtroBiblioteca;
    final incluirPlaylists = filtro == 'todos' ||
        filtro == 'playlists' ||
        filtro.startsWith('playlists:');
    final soloTuyas = filtro == 'playlists:tuyas';
    final soloDeSpotify = filtro == 'playlists:spotify';
    final incluirPodcasts = filtro == 'podcasts';
    final incluirArtistas = !reducido && (filtro == 'todos' || filtro == 'artistas');
    final incluirAlbumes = !reducido && (filtro == 'todos' || filtro == 'albumes');
    final uid = player.currentUserId?.toLowerCase() ?? '';

    bool pasaSubfiltroPlaylist(Playlist pl) {
      final ownerId = pl.ownerId.toLowerCase();
      final owner = pl.owner.toLowerCase();
      final esDeSpotify = ownerId == 'spotify' || owner == 'spotify';
      if (soloDeSpotify) return esDeSpotify;
      if (soloTuyas) {
        if (uid.isNotEmpty && ownerId.isNotEmpty) return ownerId == uid;
        return !esDeSpotify;
      }
      return true;
    }

    bool coincide(String texto, [String extra = '']) =>
        q.isEmpty ||
        texto.toLowerCase().contains(q) ||
        extra.toLowerCase().contains(q);

    final fijadas = <_EntradaBib>[];
    final normales = <_EntradaBib>[];
    final porId = {for (final pl in playlists) pl.id: pl};
    final enCarpeta = <String>{for (final c in carpetas) ...c.playlistIds};
    final usarCarpetas =
        incluirPlaylists &&
        filtro == 'todos' &&
        orden == 'recientes' &&
        q.isEmpty &&
        vista != 'cuadricula';

    if (incluirPlaylists &&
        !soloDeSpotify &&
        coincide('Canciones que te gustan', 'playlist')) {
      const entrada = _BibLiked();
      if (settings.estaFijadoEnBiblioteca('neofy:liked')) {
        fijadas.add(entrada);
      } else {
        normales.add(entrada);
      }
    }

    if (incluirPodcasts && coincide('Pódcasts', 'programas episodios')) {
      normales.add(const _BibPodcasts());
    }

    if (incluirPlaylists) {
      if (usarCarpetas) {
        for (final c in carpetas) {
          var cargadas = 0;
          for (final id in c.playlistIds) {
            if (porId.containsKey(id)) cargadas++;
          }
          normales.add(_BibCarpeta(c, cargadas: cargadas));
          if (!carpetasPlegadas.contains(c.id)) {
            for (final id in c.playlistIds) {
              final pl = porId[id];
              if (pl == null || !pasaSubfiltroPlaylist(pl)) continue;
              final pin = settings.estaFijadoEnBiblioteca('playlist:${pl.id}');
              if (pin) {
                fijadas.add(_BibPlaylist(pl, fijada: true));
              } else {
                normales.add(_BibPlaylist(pl, indentada: true));
              }
            }
          }
        }
        for (final pl in playlists) {
          if (enCarpeta.contains(pl.id) || !pasaSubfiltroPlaylist(pl)) continue;
          final pin = settings.estaFijadoEnBiblioteca('playlist:${pl.id}');
          final entry = _BibPlaylist(pl, fijada: pin);
          (pin ? fijadas : normales).add(entry);
        }
      } else {
        for (final pl in playlists) {
          if (!pasaSubfiltroPlaylist(pl)) continue;
          if (!coincide(pl.name, pl.owner)) continue;
          final pin = settings.estaFijadoEnBiblioteca('playlist:${pl.id}');
          final entry = _BibPlaylist(pl, fijada: pin);
          (pin ? fijadas : normales).add(entry);
        }
      }
    }

    if (incluirArtistas) {
      for (final a in artistasFavoritos) {
        if (!coincide(a.name, 'artista')) continue;
        final pin = settings.estaFijadoEnBiblioteca('artist:${a.id}');
        final entry = _BibArtista(a, fijada: pin);
        (pin ? fijadas : normales).add(entry);
      }
    }

    if (incluirAlbumes) {
      for (final al in albumesBiblioteca) {
        if (!coincide(al.name, al.artists)) continue;
        final pin = settings.estaFijadoEnBiblioteca('album:${al.id}');
        final entry = _BibAlbum(al, fijada: pin);
        (pin ? fijadas : normales).add(entry);
      }
    }

    if (orden == 'anadidos') {
      final invertidas = normales.reversed.toList(growable: false);
      normales
        ..clear()
        ..addAll(invertidas);
    } else if (orden == 'alfabetico') {
      normales.sort((a, b) => a.titulo.toLowerCase().compareTo(b.titulo.toLowerCase()));
    } else if (orden == 'creador') {
      normales.sort((a, b) {
        final cmp = a.creador.toLowerCase().compareTo(b.creador.toLowerCase());
        if (cmp != 0) return cmp;
        return a.titulo.toLowerCase().compareTo(b.titulo.toLowerCase());
      });
    }

    return [...fijadas, ...normales];
  }

  Widget _envolverDropVisual({
    required BuildContext context,
    required bool activo,
    required Widget child,
  }) {
    if (!activo) return child;
    final estilo = EstiloNeoFy.de(context);
    final colores = Theme.of(context).colorScheme;
    return Material(
      color: colores.primary.withValues(alpha: 0.14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(estilo.radio),
        side: BorderSide(color: colores.primary, width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }

  Widget _conDragYDropPlaylist(
    BuildContext context, {
    required Playlist playlist,
    required Widget child,
  }) {
    if (!EstiloNeoFy.de(context).esExperimental) return child;
    final conDropPista = DragTarget<Track>(
      onWillAcceptWithDetails: (d) => d.data.uri.isNotEmpty,
      onAcceptWithDetails: (d) =>
          unawaited(onSoltarPistaEnPlaylist?.call(d.data, playlist)),
      builder: (context, candidatos, _) => _envolverDropVisual(
        context: context,
        activo: candidatos.isNotEmpty,
        child: child,
      ),
    );
    return Draggable<Playlist>(
      data: playlist,
      maxSimultaneousDrags: 1,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: PillDeArrastre(
        icono: Icons.queue_music_rounded,
        titulo: playlist.name,
        maxWidth: 200,
      ),
      childWhenDragging: modoRendimiento.value
          ? conDropPista
          : Opacity(opacity: 0.45, child: conDropPista),
      child: conDropPista,
    );
  }

  Widget _conDropDePistaEnMeGusta(
    BuildContext context, {
    required Widget child,
  }) {
    if (!EstiloNeoFy.de(context).esExperimental) return child;
    return DragTarget<Track>(
      onWillAcceptWithDetails: (d) =>
          !d.data.isEpisode && d.data.uri.isNotEmpty,
      onAcceptWithDetails: (d) =>
          unawaited(onSoltarPistaEnMeGusta?.call(d.data)),
      builder: (context, candidatos, _) => _envolverDropVisual(
        context: context,
        activo: candidatos.isNotEmpty,
        child: child,
      ),
    );
  }

  Widget _conDropDePlaylistEnCarpeta(
    BuildContext context, {
    required Carpeta carpeta,
    required Widget child,
  }) {
    if (!EstiloNeoFy.de(context).esExperimental) return child;
    return DragTarget<Playlist>(
      onWillAcceptWithDetails: (d) => !carpeta.playlistIds.contains(d.data.id),
      onAcceptWithDetails: (d) =>
          unawaited(onMoverPlaylistACarpeta?.call(d.data, carpeta)),
      builder: (context, candidatos, _) => _envolverDropVisual(
        context: context,
        activo: candidatos.isNotEmpty,
        child: child,
      ),
    );
  }

  Widget _filaListaBib(BuildContext context, _EntradaBib entrada) {
    return switch (entrada) {
      _BibLiked() => _conDropDePistaEnMeGusta(
          context,
          child: _LikedLibraryTile(
            likes: likes,
            selected: view == _View.liked,
            playing: playingContextUri?.contains(':collection') == true,
            isPlaying: isPlaying,
            fijada: settings.estaFijadoEnBiblioteca('neofy:liked'),
            onToggleFijar: () =>
                unawaited(settings.toggleFijadoBiblioteca('neofy:liked')),
            onTap: () => onSelectView(_View.liked),
            onPlay: _reproducirLiked,
          ),
        ),
      _BibCarpeta(:final carpeta, :final cargadas) =>
        _conDropDePlaylistEnCarpeta(
          context,
          carpeta: carpeta,
          child: _CarpetaTile(
            carpeta: carpeta,
            cargadas: cargadas,
            plegada: carpetasPlegadas.contains(carpeta.id),
            onTap: () => onToggleCarpeta(carpeta.id),
            onRenombrar: () => onRenombrarCarpeta(carpeta),
            onBorrar: () => onBorrarCarpeta(carpeta),
          ),
        ),
      _BibPlaylist(:final playlist, :final indentada, :final fijada) =>
        _conDragYDropPlaylist(
          context,
          playlist: playlist,
          child: _PlaylistTile(
            playlist: playlist,
            selected: view == _View.playlist && selected?.id == playlist.id,
            playing: playlist.uri == playingContextUri,
            isPlaying: isPlaying,
            hayCarpetas: carpetas.isNotEmpty,
            indentada: indentada,
            fijada: fijada,
            onToggleFijar: () => unawaited(
              settings.toggleFijadoBiblioteca('playlist:${playlist.id}'),
            ),
            onTap: () => onSelectPlaylist(playlist),
            onPlay: () {
              if (playlist.uri == playingContextUri) {
                unawaited(player.togglePlay());
              } else {
                unawaited(player.playContext(playlist.uri));
              }
            },
            onDelete: () => onDeletePlaylist(playlist),
            onMover: () => onMoverPlaylist(playlist),
          ),
        ),
      _BibArtista(:final artista, :final fijada) => _ArtistaBibliotecaTile(
          artista: artista,
          selected: view == _View.artist && artistaSeleccionado?.id == artista.id,
          fijado: fijada,
          onTap: () => onSelectArtista(artista),
          onToggleFijar: () => unawaited(
            settings.toggleFijadoBiblioteca('artist:${artista.id}'),
          ),
        ),
      _BibPodcasts() => FilaBibliotecaSpotify(
          portada: (_) => DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xFF006450),
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Center(
              child: Icon(
                Icons.podcasts_rounded,
                color: Colors.white,
                size: 24,
              ),
            ),
          ),
          titulo: textoFijoVisible(context, 'Pódcasts'),
          subtitulo: textoFijoVisible(context, 'Programas y episodios'),
          seleccionada: view == _View.podcasts || view == _View.podcast,
          sonando: false,
          onTap: () => onSelectView(_View.podcasts),
        ),
      _BibAlbum(:final album, :final fijada) => _AlbumBibliotecaTile(
          album: album,
          selected: view == _View.album && albumSeleccionado?.id == album.id,
          playing: album.uri.isNotEmpty && album.uri == playingContextUri,
          isPlaying: isPlaying,
          fijado: fijada,
          onTap: () => onSelectAlbum(album),
          onPlay: album.uri.isNotEmpty
              ? () {
                  if (album.uri == playingContextUri) {
                    unawaited(player.togglePlay());
                  } else {
                    unawaited(player.playContext(album.uri));
                  }
                }
              : null,
          onToggleFijar: () => unawaited(
            settings.toggleFijadoBiblioteca('album:${album.id}'),
          ),
        ),
    };
  }

  Widget _filaCompactaBib(BuildContext context, _EntradaBib entrada) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    final seleccionado = switch (entrada) {
      _BibLiked() => view == _View.liked,
      _BibPlaylist(:final playlist) =>
        view == _View.playlist && selected?.id == playlist.id,
      _BibArtista(:final artista) =>
        view == _View.artist && artistaSeleccionado?.id == artista.id,
      _BibAlbum(:final album) =>
        view == _View.album && albumSeleccionado?.id == album.id,
      _BibPodcasts() => view == _View.podcasts || view == _View.podcast,
      _BibCarpeta() => false,
    };
    final widgetFila = RegionContextual(
      opciones: () => _opcionesEntradaBib(context, entrada),
      child: InkWell(
        mouseCursor: WidgetStateMouseCursor.clickable,
        onTap: () => _abrirEntradaBib(entrada),
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          color: seleccionado
              ? colores.secondaryContainer.withValues(alpha: 0.55)
              : null,
          child: Row(
            children: [
              if (entrada.fijada) ...[
                Icon(Icons.push_pin, size: 12, color: colores.primary),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  entrada is _BibLiked ? textoFijoVisible(context, 'Me gusta') : entrada.titulo,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tema.textTheme.bodySmall?.copyWith(
                    color: seleccionado ? colores.onSecondaryContainer : null,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              if (entrada is _BibLiked && likes.totalBiblioteca != null)
                Text('${likes.totalBiblioteca}', style: tema.textTheme.labelMedium)
              else if (!EstiloNeoFy.de(context).esReducido)
                T(entrada.tipoCorto, style: tema.textTheme.labelSmall?.copyWith(
                  color: colores.onSurfaceVariant,
                )),
            ],
          ),
        ),
      ),
    );
    return switch (entrada) {
      _BibLiked() => _conDropDePistaEnMeGusta(context, child: widgetFila),
      _BibCarpeta(:final carpeta) =>
        _conDropDePlaylistEnCarpeta(context, carpeta: carpeta, child: widgetFila),
      _BibPlaylist(:final playlist) =>
        _conDragYDropPlaylist(context, playlist: playlist, child: widgetFila),
      _BibArtista() || _BibAlbum() || _BibPodcasts() => widgetFila,
    };
  }

  Widget _tarjetaCuadriculaBib(BuildContext context, _EntradaBib entrada) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    Widget caratula;
    switch (entrada) {
      case _BibLiked():
        caratula = DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [colores.primary, colores.tertiary],
            ),
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Center(
            child: Icon(Icons.favorite_rounded, color: Colors.white, size: 30),
          ),
        );
      case _BibPodcasts():
        caratula = DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xFF006450),
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Center(
            child: Icon(Icons.podcasts_rounded, color: Colors.white, size: 30),
          ),
        );
      case _BibCarpeta():
        caratula = DecoratedBox(
          decoration: BoxDecoration(
            color: colores.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Center(
            child: Icon(Icons.folder, color: colores.primary, size: 30),
          ),
        );
      case _BibPlaylist(:final playlist):
        caratula = ArtImage(url: playlist.art, size: 96, radius: 8);
      case _BibArtista(:final artista):
        caratula = ArtImage(
          url: artista.art ?? artista.artGrande,
          size: 96,
          radius: 48,
        );
      case _BibAlbum(:final album):
        caratula = ArtImage(url: album.art, size: 96, radius: 8);
    }

    final widgetTarjeta = RegionContextual(
      opciones: () => _opcionesEntradaBib(context, entrada),
      child: InkWell(
        mouseCursor: WidgetStateMouseCursor.clickable,
        onTap: () => _abrirEntradaBib(entrada),
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: AspectRatio(aspectRatio: 1, child: caratula)),
              const SizedBox(height: 6),
              Text(
                entrada.titulo,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tema.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                entrada.subtitulo,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tema.textTheme.labelSmall?.copyWith(
                  color: colores.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return switch (entrada) {
      _BibLiked() => _conDropDePistaEnMeGusta(context, child: widgetTarjeta),
      _BibCarpeta(:final carpeta) => _conDropDePlaylistEnCarpeta(
          context,
          carpeta: carpeta,
          child: widgetTarjeta,
        ),
      _BibPlaylist(:final playlist) =>
        _conDragYDropPlaylist(context, playlist: playlist, child: widgetTarjeta),
      _BibArtista() || _BibAlbum() || _BibPodcasts() => widgetTarjeta,
    };
  }

  void _abrirEntradaBib(_EntradaBib entrada) {
    switch (entrada) {
      case _BibLiked():
        onSelectView(_View.liked);
      case _BibPodcasts():
        onSelectView(_View.podcasts);
      case _BibCarpeta(:final carpeta):
        onToggleCarpeta(carpeta.id);
      case _BibPlaylist(:final playlist):
        onSelectPlaylist(playlist);
      case _BibArtista(:final artista):
        onSelectArtista(artista);
      case _BibAlbum(:final album):
        onSelectAlbum(album);
    }
  }

  List<OpcionEnSitio> _opcionesEntradaBib(
    BuildContext context,
    _EntradaBib entrada,
  ) {
    return switch (entrada) {
      _BibLiked() => [
          OpcionEnSitio(
            icono: Icons.play_arrow_rounded,
            texto: 'Reproducir',
            onTap: _reproducirLiked,
          ),
          OpcionEnSitio(
            icono: settings.estaFijadoEnBiblioteca('neofy:liked')
                ? Icons.push_pin
                : Icons.push_pin_outlined,
            texto: settings.estaFijadoEnBiblioteca('neofy:liked')
                ? 'Desfijar de Biblioteca'
                : 'Fijar en Biblioteca',
            onTap: () =>
                unawaited(settings.toggleFijadoBiblioteca('neofy:liked')),
          ),
        ],
      _BibPodcasts() => [
          OpcionEnSitio(
            icono: Icons.podcasts_rounded,
            texto: 'Abrir',
            onTap: () => onSelectView(_View.podcasts),
          ),
        ],
      _BibCarpeta(:final carpeta) => [
          OpcionEnSitio(
            icono: Icons.edit_outlined,
            texto: 'Renombrar',
            onTap: () => onRenombrarCarpeta(carpeta),
          ),
          OpcionEnSitio(
            icono: Icons.delete_outline,
            texto: 'Eliminar carpeta',
            onTap: () => onBorrarCarpeta(carpeta),
            destructiva: true,
          ),
        ],
      _BibPlaylist(:final playlist, :final fijada) =>
        accionesContextualesDePlaylist(
          context,
          playlist: playlist,
          onPlay: () => unawaited(player.playContext(playlist.uri)),
          onAbrir: () => onSelectPlaylist(playlist),
          fijada: fijada,
          onToggleFijar: () => unawaited(
            settings.toggleFijadoBiblioteca('playlist:${playlist.id}'),
          ),
          onMover: carpetas.isNotEmpty ? () => onMoverPlaylist(playlist) : null,
          onQuitar: () => onDeletePlaylist(playlist),
        ),
      _BibArtista(:final artista, :final fijada) =>
        accionesContextualesDeArtista(
          context,
          artist: artista,
          onAbrir: () => onSelectArtista(artista),
          fijado: fijada,
          onToggleFijar: () => unawaited(
            settings.toggleFijadoBiblioteca('artist:${artista.id}'),
          ),
        ),
      _BibAlbum(:final album, :final fijada) =>
        accionesContextualesDeAlbum(
          context,
          album: album,
          onPlay: album.uri.isNotEmpty
              ? () => unawaited(player.playContext(album.uri))
              : null,
          onAbrir: () => onSelectAlbum(album),
          fijado: fijada,
          onToggleFijar: () => unawaited(
            settings.toggleFijadoBiblioteca('album:${album.id}'),
          ),
        ),
    };
  }

  /// Artistas favoritos y playlists. Los artistas no son flex a propósito:
  /// se les pone un tope y las playlists se quedan con todo lo que sobre,
  /// que es lo que mantiene el pie del panel abajo.
  Widget _zonaDeListas(BuildContext context) {
    final theme = Theme.of(context);
    final playing = _playing;

    return LayoutBuilder(
      builder: (context, cons) {
        // Reserva espacio para ambas cabeceras antes de repartir las listas.
        final tope = cons.maxHeight.isFinite
            ? math.min(240.0, math.max(0.0, cons.maxHeight - 88) * 0.45)
            : 240.0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _CabeceraSeccion(
              label: EstiloNeoFy.de(context).usaInterfazNocturna
                  ? 'Artistas seguidos'
                  : 'TUS ARTISTAS SEGUIDOS',
              expanded: artistasExpanded,
              onTap: onToggleArtistas,
            ),
            Plegable(
              abierto: artistasExpanded,
              recorteDirecto: EstiloNeoFy.de(context).usaInterfazNocturna,
              contenidoAbierto: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: tope),
                child: ListaArtistasFavoritos(
                  artistas: artistasFavoritos,
                  puedeLeer: artistasPuedeLeer,
                  cargando: artistasCargando,
                  error: artistasError,
                  onConectarWeb: onConectarWebCatalogo,
                  conectandoWeb: conectandoWeb,
                  seleccionado: artistaSeleccionado,
                  onSelect: onSelectArtista,
                  onReautorizar: onReautorizarArtistas,
                  onReintentar: onReintentarArtistas,
                ),
              ),
              contenidoCerrado: const SizedBox.shrink(),
            ),
            if (cons.maxHeight >= 112) const SizedBox(height: 8),
            _SectionHeader(
              label: EstiloNeoFy.de(context).usaInterfazNocturna
                  ? 'Playlists'
                  : 'TUS PLAYLISTS',
              expanded: expanded,
              onTap: onToggleExpanded,
              onCreatePlaylist: onCreatePlaylist,
              onCreateCarpeta: onCreateCarpeta,
              mostrarCrear: !EstiloNeoFy.de(context).esExperimental,
            ),
            Expanded(
              child: Plegable(
                abierto: expanded,
                recorteDirecto: EstiloNeoFy.de(context).usaInterfazNocturna,
                contenidoAbierto: error != null && playlists.isEmpty
                    ? SingleChildScrollView(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_esErrorWeb403 &&
                                onConectarWebCatalogo != null) ...[
                              T(
                                'Conecta la sesión web para tu biblioteca Free',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 8),
                              FilledButton.tonalIcon(
                                onPressed: conectandoWeb
                                    ? null
                                    : () => unawaited(onConectarWebCatalogo!()),
                                icon: conectandoWeb
                                    ? const SizedBox.square(
                                        dimension: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.login, size: 15),
                                label: T(
                                  conectandoWeb
                                      ? 'Conectando…'
                                      : 'Conectar sesión web',
                                ),
                              ),
                              if (onReintentarPlaylists != null) ...[
                                const SizedBox(height: 4),
                                TextButton(
                                  onPressed: onReintentarPlaylists,
                                  child: const T('Reintentar'),
                                ),
                              ],
                            ] else ...[
                              Text(
                                error!,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.error,
                                ),
                              ),
                              if (onReintentarPlaylists != null) ...[
                                const SizedBox(height: 6),
                                TextButton(
                                  onPressed: onReintentarPlaylists,
                                  child: const T('Reintentar'),
                                ),
                              ],
                            ],
                          ],
                        ),
                      )
                    : _listaDePlaylists(context),
                contenidoCerrado: playing == null
                    ? const SizedBox.shrink()
                    : _PlaylistTile(
                        playlist: playing,
                        selected: view == _View.playlist &&
                            selected?.id == playing.id,
                        playing: true,
                        isPlaying: isPlaying,
                        hayCarpetas: carpetas.isNotEmpty,
                        onTap: () => onSelectPlaylist(playing),
                        onPlay: () {
                          if (playing.uri == playingContextUri) {
                            unawaited(player.togglePlay());
                          } else {
                            unawaited(player.playContext(playing.uri));
                          }
                        },
                        onDelete: () => onDeletePlaylist(playing),
                        onMover: () => onMoverPlaylist(playing),
                      ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _contenidoRail(BuildContext context) {
    if (EstiloNeoFy.de(context).esExperimental) {
      return _contenidoRailExperimental(context);
    }
    final nocturno = EstiloNeoFy.de(context).usaInterfazNocturna;
    final artistas = artistasFavoritos;
    final listas = _playlistsPlanas();
    final nArt = artistas.length;
    final nPl = listas.length;
    final sepArt = nArt > 0 ? 1 : 0;
    final sepPl = nPl > 0 ? 1 : 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!nocturno) const SizedBox(height: 14),
        if (!nocturno)
          Center(
            child: Tooltip(
              message: 'Expandir barra lateral',
              child: Pulsable(
                escalaPulsada: 0.96,
                child: InkWell(
                  mouseCursor: WidgetStateMouseCursor.clickable,
                  onTap: onTogglePlegado,
                  customBorder: const CircleBorder(),
                  child: SizedBox(
                    width: anchoRail,
                    height: 44,
                    child: Center(
                      child: Image.asset(
                        'assets/neofy.png',
                        width: 24,
                        height: 24,
                        cacheWidth:
                            (24 * MediaQuery.devicePixelRatioOf(context))
                                .round(),
                        cacheHeight:
                            (24 * MediaQuery.devicePixelRatioOf(context))
                                .round(),
                        excludeFromSemantics: true,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 4),
        if (!nocturno) ...[
          _IconoRail(
            icon: Icons.home,
            label: 'Inicio',
            selected: view == _View.home,
            onTap: () => onSelectView(_View.home),
          ),
          _IconoRail(
            icon: Icons.search,
            label: 'Buscar',
            selected: view == _View.search,
            onTap: () => onSelectView(_View.search),
          ),
        ],
      if (player.descargas != null)
        _IconoRail(
          icon: Icons.download_done_rounded,
          label: 'Descargas',
          selected: view == _View.descargas,
          onTap: () => onSelectView(_View.descargas),
        ),
        _conDropDePistaEnMeGusta(
          context,
          child: _IconoRail(
            icon: Icons.favorite,
            label: 'Canciones que te gustan',
            selected: view == _View.liked,
            onTap: () => onSelectView(_View.liked),
          ),
        ),
        if (nocturno)
          _IconoRail(
            icon: Icons.podcasts_outlined,
            label: 'Pódcasts',
            selected: view == _View.podcasts || view == _View.podcast,
            onTap: () => onSelectView(_View.podcasts),
          ),
        if (!nocturno)
          _IconoRail(
            icon: Icons.queue_music,
            label: 'Cola',
            selected: view == _View.queue,
            onTap: () => onSelectView(_View.queue),
          ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: 2),
            addAutomaticKeepAlives: false,
            itemCount: sepArt + nArt + sepPl + nPl,
            itemBuilder: (context, i) {
              var idx = i;
              if (nArt > 0) {
                if (idx == 0) {
                  return const _SeparadorRail(
                    icono: Icons.person_outline,
                    etiqueta: 'Artistas seguidos',
                  );
                }
                idx--;
                if (idx < nArt) {
                  final a = artistas[idx];
                  return _CaratulaRail(
                    key: ValueKey('artista-${a.id}'),
                    url: a.art ?? a.artGrande,
                    nombre: a.name,
                    redonda: true,
                    seleccionada:
                        view == _View.artist && artistaSeleccionado?.id == a.id,
                    sonando: false,
                    onTap: () => onSelectArtista(a),
                  );
                }
                idx -= nArt;
              }
              if (idx == 0 && nPl > 0) {
                return const _SeparadorRail(
                  icono: Icons.playlist_play,
                  etiqueta: 'Playlists',
                );
              }
              if (nPl > 0) idx--;
              final pl = listas[idx];
              return _CaratulaRail(
                key: ValueKey('playlist-${pl.id}'),
                url: pl.art,
                nombre: pl.name,
                redonda: false,
                seleccionada: view == _View.playlist && selected?.id == pl.id,
                sonando: pl.uri == playingContextUri,
                onTap: () => onSelectPlaylist(pl),
              );
            },
          ),
        ),
        if (!nocturno) ...[
          _IconoRail(
            icon: Icons.tune,
            label: 'Ajustes',
            selected: false,
            onTap: () => _abrirAjustes(context),
          ),
          _IconoRail(
            icon: Icons.logout,
            label: 'Salir',
            selected: false,
            onTap: () => unawaited(onLogout()),
          ),
        ],
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _contenidoRailExperimental(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    final listas = _playlistsPlanas();
    final artistas = artistasFavoritos;
    final albumes = albumesBiblioteca;

    final elementos = <Widget>[
      if (player.descargas != null)
        _IconoRail(
          icon: Icons.download_done_rounded,
          label: 'Descargas',
          selected: view == _View.descargas,
          onTap: () => onSelectView(_View.descargas),
        ),
      _conDropDePistaEnMeGusta(
        context,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Center(
            child: Tooltip(
              message: textoFijoVisible(context, 'Canciones que te gustan'),
              child: InkWell(
                mouseCursor: WidgetStateMouseCursor.clickable,
                onTap: () => onSelectView(_View.liked),
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF450AF5), Color(0xFFC4EFD9)],
                    ),
                    borderRadius: BorderRadius.circular(6),
                    border: view == _View.liked
                        ? Border.all(color: colores.primary, width: 2)
                        : null,
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.favorite_rounded,
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      for (final pl in listas)
        _CaratulaRail(
          key: ValueKey('rail-exp-playlist-${pl.id}'),
          url: pl.art,
          nombre: pl.name,
          redonda: false,
          seleccionada: view == _View.playlist && selected?.id == pl.id,
          sonando: pl.uri == playingContextUri,
          onTap: () => onSelectPlaylist(pl),
        ),
      for (final a in artistas)
        _CaratulaRail(
          key: ValueKey('rail-exp-artista-${a.id}'),
          url: a.art ?? a.artGrande,
          nombre: a.name,
          redonda: true,
          seleccionada: view == _View.artist && artistaSeleccionado?.id == a.id,
          sonando: false,
          onTap: () => onSelectArtista(a),
        ),
      for (final al in albumes)
        _CaratulaRail(
          key: ValueKey('rail-exp-album-${al.id}'),
          url: al.art,
          nombre: al.name,
          redonda: false,
          seleccionada: view == _View.album && albumSeleccionado?.id == al.id,
          sonando: al.uri.isNotEmpty && al.uri == playingContextUri,
          onTap: () => onSelectAlbum(al),
        ),
    ];

    return Column(
      key: const ValueKey('biblioteca-colapsada-experimental'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Center(
          child: IconButton(
            tooltip: textoFijoVisible(context, 'Expandir biblioteca'),
            onPressed: onTogglePlegado,
            icon: Icon(
              Icons.view_sidebar_outlined,
              color: colores.onSurfaceVariant,
              size: 22,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 4),
            children: elementos,
          ),
        ),
      ],
    );
  }

  ListView _listaDePlaylists(BuildContext context) {
    final porId = {for (final pl in playlists) pl.id: pl};
    final enCarpeta = <String>{
      for (final c in carpetas) ...c.playlistIds,
    };
    final entradas = <_EntradaSidebar>[];
    for (final c in carpetas) {
      var cargadas = 0;
      for (final plId in c.playlistIds) {
        if (porId.containsKey(plId)) cargadas++;
      }
      entradas.add(_EntradaCarpeta(c, cargadas: cargadas));
      if (!carpetasPlegadas.contains(c.id)) {
        for (final plId in c.playlistIds) {
          final pl = porId[plId];
          if (pl != null) entradas.add(_EntradaPlaylist(pl, indentada: true));
        }
      }
    }
    for (final pl in playlists) {
      if (!enCarpeta.contains(pl.id)) {
        entradas.add(_EntradaPlaylist(pl));
      }
    }
    return ListView.builder(
      key: const PageStorageKey('playlists-de-la-biblioteca'),
      controller: scroll,
      addAutomaticKeepAlives: false,
      itemCount: entradas.length + (loading ? 1 : 0),
      itemBuilder: (context, i) {
        if (i >= entradas.length) {
          return const Padding(
            padding: EdgeInsets.all(12),
            child: Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        return switch (entradas[i]) {
          _EntradaCarpeta(:final carpeta, cargadas: final cargadas) => _CarpetaTile(
              carpeta: carpeta,
              cargadas: cargadas,
              plegada: carpetasPlegadas.contains(carpeta.id),
              onTap: () => onToggleCarpeta(carpeta.id),
              onRenombrar: () => onRenombrarCarpeta(carpeta),
              onBorrar: () => onBorrarCarpeta(carpeta),
            ),
          _EntradaPlaylist(:final playlist, indentada: final indentada) =>
            _PlaylistTile(
              playlist: playlist,
              selected: view == _View.playlist && selected?.id == playlist.id,
              playing: playlist.uri == playingContextUri,
              isPlaying: isPlaying,
              hayCarpetas: carpetas.isNotEmpty,
              indentada: indentada,
              onTap: () => onSelectPlaylist(playlist),
              onPlay: () {
                if (playlist.uri == playingContextUri) {
                  unawaited(player.togglePlay());
                } else {
                  unawaited(player.playContext(playlist.uri));
                }
              },
              onDelete: () => onDeletePlaylist(playlist),
              onMover: () => onMoverPlaylist(playlist),
            ),
        };
      },
    );
  }
}

sealed class _EntradaSidebar {}

/// Marca visual entre bloques del rail: un icono pequeño con tooltip para
/// que, comprimido, se sepa si lo de debajo son artistas o playlists.
class _SeparadorRail extends StatelessWidget {
  const _SeparadorRail({required this.icono, required this.etiqueta});

  final IconData icono;
  final String etiqueta;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 4),
      child: Tooltip(
        message: etiqueta,
        child: Column(
          children: [
            Divider(
              height: 1,
              thickness: 1,
              indent: 18,
              endIndent: 18,
              color: esquema.outlineVariant.withValues(alpha: 0.55),
            ),
            const SizedBox(height: 6),
            Icon(icono, size: 14, color: esquema.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

class _EntradaCarpeta extends _EntradaSidebar {
  _EntradaCarpeta(this.carpeta, {required this.cargadas});
  final Carpeta carpeta;

  final int cargadas;
}

class _EntradaPlaylist extends _EntradaSidebar {
  _EntradaPlaylist(this.playlist, {this.indentada = false});
  final Playlist playlist;

  final bool indentada;
}

/// `true` si el texto de un error indica que Spotify negó el acceso (403).
bool _esError403(String? err) {
  if (err == null || err.isEmpty) return false;
  return err.contains('403') || err.toLowerCase().contains('forbidden');
}

/// Aviso con el botón «Conectar sesión web» para las secciones de la
/// biblioteca que en Spotify Free solo se leen con la sesión web.
class _TarjetaConectarWeb extends StatelessWidget {
  const _TarjetaConectarWeb({
    required this.conectando,
    required this.onConectar,
    this.margen = const EdgeInsets.fromLTRB(10, 4, 10, 6),
  });

  final bool conectando;
  final VoidCallback onConectar;
  final EdgeInsets margen;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Padding(
      padding: margen,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tema.colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              T(
                'Conecta la sesión web para tu biblioteca Free',
                style: tema.textTheme.labelMedium,
              ),
              const SizedBox(height: 6),
              FilledButton.tonalIcon(
                onPressed: conectando ? null : onConectar,
                icon: conectando
                    ? const SizedBox.square(
                        dimension: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.login, size: 15),
                label: T(conectando ? 'Conectando…' : 'Conectar sesión web'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

@visibleForTesting
class ListaArtistasFavoritos extends StatefulWidget {
  const ListaArtistasFavoritos({
    super.key,
    required this.artistas,
    required this.puedeLeer,
    required this.cargando,
    required this.error,
    required this.seleccionado,
    required this.onSelect,
    required this.onReautorizar,
    required this.onReintentar,
    this.onConectarWeb,
    this.conectandoWeb = false,
  });

  final List<Artist> artistas;
  final bool puedeLeer;
  final bool cargando;
  final String? error;
  final Future<void> Function()? onConectarWeb;
  final bool conectandoWeb;
  final Artist? seleccionado;
  final void Function(Artist) onSelect;
  final Future<void> Function() onReautorizar;
  final VoidCallback onReintentar;

  @override
  State<ListaArtistasFavoritos> createState() =>
      _ListaArtistasFavoritosState();
}

class _ListaArtistasFavoritosState extends State<ListaArtistasFavoritos> {
  final Set<String> _yaVistos = {};
  var _primeraPasada = true;

  @override
  void initState() {
    super.initState();
    _yaVistos.addAll(widget.artistas.map((a) => a.id));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _primeraPasada = false;
    });
  }

  @override
  void didUpdateWidget(covariant ListaArtistasFavoritos old) {
    super.didUpdateWidget(old);
    final vivos = {for (final a in widget.artistas) a.id};
    _yaVistos.removeWhere((id) => !vivos.contains(id));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!widget.puedeLeer) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            T(
              'Inicia sesión de nuevo para sincronizar tus artistas seguidos.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () => unawaited(widget.onReautorizar()),
              child: const T('Conectar con Spotify'),
            ),
          ],
        ),
      );
    }
    if (widget.cargando && widget.artistas.isEmpty) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: LinearProgressIndicator(minHeight: 2),
      );
    }
    if (widget.error != null &&
        widget.artistas.isEmpty &&
        widget.onConectarWeb != null &&
        _esError403(widget.error)) {
      return SingleChildScrollView(
        child: _TarjetaConectarWeb(
          conectando: widget.conectandoWeb,
          onConectar: () => unawaited(widget.onConectarWeb!()),
          margen: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        ),
      );
    }
    if (widget.error != null && widget.artistas.isEmpty) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            T(
              'No se pudieron cargar tus artistas seguidos.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.error),
            ),
            const SizedBox(height: 4),
            TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: widget.onReintentar,
              child: const T('Reintentar'),
            ),
          ],
        ),
      );
    }
    if (widget.artistas.isEmpty) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: T(
          'Los artistas que sigas en Spotify aparecerán aquí.',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      );
    }

    final filas = widget.artistas;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _yaVistos.addAll(widget.artistas.map((a) => a.id));
    });

    final mueve =
        EstiloNeoFy.de(context).movimiento.seMueve && !modoRendimiento.value;
    return LayoutBuilder(
      builder: (context, cons) {
        const altoFila = 48.0;
        final tope = cons.maxHeight.isFinite ? cons.maxHeight : 240.0;
        final alto = math.min(filas.length * altoFila, tope);
        return AnimatedSize(
          duration: mueve ? kDuracionDesplegable : Duration.zero,
          curve: kCurvaDesplegable,
          alignment: Alignment.topCenter,
          child: SizedBox(
            height: alto,
            child: ListView.builder(
              padding: EdgeInsets.zero,
              itemExtent: altoFila,
              addAutomaticKeepAlives: false,
              itemCount: filas.length,
              itemBuilder: (context, i) {
                final a = filas[i];
                final url = a.art ?? a.artGrande;
                return EntradaDeLista(
                  key: ValueKey(a.id),
                  animar: !_primeraPasada && !_yaVistos.contains(a.id),
                  child: ListTile(
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    selected: widget.seleccionado?.id == a.id,
                    leading: ArtImage(
                      url: url,
                      urlGrande: a.artGrande ?? url,
                      size: 28,
                      radius: 14,
                    ),
                    title: Text(
                      a.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => widget.onSelect(a),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _CabeceraSeccion extends StatelessWidget {
  const _CabeceraSeccion({
    required this.label,
    required this.expanded,
    required this.onTap,
  });

  final String label;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      mouseCursor: WidgetStateMouseCursor.clickable,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
        child: Row(
          children: [
            Expanded(
              child: T(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            GiroConMuelle(
              abierto: expanded,
              child: Icon(
                Icons.expand_less,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.label,
    required this.expanded,
    required this.onTap,
    required this.onCreatePlaylist,
    required this.onCreateCarpeta,
    this.mostrarCrear = true,
  });

  final String label;
  final bool expanded;
  final VoidCallback onTap;
  final Future<void> Function() onCreatePlaylist;
  final Future<void> Function() onCreateCarpeta;
  final bool mostrarCrear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget cabecera(Widget disparador) => InkWell(
      mouseCursor: WidgetStateMouseCursor.clickable,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
        child: Row(
          children: [
            Expanded(
              child: T(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            disparador,
            GiroConMuelle(
              abierto: expanded,
              child: Icon(
                Icons.expand_less,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
    if (!mostrarCrear) return cabecera(const SizedBox.shrink());
    return DesplegableEnSitio(
      icono: Icons.add,
      tooltip: 'Nueva playlist o carpeta',
      colorIcono: theme.colorScheme.onSurfaceVariant,
      paddingOpciones: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      opciones: [
        OpcionEnSitio(
          icono: Icons.playlist_add,
          texto: 'Nueva playlist',
          onTap: () => unawaited(onCreatePlaylist()),
        ),
        OpcionEnSitio(
          icono: Icons.create_new_folder_outlined,
          texto: 'Nueva carpeta',
          onTap: () => unawaited(onCreateCarpeta()),
        ),
      ],
      constructor: (context, disparador) => cabecera(disparador),
    );
  }
}

class _CaratulaConPlayHover extends StatelessWidget {
  const _CaratulaConPlayHover({
    required this.child,
    required this.size,
    required this.hovered,
    required this.playing,
    required this.isPlaying,
    required this.onPlay,
  });

  final Widget child;
  final double size;
  final bool hovered;
  final bool playing;
  final bool isPlaying;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    final r = EstiloNeoFy.de(context).radioDeCaratula(size);
    final mostrarBoton = hovered && onPlay != null;
    final sinAnimar =
        modoRendimiento.value || MediaQuery.disableAnimationsOf(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(r),
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            child,
            if (onPlay != null)
              AnimatedOpacity(
                opacity: mostrarBoton ? 1 : 0,
                duration: sinAnimar
                    ? Duration.zero
                    : const Duration(milliseconds: 130),
                child: IgnorePointer(
                  ignoring: !mostrarBoton,
                  child: GestureDetector(
                    onTap: onPlay,
                    behavior: HitTestBehavior.opaque,
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: 0.48),
                      child: Center(
                        child: Icon(
                          playing && isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: size * 0.54,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _LikedLibraryTile extends StatefulWidget {
  const _LikedLibraryTile({
    required this.likes,
    required this.selected,
    required this.playing,
    required this.isPlaying,
    required this.onTap,
    required this.onPlay,
    this.fijada = true,
    this.onToggleFijar,
  });

  final LikedStore likes;
  final bool selected;
  final bool playing;
  final bool isPlaying;
  final VoidCallback onTap;
  final VoidCallback onPlay;
  final bool fijada;
  final VoidCallback? onToggleFijar;

  @override
  State<_LikedLibraryTile> createState() => _LikedLibraryTileState();
}

class _LikedLibraryTileState extends State<_LikedLibraryTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final count = widget.likes.totalBiblioteca ??
        (widget.likes.bibliotecaCompleta ? widget.likes.biblioteca.length : null);
    final subtitulo = count == null
        ? 'Playlist'
        : count == 1
        ? 'Playlist · 1 canción'
        : 'Playlist · $count canciones';
    final experimental = EstiloNeoFy.de(context).esExperimental;

    List<OpcionEnSitio> opciones() => [
      OpcionEnSitio(
        icono: Icons.play_arrow_rounded,
        texto: 'Reproducir',
        onTap: widget.onPlay,
      ),
      if (widget.onToggleFijar != null)
        OpcionEnSitio(
          icono: widget.fijada ? Icons.push_pin : Icons.push_pin_outlined,
          texto: widget.fijada
              ? 'Desfijar de Biblioteca'
              : 'Fijar en Biblioteca',
          onTap: widget.onToggleFijar!,
        ),
      OpcionEnSitio(
        icono: Icons.favorite,
        texto: 'Abrir Canciones que te gustan',
        onTap: widget.onTap,
      ),
    ];

    if (experimental) {
      return RegionContextual(
        opciones: opciones,
        child: FilaBibliotecaSpotify(
          titulo: textoFijoVisible(context, 'Canciones que te gustan'),
          subtitulo: unirTipoYDato(
            context,
            'Playlist',
            dato: count == null
                ? ''
                : count == 1
                ? '1 canción'
                : '$count canciones',
            traducirDato: true,
          ),
          seleccionada: widget.selected,
          sonando: widget.playing,
          fijada: widget.fijada,
          mostrarAltavoz: widget.playing && widget.isPlaying,
          onTap: widget.onTap,
          portada: (encima) => _CaratulaConPlayHover(
            size: 48,
            hovered: encima,
            playing: widget.playing,
            isPlaying: widget.isPlaying,
            onPlay: widget.onPlay,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFF450AF5),
                    Color(0xFF8E8EE5),
                    Color(0xFFC4EFD9),
                  ],
                ),
              ),
              child: const Icon(
                Icons.favorite_rounded,
                color: Colors.white,
                size: 22,
              ),
            ),
          ),
        ),
      );
    }

    return RegionContextual(
      opciones: opciones,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          child: Material(
            color: widget.selected
                ? colors.secondaryContainer.withValues(alpha: 0.65)
                : _hovered
                ? colors.surfaceContainerHigh
                : Colors.transparent,
            borderRadius: BorderRadius.circular(EstiloNeoFy.de(context).radio),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 2,
            ),
            selected: widget.selected,
            leading: _CaratulaConPlayHover(
              size: 48,
              hovered: _hovered,
              playing: widget.playing,
              isPlaying: widget.isPlaying,
              onPlay: widget.onPlay,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [colors.primary, colors.tertiary],
                  ),
                ),
                child: const Icon(
                  Icons.favorite_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
            ),
            title: Text(
              'Canciones que te gustan',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: widget.playing
                  ? theme.textTheme.bodyMedium?.copyWith(
                      color: colors.primary,
                      fontWeight: FontWeight.w600,
                    )
                  : theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
            ),
            subtitle: Row(
              children: [
                if (widget.fijada) ...[
                  Icon(Icons.push_pin, size: 12, color: colors.primary),
                  const SizedBox(width: 4),
                ],
                Expanded(
                  child: T(
                    subtitulo,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            onTap: widget.onTap,
          ),
        ),
      ),
      ),
    );
  }
}

class _PlaylistTile extends StatefulWidget {
  const _PlaylistTile({
    required this.playlist,
    required this.selected,
    required this.playing,
    required this.onTap,
    required this.onDelete,
    required this.onMover,
    this.isPlaying = false,
    this.onPlay,
    this.hayCarpetas = false,
    this.indentada = false,
    this.fijada = false,
    this.onToggleFijar,
  });

  final Playlist playlist;
  final bool selected;
  final bool playing;
  final bool isPlaying;
  final VoidCallback? onPlay;
  final bool hayCarpetas;
  final bool indentada;
  final bool fijada;
  final VoidCallback? onToggleFijar;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final VoidCallback onMover;

  @override
  State<_PlaylistTile> createState() => _PlaylistTileState();
}

class _PlaylistTileState extends State<_PlaylistTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final experimental = EstiloNeoFy.de(context).esExperimental;
    final lado = experimental ? 48.0 : 32.0;
    List<OpcionEnSitio> opciones() => accionesContextualesDePlaylist(
      context,
      playlist: widget.playlist,
      onPlay: widget.onPlay,
      onAbrir: widget.onTap,
      fijada: widget.fijada,
      onToggleFijar: widget.onToggleFijar,
      onMover: widget.hayCarpetas ? widget.onMover : null,
      onQuitar: widget.onDelete,
    );
    if (experimental) {
      // Como en Spotify: sin «⋯» en cada fila; el menú sale con clic derecho.
      final fila = RegionContextual(
        opciones: opciones,
        child: FilaBibliotecaSpotify(
          titulo: widget.playlist.name,
          subtitulo: unirTipoYDato(
            context,
            'Playlist',
            dato: widget.playlist.owner,
          ),
          seleccionada: widget.selected,
          sonando: widget.playing,
          fijada: widget.fijada,
          mostrarAltavoz: widget.playing && widget.isPlaying,
          onTap: widget.onTap,
          portada: (encima) => _CaratulaConPlayHover(
            size: lado,
            hovered: encima,
            playing: widget.playing,
            isPlaying: widget.isPlaying,
            onPlay: widget.onPlay,
            child: ArtImage(url: widget.playlist.art, size: lado),
          ),
        ),
      );
      if (!widget.indentada) return fila;
      return Padding(padding: const EdgeInsets.only(left: 20), child: fila);
    }
    final tile = RegionContextual(
      opciones: opciones,
      child: MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: DesplegableEnSitio(
        opciones: [
          if (widget.hayCarpetas)
            OpcionEnSitio(
              icono: Icons.drive_file_move_outlined,
              texto: 'Mover a carpeta...',
              onTap: widget.onMover,
            ),
          OpcionEnSitio(
            icono: Icons.remove_circle_outline,
            texto: 'Quitar de tu biblioteca',
            onTap: widget.onDelete,
            destructiva: true,
            confirmacion: '¿Quitar «${widget.playlist.name}» de tu biblioteca?',
            textoConfirmar: 'Quitar',
          ),
        ],
        constructor: (context, disparador) => ListTile(
          dense: true,
          selected: widget.selected,
          leading: experimental
              ? _CaratulaConPlayHover(
                  size: lado,
                  hovered: _hovered,
                  playing: widget.playing,
                  isPlaying: widget.isPlaying,
                  onPlay: widget.onPlay,
                  child: ArtImage(url: widget.playlist.art, size: lado),
                )
              : ArtImage(url: widget.playlist.art, size: lado),
          title: Text(
            widget.playlist.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: widget.playing
                ? theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  )
                : null,
          ),
          subtitle: Row(
            children: [
              if (widget.fijada) ...[
                Icon(Icons.push_pin, size: 12, color: colors.primary),
                const SizedBox(width: 4),
              ],
              Expanded(
                child: T(
                  widget.playlist.etiquetaConteo ??
                      (widget.playlist.owner.isNotEmpty
                          ? widget.playlist.owner
                          : 'Playlist'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.playing)
                Icon(Icons.volume_up, size: 16, color: theme.colorScheme.primary),
              disparador,
            ],
          ),
          onTap: widget.onTap,
        ),
      ),
      ),
    );
    if (!widget.indentada) return tile;
    return Padding(padding: const EdgeInsets.only(left: 20), child: tile);
  }
}

class _CarpetaTile extends StatelessWidget {
  const _CarpetaTile({
    required this.carpeta,
    required this.cargadas,
    required this.plegada,
    required this.onTap,
    required this.onRenombrar,
    required this.onBorrar,
  });

  final Carpeta carpeta;

  final int cargadas;
  final bool plegada;
  final VoidCallback onTap;
  final VoidCallback onRenombrar;
  final VoidCallback onBorrar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = carpeta.playlistIds.length;
    final subtitulo = cargadas == total
        ? '$total playlists'
        : '$cargadas de $total playlists';
    List<OpcionEnSitio> opciones() => [
      OpcionEnSitio(
        icono: Icons.edit_outlined,
        texto: 'Renombrar',
        onTap: onRenombrar,
      ),
      OpcionEnSitio(
        icono: Icons.delete_outline,
        texto: 'Eliminar carpeta',
        onTap: onBorrar,
        destructiva: true,
        confirmacion:
            '«${carpeta.nombre}» desaparece, pero sus playlists vuelven a la lista.',
        textoConfirmar: 'Eliminar',
      ),
    ];
    if (EstiloNeoFy.de(context).esExperimental) {
      final colores = theme.colorScheme;
      return RegionContextual(
        opciones: opciones,
        child: FilaBibliotecaSpotify(
          titulo: carpeta.nombre,
          subtitulo: textoFijoVisible(context, subtitulo),
          onTap: onTap,
          portada: (_) => DecoratedBox(
            decoration: BoxDecoration(
              color: colores.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(4),
            ),
            child: SizedBox.square(
              dimension: 48,
              child: Icon(
                plegada ? Icons.folder_outlined : Icons.folder_open_outlined,
                size: 24,
                color: colores.onSurfaceVariant,
              ),
            ),
          ),
          derecha: Padding(
            padding: const EdgeInsets.only(left: 8, right: 4),
            child: Icon(
              plegada ? Icons.chevron_right_rounded : Icons.expand_more_rounded,
              size: 18,
              color: colores.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    return RegionContextual(
      opciones: opciones,
      child: DesplegableEnSitio(
      opciones: opciones(),
      constructor: (context, disparador) => ListTile(
        dense: true,
        selected: false,
        leading: Icon(
          plegada ? Icons.folder : Icons.folder_open,
          size: 20,
          color: theme.colorScheme.primary,
        ),
        title: Text(
          carpeta.nombre,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium
              ?.copyWith(fontWeight: FontWeight.w600),
        ),
        subtitle: T(
          subtitulo,
          style: theme.textTheme.bodySmall,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              plegada ? Icons.expand_more : Icons.expand_less,
              size: 16,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            disparador,
          ],
        ),
        onTap: onTap,
      ),
      ),
    );
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (!EstiloNeoFy.de(context).navegacionEnPildora) {
      return ListTile(
        dense: true,
        selected: selected,
        leading: Icon(icon, size: 20),
        title: T(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        onTap: onTap,
      );
    }

    final esquema = Theme.of(context).colorScheme;
    final tinta =
        selected ? esquema.onSecondaryContainer : esquema.onSurfaceVariant;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Pulsable(
        escalaPulsada: 0.98,
        child: PildoraDeNavegacion(
          seleccionado: selected,
          color: esquema.secondaryContainer,
          child: Material(
            color: Colors.transparent,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              mouseCursor: WidgetStateMouseCursor.clickable,
              onTap: onTap,
              customBorder: const StadiumBorder(),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                child: Row(
                  children: [
                    Icon(icon, size: 20, color: tinta),
                    const SizedBox(width: 12),
                    Expanded(
                      child: T(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                              color: tinta,
                              fontWeight:
                                  selected ? FontWeight.w600 : FontWeight.w500,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Destino del rail plegado: el indicador en píldora de Material 3 con el
/// icono centrado y el nombre en el tooltip.
class _IconoRail extends StatelessWidget {
  const _IconoRail({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final enPildora = EstiloNeoFy.de(context).navegacionEnPildora;
    final tinta = selected
        ? (enPildora ? esquema.onSecondaryContainer : esquema.primary)
        : esquema.onSurfaceVariant;

    final indicador = SizedBox(
      width: 56,
      height: 32,
      child: enPildora
          ? PildoraDeNavegacion(
              seleccionado: selected,
              color: esquema.secondaryContainer,
              child: Center(child: Icon(icon, size: 20, color: tinta)),
            )
          : AnimatedContainer(
              duration: duracionNeoFy(context, kDuracionFeedback),
              curve: kCurvaNeoFy,
              decoration: BoxDecoration(
                color: selected
                    ? esquema.secondaryContainer
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Center(child: Icon(icon, size: 20, color: tinta)),
            ),
    );

    return Tooltip(
      message: label,
      child: Pulsable(
        escalaPulsada: 0.96,
        child: InkWell(
          mouseCursor: WidgetStateMouseCursor.clickable,
          onTap: onTap,
          customBorder: const StadiumBorder(),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Center(child: indicador),
          ),
        ),
      ),
    );
  }
}

/// Carátula de artista (redonda) o playlist (cuadrada) en el rail plegado,
/// con la convención de Spotify para distinguirlas de un vistazo.
class _CaratulaRail extends StatelessWidget {
  const _CaratulaRail({
    super.key,
    required this.url,
    required this.nombre,
    required this.redonda,
    required this.seleccionada,
    required this.sonando,
    required this.onTap,
  });

  final String? url;
  final String nombre;
  final bool redonda;
  final bool seleccionada;
  final bool sonando;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final estilo = EstiloNeoFy.de(context);

    return Tooltip(
      message: redonda ? 'Artista · $nombre' : 'Playlist · $nombre',
      child: Pulsable(
        escalaPulsada: 0.96,
        child: InkWell(
          mouseCursor: WidgetStateMouseCursor.clickable,
          onTap: onTap,
          customBorder: const StadiumBorder(),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Center(
              child: AnimatedContainer(
                duration: duracionNeoFy(context, kDuracionFeedback),
                curve: kCurvaNeoFy,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: seleccionada
                      ? esquema.secondaryContainer
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(
                      redonda ? 28 : estilo.radio + 4),
                ),
                child: Stack(
                  children: [
                    ArtImage(
                      url: url,
                      size: 40,
                      radius: redonda ? 20 : estilo.radioDeCaratula(40),
                    ),
                    if (sonando)
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: esquema.surface,
                            shape: BoxShape.circle,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(2),
                            child: Icon(Icons.volume_up,
                                size: 12, color: esquema.primary),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SeparadorRedimensionable extends StatefulWidget {
  const _SeparadorRedimensionable({
    super.key,
    required this.ancho,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
    required this.onDoubleTap,
    this.lineaVisible = false,
  });

  final double ancho;
  final VoidCallback onDragStart;
  final void Function(double deltaX) onDragUpdate;
  final VoidCallback onDragEnd;
  final VoidCallback onDoubleTap;
  final bool lineaVisible;

  @override
  State<_SeparadorRedimensionable> createState() =>
      _SeparadorRedimensionableState();
}

class _SeparadorRedimensionableState extends State<_SeparadorRedimensionable> {
  bool _encima = false;
  bool _arrastrando = false;

  @override
  Widget build(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    final activo = _encima || _arrastrando;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _encima = true),
      onExit: (_) => setState(() => _encima = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) {
          setState(() => _arrastrando = true);
          widget.onDragStart();
        },
        onHorizontalDragUpdate: (d) => widget.onDragUpdate(d.delta.dx),
        onHorizontalDragEnd: (_) {
          setState(() => _arrastrando = false);
          widget.onDragEnd();
        },
        onHorizontalDragCancel: () {
          setState(() => _arrastrando = false);
          widget.onDragEnd();
        },
        onDoubleTap: widget.onDoubleTap,
        child: SizedBox(
          width: widget.ancho,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: activo ? 3 : (widget.lineaVisible ? 1 : 0),
              margin: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                color: activo
                    ? colores.primary.withValues(alpha: 0.75)
                    : (widget.lineaVisible
                        ? colores.outlineVariant
                        : Colors.transparent),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ChipFiltroBiblioteca extends StatelessWidget {
  const _ChipFiltroBiblioteca({
    required this.etiqueta,
    required this.activo,
    required this.onTap,
  });

  final String etiqueta;
  final bool activo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    if (EstiloNeoFy.de(context).esExperimental) {
      // Como en Spotify: 32 px de alto en una sola fila, activo invertido
      // (blanco con texto negro) y los demás sobre un velo blanco suave.
      return SizedBox(
        height: 32,
        child: Material(
          color: activo
              ? colores.onSurface
              : colores.onSurface.withValues(alpha: 0.07),
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            mouseCursor: WidgetStateMouseCursor.clickable,
            onTap: onTap,
            hoverColor: activo
                ? Colors.transparent
                : colores.onSurface.withValues(alpha: 0.05),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: T(
                  etiqueta,
                  maxLines: 1,
                  softWrap: false,
                  style: tema.textTheme.bodyMedium?.copyWith(
                    fontSize: 14,
                    color: activo ? colores.surface : colores.onSurface,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return SizedBox(
      height: 28,
      child: Material(
        color: activo ? colores.secondaryContainer : colores.surfaceContainerHigh,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: WidgetStateMouseCursor.clickable,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: T(
                etiqueta,
                maxLines: 1,
                softWrap: false,
                style: tema.textTheme.labelSmall?.copyWith(
                  color: activo ? colores.onSecondaryContainer : colores.onSurface,
                  fontWeight: activo ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

sealed class _EntradaBib {
  const _EntradaBib({required this.fijada});
  final bool fijada;

  String get titulo;
  String get subtitulo;
  String get creador;
  String get tipoCorto;
}

class _BibLiked extends _EntradaBib {
  const _BibLiked() : super(fijada: true);

  @override
  String get titulo => 'Canciones que te gustan';

  @override
  String get subtitulo => 'Playlist';

  @override
  String get creador => '';

  @override
  String get tipoCorto => 'Playlist';
}

class _BibPodcasts extends _EntradaBib {
  const _BibPodcasts() : super(fijada: false);

  @override
  String get titulo => 'Pódcasts';

  @override
  String get subtitulo => 'Programas y episodios';

  @override
  String get creador => '';

  @override
  String get tipoCorto => 'Pódcasts';
}

class _BibCarpeta extends _EntradaBib {
  const _BibCarpeta(this.carpeta, {required this.cargadas})
      : super(fijada: false);

  final Carpeta carpeta;
  final int cargadas;

  @override
  String get titulo => carpeta.nombre;

  @override
  String get subtitulo => '${carpeta.playlistIds.length} playlists';

  @override
  String get creador => '';

  @override
  String get tipoCorto => 'Carpeta';
}

class _BibPlaylist extends _EntradaBib {
  const _BibPlaylist(
    this.playlist, {
    this.indentada = false,
    super.fijada = false,
  });

  final Playlist playlist;
  final bool indentada;

  @override
  String get titulo => playlist.name;

  @override
  String get subtitulo => playlist.owner.isNotEmpty
      ? 'Playlist · ${playlist.owner}'
      : 'Playlist';

  @override
  String get creador => playlist.owner;

  @override
  String get tipoCorto => 'Playlist';
}

class _BibArtista extends _EntradaBib {
  const _BibArtista(this.artista, {super.fijada = false});

  final Artist artista;

  @override
  String get titulo => artista.name;

  @override
  String get subtitulo => 'Artista';

  @override
  String get creador => artista.name;

  @override
  String get tipoCorto => 'Artista';
}

class _BibAlbum extends _EntradaBib {
  const _BibAlbum(this.album, {super.fijada = false});

  final Album album;

  @override
  String get titulo => album.name;

  @override
  String get subtitulo =>
      album.artists.isNotEmpty ? 'Álbum · ${album.artists}' : 'Álbum';

  @override
  String get creador => album.artists;

  @override
  String get tipoCorto => 'Álbum';
}

class _ArtistaBibliotecaTile extends StatelessWidget {
  const _ArtistaBibliotecaTile({
    required this.artista,
    required this.selected,
    required this.fijado,
    required this.onTap,
    required this.onToggleFijar,
  });

  final Artist artista;
  final bool selected;
  final bool fijado;
  final VoidCallback onTap;
  final VoidCallback onToggleFijar;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    if (EstiloNeoFy.de(context).esExperimental) {
      return RegionContextual(
        opciones: () => accionesContextualesDeArtista(
          context,
          artist: artista,
          onAbrir: onTap,
          fijado: fijado,
          onToggleFijar: onToggleFijar,
        ),
        child: FilaBibliotecaSpotify(
          titulo: artista.name,
          subtitulo: unirTipoYDato(context, 'Artista'),
          seleccionada: selected,
          fijada: fijado,
          onTap: onTap,
          portada: (_) => ArtImage(
            url: artista.art ?? artista.artGrande,
            size: 48,
            radius: 24,
          ),
        ),
      );
    }
    return RegionContextual(
      opciones: () => accionesContextualesDeArtista(
        context,
        artist: artista,
        onAbrir: onTap,
        fijado: fijado,
        onToggleFijar: onToggleFijar,
      ),
      child: ListTile(
        dense: true,
        selected: selected,
        leading: ArtImage(
          url: artista.art ?? artista.artGrande,
          size: 48,
          radius: 24,
        ),
        title: Text(
          artista.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Row(
          children: [
            if (fijado) ...[
              Icon(Icons.push_pin, size: 12, color: colores.primary),
              const SizedBox(width: 4),
            ],
            Expanded(
              child: T(
                'Artista',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tema.textTheme.bodySmall,
              ),
            ),
          ],
        ),
        onTap: onTap,
      ),
    );
  }
}

class _AlbumBibliotecaTile extends StatefulWidget {
  const _AlbumBibliotecaTile({
    required this.album,
    required this.selected,
    required this.playing,
    required this.isPlaying,
    required this.fijado,
    required this.onTap,
    required this.onPlay,
    required this.onToggleFijar,
  });

  final Album album;
  final bool selected;
  final bool playing;
  final bool isPlaying;
  final bool fijado;
  final VoidCallback onTap;
  final VoidCallback? onPlay;
  final VoidCallback onToggleFijar;

  @override
  State<_AlbumBibliotecaTile> createState() => _AlbumBibliotecaTileState();
}

class _AlbumBibliotecaTileState extends State<_AlbumBibliotecaTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    List<OpcionEnSitio> opciones() => accionesContextualesDeAlbum(
      context,
      album: widget.album,
      onPlay: widget.onPlay,
      onAbrir: widget.onTap,
      fijado: widget.fijado,
      onToggleFijar: widget.onToggleFijar,
    );
    if (EstiloNeoFy.de(context).esExperimental) {
      return RegionContextual(
        opciones: opciones,
        child: FilaBibliotecaSpotify(
          titulo: widget.album.name,
          subtitulo: unirTipoYDato(
            context,
            'Álbum',
            dato: widget.album.artists,
          ),
          seleccionada: widget.selected,
          sonando: widget.playing,
          fijada: widget.fijado,
          mostrarAltavoz: widget.playing && widget.isPlaying,
          onTap: widget.onTap,
          portada: (encima) => _CaratulaConPlayHover(
            size: 48,
            hovered: encima,
            playing: widget.playing,
            isPlaying: widget.isPlaying,
            onPlay: widget.onPlay,
            child: ArtImage(url: widget.album.art, size: 48),
          ),
        ),
      );
    }
    return RegionContextual(
      opciones: opciones,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: ListTile(
          dense: true,
          selected: widget.selected,
          leading: _CaratulaConPlayHover(
            size: 48,
            hovered: _hovered,
            playing: widget.playing,
            isPlaying: widget.isPlaying,
            onPlay: widget.onPlay,
            child: ArtImage(url: widget.album.art, size: 48),
          ),
          title: Text(
            widget.album.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: widget.playing
                ? tema.textTheme.bodyMedium?.copyWith(
                    color: colores.primary,
                    fontWeight: FontWeight.w600,
                  )
                : null,
          ),
          subtitle: Row(
            children: [
              if (widget.fijado) ...[
                Icon(Icons.push_pin, size: 12, color: colores.primary),
                const SizedBox(width: 4),
              ],
              Expanded(
                child: T(
                  widget.album.artists.isNotEmpty
                      ? 'Álbum · ${widget.album.artists}'
                      : 'Álbum',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tema.textTheme.bodySmall,
                ),
              ),
            ],
          ),
          trailing: widget.playing
              ? Icon(Icons.volume_up, size: 16, color: colores.primary)
              : null,
          onTap: widget.onTap,
        ),
      ),
    );
  }
}

/// Botón que abre un menú propio anclado a sí mismo (sustituye a los
/// PopupMenuButton de Material).
class _BotonMenuNeoFy<V> extends StatelessWidget {
  const _BotonMenuNeoFy({
    super.key,
    required this.entradas,
    required this.onElegir,
    required this.child,
    this.tooltip,
    this.ancho = 240,
    this.mostrarIconos = false,
  });

  final List<EntradaMenuNeoFy<V>> entradas;
  final ValueChanged<V> onElegir;
  final Widget child;
  final String? tooltip;
  final double ancho;
  final bool mostrarIconos;

  Future<void> _abrir(BuildContext context) async {
    final v = await mostrarMenuDesde<V>(
      context,
      entradas: entradas,
      ancho: ancho,
      mostrarIconos: mostrarIconos,
    );
    if (v != null) onElegir(v);
  }

  @override
  Widget build(BuildContext context) {
    final boton = InkWell(
      mouseCursor: WidgetStateMouseCursor.clickable,
      borderRadius: BorderRadius.circular(16),
      onTap: () => unawaited(_abrir(context)),
      child: child,
    );
    final mensaje = tooltip;
    if (mensaje == null) return boton;
    return Tooltip(message: textoFijoVisible(context, mensaje), child: boton);
  }
}
