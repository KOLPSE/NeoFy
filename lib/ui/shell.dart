import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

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
import '../core/yt_auth.dart';
import 'album_screen.dart';
import 'art_image.dart';
import 'conectar_youtube.dart';
import 'cristal.dart';
import 'desplegable_en_sitio.dart';
import 'movimiento.dart';
import 'artist_screen.dart';
import 'home_screen.dart';
import 'liked_screen.dart';
import 'lyrics_view.dart';
import 'now_playing_bar.dart';
import 'idioma_dialog.dart';
import 'settings_dialog.dart';
import 'temas_dialog.dart';
import 'transiciones_ajustes.dart';
import 'playlist_screen.dart';
import 'podcast_screen.dart';
import 'queue_screen.dart';
import 'right_sidebar.dart';
import 'search_screen.dart';
import 'texto_traducido.dart';

enum _View {
  home,
  search,
  queue,
  liked,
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
    required this.ytAuth,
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

  final YtAuth ytAuth;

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
  bool _colaAbierta = false;
  bool _letraAbierta = false;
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

  int _offset = 0;
  late Listenable _escuchaSidebar;

  @override
  void initState() {
    super.initState();
    _escuchaSidebar = Listenable.merge([
      widget.carpetas,
      widget.favoritos,
      widget.settings,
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
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.carpetas != widget.carpetas ||
        oldWidget.favoritos != widget.favoritos ||
        oldWidget.settings != widget.settings) {
      _escuchaSidebar = Listenable.merge([
        widget.carpetas,
        widget.favoritos,
        widget.settings,
      ]);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _busqueda.dispose();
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
    _view = ruta.view;
    _selected = ruta.playlist;
    _artista = ruta.artist;
    _album = ruta.album;
    _artistaOrigenAlbum = ruta.albumOrigin;
    _podcast = ruta.podcast;
    _letraAbierta = false;
    _sidebarDerechoExpandido = false;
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
    if (_ruta == ruta && !_letraAbierta) return;
    setState(() {
      if (_ruta != ruta) {
        _historial.add(_ruta);
        if (_historial.length > 30) {
          _historial.removeRange(0, _historial.length - 30);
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
    setState(() => _loading = true);
    try {
      final page = await widget.api.myPlaylists(limit: 50, offset: _offset);
      if (!mounted) return;
      setState(() {
        _playlists.addAll(page.items);
        _offset += page.rawCount;
        _hasMore = page.hasMore;
        _error = null;
      });
      widget.followed.seedFollowed(page.items.map((p) => p.id));
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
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
    return showDialogTraducido<String>(
      context: context,
      builder: (context) => _DialogoNombre(
        titulo: titulo,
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
    final elegida = await showDialogTraducido<String>(
      context: context,
      builder: (context) {
        final carpetas = widget.carpetas.carpetas;
        final actual = widget.carpetas.carpetaDe(pl.id);
        return SimpleDialog(
          title: T('Mover a carpeta'),
          children: [
            for (final c in carpetas)
              SimpleDialogOption(
                onPressed: () => Navigator.of(context).pop(c.id),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(c.nombre,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    if (c.id == actual?.id)
                      const Icon(Icons.check, size: 18),
                  ],
                ),
              ),
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(fuera),
              child: Row(
                children: [
                  const Expanded(child: T('Fuera de cualquier carpeta')),
                  if (actual == null) const Icon(Icons.check, size: 18),
                ],
              ),
            ),
          ],
        );
      },
    );
    if (elegida == null) return;
    await widget.carpetas.moverPlaylist(pl.id, elegida == fuera ? null : elegida);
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

  Widget _scaffold(BuildContext context) {
    final estilo = EstiloNeoFy.de(context);
    final hayCristal = estilo.hayCristal;
    final nocturno = estilo.usaInterfazNocturna;
    final colores = Theme.of(context).colorScheme;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if ((event.buttons & kBackMouseButton) != 0) {
          if (_historial.isNotEmpty) _recorrer(_historial, _adelante);
        } else if ((event.buttons & kForwardMouseButton) != 0) {
          if (_adelante.isNotEmpty) _recorrer(_adelante, _historial);
        }
      },
      child: Scaffold(
        body: Column(
          children: [
            if (nocturno) _barraSuperior(context),
            Expanded(
              child: AnimatedBuilder(
                animation: widget.settings,
                builder: (context, _) => LayoutBuilder(
                  builder: (context, constraints) {
                  final enColumna = constraints.maxWidth >= 980;
                  final enModoCola = _colaAbierta;
                  final expandido = _sidebarDerechoExpandido;
                  final plegado = expandido
                      ? true
                      : enColumna
                      ? (widget.settings.sidebarDerechoPlegado && !enModoCola)
                      : (!enModoCola && !_sidebarDerechoAbiertoEnEstrecho);
                  final flotandoEnEstrecho = !enColumna && !plegado && !expandido;

                  final izqPlegado = widget.settings.sidebarPlegado;
                  final derVisibleEnColumna = !expandido && !flotandoEnEstrecho;
                  final derExpandido = derVisibleEnColumna && !plegado;

                  final anchoIzqDefecto = nocturno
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

                  final contenido = Padding(
                    padding: nocturno
                        ? const EdgeInsets.fromLTRB(8, 4, 8, 6)
                        : EdgeInsets.zero,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _panelLateral(
                          hayCristal,
                          AnimatedBuilder(
                            animation: _escuchaSidebar,
                            builder: (context, _) => _EscuchaReproductor(
                              player: widget.player,
                              builder: (context, playingContextUri, sinPremium) =>
                                  _Sidebar(
                                    playlists: _playlists,
                                    carpetas: widget.carpetas.carpetas,
                                    carpetasPlegadas: _carpetasPlegadas,
                                    scroll: _scroll,
                                    loading: _loading,
                                    error: _error,
                                    view: _view,
                                    selected: _selected,
                                    expanded: _playlistsExpanded,
                                    artistasFavoritos: widget.favoritos.artistas,
                                    artistasPuedeLeer: widget.favoritos.canRead,
                                    artistasCargando: widget.favoritos.cargando,
                                    artistasError: widget.favoritos.error,
                                    onReautorizarArtistas: widget.onReauth,
                                    onReintentarArtistas: () => unawaited(
                                      widget.favoritos.cargar(forzar: true),
                                    ),
                                    artistasExpanded: _artistasExpanded,
                                    artistaSeleccionado: _view == _View.artist
                                        ? _artista
                                        : null,
                                    playingContextUri: playingContextUri,
                                    player: widget.player,
                                    plegado: izqPlegado,
                                    anchoExpandidoPersonalizado: anchoIzqEfectivo,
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
                                    ytAuth: widget.ytAuth,
                                    sinPremium: sinPremium,
                                  ),
                            ),
                          ),
                        ),
                        if (!izqPlegado)
                          _SeparadorRedimensionable(
                            key: const ValueKey('separador-sidebar-izq'),
                            ancho: nocturno ? 8 : 6,
                            lineaVisible: !nocturno && !hayCristal,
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
                        else if (nocturno)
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
                                      estilo.radio,
                                    ),
                                  )
                                : null,
                            clipBehavior: nocturno ? Clip.antiAlias : Clip.none,
                            child: expandido
                                ? _panelDerecho(
                                    plegado: false,
                                    expandido: true,
                                    enColumna: enColumna,
                                    anchoCompacto: anchoDerEfectivo,
                                  )
                                : _letraAbierta && nocturno
                                ? ValueListenableBuilder<String?>(
                                    valueListenable: widget.player.currentUri,
                                    builder: (context, _, _) {
                                      final track = widget.player.state.track;
                                      if (track == null || track.isEpisode) {
                                        return Center(
                                          child: TextButton(
                                            onPressed: _cerrarLetra,
                                            child: const T('Volver al contenido'),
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
                          ),
                        ),
                        if (derVisibleEnColumna) ...[
                          if (derExpandido)
                            _SeparadorRedimensionable(
                              key: const ValueKey('separador-sidebar-der'),
                              ancho: nocturno ? 8 : 6,
                              lineaVisible: !nocturno && !hayCristal,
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
                          else if (nocturno)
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
                  );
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
                              curve: Curves.easeOutCubic,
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
            ),
            if (!hayCristal && !nocturno) const Divider(height: 1),
            _panelInferior(
              hayCristal,
              NowPlayingBar(
                player: widget.player,
                librespot: widget.librespot,
                likes: widget.likes,
                home: widget.home,
                onAbrirArtista: _abrirArtista,
                colaAbierta: _colaAbierta,
                letraAbierta: _letraAbierta,
                onCola: nocturno ? _alternarCola : null,
                onLetra: nocturno
                    ? () => setState(() => _letraAbierta = !_letraAbierta)
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Duration _duracionPanel(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 210);

  void _alternarCola() => setState(() {
    _colaAbierta = !_colaAbierta;
    if (_colaAbierta) {
      _sidebarDerechoExpandido = false;
    }
  });

  void _cerrarLetra() => setState(() => _letraAbierta = false);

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
          settings: widget.settings,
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
        padding: const EdgeInsets.fromLTRB(18, 6, 12, 6),
        child: Row(
          children: [
            Image.asset(
              'assets/neofy.png',
              width: 24,
              height: 24,
              cacheWidth: (24 * MediaQuery.devicePixelRatioOf(context)).round(),
              cacheHeight: (24 * MediaQuery.devicePixelRatioOf(context)).round(),
              excludeFromSemantics: true,
            ),
            const SizedBox(width: 8),
            ValueListenableBuilder<bool>(
              valueListenable: modoPreview,
              builder: (context, enPreview, _) => Text(
                nombreVentanaNeoFy(preview: enPreview),
                style: tema.textTheme.titleLarge,
              ),
            ),
            const SizedBox(width: 20),
            IconButton(
              tooltip: 'Atrás',
              onPressed: _historial.isEmpty
                  ? null
                  : () => _recorrer(_historial, _adelante),
              icon: const Icon(Icons.arrow_back),
            ),
            IconButton(
              tooltip: 'Adelante',
              onPressed: _adelante.isEmpty
                  ? null
                  : () => _recorrer(_adelante, _historial),
              icon: const Icon(Icons.arrow_forward),
            ),
            IconButton(
              tooltip: 'Inicio',
              isSelected: _view == _View.home && !_letraAbierta,
              onPressed: () => _navegar(_View.home),
              icon: const Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded, color: colores.primary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Align(
                alignment: Alignment.center,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _busqueda,
                    builder: (context, value, _) => TextField(
                      controller: _busqueda,
                      focusNode: _focoBusqueda,
                      onTap: () {
                        if (_view != _View.podcasts) _navegar(_View.search);
                        if (_letraAbierta) _cerrarLetra();
                      },
                      onChanged: (_) {
                        if (_view != _View.podcasts) _navegar(_View.search);
                      },
                      decoration: InputDecoration(
                        hintText: 'Buscar música y pódcasts',
                        isDense: true,
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: value.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Borrar búsqueda',
                                onPressed: _busqueda.clear,
                                icon: const Icon(Icons.clear),
                              ),
                        filled: true,
                        fillColor: colores.surfaceContainerHigh,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            _menuCuenta(),
          ],
        ),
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
              borderRadius: BorderRadius.circular(estilo.radio),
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
        return _SelectorDeReproductor<(bool, bool, bool)>(
          player: widget.player,
          selector: (p) => (
            p.premiumChecked,
            p.isPremium,
            p.libre != null,
          ),
          builder: (context, datos) {
            final (premiumChecked, isPremium, enLibre) = datos;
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
                if (premiumChecked && !isPremium)
                  ConectarYouTubeMusic(auth: widget.ytAuth),
                if (!enLibre)
                  CalidadDeAudio(
                    settings: widget.settings,
                    onReiniciar: widget.onReiniciarAudio,
                  ),
                ConfiguracionDeTransiciones(settings: widget.settings),
                ReiniciarAudioDeNeoFy(onReiniciar: widget.onReiniciarAudio),
              ],
            );
          },
        );
      case _View.account:
        return _cuenta();
      case _View.home:
        return HomeScreen(
          home: widget.home,
          player: widget.player,
          likes: widget.likes,
          onReauth: widget.onReauth,
          onAbrirArtista: _abrirArtista,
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
          autofocus: !nocturno,
          busquedaGlobal: nocturno ? _busqueda : null,
          filtroInicial: _view == _View.podcasts ? SearchFilter.podcasts : null,
          onAbrirPodcast: (podcast) =>
              _navegar(_View.podcast, podcast: podcast),
          onAbrirPlaylist: (pl) => _navegar(_View.playlist, playlist: pl),
          onAbrirArtista: _abrirArtista,
          onCambioSeguimiento: _alCambiarSeguimiento,
        );
      case _View.queue:
        return QueueScreen(
          api: widget.api,
          player: widget.player,
          likes: widget.likes,
          settings: widget.settings,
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
      case _View.liked:
        return LikedScreen(
          api: widget.api,
          auth: widget.auth,
          player: widget.player,
          playlists: _playlists,
          likes: widget.likes,
          onReauth: widget.onReauth,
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
    final movimiento = EstiloNeoFy.de(context).movimiento;
    if (!movimiento.seMueve ||
        modoRendimiento.value ||
        MediaQuery.disableAnimationsOf(context)) {
      _ancho.value = _destino;
      return;
    }
    unawaited(
      _ancho.animateTo(
        _destino,
        duration: widget.cabecera == null
            ? kDuracionDesplegable
            : Duration(milliseconds: widget.plegado ? 170 : 220),
        curve: widget.cabecera == null ? kCurvaDesplegable : Curves.easeOutCubic,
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

class _DialogoNombre extends StatefulWidget {
  const _DialogoNombre({
    required this.titulo,
    required this.etiqueta,
    required this.boton,
    required this.pista,
    required this.inicial,
  });

  final String titulo;
  final String etiqueta;
  final String boton;
  final String pista;
  final String inicial;

  @override
  State<_DialogoNombre> createState() => _DialogoNombreState();
}

class _DialogoNombreState extends State<_DialogoNombre> {
  late final TextEditingController _controlador =
      TextEditingController(text: widget.inicial);

  @override
  void dispose() {
    _controlador.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: T(widget.titulo),
      content: TextField(
        controller: _controlador,
        autofocus: true,
        decoration: InputDecoration(
          labelText: widget.etiqueta,
          hintText: widget.pista,
        ),
        onSubmitted: (v) => Navigator.of(context).pop(v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: T('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controlador.text),
          child: T(widget.boton),
        ),
      ],
    );
  }
}

/// El sondeo del reproductor avisa cada pocos segundos. El sidebar solo
/// necesita el contexto que está sonando y si hay que mostrar YouTube.
class _EscuchaReproductor extends StatefulWidget {
  const _EscuchaReproductor({
    required this.player,
    required this.builder,
  });

  final PlayerController player;
  final Widget Function(
    BuildContext context,
    String? playingContextUri,
    bool sinPremium,
  ) builder;

  @override
  State<_EscuchaReproductor> createState() => _EscuchaReproductorState();
}

class _EscuchaReproductorState extends State<_EscuchaReproductor> {
  String? _uri;
  bool _sinPremium = false;

  @override
  void initState() {
    super.initState();
    _leer();
    widget.player.addListener(_alReproductor);
  }

  @override
  void didUpdateWidget(_EscuchaReproductor old) {
    super.didUpdateWidget(old);
    if (old.player != widget.player) {
      old.player.removeListener(_alReproductor);
      widget.player.addListener(_alReproductor);
      _alReproductor();
    }
  }

  @override
  void dispose() {
    widget.player.removeListener(_alReproductor);
    super.dispose();
  }

  void _leer() {
    _uri = widget.player.state.contextUri;
    _sinPremium =
        widget.player.premiumChecked && !widget.player.isPremium;
  }

  void _alReproductor() {
    final uri = widget.player.state.contextUri;
    final sin = widget.player.premiumChecked && !widget.player.isPremium;
    if (uri == _uri && sin == _sinPremium) return;
    _uri = uri;
    _sinPremium = sin;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _uri, _sinPremium);
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.playlists,
    required this.carpetas,
    required this.carpetasPlegadas,
    required this.scroll,
    required this.loading,
    required this.error,
    required this.view,
    required this.selected,
    required this.expanded,
    required this.artistasFavoritos,
    required this.artistasPuedeLeer,
    required this.artistasCargando,
    required this.artistasError,
    required this.onReautorizarArtistas,
    required this.onReintentarArtistas,
    required this.artistasExpanded,
    required this.artistaSeleccionado,
    required this.playingContextUri,
    required this.player,
    required this.plegado,
    required this.anchoExpandidoPersonalizado,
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
    required this.ytAuth,
    required this.sinPremium,
  });

  static const double anchoExpandido = 244;
  static const double anchoRail = 72;

  final List<Playlist> playlists;
  final List<Carpeta> carpetas;
  final Set<String> carpetasPlegadas;
  final ScrollController scroll;
  final bool loading;
  final String? error;
  final _View view;
  final Playlist? selected;
  final bool expanded;
  final List<Artist> artistasFavoritos;
  final bool artistasPuedeLeer;
  final bool artistasCargando;
  final String? artistasError;
  final Future<void> Function() onReautorizarArtistas;
  final VoidCallback onReintentarArtistas;
  final bool artistasExpanded;
  final Artist? artistaSeleccionado;
  final String? playingContextUri;
  final PlayerController player;
  final bool plegado;
  final double anchoExpandidoPersonalizado;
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
  final YtAuth ytAuth;

  final bool sinPremium;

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
    return SizedBox(
      height: 60,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: LayoutBuilder(
          builder: (context, espacio) => Row(
            children: [
              Semantics(
                expanded: !plegado,
                child: IconButton.filledTonal(
                  tooltip: plegado
                      ? 'Expandir barra lateral'
                      : 'Contraer barra lateral',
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
                    padding: const EdgeInsetsDirectional.only(start: 12),
                    child: Opacity(
                      opacity: ((espacio.maxWidth - 44) / 80).clamp(0.0, 1.0),
                      child: T(
                        'Biblioteca',
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        style: tema.textTheme.titleMedium,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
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
          if (sinPremium) ConectarYouTubeMusic(auth: ytAuth),
          ConfiguracionDeTransiciones(settings: settings),
          ReiniciarAudioDeNeoFy(onReiniciar: onReiniciarAudio),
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
    final nocturno = EstiloNeoFy.de(context).usaInterfazNocturna;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!nocturno)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 16, 8, 8),
            child: Tooltip(
              message: 'Contraer barra lateral',
              child: Pulsable(
                escalaSobre: 1.03,
                escalaPulsada: 0.96,
                child: InkWell(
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
        // Un único hijo flexible en todo el Column. Antes había dos
        // hermanos flex (artistas y playlists) y el reparto los partía a
        // medias: el de artistas, al ser `loose`, devolvía la mitad que no
        // usaba y ese sobrante no lo recuperaba nadie. Ese era el hueco que
        // dejaba Ajustes y Salir colgando a media altura.
        Expanded(child: _zonaDeListas(context)),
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
                child: _ListaArtistasFavoritos(
                  artistas: artistasFavoritos,
                  puedeLeer: artistasPuedeLeer,
                  cargando: artistasCargando,
                  error: artistasError,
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
            ),
            Expanded(
              child: Plegable(
                abierto: expanded,
                recorteDirecto: EstiloNeoFy.de(context).usaInterfazNocturna,
                contenidoAbierto: error != null && playlists.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(error!,
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: theme.colorScheme.error)),
                      )
                    : _listaDePlaylists(context),
                contenidoCerrado: playing == null
                    ? const SizedBox.shrink()
                    : _PlaylistTile(
                        playlist: playing,
                        selected: view == _View.playlist &&
                            selected?.id == playing.id,
                        playing: true,
                        hayCarpetas: carpetas.isNotEmpty,
                        onTap: () => onSelectPlaylist(playing),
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
                escalaSobre: 1.08,
                escalaPulsada: 0.92,
                child: InkWell(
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
        _IconoRail(
          icon: Icons.favorite,
          label: 'Canciones que te gustan',
          selected: view == _View.liked,
          onTap: () => onSelectView(_View.liked),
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
              hayCarpetas: carpetas.isNotEmpty,
              indentada: indentada,
              onTap: () => onSelectPlaylist(playlist),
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

class _ListaArtistasFavoritos extends StatefulWidget {
  const _ListaArtistasFavoritos({
    required this.artistas,
    required this.puedeLeer,
    required this.cargando,
    required this.error,
    required this.seleccionado,
    required this.onSelect,
    required this.onReautorizar,
    required this.onReintentar,
  });

  final List<Artist> artistas;
  final bool puedeLeer;
  final bool cargando;
  final String? error;
  final Artist? seleccionado;
  final void Function(Artist) onSelect;
  final Future<void> Function() onReautorizar;
  final VoidCallback onReintentar;

  @override
  State<_ListaArtistasFavoritos> createState() =>
      _ListaArtistasFavoritosState();
}

class _ListaArtistasFavoritosState extends State<_ListaArtistasFavoritos> {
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
  void didUpdateWidget(covariant _ListaArtistasFavoritos old) {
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
  });

  final String label;
  final bool expanded;
  final VoidCallback onTap;
  final Future<void> Function() onCreatePlaylist;
  final Future<void> Function() onCreateCarpeta;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
      constructor: (context, disparador) => InkWell(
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
      ),
    );
  }
}

class _PlaylistTile extends StatelessWidget {
  const _PlaylistTile({
    required this.playlist,
    required this.selected,
    required this.playing,
    required this.onTap,
    required this.onDelete,
    required this.onMover,
    this.hayCarpetas = false,
    this.indentada = false,
  });

  final Playlist playlist;
  final bool selected;
  final bool playing;
  final bool hayCarpetas;
  final bool indentada;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final VoidCallback onMover;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tile = DesplegableEnSitio(
      opciones: [
        if (hayCarpetas)
          OpcionEnSitio(
            icono: Icons.drive_file_move_outlined,
            texto: 'Mover a carpeta...',
            onTap: onMover,
          ),
        OpcionEnSitio(
          icono: Icons.remove_circle_outline,
          texto: 'Quitar de tu biblioteca',
          onTap: onDelete,
          destructiva: true,
          confirmacion: '¿Quitar «${playlist.name}» de tu biblioteca?',
          textoConfirmar: 'Quitar',
        ),
      ],
      constructor: (context, disparador) => ListTile(
        dense: true,
        selected: selected,
        leading: ArtImage(url: playlist.art, size: 32),
        title: Text(
          playlist.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: playing
              ? theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.primary, fontWeight: FontWeight.w600)
              : null,
        ),
        subtitle: T('${playlist.trackCount} canciones',
            style: theme.textTheme.bodySmall),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (playing)
              Icon(Icons.volume_up, size: 16, color: theme.colorScheme.primary),
            disparador,
          ],
        ),
        onTap: onTap,
      ),
    );
    if (!indentada) return tile;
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
    return DesplegableEnSitio(
      opciones: [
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
      ],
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
          cargadas == total
              ? '$total playlists'
              : '$cargadas de $total playlists',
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
        escalaSobre: 1.015,
        escalaPulsada: 0.97,
        child: PildoraDeNavegacion(
          seleccionado: selected,
          color: esquema.secondaryContainer,
          child: Material(
            color: Colors.transparent,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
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
              duration: kDuracionDesplegable,
              curve: kCurvaDesplegable,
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
        escalaSobre: 1.06,
        escalaPulsada: 0.94,
        child: InkWell(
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
        escalaSobre: 1.08,
        escalaPulsada: 0.92,
        child: InkWell(
          onTap: onTap,
          customBorder: const StadiumBorder(),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Center(
              child: AnimatedContainer(
                duration: kDuracionDesplegable,
                curve: kCurvaDesplegable,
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
