import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../core/app_config.dart' show conPodcasts;
import '../core/home_store.dart';
import '../core/liked_store.dart';
import '../core/models.dart';
import '../core/player_state.dart';
import '../core/settings.dart' show modoRendimiento;
import '../core/spotify_api.dart' show SpotifyApi;
import '../core/temas.dart';
import 'art_image.dart';
import 'desplegable_en_sitio.dart' show OpcionEnSitio;
import 'episodio.dart' show BarraDeEpisodio;
import 'menu_contextual.dart';
import 'movimiento.dart';
import 'tira_horizontal.dart';
import 'texto_traducido.dart';
import 'track_tile.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.home,
    required this.player,
    required this.likes,
    required this.onReauth,
    this.onConectarWebCatalogo,
    required this.onAbrirArtista,
    this.onAbrirAlbum,
    this.onAbrirAlbumDePista,
    this.onAbrirPodcasts,
    this.playlists = const [],
    this.albumesBiblioteca = const [],
    this.onAbrirPlaylist,
    this.onAbrirLiked,
  });

  final HomeStore home;
  final PlayerController player;
  final LikedStore likes;
  final Future<void> Function() onReauth;
  final Future<void> Function()? onConectarWebCatalogo;

  final void Function(Artist) onAbrirArtista;
  final void Function(Album)? onAbrirAlbum;
  final void Function(Track)? onAbrirAlbumDePista;
  final VoidCallback? onAbrirPodcasts;
  final List<Playlist> playlists;
  final List<Album> albumesBiblioteca;
  final void Function(Playlist)? onAbrirPlaylist;
  final VoidCallback? onAbrirLiked;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String _filtro = 'todo';
  String? _seccionExpandida;

  final ScrollController _scroll = ScrollController();
  final ValueNotifier<double> _scrollOffset = ValueNotifier<double>(0);
  final ValueNotifier<Color?> _colorAmbiental = ValueNotifier<Color?>(null);
  final Map<String, Color> _cacheColores = {};
  String? _idHoverAcceso;
  bool _conectandoWeb = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_alHacerScroll);
    unawaited(widget.home.cargar());
  }

  @override
  void dispose() {
    _scroll.removeListener(_alHacerScroll);
    _scroll.dispose();
    _scrollOffset.dispose();
    _colorAmbiental.dispose();
    super.dispose();
  }

  void _abrirSeccion(String clave) {
    setState(() => _seccionExpandida = clave);
    _scrollOffset.value = 0;
    if (_scroll.hasClients && _scroll.offset > 0) {
      _scroll.jumpTo(0);
    }
  }

  void _alHacerScroll() {
    if (!_scroll.hasClients) return;
    final clamped = _scroll.offset.clamp(0.0, 260.0);
    if ((clamped - _scrollOffset.value).abs() > 0.5) {
      _scrollOffset.value = clamped;
    }
  }

  Future<void> _reauthYRecargar() async {
    await widget.onReauth();
    // Tras el login el State de esta pantalla se reutiliza: initState no
    // vuelve a correr y, si la primera carga salió por falta de permisos,
    // aquí seguiría el hueco vacío para siempre.
    await widget.home.cargar(forzar: true);
  }

  Future<void> _conectarWebYRecargar() async {
    final cb = widget.onConectarWebCatalogo;
    if (cb == null || _conectandoWeb) return;
    setState(() => _conectandoWeb = true);
    try {
      await cb();
      await widget.home.cargar(forzar: true);
    } finally {
      if (mounted) setState(() => _conectandoWeb = false);
    }
  }

  Future<void> _anadirACola(Track t) async {
    await widget.player.addToQueue(t.uri);
    if (!mounted) return;
    final msg = await traducirTexto(context, 'Añadida a la cola');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _reproducirMeGusta() async {
    final userId = widget.player.currentUserId;
    if (userId != null) {
      await widget.player.playContext(SpotifyApi.likedContextUri(userId));
      return;
    }
    if (widget.likes.biblioteca.isNotEmpty) {
      final pistas = widget.likes.biblioteca.take(100).toList();
      await widget.player.playLista([
        for (final t in pistas) t.uri,
      ], pistas: pistas);
      return;
    }
    if (widget.likes.urisGuardadas.isNotEmpty) {
      await widget.player.playLista(
        widget.likes.urisGuardadas.take(100).toList(),
      );
      return;
    }
    widget.onAbrirLiked?.call();
  }

  void _alEntrarAcceso(_AccesoRapidoItem item) {
    if (modoRendimiento.value) return;
    _idHoverAcceso = item.id;
    final url = item.artUrlGrande ?? item.artUrl;
    if (url != null) {
      final cached = _cacheColores[url];
      if (cached != null) {
        _colorAmbiental.value = cached;
        return;
      }
    }
    _colorAmbiental.value = item.colorFallback;
    if (url == null || _cacheColores.containsKey(url)) return;
    unawaited(() async {
      final extraido = await extraerColorCaratula(url);
      if (extraido == null) return;
      if (_cacheColores.length >= 64) {
        _cacheColores.remove(_cacheColores.keys.first);
      }
      _cacheColores[url] = extraido;
      if (mounted && _idHoverAcceso == item.id && !modoRendimiento.value) {
        _colorAmbiental.value = extraido;
      }
    }());
  }

  void _alSalirAcceso(_AccesoRapidoItem item) {
    if (_idHoverAcceso != item.id) return;
    _idHoverAcceso = null;
    _colorAmbiental.value = null;
  }

  List<_AccesoRapidoItem> _construirAccesosRapidos(
    HomeStore home, {
    required bool soloMusica,
  }) {
    if (home.vacio) return const [];

    final poolRecientes = [
      for (final t in home.recientes)
        if (!soloMusica || !t.isEpisode) t,
    ];

    final recientesUnicos = <Track>[];
    final urisVistas = <String>{};
    final albumesVistos = <String>{};
    for (final t in poolRecientes) {
      if (t.uri.isEmpty || !urisVistas.add(t.uri)) continue;
      final claveAlbum = t.album.trim().toLowerCase();
      if (claveAlbum.isNotEmpty && !albumesVistos.add(claveAlbum)) continue;
      recientesUnicos.add(t);
    }

    final items = <_AccesoRapidoItem>[];
    final idsUsados = <String>{};

    void anadirMeGusta() {
      final tieneLikes =
          widget.likes.biblioteca.isNotEmpty ||
          widget.likes.urisGuardadas.isNotEmpty;
      if (!tieneLikes || items.length >= 8) return;
      if (!idsUsados.add('liked')) return;
      items.add(
        _AccesoRapidoItem(
          id: 'liked',
          titulo: 'Canciones que te gustan',
          traducirTitulo: true,
          esMeGusta: true,
          colorFallback: const Color(0xFF4B3792),
          onTap: widget.onAbrirLiked ?? () => unawaited(_reproducirMeGusta()),
          onPlay: () => unawaited(_reproducirMeGusta()),
        ),
      );
    }

    void anadirPlaylists({required int maximo}) {
      var puestas = 0;
      for (final pl in widget.playlists) {
        if (items.length >= 8 || puestas >= maximo) break;
        if (pl.name.trim().isEmpty) continue;
        final id = 'playlist:${pl.id}';
        if (!idsUsados.add(id)) continue;
        items.add(
          _AccesoRapidoItem(
            id: id,
            titulo: pl.name,
            artUrl: pl.art,
            artUrlGrande: pl.art,
            colorFallback: colorFallbackParaSemilla(id),
            onTap: widget.onAbrirPlaylist != null
                ? () => widget.onAbrirPlaylist!(pl)
                : () => unawaited(widget.player.playContext(pl.uri)),
            onPlay: () => unawaited(widget.player.playContext(pl.uri)),
            opcionesContextuales: (ctx) => accionesContextualesDePlaylist(
              ctx,
              playlist: pl,
              onPlay: () => unawaited(widget.player.playContext(pl.uri)),
              onAbrir: widget.onAbrirPlaylist != null
                  ? () => widget.onAbrirPlaylist!(pl)
                  : null,
            ),
          ),
        );
        puestas++;
      }
    }

    void anadirAlbumes({required int maximo}) {
      var puestos = 0;
      for (final alb in widget.albumesBiblioteca) {
        if (items.length >= 8 || puestos >= maximo) break;
        if (alb.name.trim().isEmpty) continue;
        final id = 'album:${alb.id}';
        if (!idsUsados.add(id)) continue;
        items.add(
          _AccesoRapidoItem(
            id: id,
            titulo: alb.name,
            artUrl: alb.art,
            artUrlGrande: alb.art,
            colorFallback: colorFallbackParaSemilla(id),
            onTap: widget.onAbrirAlbum != null
                ? () => widget.onAbrirAlbum!(alb)
                : () => unawaited(widget.player.playContext(alb.uri)),
            onPlay: () => unawaited(widget.player.playContext(alb.uri)),
            opcionesContextuales: (ctx) => accionesContextualesDeAlbum(
              ctx,
              album: alb,
              onPlay: () => unawaited(widget.player.playContext(alb.uri)),
              onAbrir: widget.onAbrirAlbum != null
                  ? () => widget.onAbrirAlbum!(alb)
                  : null,
              onAbrirArtista: alb.listaDeArtistas.isNotEmpty
                  ? () => widget.onAbrirArtista(
                        alb.listaDeArtistas.first.comoArtista,
                      )
                  : null,
            ),
          ),
        );
        puestos++;
      }
    }

    void anadirPistas(List<Track> pistas) {
      for (final t in pistas) {
        if (items.length >= 8) break;
        final id = 'track:${t.uri}';
        if (!idsUsados.add(id)) continue;
        items.add(
          _AccesoRapidoItem(
            id: id,
            titulo: t.name,
            artUrl: t.artSmall,
            artUrlGrande: t.artMedium,
            trackUri: t.uri,
            colorFallback: colorFallbackParaSemilla(t.artMedium ?? t.artSmall ?? t.uri),
            onTap: () => unawaited(widget.player.playLista([t.uri])),
            onPlay: () => unawaited(widget.player.playLista([t.uri])),
            opcionesContextuales: (ctx) => accionesContextualesDePista(
              ctx,
              pista: t,
              likes: widget.likes,
              actions: TrackActions(
                onPlay: () => unawaited(widget.player.playLista([t.uri])),
                onQueue: () => unawaited(_anadirACola(t)),
                onIrAlbum: widget.onAbrirAlbumDePista != null &&
                        t.album.isNotEmpty
                    ? () => widget.onAbrirAlbumDePista!(t)
                    : null,
                onIrArtista: t.listaDeArtistas.isNotEmpty
                    ? () => widget.onAbrirArtista(
                          t.listaDeArtistas.first.comoArtista,
                        )
                    : null,
              ),
            ),
          ),
        );
      }
    }

    anadirMeGusta();
    if (poolRecientes.length > 8) {
      // Con historial amplio, prioriza contextos reales cargados junto a las escuchas.
      anadirPlaylists(maximo: 3);
      anadirAlbumes(maximo: 2);
      anadirPistas(recientesUnicos);
      anadirPistas(poolRecientes);
    } else {
      anadirPistas(recientesUnicos);
      anadirPlaylists(maximo: 8);
      anadirAlbumes(maximo: 8);
      anadirPistas(poolRecientes);
    }

    return items;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final estilo = EstiloNeoFy.de(context);
    final nocturno = estilo.usaInterfazNocturna;
    final experimental = estilo.esExperimental;

    if (!widget.home.puedeLeer) return _avisoPermisos(theme);

    return AnimatedBuilder(
      animation: Listenable.merge([
        widget.home,
        widget.home.api.auth.webCatalogRequired,
      ]),
      builder: (context, _) {
        final home = widget.home;
        // Permisos llegaron después (reauth desde otra pantalla, scopes
        // tardíos): dispara la carga que initState no pudo hacer. Si ya
        // falló, no insistir en cada rebuild — el botón de actualizar sí.
        if (!home.cargado && !home.cargando && home.error == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            if (!home.cargado && !home.cargando && home.error == null) {
              unawaited(home.cargar());
            }
          });
        }

        if (experimental) {
          return ListenableBuilder(
            listenable: widget.likes,
            builder: (context, _) => _buildExperimental(context, theme, home),
          );
        }

        return _buildClasico(context, theme, home, nocturno: nocturno);
      },
    );
  }

  Widget _buildExperimental(
    BuildContext context,
    ThemeData theme,
    HomeStore home,
  ) {
    final colores = theme.colorScheme;
    final fondoBase = colores.surfaceContainer;

    if (home.cargando && home.vacio) {
      return ColoredBox(
        color: fondoBase,
        child: const Center(child: CircularProgressIndicator()),
      );
    }
    if (home.error != null && home.vacio) {
      return _estadoError(context, theme, home, fondo: fondoBase);
    }

    final soloMusica = _filtro == 'musica' || !conPodcasts;
    final accesosExp = _construirAccesosRapidos(home, soloMusica: soloMusica);
    final urisEnAccesos = {
      for (final a in accesosExp)
        if (a.trackUri != null) a.trackUri!,
    };
    final recientes = [
      for (final t in home.recientes)
        if (!urisEnAccesos.contains(t.uri) && (!soloMusica || !t.isEpisode)) t,
    ];
    final paraTi = [
      for (final t in home.paraTi)
        if (!soloMusica || !t.isEpisode) t,
    ];
    final masEscuchadas = [
      for (final t in home.masEscuchadas)
        if (!soloMusica || !t.isEpisode) t,
    ];
    final episodiosRecientes = [
      for (final t in home.recientes)
        if (t.isEpisode) t,
    ];

    return LayoutBuilder(
      builder: (context, espacio) {
        final anchoPanel = espacio.maxWidth;
        final padLateral = anchoPanel >= 1000 ? 32.0 : 24.0;
        final ladoPortada = _ladoPortadaExperimental(anchoPanel);
        final padCarrusel = padLateral - _margenTarjetaWeb;
        final estiloTira = EstiloTiraHome(
          ladoPortada: ladoPortada,
          paddingHorizontal: padCarrusel,
          flechasSoloEnHover: true,
        );

        Widget? construirSeccionExpandida() {
          final clave = _seccionExpandida;
          if (clave == null) return null;
          final estiloGrid = estiloTira.enModoCuadricula();
          switch (clave) {
            case 'recientes':
              if (recientes.isEmpty) return null;
              return TiraDeCanciones(
                tracks: recientes,
                likes: widget.likes,
                estiloHome: estiloGrid,
                onPlay: (i) => widget.player.playLista(
                  [for (final t in recientes) t.uri],
                  desde: i,
                  pistas: recientes,
                ),
                onQueue: _anadirACola,
                onIrAlbum: widget.onAbrirAlbumDePista,
                onIrArtista: widget.onAbrirArtista,
              );
            case 'paraTi':
              if (paraTi.isEmpty) return null;
              return TiraDeCanciones(
                tracks: paraTi,
                likes: widget.likes,
                estiloHome: estiloGrid,
                onPlay: (i) => widget.player.playLista(
                  [for (final t in paraTi) t.uri],
                  desde: i,
                  pistas: paraTi,
                ),
                onQueue: _anadirACola,
                onIrAlbum: widget.onAbrirAlbumDePista,
                onIrArtista: widget.onAbrirArtista,
              );
            case 'artistas':
              if (home.artistas.isEmpty) return null;
              return TiraDeArtistas(
                artistas: home.artistas,
                estiloHome: estiloGrid,
                onAbrir: widget.onAbrirArtista,
                onPlayArtist: (a) => unawaited(widget.player.playContext(a.uri)),
              );
            case 'novedades':
              if (home.novedades.isEmpty) return null;
              return TiraDeAlbumes(
                albumes: home.novedades,
                estiloHome: estiloGrid,
                onAbrir:
                    widget.onAbrirAlbum ??
                    (a) => widget.player.playContext(a.uri),
                onPlayAlbum: (a) => widget.player.playContext(a.uri),
                onAbrirArtista: widget.onAbrirArtista,
              );
            case 'masEscuchadas':
              if (masEscuchadas.isEmpty) return null;
              return TiraDeCanciones(
                tracks: masEscuchadas,
                likes: widget.likes,
                estiloHome: estiloGrid,
                subtituloDe: (i, t) => '#${i + 1} · ${t.artists}',
                onPlay: (i) => widget.player.playLista(
                  [for (final t in masEscuchadas) t.uri],
                  desde: i,
                  pistas: masEscuchadas,
                ),
                onQueue: _anadirACola,
                onIrAlbum: widget.onAbrirAlbumDePista,
                onIrArtista: widget.onAbrirArtista,
              );
            default:
              return null;
          }
        }

        final tituloSeccion = switch (_seccionExpandida) {
          'recientes' => 'Vuelve a escuchar',
          'paraTi' => 'Hecho para ti',
          'artistas' => 'Tus artistas',
          'novedades' => 'Novedades',
          'masEscuchadas' => 'Lo que más escuchas',
          _ => null,
        };
        final gridExpandida = construirSeccionExpandida();
        final sinAnimar =
            modoRendimiento.value || MediaQuery.disableAnimationsOf(context);

        Widget cuerpoInicio() {
          if (gridExpandida != null && tituloSeccion != null) {
            return Padding(
              key: ValueKey('home-grid-$_seccionExpandida'),
              padding: const EdgeInsets.only(top: 12),
              child: gridExpandida,
            );
          }
          if (_filtro == 'podcasts') {
            return Column(
              key: const ValueKey('home-filtro-podcasts'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (episodiosRecientes.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: _CabeceraSeccionHome(
                      titulo: 'Episodios recientes',
                      paddingHorizontal: padLateral,
                      onMostrarTodo: widget.onAbrirPodcasts,
                    ),
                  ),
                  TiraDeCanciones(
                    tracks: episodiosRecientes,
                    likes: widget.likes,
                    estiloHome: estiloTira,
                    onPlay: (i) =>
                        widget.player.playEpisodio(episodiosRecientes[i]),
                    onQueue: _anadirACola,
                  ),
                ] else
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      padLateral,
                      16,
                      padLateral,
                      24,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        T(
                          'Aún no has reproducido pódcasts recientemente.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colores.onSurfaceVariant,
                          ),
                        ),
                        if (widget.onAbrirPodcasts != null) ...[
                          const SizedBox(height: 12),
                          FilledButton.tonalIcon(
                            onPressed: widget.onAbrirPodcasts,
                            icon: const Icon(Icons.podcasts_outlined),
                            label: const T('Explorar pódcasts'),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            );
          }

          return Column(
            key: ValueKey('home-filtro-$_filtro'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.home.api.auth.webCatalogRequired.value &&
                  widget.onConectarWebCatalogo != null)
                Padding(
                  padding: EdgeInsets.fromLTRB(padLateral, 0, padLateral, 16),
                  child: _bannerConexionWeb(theme),
                ),
              if (accesosExp.isNotEmpty)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    padLateral,
                    8,
                    padLateral,
                    24,
                  ),
                  child: _GridAccesosRapidosExperimental(
                    items: accesosExp,
                    onHoverItem: _alEntrarAcceso,
                    onExitItem: _alSalirAcceso,
                  ),
                ),
              if (recientes.isNotEmpty)
                _EstanteriaHome(
                  titulo: 'Vuelve a escuchar',
                  paddingHorizontal: padLateral,
                  onMostrarTodo: recientes.length > 5
                      ? () => _abrirSeccion('recientes')
                      : null,
                  contenido: TiraDeCanciones(
                    tracks: recientes,
                    likes: widget.likes,
                    estiloHome: estiloTira,
                    onPlay: (i) => widget.player.playLista(
                      [for (final t in recientes) t.uri],
                      desde: i,
                      pistas: recientes,
                    ),
                    onQueue: _anadirACola,
                    onIrAlbum: widget.onAbrirAlbumDePista,
                    onIrArtista: widget.onAbrirArtista,
                  ),
                ),
              if (paraTi.isNotEmpty)
                _EstanteriaHome(
                  titulo: 'Hecho para ti',
                  paddingHorizontal: padLateral,
                  onMostrarTodo: paraTi.length > 5
                      ? () => _abrirSeccion('paraTi')
                      : null,
                  contenido: TiraDeCanciones(
                    tracks: paraTi,
                    likes: widget.likes,
                    estiloHome: estiloTira,
                    onPlay: (i) => widget.player.playLista(
                      [for (final t in paraTi) t.uri],
                      desde: i,
                      pistas: paraTi,
                    ),
                    onQueue: _anadirACola,
                    onIrAlbum: widget.onAbrirAlbumDePista,
                    onIrArtista: widget.onAbrirArtista,
                  ),
                ),
              if (home.artistas.isNotEmpty)
                _EstanteriaHome(
                  titulo: 'Tus artistas',
                  paddingHorizontal: padLateral,
                  onMostrarTodo: home.artistas.length > 5
                      ? () => _abrirSeccion('artistas')
                      : null,
                  contenido: TiraDeArtistas(
                    artistas: home.artistas,
                    estiloHome: estiloTira,
                    onAbrir: widget.onAbrirArtista,
                    onPlayArtist: (a) =>
                        unawaited(widget.player.playContext(a.uri)),
                  ),
                ),
              if (home.novedades.isNotEmpty)
                _EstanteriaHome(
                  titulo: 'Novedades',
                  paddingHorizontal: padLateral,
                  onMostrarTodo: home.novedades.length > 5
                      ? () => _abrirSeccion('novedades')
                      : null,
                  contenido: TiraDeAlbumes(
                    albumes: home.novedades,
                    estiloHome: estiloTira,
                    onAbrir:
                        widget.onAbrirAlbum ??
                        (a) => widget.player.playContext(a.uri),
                    onPlayAlbum: (a) => widget.player.playContext(a.uri),
                    onAbrirArtista: widget.onAbrirArtista,
                  ),
                ),
              if (masEscuchadas.isNotEmpty)
                _EstanteriaHome(
                  titulo: 'Lo que más escuchas',
                  paddingHorizontal: padLateral,
                  onMostrarTodo: masEscuchadas.length > 5
                      ? () => _abrirSeccion('masEscuchadas')
                      : null,
                  contenido: TiraDeCanciones(
                    tracks: masEscuchadas,
                    likes: widget.likes,
                    estiloHome: estiloTira,
                    subtituloDe: (i, t) => '#${i + 1} · ${t.artists}',
                    onPlay: (i) => widget.player.playLista(
                      [for (final t in masEscuchadas) t.uri],
                      desde: i,
                      pistas: masEscuchadas,
                    ),
                    onQueue: _anadirACola,
                    onIrAlbum: widget.onAbrirAlbumDePista,
                    onIrArtista: widget.onAbrirArtista,
                  ),
                ),
              if (!home.cargando && home.vacio)
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: T(
                    'Todavía no hay historial que enseñar. Pon algo de música y '
                    'vuelve por aquí.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colores.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          );
        }

        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned.fill(child: ColoredBox(color: fondoBase)),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 256,
              child: IgnorePointer(
                child: ClipRect(
                  child: ValueListenableBuilder<double>(
                    valueListenable: _scrollOffset,
                    builder: (context, offset, child) {
                      if (offset >= 256) return const SizedBox.shrink();
                      return Transform.translate(
                        offset: Offset(0, -offset),
                        child: child,
                      );
                    },
                    child: _FondoAmbientalInicio(
                      fondoBase: fondoBase,
                      colorHover: _colorAmbiental,
                    ),
                  ),
                ),
              ),
            ),
            CustomScrollView(
              controller: _scroll,
              slivers: [
                if (gridExpandida != null && tituloSeccion != null)
                  SliverPersistentHeader(
                    key: ValueKey('cabecera-expandida-$_seccionExpandida'),
                    pinned: true,
                    delegate: _CabeceraSeccionExpandidaDelegate(
                      scrollOffset: _scrollOffset,
                      fondoBase: fondoBase,
                      paddingHorizontal: padLateral,
                      titulo: tituloSeccion,
                      onVolver: () {
                        setState(() => _seccionExpandida = null);
                        _scrollOffset.value = 0;
                        if (_scroll.hasClients && _scroll.offset > 0) {
                          _scroll.jumpTo(0);
                        }
                      },
                    ),
                  )
                else
                  SliverPersistentHeader(
                    key: const ValueKey('cabecera-chips'),
                    pinned: true,
                    delegate: _CabeceraChipsInicioDelegate(
                      scrollOffset: _scrollOffset,
                      fondoBase: fondoBase,
                      paddingHorizontal: padLateral,
                      filtro: _filtro,
                      cargando: home.cargando,
                      onCambiarFiltro: (nuevo) {
                        setState(() {
                          _filtro = nuevo;
                          _seccionExpandida = null;
                        });
                        if (_scroll.hasClients && _scroll.offset > 0) {
                          _scroll.jumpTo(0);
                        }
                      },
                      onActualizar: () => unawaited(home.cargar(forzar: true)),
                    ),
                  ),
                SliverToBoxAdapter(
                  child: sinAnimar
                      ? cuerpoInicio()
                      : AnimatedSwitcher(
                          duration: kDuracionPanel,
                          switchInCurve: kCurvaNeoFy,
                          switchOutCurve: Curves.easeIn,
                          layoutBuilder: (actual, anteriores) => Stack(
                            alignment: Alignment.topCenter,
                            children: [...anteriores, ?actual],
                          ),
                          child: cuerpoInicio(),
                        ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 28)),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildClasico(
    BuildContext context,
    ThemeData theme,
    HomeStore home, {
    required bool nocturno,
  }) {
    final destacada = nocturno && home.recientes.isNotEmpty
        ? home.recientes.first
        : null;
    final accesos = destacada == null
        ? const <Track>[]
        : home.recientes.skip(1).take(4).toList();
    final cantidadAccesos = destacada == null ? 0 : 1 + accesos.length;
    final recientes = cantidadAccesos == 0
        ? home.recientes
        : home.recientes.skip(cantidadAccesos).toList();

    Future<void> reproducirReciente(int indice) => widget.player.playLista(
      [for (final t in home.recientes) t.uri],
      desde: indice,
      pistas: home.recientes,
    );

    if (home.cargando && home.vacio) {
      return const Center(child: CircularProgressIndicator());
    }
    if (home.error != null && home.vacio) {
      return _estadoError(context, theme, home);
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
          child: Row(
            children: [
              T(
                'Inicio',
                style: nocturno
                    ? theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.6,
                      )
                    : theme.textTheme.headlineSmall,
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Actualizar',
                icon: const Icon(Icons.refresh),
                onPressed: home.cargando
                    ? null
                    : () => unawaited(home.cargar(forzar: true)),
              ),
            ],
          ),
        ),
        if (widget.home.api.auth.webCatalogRequired.value &&
            widget.onConectarWebCatalogo != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: _bannerConexionWeb(theme),
          ),
        if (destacada != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
            child: LayoutBuilder(
              builder: (context, espacio) {
                final enParalelo =
                    accesos.isNotEmpty && espacio.maxWidth >= 1000;
                final destacadaActual = _EscuchaDestacada(
                  pista: destacada,
                  reproducir: () => reproducirReciente(0),
                );
                final recientesRapidas = _AccesosRecientes(
                  pistas: accesos,
                  onPlay: (i) => reproducirReciente(i + 1),
                  alLado: enParalelo,
                );
                if (enParalelo) {
                  return Row(
                    children: [
                      Expanded(flex: 5, child: destacadaActual),
                      const SizedBox(width: 12),
                      Expanded(flex: 4, child: recientesRapidas),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    destacadaActual,
                    if (accesos.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      recientesRapidas,
                    ],
                  ],
                );
              },
            ),
          ),
        if (recientes.isNotEmpty) ...[
          const _Titulo('Vuelve a escuchar'),
          TiraDeCanciones(
            tracks: recientes,
            likes: widget.likes,
            onPlay: (i) => reproducirReciente(i + cantidadAccesos),
            onQueue: _anadirACola,
            onIrAlbum: widget.onAbrirAlbumDePista,
            onIrArtista: widget.onAbrirArtista,
          ),
        ],
        if (home.paraTi.isNotEmpty) ...[
          const _Titulo('Hecho para ti'),
          if (!nocturno)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: T(
                '   Canciones de tus artistas top que no has escuchado hace poco',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          TiraDeCanciones(
            tracks: home.paraTi,
            likes: widget.likes,
            onPlay: (i) => widget.player.playLista(
              [for (final t in home.paraTi) t.uri],
              desde: i,
              pistas: home.paraTi,
            ),
            onQueue: _anadirACola,
            onIrAlbum: widget.onAbrirAlbumDePista,
            onIrArtista: widget.onAbrirArtista,
          ),
        ],
        if (home.artistas.isNotEmpty) ...[
          const _Titulo('Tus artistas'),
          TiraDeArtistas(
            artistas: home.artistas,
            onAbrir: widget.onAbrirArtista,
            onPlayArtist: (a) => unawaited(widget.player.playContext(a.uri)),
          ),
        ],
        if (home.novedades.isNotEmpty) ...[
          const _Titulo('Novedades'),
          if (!nocturno)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: T(
                '   Lo último publicado en Spotify',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          TiraDeAlbumes(
            albumes: home.novedades,
            onAbrir:
                widget.onAbrirAlbum ?? (a) => widget.player.playContext(a.uri),
            onPlayAlbum: (a) => widget.player.playContext(a.uri),
            onAbrirArtista: widget.onAbrirArtista,
          ),
        ],
        if (home.masEscuchadas.isNotEmpty) ...[
          const _Titulo('Lo que más escuchas'),
          if (!nocturno)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: T(
                '   De las últimas semanas',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ListenableBuilder(
            listenable: Listenable.merge([
              widget.player.currentUri,
              widget.player,
            ]),
            builder: (context, _) {
              final currentUri = widget.player.currentUri.value;
              final sonando = widget.player.state.isPlaying;
              return Column(
                children: [
                  for (var i = 0; i < home.masEscuchadas.length; i++)
                    TrackTile(
                      track: home.masEscuchadas[i],
                      likes: widget.likes,
                      leadingNumber: i + 1,
                      isCurrent: currentUri == home.masEscuchadas[i].uri,
                      isPlaying: sonando,
                      actions: TrackActions(
                        onPlay: () => widget.player.playLista(
                          [for (final t in home.masEscuchadas) t.uri],
                          desde: i,
                          pistas: home.masEscuchadas,
                        ),
                        onPause: () => unawaited(widget.player.togglePlay()),
                        onQueue: () => unawaited(
                          _anadirACola(home.masEscuchadas[i]),
                        ),
                        onIrAlbum: widget.onAbrirAlbumDePista != null &&
                                home.masEscuchadas[i].album.isNotEmpty
                            ? () => widget.onAbrirAlbumDePista!(
                                  home.masEscuchadas[i],
                                )
                            : null,
                        onIrArtista:
                            home.masEscuchadas[i].listaDeArtistas.isNotEmpty
                                ? () => widget.onAbrirArtista(
                                      home.masEscuchadas[i]
                                          .listaDeArtistas
                                          .first
                                          .comoArtista,
                                    )
                                : null,
                        onArtistaTap: widget.onAbrirArtista,
                      ),
                    ),
                ],
              );
            },
          ),
        ],
        if (!home.cargando && home.vacio)
          Padding(
            padding: const EdgeInsets.all(32),
            child: T(
              'Todavía no hay historial que enseñar. Pon algo de música y '
              'vuelve por aquí.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }

  Widget _bannerConexionWeb(ThemeData theme) {
    final colores = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colores.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colores.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: T(
                'Tu cuenta usa modo Free con acceso limitado. Conecta la sesión web una vez para ver tus listas y actividad.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colores.onSurfaceVariant,
                ),
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: _conectandoWeb ? null : _conectarWebYRecargar,
              icon: _conectandoWeb
                  ? const SizedBox.square(
                      dimension: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.login, size: 16),
              label: T(
                _conectandoWeb ? 'Conectando…' : 'Conectar sesión web',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _estadoError(
    BuildContext context,
    ThemeData theme,
    HomeStore home, {
    Color? fondo,
  }) {
    final colores = theme.colorScheme;
    final err = home.error ?? '';
    final esWeb403 = (home.api.auth.webCatalogRequired.value ||
            err.contains('403') ||
            err.toLowerCase().contains('forbidden')) &&
        widget.onConectarWebCatalogo != null;
    final contenido = Center(
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (esWeb403) ...[
                  Icon(
                    Icons.public_outlined,
                    size: 38,
                    color: colores.primary,
                  ),
                  const SizedBox(height: 12),
                  T(
                    'Conecta la sesión web para tu biblioteca Free',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  T(
                    'Spotify limita esta lectura en cuentas Free. Conecta la sesión web una vez para cargar tus listas, Me gusta e Inicio.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colores.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      FilledButton.icon(
                        onPressed: _conectandoWeb ? null : _conectarWebYRecargar,
                        icon: _conectandoWeb
                            ? const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.login, size: 18),
                        label: T(
                          _conectandoWeb
                              ? 'Conectando…'
                              : 'Conectar sesión web',
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: home.cargando
                            ? null
                            : () => unawaited(home.cargar(forzar: true)),
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const T('Reintentar'),
                      ),
                    ],
                  ),
                ] else ...[
                  Text(
                    home.error!,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colores.error,
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.tonalIcon(
                    onPressed: home.cargando
                        ? null
                        : () => unawaited(home.cargar(forzar: true)),
                    icon: const Icon(Icons.refresh),
                    label: const T('Reintentar'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    if (fondo != null) return ColoredBox(color: fondo, child: contenido);
    return contenido;
  }

  Widget _avisoPermisos(ThemeData theme) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.home_outlined, size: 40, color: theme.colorScheme.primary),
              const SizedBox(height: 16),
              T('Falta un permiso para la portada',
                  style: theme.textTheme.titleLarge),
              const SizedBox(height: 8),
              T(
                'Para enseñarte lo que más escuchas y tu historial hacen falta '
                'dos permisos que tu sesión no incluye, porque se pidieron '
                'después de que la iniciaras.\n\n'
                'Un inicio de sesión antiguo no gana permisos al renovarse: hay '
                'que volver a pasar por Spotify una vez. No perderás nada.',
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: () => unawaited(_reauthYRecargar()),
                icon: const Icon(Icons.refresh),
                label: T('Volver a iniciar sesión'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class EstiloTiraHome {
  const EstiloTiraHome({
    required this.ladoPortada,
    required this.paddingHorizontal,
    this.flechasSoloEnHover = false,
    this.enCuadricula = false,
  });

  final double ladoPortada;
  final double paddingHorizontal;
  final bool flechasSoloEnHover;
  final bool enCuadricula;

  EstiloTiraHome enModoCuadricula() => EstiloTiraHome(
    ladoPortada: ladoPortada,
    paddingHorizontal: paddingHorizontal,
    flechasSoloEnHover: false,
    enCuadricula: true,
  );
}

double _ladoPortadaExperimental(double anchoPanel) {
  if (anchoPanel <= 680) return 154;
  if (anchoPanel >= 1120) return 176;
  final t = (anchoPanel - 680) / (1120 - 680);
  return (154 + t * (176 - 154)).roundToDouble();
}

class _FondoAmbientalInicio extends StatelessWidget {
  const _FondoAmbientalInicio({
    required this.fondoBase,
    required this.colorHover,
  });

  static const Color _baseAmbiental = Color(0xFF43356E);

  final Color fondoBase;
  final ValueListenable<Color?> colorHover;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: modoRendimiento,
      builder: (context, rendimiento, _) {
        final sinAnimar = rendimiento || MediaQuery.disableAnimationsOf(context);
        return ValueListenableBuilder<Color?>(
          valueListenable: colorHover,
          builder: (context, hover, _) {
            final acento = (!rendimiento && hover != null)
                ? normalizarColorAmbiental(hover)
                : _baseAmbiental;
            final superior = Color.lerp(fondoBase, acento, Theme.of(context).brightness == Brightness.light ? 0.18 : 0.45)!;
            final medio = Color.lerp(
              fondoBase,
              acento,
              0.16,
            )!.withValues(alpha: 0.72);
            return AnimatedContainer(
              duration: sinAnimar ? Duration.zero : const Duration(seconds: 1),
              curve: Curves.ease,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.55, 1.0],
                  colors: [
                    superior,
                    medio,
                    fondoBase.withValues(alpha: 0),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _CabeceraChipsInicioDelegate extends SliverPersistentHeaderDelegate {
  const _CabeceraChipsInicioDelegate({
    required this.scrollOffset,
    required this.fondoBase,
    required this.paddingHorizontal,
    required this.filtro,
    required this.cargando,
    required this.onCambiarFiltro,
    required this.onActualizar,
  });

  final ValueListenable<double> scrollOffset;
  final Color fondoBase;
  final double paddingHorizontal;
  final String filtro;
  final bool cargando;
  final ValueChanged<String> onCambiarFiltro;
  final VoidCallback onActualizar;

  @override
  double get minExtent => 52;

  @override
  double get maxExtent => 52;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return ValueListenableBuilder<double>(
      valueListenable: scrollOffset,
      builder: (context, offset, _) {
        final opacidadFondo = ((offset - 2) / 36).clamp(0.0, 1.0);
        return SizedBox.expand(
          child: ColoredBox(
            color: fondoBase.withValues(alpha: opacidadFondo),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: paddingHorizontal),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          _ChipInicio(
                            etiqueta: 'Todo',
                            seleccionado: filtro == 'todo',
                            estiloWeb: true,
                            onTap: () => onCambiarFiltro('todo'),
                          ),
                          const SizedBox(width: 8),
                          _ChipInicio(
                            etiqueta: 'Música',
                            seleccionado: filtro == 'musica',
                            estiloWeb: true,
                            onTap: () => onCambiarFiltro('musica'),
                          ),
                          if (conPodcasts) ...[
                            const SizedBox(width: 8),
                            _ChipInicio(
                              etiqueta: 'Pódcasts',
                              seleccionado: filtro == 'podcasts',
                              estiloWeb: true,
                              onTap: () => onCambiarFiltro('podcasts'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Actualizar',
                    icon: const Icon(Icons.refresh, size: 18),
                    onPressed: cargando ? null : onActualizar,
                    style: IconButton.styleFrom(
                      fixedSize: const Size.square(32),
                      minimumSize: const Size.square(32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: EdgeInsets.zero,
                      foregroundColor: Theme.of(
                        context,
                      ).colorScheme.onSurface.withValues(alpha: 0.72),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  bool shouldRebuild(covariant _CabeceraChipsInicioDelegate oldDelegate) =>
      oldDelegate.filtro != filtro ||
      oldDelegate.cargando != cargando ||
      oldDelegate.paddingHorizontal != paddingHorizontal ||
      oldDelegate.fondoBase != fondoBase;
}

class _CabeceraSeccionExpandidaDelegate extends SliverPersistentHeaderDelegate {
  const _CabeceraSeccionExpandidaDelegate({
    required this.scrollOffset,
    required this.fondoBase,
    required this.paddingHorizontal,
    required this.titulo,
    required this.onVolver,
  });

  final ValueListenable<double> scrollOffset;
  final Color fondoBase;
  final double paddingHorizontal;
  final String titulo;
  final VoidCallback onVolver;

  @override
  double get minExtent => 56;

  @override
  double get maxExtent => 56;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return ValueListenableBuilder<double>(
      valueListenable: scrollOffset,
      builder: (context, offset, _) {
        final opacidadFondo = ((offset - 2) / 36).clamp(0.0, 1.0);
        return SizedBox.expand(
          child: ColoredBox(
            color: fondoBase.withValues(alpha: opacidadFondo),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: paddingHorizontal),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Volver',
                    icon: const Icon(Icons.arrow_back),
                    onPressed: onVolver,
                    style: IconButton.styleFrom(
                      fixedSize: const Size.square(36),
                      minimumSize: const Size.square(36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: EdgeInsets.zero,
                      foregroundColor: Theme.of(context).colorScheme.onSurface,
                      backgroundColor: Theme.of(
                        context,
                      ).colorScheme.onSurface.withValues(alpha: 0.10),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: T(
                      titulo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: Theme.of(context).colorScheme.onSurface,
                        height: 1.2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  bool shouldRebuild(covariant _CabeceraSeccionExpandidaDelegate oldDelegate) =>
      oldDelegate.titulo != titulo ||
      oldDelegate.paddingHorizontal != paddingHorizontal ||
      oldDelegate.fondoBase != fondoBase;
}

class _CabeceraSeccionHome extends StatelessWidget {
  const _CabeceraSeccionHome({
    required this.titulo,
    required this.paddingHorizontal,
    this.onMostrarTodo,
  });

  final String titulo;
  final double paddingHorizontal;
  final VoidCallback? onMostrarTodo;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(paddingHorizontal, 4, paddingHorizontal, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: T(
              titulo,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.onSurface,
                height: 1.2,
              ),
            ),
          ),
          if (onMostrarTodo != null) ...[
            const SizedBox(width: 12),
            _EnlaceMostrarTodo(onTap: onMostrarTodo!),
          ],
        ],
      ),
    );
  }
}

class _EnlaceMostrarTodo extends StatefulWidget {
  const _EnlaceMostrarTodo({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_EnlaceMostrarTodo> createState() => _EnlaceMostrarTodoState();
}

class _EnlaceMostrarTodoState extends State<_EnlaceMostrarTodo> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: T(
            'Mostrar todo',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: _hovered
                  ? Theme.of(context).colorScheme.onSurface
                  : Theme.of(context).colorScheme.onSurfaceVariant,
              decoration: _hovered ? TextDecoration.underline : null,
              decorationColor: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

class _EstanteriaHome extends StatelessWidget {
  const _EstanteriaHome({
    required this.titulo,
    required this.paddingHorizontal,
    required this.contenido,
    this.onMostrarTodo,
  });

  final String titulo;
  final double paddingHorizontal;
  final Widget contenido;
  final VoidCallback? onMostrarTodo;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CabeceraSeccionHome(
            titulo: titulo,
            paddingHorizontal: paddingHorizontal,
            onMostrarTodo: onMostrarTodo,
          ),
          contenido,
        ],
      ),
    );
  }
}

class _EscuchaDestacada extends StatelessWidget {
  const _EscuchaDestacada({required this.pista, required this.reproducir});

  final Track pista;
  final VoidCallback reproducir;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(EstiloNeoFy.de(context).radio),
        gradient: LinearGradient(
          colors: [
            colores.surfaceContainerHigh,
            Color.lerp(colores.surfaceContainerHigh, colores.primary, 0.12)!,
          ],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 16, 16),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  T(
                    'Última escucha',
                    style: tema.textTheme.bodySmall?.copyWith(
                      color: colores.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    pista.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: tema.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      height: 1.12,
                    ),
                  ),
                  Text(
                    pista.artists,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tema.textTheme.bodyMedium?.copyWith(
                      color: colores.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: reproducir,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const T('Reproducir'),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 20),
            ArtImage(
              url: pista.artSmall,
              urlGrande: pista.artMedium,
              size: 128,
            ),
          ],
        ),
      ),
    );
  }
}

class _AccesosRecientes extends StatelessWidget {
  const _AccesosRecientes({
    required this.pistas,
    required this.onPlay,
    required this.alLado,
  });

  final List<Track> pistas;
  final ValueChanged<int> onPlay;
  final bool alLado;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    const hueco = 8.0;
    const radio = BorderRadius.all(Radius.circular(8));
    final lado = alLado ? 76.0 : 48.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columnas = !alLado && constraints.maxWidth >= 850 ? 4 : 2;
        final ancho =
            (constraints.maxWidth - hueco * (columnas - 1)) / columnas;
        return Wrap(
          spacing: hueco,
          runSpacing: hueco,
          children: [
            for (final (i, pista) in pistas.indexed)
              SizedBox(
                width: ancho,
                child: Material(
                  color: colores.surfaceContainerHigh,
                  borderRadius: radio,
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    mouseCursor: WidgetStateMouseCursor.clickable,
                    onTap: () => onPlay(i),
                    borderRadius: radio,
                    child: Row(
                      children: [
                        ArtImage(
                          url: pista.artSmall,
                          urlGrande: pista.artMedium,
                          size: lado,
                          radius: 0,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            pista.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: tema.textTheme.titleSmall,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Icon(
                            Icons.play_arrow_rounded,
                            size: 18,
                            color: colores.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
    child: T(
      texto,
      style: EstiloNeoFy.de(context).usaInterfazNocturna
          ? Theme.of(context).textTheme.titleLarge
          : Theme.of(context).textTheme.titleMedium,
    ),
  );
}

const double _huecoTarjeta = 6;
const double _margenTarjeta = 4;
const double _huecoTarjetaWeb = 8;
const double _margenTarjetaWeb = 12;

double _altoDeTarjeta(
  BuildContext context,
  TextStyle estilo, {
  required double lado,
  required int lineas,
}) {
  final tamano = MediaQuery.textScalerOf(context).scale(estilo.fontSize ?? 14);
  final altoDeLinea = tamano * (estilo.height ?? 1.4);
  return _margenTarjeta * 2 +
      lado +
      _huecoTarjeta +
      (altoDeLinea * lineas).ceilToDouble();
}

({TextStyle titulo, TextStyle subtitulo}) _estilosTarjeta(
  BuildContext context, {
  required bool estiloWeb,
}) {
  final theme = Theme.of(context);
  if (estiloWeb) {
    final colores = theme.colorScheme;
    return (
      titulo: TextStyle(
        fontSize: 15.5,
        fontWeight: FontWeight.w600,
        height: 1.25,
        color: colores.onSurface,
      ),
      subtitulo: TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w400,
        height: 1.3,
        color: colores.onSurfaceVariant,
      ),
    );
  }
  final base = theme.textTheme.bodySmall ?? const TextStyle(fontSize: 12);
  return (
    titulo: base.copyWith(fontWeight: FontWeight.w600),
    subtitulo: base.copyWith(color: theme.colorScheme.onSurfaceVariant),
  );
}

double _altoDeTarjetaWeb(
  BuildContext context, {
  required double lado,
  required TextStyle estiloTitulo,
  required TextStyle estiloSubtitulo,
  int lineasSubtitulo = 2,
}) {
  final scaler = MediaQuery.textScalerOf(context);
  final altoTitulo =
      scaler.scale(estiloTitulo.fontSize ?? 15.5) * (estiloTitulo.height ?? 1.25);
  final altoSubtitulo =
      scaler.scale(estiloSubtitulo.fontSize ?? 13.5) *
      (estiloSubtitulo.height ?? 1.3);
  return _margenTarjetaWeb * 2 +
      lado +
      _huecoTarjetaWeb +
      altoTitulo.ceilToDouble() +
      (lineasSubtitulo > 0
          ? 4 + (altoSubtitulo * lineasSubtitulo).ceilToDouble()
          : 0) +
      2;
}

Widget _contenedorTira(
  BuildContext context, {
  required EstiloTiraHome? estiloHome,
  required double alto,
  required double centroDeFlechas,
  required int itemCount,
  required IndexedWidgetBuilder itemBuilder,
}) {
  if (estiloHome != null && estiloHome.enCuadricula) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: estiloHome.paddingHorizontal),
      child: Wrap(
        runSpacing: 8,
        children: [
          for (var i = 0; i < itemCount; i++) itemBuilder(context, i),
        ],
      ),
    );
  }
  return TiraHorizontal(
    alto: alto,
    centroDeFlechas: centroDeFlechas,
    paddingHorizontal: estiloHome?.paddingHorizontal ?? 16,
    flechasSoloEnHover: estiloHome?.flechasSoloEnHover ?? false,
    itemCount: itemCount,
    itemBuilder: itemBuilder,
  );
}

class TiraDeCanciones extends StatelessWidget {
  const TiraDeCanciones({
    super.key,
    required this.tracks,
    required this.onPlay,
    this.likes,
    this.onQueue,
    this.onIrAlbum,
    this.onIrArtista,
    this.estiloHome,
    this.subtituloDe,
    this.progresoDe,
    this.opcionesDe,
  });

  static const double _ladoTarjeta = 128;

  final List<Track> tracks;

  /// Lo que se lleva escuchado, para pintarlo al pie de la portada.
  final double Function(int indice)? progresoDe;

  /// Sustituye las opciones del botón derecho.
  final List<OpcionEnSitio> Function(Track)? opcionesDe;

  final void Function(int indice) onPlay;
  final LikedStore? likes;
  final Future<void> Function(Track)? onQueue;
  final void Function(Track)? onIrAlbum;
  final void Function(Artist)? onIrArtista;
  final EstiloTiraHome? estiloHome;
  final String Function(int indice, Track pista)? subtituloDe;

  @override
  Widget build(BuildContext context) {
    final estiloWeb = estiloHome != null;
    final lado = estiloHome?.ladoPortada ?? _ladoTarjeta;
    final margen = estiloWeb ? _margenTarjetaWeb : _margenTarjeta;
    final estilos = _estilosTarjeta(context, estiloWeb: estiloWeb);
    final alto = estiloWeb
        ? _altoDeTarjetaWeb(
            context,
            lado: lado,
            estiloTitulo: estilos.titulo,
            estiloSubtitulo: estilos.subtitulo,
          )
        : _altoDeTarjeta(
            context,
            Theme.of(context).textTheme.bodySmall ?? const TextStyle(fontSize: 12),
            lado: lado,
            lineas: 2,
          );
    return _contenedorTira(
      context,
      estiloHome: estiloHome,
      alto: alto,
      centroDeFlechas: margen + lado / 2,
      itemCount: tracks.length,
      itemBuilder: (context, i) {
        final t = tracks[i];
        final opciones = opcionesDe;
        final portada = ArtImage(
          url: t.artSmall,
          urlGrande: t.artMedium,
          size: lado,
        );
        return RegionContextual(
          soloExperimental: opciones == null,
          opciones: () => opciones != null ? opciones(t) : accionesContextualesDePista(
            context,
            pista: t,
            likes: likes,
            actions: TrackActions(
              onPlay: () => onPlay(i),
              onQueue: onQueue != null ? () => unawaited(onQueue!(t)) : null,
              onIrAlbum: onIrAlbum != null && t.album.isNotEmpty
                  ? () => onIrAlbum!(t)
                  : null,
              onIrArtista: onIrArtista != null && t.listaDeArtistas.isNotEmpty
                  ? () => onIrArtista!(t.listaDeArtistas.first.comoArtista)
                  : null,
            ),
          ),
          child: _TarjetaConPlayFlotante(
            ancho: lado,
            radio: estiloWeb ? 6 : EstiloNeoFy.de(context).radio,
            estiloWeb: estiloWeb,
            onTap: () => onPlay(i),
            onPlay: () => onPlay(i),
            imagen: progresoDe == null
                ? portada
                : Stack(
                    children: [
                      portada,
                      Positioned(
                        left: 6,
                        right: 6,
                        bottom: 6,
                        child: BarraDeEpisodio(fraccion: progresoDe!(i)),
                      ),
                    ],
                  ),
            textos: [
              Text(
                t.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: estilos.titulo,
              ),
              if (estiloWeb) const SizedBox(height: 4),
              if (progresoDe != null && subtituloDe != null)
                T(
                  subtituloDe!(i, t),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: estilos.subtitulo,
                )
              else
                Text(
                  subtituloDe?.call(i, t) ?? t.artists,
                  maxLines: estiloWeb ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: estilos.subtitulo,
                ),
            ],
          ),
        );
      },
    );
  }
}

class TiraDeArtistas extends StatelessWidget {
  const TiraDeArtistas({
    super.key,
    required this.artistas,
    required this.onAbrir,
    this.subtituloDe,
    this.onPlayArtist,
    this.estiloHome,
  });

  static const double _lado = 108;

  final List<Artist> artistas;

  final void Function(Artist) onAbrir;
  final String? Function(Artist)? subtituloDe;
  final void Function(Artist)? onPlayArtist;
  final EstiloTiraHome? estiloHome;

  @override
  Widget build(BuildContext context) {
    final estiloWeb = estiloHome != null;
    final lado = estiloHome?.ladoPortada ?? _lado;
    final margen = estiloWeb ? _margenTarjetaWeb : _margenTarjeta;
    final estilos = _estilosTarjeta(context, estiloWeb: estiloWeb);
    final baseClasico =
        Theme.of(context).textTheme.bodySmall ?? const TextStyle(fontSize: 12);
    final extra = estiloWeb || subtituloDe != null;
    final alto = estiloWeb
        ? _altoDeTarjetaWeb(
            context,
            lado: lado,
            estiloTitulo: estilos.titulo,
            estiloSubtitulo: estilos.subtitulo,
          )
        : _altoDeTarjeta(
            context,
            baseClasico,
            lado: lado,
            lineas: extra ? 2 : 1,
          );
    return _contenedorTira(
      context,
      estiloHome: estiloHome,
      alto: alto,
      centroDeFlechas: margen + lado / 2,
      itemCount: artistas.length,
      itemBuilder: (context, i) {
        final a = artistas[i];
        final subtitulo = subtituloDe?.call(a) ?? (estiloWeb ? 'Artista' : null);
        return RegionContextual(
          opciones: () => accionesContextualesDeArtista(
            context,
            artist: a,
            onPlay: onPlayArtist != null ? () => onPlayArtist!(a) : null,
            onAbrir: () => onAbrir(a),
          ),
          child: _TarjetaConPlayFlotante(
            ancho: lado,
            radio: estiloWeb ? 6 : lado,
            estiloWeb: estiloWeb,
            esCircular: true,
            onTap: () => onAbrir(a),
            onPlay: onPlayArtist != null ? () => onPlayArtist!(a) : null,
            centrada: !estiloWeb,
            imagen: ArtImage(
              url: a.art,
              urlGrande: a.artGrande,
              size: lado,
              radius: lado / 2,
            ),
            textos: [
              Text(
                a.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: estiloWeb ? TextAlign.start : TextAlign.center,
                style: estiloWeb ? estilos.titulo : baseClasico,
              ),
              if (estiloWeb) const SizedBox(height: 4),
              if (subtitulo != null)
                estiloWeb
                    ? T(
                        subtitulo,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.start,
                        style: estilos.subtitulo,
                      )
                    : Text(
                        subtitulo,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: estilos.subtitulo,
                      ),
            ],
          ),
        );
      },
    );
  }
}

class TiraDeAlbumes extends StatelessWidget {
  const TiraDeAlbumes({
    super.key,
    required this.albumes,
    required this.onAbrir,
    this.subtituloDe,
    this.onPlayAlbum,
    this.onAbrirArtista,
    this.estiloHome,
  });

  static const double _ladoTarjeta = 128;

  final List<Album> albumes;
  final void Function(Album) onAbrir;
  final String Function(Album)? subtituloDe;
  final void Function(Album)? onPlayAlbum;
  final void Function(Artist)? onAbrirArtista;
  final EstiloTiraHome? estiloHome;

  @override
  Widget build(BuildContext context) {
    final estiloWeb = estiloHome != null;
    final lado = estiloHome?.ladoPortada ?? _ladoTarjeta;
    final margen = estiloWeb ? _margenTarjetaWeb : _margenTarjeta;
    final estilos = _estilosTarjeta(context, estiloWeb: estiloWeb);
    final alto = estiloWeb
        ? _altoDeTarjetaWeb(
            context,
            lado: lado,
            estiloTitulo: estilos.titulo,
            estiloSubtitulo: estilos.subtitulo,
          )
        : _altoDeTarjeta(
            context,
            Theme.of(context).textTheme.bodySmall ?? const TextStyle(fontSize: 12),
            lado: lado,
            lineas: 2,
          );
    return _contenedorTira(
      context,
      estiloHome: estiloHome,
      alto: alto,
      centroDeFlechas: margen + lado / 2,
      itemCount: albumes.length,
      itemBuilder: (context, i) {
        final a = albumes[i];
        return RegionContextual(
          opciones: () => accionesContextualesDeAlbum(
            context,
            album: a,
            onPlay: onPlayAlbum != null ? () => onPlayAlbum!(a) : null,
            onAbrir: () => onAbrir(a),
            onAbrirArtista: onAbrirArtista != null && a.listaDeArtistas.isNotEmpty
                ? () => onAbrirArtista!(a.listaDeArtistas.first.comoArtista)
                : null,
          ),
          child: _TarjetaConPlayFlotante(
            ancho: lado,
            radio: estiloWeb ? 6 : EstiloNeoFy.de(context).radio,
            estiloWeb: estiloWeb,
            onTap: () => onAbrir(a),
            onPlay: onPlayAlbum != null ? () => onPlayAlbum!(a) : null,
            imagen: ArtImage(url: a.art, urlGrande: a.art, size: lado),
            textos: [
              Text(
                a.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: estilos.titulo,
              ),
              if (estiloWeb) const SizedBox(height: 4),
              Text(
                subtituloDe?.call(a) ?? a.artists,
                maxLines: estiloWeb ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: estilos.subtitulo,
              ),
            ],
          ),
        );
      },
    );
  }
}

class TiraDePodcasts extends StatelessWidget {
  const TiraDePodcasts({
    super.key,
    required this.podcasts,
    required this.onAbrir,
  });

  static const double _ladoTarjeta = 128;

  final List<Podcast> podcasts;
  final void Function(Podcast) onAbrir;

  @override
  Widget build(BuildContext context) {
    final estilos = _estilosTarjeta(context, estiloWeb: false);
    return _contenedorTira(
      context,
      estiloHome: null,
      alto: _altoDeTarjeta(
        context,
        Theme.of(context).textTheme.bodySmall ?? const TextStyle(fontSize: 12),
        lado: _ladoTarjeta,
        lineas: 2,
      ),
      centroDeFlechas: _margenTarjeta + _ladoTarjeta / 2,
      itemCount: podcasts.length,
      itemBuilder: (context, i) {
        final p = podcasts[i];
        return _TarjetaConPlayFlotante(
          ancho: _ladoTarjeta,
          radio: EstiloNeoFy.de(context).radio,
          onTap: () => onAbrir(p),
          imagen: ArtImage(url: p.art, urlGrande: p.art, size: _ladoTarjeta),
          textos: [
            Text(
              p.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: estilos.titulo,
            ),
            Text(
              p.publisher,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: estilos.subtitulo,
            ),
          ],
        );
      },
    );
  }
}

class TiraDePlaylists extends StatelessWidget {
  const TiraDePlaylists({
    super.key,
    required this.playlists,
    required this.onAbrir,
    this.onPlayPlaylist,
    this.estiloHome,
  });

  static const double _ladoTarjeta = 128;

  final List<Playlist> playlists;
  final void Function(Playlist) onAbrir;
  final void Function(Playlist)? onPlayPlaylist;
  final EstiloTiraHome? estiloHome;

  @override
  Widget build(BuildContext context) {
    final estiloWeb = estiloHome != null;
    final lado = estiloHome?.ladoPortada ?? _ladoTarjeta;
    final margen = estiloWeb ? _margenTarjetaWeb : _margenTarjeta;
    final estilos = _estilosTarjeta(context, estiloWeb: estiloWeb);
    final alto = estiloWeb
        ? _altoDeTarjetaWeb(
            context,
            lado: lado,
            estiloTitulo: estilos.titulo,
            estiloSubtitulo: estilos.subtitulo,
          )
        : _altoDeTarjeta(
            context,
            Theme.of(context).textTheme.bodySmall ?? const TextStyle(fontSize: 12),
            lado: lado,
            lineas: 2,
          );
    return _contenedorTira(
      context,
      estiloHome: estiloHome,
      alto: alto,
      centroDeFlechas: margen + lado / 2,
      itemCount: playlists.length,
      itemBuilder: (context, i) {
        final pl = playlists[i];
        return RegionContextual(
          opciones: () => accionesContextualesDePlaylist(
            context,
            playlist: pl,
            onPlay: onPlayPlaylist != null ? () => onPlayPlaylist!(pl) : null,
            onAbrir: () => onAbrir(pl),
          ),
          child: _TarjetaConPlayFlotante(
            ancho: lado,
            radio: estiloWeb ? 6 : EstiloNeoFy.de(context).radio,
            estiloWeb: estiloWeb,
            onTap: () => onAbrir(pl),
            onPlay: onPlayPlaylist != null ? () => onPlayPlaylist!(pl) : null,
            imagen: ArtImage(url: pl.art, urlGrande: pl.art, size: lado),
            textos: [
              Text(
                pl.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: estilos.titulo,
              ),
              if (estiloWeb) const SizedBox(height: 4),
              T(
                pl.owner.isEmpty ? 'Lista de reproducción' : pl.owner,
                maxLines: estiloWeb ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: estilos.subtitulo,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ChipInicio extends StatefulWidget {
  const _ChipInicio({
    required this.etiqueta,
    required this.seleccionado,
    required this.onTap,
    this.estiloWeb = false,
  });

  final String etiqueta;
  final bool seleccionado;
  final VoidCallback onTap;
  final bool estiloWeb;

  @override
  State<_ChipInicio> createState() => _ChipInicioState();
}

class _ChipInicioState extends State<_ChipInicio> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    if (!widget.estiloWeb) {
      return SizedBox(
        height: 32,
        child: Material(
          color: widget.seleccionado
              ? colores.primary
              : colores.surfaceContainerHigh,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            mouseCursor: WidgetStateMouseCursor.clickable,
            onTap: widget.onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: T(
                  widget.etiqueta,
                  maxLines: 1,
                  softWrap: false,
                  style: tema.textTheme.labelMedium?.copyWith(
                    color: widget.seleccionado
                        ? colores.onPrimary
                        : colores.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final sinAnimar =
        modoRendimiento.value || MediaQuery.disableAnimationsOf(context);
    // Chip claro sobre oscuro y al revés: se invierte con el brillo.
    final fondo = widget.seleccionado
        ? colores.onSurface
        : colores.onSurface.withValues(alpha: _hovered ? 0.16 : 0.10);
    final textoColor = widget.seleccionado
        ? contrasteSobre(colores.onSurface)
        : colores.onSurface;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: sinAnimar ? Duration.zero : const Duration(milliseconds: 150),
        height: 32,
        constraints: const BoxConstraints(minHeight: 32, maxHeight: 32),
        decoration: ShapeDecoration(
          color: fondo,
          shape: const StadiumBorder(),
        ),
        child: Material(
          type: MaterialType.transparency,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            mouseCursor: WidgetStateMouseCursor.clickable,
            onTap: widget.onTap,
            hoverColor: Colors.transparent,
            highlightColor: Colors.transparent,
            splashColor: Colors.transparent,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: T(
                  widget.etiqueta,
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.2,
                    color: textoColor,
                    fontWeight:
                        widget.seleccionado ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AccesoRapidoItem {
  const _AccesoRapidoItem({
    required this.id,
    required this.titulo,
    required this.colorFallback,
    required this.onTap,
    required this.onPlay,
    this.artUrl,
    this.artUrlGrande,
    this.trackUri,
    this.traducirTitulo = false,
    this.esMeGusta = false,
    this.opcionesContextuales,
  });

  final String id;
  final String titulo;
  final String? artUrl;
  final String? artUrlGrande;
  final String? trackUri;
  final bool traducirTitulo;
  final bool esMeGusta;
  final Color colorFallback;
  final VoidCallback onTap;
  final VoidCallback onPlay;
  final List<OpcionEnSitio> Function(BuildContext)? opcionesContextuales;
}

class _GridAccesosRapidosExperimental extends StatelessWidget {
  const _GridAccesosRapidosExperimental({
    required this.items,
    required this.onHoverItem,
    required this.onExitItem,
  });

  final List<_AccesoRapidoItem> items;
  final ValueChanged<_AccesoRapidoItem> onHoverItem;
  final ValueChanged<_AccesoRapidoItem> onExitItem;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columnas = constraints.maxWidth >= 740 ? 4 : 2;
        final panelAncho = constraints.maxWidth >= 1141;
        final altura = panelAncho ? 64.0 : 48.0;
        final hueco = panelAncho ? 12.0 : 8.0;
        final ancho =
            ((constraints.maxWidth - hueco * (columnas - 1)) / columnas) - 0.05;
        return Wrap(
          spacing: hueco,
          runSpacing: hueco,
          children: [
            for (final item in items)
              _TarjetaAccesoRapido(
                ancho: ancho,
                altura: altura,
                item: item,
                onHover: () => onHoverItem(item),
                onExit: () => onExitItem(item),
              ),
          ],
        );
      },
    );
  }
}

class _TarjetaAccesoRapido extends StatefulWidget {
  const _TarjetaAccesoRapido({
    required this.ancho,
    required this.altura,
    required this.item,
    required this.onHover,
    required this.onExit,
  });

  final double ancho;
  final double altura;
  final _AccesoRapidoItem item;
  final VoidCallback onHover;
  final VoidCallback onExit;

  @override
  State<_TarjetaAccesoRapido> createState() => _TarjetaAccesoRapidoState();
}

class _TarjetaAccesoRapidoState extends State<_TarjetaAccesoRapido> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final sinAnimar =
        modoRendimiento.value || MediaQuery.disableAnimationsOf(context);
    final playSize = widget.altura >= 64 ? 40.0 : 32.0;
    final playIconSize = widget.altura >= 64 ? 22.0 : 20.0;

    final Widget miniatura = widget.item.esMeGusta
        ? Container(
            width: widget.altura,
            height: widget.altura,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF450AF5), Color(0xFF8E8EE5)],
              ),
            ),
            child: Icon(
              Icons.favorite_rounded,
              size: widget.altura * 0.44,
              color: Colors.white,
            ),
          )
        : ArtImage(
            url: widget.item.artUrl,
            urlGrande: widget.item.artUrlGrande,
            size: widget.altura,
            radius: 0,
          );

    final Widget contenido = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        setState(() => _hovered = true);
        widget.onHover();
      },
      onExit: (_) {
        setState(() => _hovered = false);
        widget.onExit();
      },
      child: SizedBox(
        width: widget.ancho,
        height: widget.altura,
        child: AnimatedContainer(
          duration: sinAnimar ? Duration.zero : kDuracionFeedback,
          curve: kCurvaNeoFy,
          decoration: BoxDecoration(
            color: Theme.of(
              context,
            ).colorScheme.onSurface.withValues(alpha: _hovered ? 0.20 : 0.10),
            borderRadius: BorderRadius.circular(4),
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              mouseCursor: WidgetStateMouseCursor.clickable,
              onTap: widget.item.onTap,
              borderRadius: BorderRadius.circular(4),
              hoverColor: Colors.transparent,
              highlightColor: Colors.transparent,
              splashColor: Colors.transparent,
              child: Row(
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      boxShadow: modoRendimiento.value
                          ? null
                          : [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.50),
                                blurRadius: 16,
                                offset: const Offset(4, 0),
                              ),
                            ],
                    ),
                    child: miniatura,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: widget.item.traducirTitulo
                        ? T(
                            widget.item.titulo,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: Theme.of(context).colorScheme.onSurface,
                              height: 1.15,
                            ),
                          )
                        : Text(
                            widget.item.titulo,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: Theme.of(context).colorScheme.onSurface,
                              height: 1.15,
                            ),
                          ),
                  ),
                  AnimatedOpacity(
                    opacity: _hovered ? 1 : 0,
                    duration: sinAnimar
                        ? Duration.zero
                        : const Duration(milliseconds: 150),
                    child: IgnorePointer(
                      ignoring: !_hovered,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 8, left: 4),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.primary,
                            shape: BoxShape.circle,
                            boxShadow: modoRendimiento.value
                                ? null
                                : const [
                                    BoxShadow(
                                      offset: Offset(0, 8),
                                      blurRadius: 8,
                                      color: Color(0x4D000000),
                                    ),
                                  ],
                          ),
                          child: Material(
                            type: MaterialType.transparency,
                            shape: const CircleBorder(),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              mouseCursor: WidgetStateMouseCursor.clickable,
                              onTap: widget.item.onPlay,
                              customBorder: const CircleBorder(),
                              child: SizedBox.square(
                                dimension: playSize,
                                child: Icon(
                                  Icons.play_arrow_rounded,
                                  size: playIconSize,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onPrimary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    final opciones = widget.item.opcionesContextuales;
    if (opciones == null) return contenido;
    return RegionContextual(
      opciones: () => opciones(context),
      child: contenido,
    );
  }
}

class _TarjetaConPlayFlotante extends StatefulWidget {
  const _TarjetaConPlayFlotante({
    required this.ancho,
    required this.radio,
    required this.imagen,
    required this.textos,
    required this.onTap,
    this.onPlay,
    this.centrada = false,
    this.estiloWeb = false,
    this.esCircular = false,
  });

  final double ancho;
  final double radio;
  final Widget imagen;
  final List<Widget> textos;
  final VoidCallback onTap;
  final VoidCallback? onPlay;
  final bool centrada;
  final bool estiloWeb;
  final bool esCircular;

  @override
  State<_TarjetaConPlayFlotante> createState() =>
      _TarjetaConPlayFlotanteState();
}

class _TarjetaConPlayFlotanteState extends State<_TarjetaConPlayFlotante> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    final experimental = EstiloNeoFy.de(context).esExperimental;
    final estiloWeb = widget.estiloWeb;
    final mostrarBoton =
        (estiloWeb || experimental) && _hovered && widget.onPlay != null;
    final sinAnimar =
        modoRendimiento.value || MediaQuery.disableAnimationsOf(context);
    final margen = estiloWeb ? _margenTarjetaWeb : _margenTarjeta;
    final hueco = estiloWeb ? _huecoTarjetaWeb : _huecoTarjeta;

    final Widget portadaConPlay = Stack(
      children: [
        if (estiloWeb && !modoRendimiento.value)
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(
                widget.esCircular ? widget.ancho / 2 : widget.radio,
              ),
              boxShadow: const [
                BoxShadow(
                  offset: Offset(0, 8),
                  blurRadius: 24,
                  color: Color(0x66000000),
                ),
              ],
            ),
            child: widget.imagen,
          )
        else
          widget.imagen,
        if ((estiloWeb || experimental) && widget.onPlay != null)
          Positioned(
            right: estiloWeb ? 8 : 6,
            bottom: estiloWeb ? 8 : 6,
            child: AnimatedOpacity(
              opacity: mostrarBoton ? 1 : 0,
              duration: sinAnimar ? Duration.zero : kDuracionFeedback,
              curve: kCurvaNeoFy,
              child: estiloWeb
                  ? AnimatedSlide(
                      offset: mostrarBoton
                          ? Offset.zero
                          : const Offset(0, 8 / 48),
                      duration: sinAnimar ? Duration.zero : kDuracionPanel,
                      curve: kCurvaNeoFy,
                      child: _botonPlay(
                        colores: colores,
                        tamano: 48,
                        iconoTamano: 26,
                        iconoColor: colores.onPrimary,
                        fondoColor: colores.primary,
                        sombraWeb: true,
                        ignorarPuntero: !mostrarBoton,
                      ),
                    )
                  : _botonPlay(
                      colores: colores,
                      tamano: 36,
                      iconoTamano: 22,
                      iconoColor: colores.onPrimary,
                      fondoColor: colores.primary,
                      sombraWeb: false,
                      ignorarPuntero: !mostrarBoton,
                    ),
            ),
          ),
      ],
    );

    final Widget cuerpo = Padding(
      padding: EdgeInsets.all(margen),
      child: SizedBox(
        width: widget.ancho,
        child: Column(
          crossAxisAlignment: widget.centrada
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            portadaConPlay,
            SizedBox(height: hueco),
            ...widget.textos,
          ],
        ),
      ),
    );

    if (estiloWeb) {
      return MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: AnimatedContainer(
          duration: sinAnimar ? Duration.zero : kDuracionFeedback,
          curve: kCurvaNeoFy,
          decoration: BoxDecoration(
            color: _hovered
                ? Theme.of(context).colorScheme.surfaceContainerHigh
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              mouseCursor: WidgetStateMouseCursor.clickable,
              onTap: widget.onTap,
              borderRadius: BorderRadius.circular(6),
              hoverColor: Colors.transparent,
              highlightColor: Colors.transparent,
              splashColor: Colors.transparent,
              child: cuerpo,
            ),
          ),
        ),
      );
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Pulsable(
        child: InkWell(
          mouseCursor: WidgetStateMouseCursor.clickable,
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(widget.radio),
          child: cuerpo,
        ),
      ),
    );
  }

  Widget _botonPlay({
    required ColorScheme colores,
    required double tamano,
    required double iconoTamano,
    required Color iconoColor,
    required Color fondoColor,
    required bool sombraWeb,
    required bool ignorarPuntero,
  }) {
    return IgnorePointer(
      ignoring: ignorarPuntero,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fondoColor,
          shape: BoxShape.circle,
          boxShadow: modoRendimiento.value
              ? null
              : sombraWeb
              ? const [
                  BoxShadow(
                    offset: Offset(0, 8),
                    blurRadius: 8,
                    color: Color(0x4D000000),
                  ),
                ]
              : const [
                  BoxShadow(
                    offset: Offset(0, 2),
                    blurRadius: 6,
                    color: Color(0x44000000),
                  ),
                ],
        ),
        child: Material(
          type: MaterialType.transparency,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            mouseCursor: WidgetStateMouseCursor.clickable,
            onTap: widget.onPlay,
            customBorder: const CircleBorder(),
            child: SizedBox.square(
              dimension: tamano,
              child: Icon(
                Icons.play_arrow_rounded,
                size: iconoTamano,
                color: iconoColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
