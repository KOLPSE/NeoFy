import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/artistas_favoritos_store.dart';
import '../core/liked_store.dart';
import '../core/metadata_sidecar.dart';
import '../core/models.dart';
import '../core/player_state.dart';
import '../core/settings.dart' show modoRendimiento;
import '../core/spotify_api.dart';
import '../core/temas.dart';
import 'art_image.dart';
import 'artist_favorite_button.dart';
import 'cabecera_coleccion.dart';
import 'desplegable_en_sitio.dart';
import 'fila_biblioteca_spotify.dart' show textoFijoVisible;
import 'home_screen.dart';
import 'menu_contextual.dart';
import 'movimiento.dart';
import 'tira_horizontal.dart';
import 'texto_traducido.dart';
import 'track_tile.dart';

const int kPopularesDelPerfil = 5;
const double kPaddingPerfil = 20;

class ArtistScreen extends StatefulWidget {
  const ArtistScreen({
    super.key,
    required this.api,
    required this.player,
    required this.likes,
    required this.favoritos,
    required this.artist,
    this.sidecar,
    this.onAbrirAlbum,
    this.onAbrirAlbumDePista,
    this.onAbrirPlaylist,
    this.onAbrirArtista,
  });

  final SpotifyApi api;
  final PlayerController player;
  final LikedStore likes;
  final ArtistasFavoritosStore favoritos;
  final Artist artist;
  final MetadataSidecar? sidecar;
  final void Function(Album album)? onAbrirAlbum;
  final void Function(Track pista)? onAbrirAlbumDePista;
  final void Function(Playlist playlist)? onAbrirPlaylist;
  final void Function(Artist artista)? onAbrirArtista;

  @override
  State<ArtistScreen> createState() => _ArtistScreenState();
}

class _ArtistScreenState extends State<ArtistScreen> {
  late Artist _artista = widget.artist;
  List<Track> _tracks = const [];
  List<Album> _albumes = const [];
  List<Album> _singles = const [];
  List<Album> _apareceEn = const [];
  List<Playlist> _playlists = const [];
  List<Artist> _relacionados = const [];
  bool _cargando = true;
  String? _error;
  var _pendienteDeSidecar = false;
  VoidCallback? _cancelarEsperaSidecar;
  List<Track>? _tracksFuente;
  bool _tracksExpandidoCache = false;
  List<Track> _popularesCache = const [];
  bool _verMasPopulares = false;
  bool _verMasBio = false;
  String _filtroDiscografia = 'populares';

  @override
  void initState() {
    super.initState();
    widget.sidecar?.addListener(_siSidecarListo);
    unawaited(_cargar());
  }

  @override
  void didUpdateWidget(covariant ArtistScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sidecar != widget.sidecar) {
      oldWidget.sidecar?.removeListener(_siSidecarListo);
      widget.sidecar?.addListener(_siSidecarListo);
    }
  }

  @override
  void dispose() {
    _cancelarEsperaSidecar?.call();
    _cancelarEsperaSidecar = null;
    widget.sidecar?.removeListener(_siSidecarListo);
    super.dispose();
  }

  void _siSidecarListo() {
    if (!_pendienteDeSidecar) return;
    if (widget.sidecar?.ready != true) return;
    _pendienteDeSidecar = false;
    unawaited(_cargar());
  }

  Future<bool> _esperarSidecar() async {
    final s = widget.sidecar;
    if (s == null || !s.puedeUsarse) return false;
    if (s.ready) return true;
    _pendienteDeSidecar = true;
    try {
      return await s
          .asegurarListo()
          .timeout(const Duration(seconds: 12), onTimeout: () => s.ready);
    } catch (_) {
      return false;
    }
  }

  Future<void> _cargar() async {
    if (!mounted) return;
    setState(() {
      _cargando = true;
      _error = null;
    });

    final sidecarListo = await _esperarSidecar();
    if (!mounted) return;

    if (sidecarListo) {
      try {
        await _cargarDelSidecar();
        _pendienteDeSidecar = false;
        return;
      } catch (e) {
        _pendienteDeSidecar = false;
        if (!mounted) return;
        if (widget.api.avisoDeCuota != null) {
          setState(() {
            _error =
                'No se pudieron leer las canciones de este artista.\n\n$e';
            _cargando = false;
          });
          return;
        }
      }
    }

    if (widget.api.avisoDeCuota != null) {
      setState(() {
        _error = widget.api.avisoDeCuota;
        _cargando = false;
      });
      return;
    }

    await _cargarDeLaApi();
  }

  Future<void> _cargarDelSidecar() async {
    final perfil = await widget.sidecar!.artista(widget.artist.id);
    if (!mounted) return;
    final cargado = perfil.artista.name.isEmpty ? widget.artist : perfil.artista;
    widget.favoritos.actualizarArtista(cargado);
    setState(() {
      _artista = cargado;
      _tracks = perfil.top;
      _albumes = perfil.albumes;
      _singles = perfil.singles;
      _apareceEn = perfil.apareceEn;
      _playlists = const [];
      _relacionados = [
        for (final a in perfil.relacionados) if (a.id != widget.artist.id) a
      ];
      _cargando = false;
    });
  }

  /// Seguidores y oyentes mensuales, solo los que se conocen.
  List<String> get _cifrasArtista => [
        if (_artista.followers > 0)
          '${formatearCuenta(_artista.followers)} seguidores',
        if (_artista.oyentesMensuales > 0)
          '${formatearCuenta(_artista.oyentesMensuales)} oyentes mensuales',
      ];

  Future<void> _cargarDeLaApi() async {
    try {
      final detalleF = widget.api.artist(widget.artist.id);
      final topF = widget.api.artistTopTracks(widget.artist.id);
      final albumesF = _suave(
        widget.api.artistAlbums(
          widget.artist.id,
          includeGroups: 'album',
          max: 20,
        ),
        const <Album>[],
      );
      final singlesF = _suave(
        widget.api.artistAlbums(
          widget.artist.id,
          includeGroups: 'single',
          max: 20,
        ),
        const <Album>[],
      );
      final apareceF = _suave(
        widget.api.artistAlbums(
          widget.artist.id,
          includeGroups: 'appears_on',
          max: 15,
        ),
        const <Album>[],
      );
      final relacionadosF = _suave(
        widget.api.relatedArtists(widget.artist.id),
        const <Artist>[],
      );
      final playlistsF = _suave(
        _playlistsDelArtista(widget.artist),
        const <Playlist>[],
      );

      Artist artist;
      try {
        artist = await detalleF;
      } catch (_) {
        artist = widget.artist;
      }
      final resuelto = artist.name.isEmpty ? widget.artist : artist;
      widget.favoritos.actualizarArtista(resuelto);
      if (mounted) {
        setState(() => _artista = resuelto);
      }

      final tracks = await topF;
      final albumes = await albumesF;
      final singles = await singlesF;
      final aparece = await apareceF;
      final parecidos = await relacionadosF;
      final listas = await playlistsF;

      if (!mounted) return;

      setState(() {
        _tracks = tracks;
        _albumes = albumes;
        _singles = singles;
        _apareceEn = aparece;
        _playlists = listas;
        _relacionados = [
          for (final a in parecidos) if (a.id != widget.artist.id) a
        ];
        _cargando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is ApiException && e.isForbidden
            ? 'Spotify no deja leer las canciones de este artista.\n\n'
                'Ni sus más populares ni sus discos: es el tope del Modo '
                'Desarrollo, no un problema de tu cuenta.'
            : 'No se pudieron leer las canciones de este artista.\n\n$e';
        _cargando = false;
      });
    }
  }

  Future<List<Playlist>> _playlistsDelArtista(Artist artista) async {
    final res = await widget.api.search(
      artista.name,
      types: const ['playlist'],
      limit: 10,
    );
    return playlistsDelArtista(res.playlists.items, artista.name);
  }

  List<Track> get _populares {
    final experimental = mounted && EstiloNeoFy.de(context).esExperimental;
    final expandido = experimental && _verMasPopulares;
    if (!identical(_tracksFuente, _tracks) ||
        _tracksExpandidoCache != expandido) {
      _tracksFuente = _tracks;
      _tracksExpandidoCache = expandido;
      final limite = expandido ? 10 : kPopularesDelPerfil;
      _popularesCache = _tracks.length <= limite
          ? _tracks
          : List.unmodifiable(_tracks.sublist(0, limite));
    }
    return _popularesCache;
  }

  List<Album> _discografiaVisible() {
    if (_filtroDiscografia == 'albumes') return _albumes;
    if (_filtroDiscografia == 'singles') return _singles;
    final combinados = [..._albumes, ..._singles];
    combinados.sort((a, b) => (b.releaseDate ?? '').compareTo(a.releaseDate ?? ''));
    return combinados;
  }

  List<String> get _urisPopulares => [for (final t in _populares) t.uri];

  void _reproducir() {
    final uri =
        _artista.uri.isNotEmpty ? _artista.uri : widget.artist.uri;
    if (uri.isNotEmpty) {
      unawaited(widget.player.playContext(uri));
      return;
    }
    if (_urisPopulares.isNotEmpty) {
      unawaited(widget.player.playLista(_urisPopulares));
    }
  }

  void _aleatorio() {
    final uris = List<String>.from(_urisPopulares)..shuffle();
    if (uris.isEmpty) {
      _reproducir();
      return;
    }
    unawaited(widget.player.playLista(uris));
  }

  void _toast(String mensaje) {
    if (!mounted) return;
    unawaited(() async {
      final t = await traducirTexto(context, mensaje);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t), duration: const Duration(seconds: 2)),
      );
    }());
  }

  void _abrirDisco(Album a) {
    if (widget.onAbrirAlbum != null) {
      widget.onAbrirAlbum!(a);
    } else {
      unawaited(widget.player.playContext(a.uri));
    }
  }

  @override
  Widget build(BuildContext context) {
    final experimental = EstiloNeoFy.de(context).esExperimental;
    return LayoutBuilder(
      builder: (context, c) {
        final dosColumnas = !experimental && c.maxWidth >= 620;
        final discografia = experimental ? _discografiaVisible() : const <Album>[];
        return CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: experimental
                  ? _cabeceraHeroExperimental(context, c.maxWidth)
                  : _cabecera(context, dosColumnas: dosColumnas),
            ),
            if (_error != null && (experimental || !dosColumnas))
              SliverFillRemaining(
                hasScrollBody: false,
                child: _errorDeCarga(context),
              )
            else if (_cargando && (experimental || !dosColumnas))
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: LinearProgressIndicator(minHeight: 2),
                ),
              )
            else if (!_cargando && _error == null) ...[
              if ((experimental || !dosColumnas) && _populares.isNotEmpty)
                ..._sliverPopulares(experimental: experimental),
              if (experimental && (_albumes.isNotEmpty || _singles.isNotEmpty)) ...[
                _cabeceraDiscografiaExperimental(context),
                SliverToBoxAdapter(
                  child: AnimatedSwitcher(
                    duration: (modoRendimiento.value ||
                            MediaQuery.disableAnimationsOf(context))
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    child: TiraDeAlbumes(
                      key: ValueKey('discografia-$_filtroDiscografia'),
                      albumes: discografia,
                      onAbrir: _abrirDisco,
                      onPlayAlbum: (a) => unawaited(widget.player.playContext(a.uri)),
                      onAbrirArtista: widget.onAbrirArtista,
                      subtituloDe: (a) =>
                          a.esSingle ? a.lineaSecundaria : (a.anio ?? a.lineaSecundaria),
                    ),
                  ),
                ),
              ] else ...[
                if (_albumes.isNotEmpty) ...[
                  _titulo('Álbumes'),
                  SliverToBoxAdapter(
                    child: TiraDeAlbumes(
                      albumes: _albumes,
                      onAbrir: _abrirDisco,
                      subtituloDe: (a) => a.anio ?? a.lineaSecundaria,
                    ),
                  ),
                ],
                if (_singles.isNotEmpty) ...[
                  _titulo('Singles y EPs'),
                  SliverToBoxAdapter(
                    child: TiraDeAlbumes(
                      albumes: _singles,
                      onAbrir: _abrirDisco,
                      subtituloDe: (a) => a.lineaSecundaria,
                    ),
                  ),
                ],
              ],
              if (_apareceEn.isNotEmpty) ...[
                _titulo('Destacado en'),
                SliverToBoxAdapter(
                  child: _TiraApaisada(
                    albumes: _apareceEn,
                    onAbrir: _abrirDisco,
                  ),
                ),
              ],
              if (_playlists.isNotEmpty) ...[
                _titulo('Listas de reproducción de ${_artista.name}'),
                SliverToBoxAdapter(
                  child: TiraDePlaylists(
                    playlists: _playlists,
                    onAbrir: (pl) => widget.onAbrirPlaylist?.call(pl),
                  ),
                ),
              ],
              if (_relacionados.isNotEmpty) ...[
                _titulo('Puede que también te guste'),
                SliverToBoxAdapter(
                  child: TiraDeArtistas(
                    artistas: _relacionados,
                    onAbrir: (a) => widget.onAbrirArtista?.call(a),
                    subtituloDe: (a) => a.followers > 0
                        ? '${formatearCuenta(a.followers)} seguidores'
                        : null,
                  ),
                ),
              ],
              if (_populares.isEmpty &&
                  _albumes.isEmpty &&
                  _singles.isEmpty &&
                  _apareceEn.isEmpty &&
                  _playlists.isEmpty &&
                  _relacionados.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: T(
                        'Este artista no tiene canciones que enseñar.',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                    ),
                  ),
                ),
              if (experimental && (_artista.biografia?.trim().isNotEmpty ?? false)) ...[
                _titulo('Acerca de'),
                SliverToBoxAdapter(
                  child: _seccionAcercaDeExperimental(context),
                ),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 28)),
            ],
          ],
        );
      },
    );
  }

  List<Widget> _sliverPopulares({bool experimental = false}) {
    return [
      _titulo(experimental ? 'Populares' : 'Canciones más escuchadas'),
      SliverPadding(
        padding: const EdgeInsets.only(bottom: 4),
        sliver: SliverList.builder(
          itemCount: _populares.length,
          itemBuilder: (context, i) => _tilePopular(i),
        ),
      ),
      if (experimental && _tracks.length > kPopularesDelPerfil)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(kPaddingPerfil, 2, kPaddingPerfil, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() {
                  _verMasPopulares = !_verMasPopulares;
                  _tracksFuente = null;
                }),
                child: T(_verMasPopulares ? 'Mostrar menos' : 'Ver más'),
              ),
            ),
          ),
        ),
    ];
  }

  Widget _cabeceraDiscografiaExperimental(BuildContext context) {
    final tema = Theme.of(context);
    final tieneAmbos = _albumes.isNotEmpty && _singles.isNotEmpty;
    if (!tieneAmbos && _filtroDiscografia == 'populares') {
      _filtroDiscografia = _albumes.isNotEmpty ? 'albumes' : 'singles';
    }
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(kPaddingPerfil, 20, kPaddingPerfil, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            T(
              'Discografía',
              style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (tieneAmbos)
                  _ChipDiscografia(
                    etiqueta: 'Lanzamientos populares',
                    activo: _filtroDiscografia == 'populares',
                    onTap: () => setState(() => _filtroDiscografia = 'populares'),
                  ),
                if (_albumes.isNotEmpty)
                  _ChipDiscografia(
                    etiqueta: 'Álbumes',
                    activo: _filtroDiscografia == 'albumes',
                    onTap: () => setState(() => _filtroDiscografia = 'albumes'),
                  ),
                if (_singles.isNotEmpty)
                  _ChipDiscografia(
                    etiqueta: 'Singles y EPs',
                    activo: _filtroDiscografia == 'singles',
                    onTap: () => setState(() => _filtroDiscografia = 'singles'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _cabeceraHeroExperimental(BuildContext context, double anchoMax) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    final art = _artista.artGrande ?? _artista.art ?? widget.artist.art;
    final altoHero = anchoMax >= 700 ? 340.0 : 240.0;
    final compacto = anchoMax < 700;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: altoHero,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (art != null)
                ArtImage(
                  url: art,
                  urlGrande: art,
                  size: altoHero,
                  ancho: anchoMax,
                  radius: 0,
                )
              else
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color.lerp(
                          colores.surfaceContainerHigh,
                          colores.primary,
                          0.25,
                        )!,
                        colores.surface,
                      ],
                    ),
                  ),
                ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.55, 1.0],
                    colors: [
                      colores.surface.withValues(alpha: art != null ? 0.22 : 0.0),
                      colores.surface.withValues(alpha: 0.65),
                      colores.surface,
                    ],
                  ),
                ),
              ),
              Positioned(
                left: kPaddingPerfil,
                right: kPaddingPerfil,
                bottom: 20,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TituloAjustableColeccion(
                      texto: _artista.name,
                      color: colores.onSurface,
                      tamanos: compacto
                          ? TituloAjustableColeccion.tamanosCompactos
                          : TituloAjustableColeccion.tamanosAnchos,
                    ),
                    if (_cifrasArtista.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        children: [
                          for (var i = 0; i < _cifrasArtista.length; i++) ...[
                            if (i > 0)
                              Text(
                                '·',
                                style: tema.textTheme.bodyLarge?.copyWith(
                                  fontSize: 15,
                                  color: colores.onSurface.withValues(alpha: 0.85),
                                ),
                              ),
                            T(
                              _cifrasArtista[i],
                              style: tema.textTheme.bodyLarge?.copyWith(
                                fontSize: 15,
                                color: colores.onSurface.withValues(alpha: 0.9),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            kPaddingPerfil,
            10,
            kPaddingPerfil,
            14,
          ),
          child: Row(
            children: [
              Tooltip(
                message: textoFijoVisible(context, 'Reproducir'),
                child: Material(
                  color: colores.primary,
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    mouseCursor: WidgetStateMouseCursor.clickable,
                    onTap: _reproducir,
                    customBorder: const CircleBorder(),
                    child: SizedBox.square(
                      dimension: 56,
                      child: Icon(
                        Icons.play_arrow_rounded,
                        size: 32,
                        color: colores.onPrimary,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              BotonAccionColeccion(
                tooltip: 'Aleatorio',
                icono: Icons.shuffle_rounded,
                tamanoIcono: 28,
                onPressed: _aleatorio,
              ),
              const SizedBox(width: 8),
              ArtistFavoriteButton(
                favoritos: widget.favoritos,
                artista: _artista,
              ),
              const SizedBox(width: 8),
              Builder(
                builder: (btnCtx) => BotonAccionColeccion(
                  tooltip: 'Más opciones',
                  icono: Icons.more_horiz_rounded,
                  tamanoIcono: 28,
                  onPressed: () {
                    final box = btnCtx.findRenderObject() as RenderBox?;
                    if (box == null) return;
                    final pos = box.localToGlobal(
                      Offset(0, box.size.height),
                    );
                    final opciones = <OpcionEnSitio>[
                      if (_urisPopulares.isNotEmpty)
                        OpcionEnSitio(
                          icono: Icons.queue_music,
                          texto: 'Añadir a la cola',
                          onTap: () {
                            unawaited(() async {
                              for (final u in _urisPopulares.take(5)) {
                                await widget.player.addToQueue(u);
                              }
                              _toast('Añadida a la cola');
                            }());
                          },
                        ),
                      ...accionesContextualesDeArtista(
                        context,
                        artist: _artista,
                        seguido: widget.favoritos.esFavorito(_artista.id),
                        onToggleSeguir: () =>
                            unawaited(widget.favoritos.toggle(_artista)),
                      ),
                    ];
                    unawaited(mostrarMenuContextual(context, pos, opciones));
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _seccionAcercaDeExperimental(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    final art = _artista.artGrande ?? _artista.art ?? widget.artist.art;
    final bio = _artista.biografia!.trim();
    return Padding(
      padding: const EdgeInsets.fromLTRB(kPaddingPerfil, 0, kPaddingPerfil, 8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colores.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (art != null) ...[
                      ClipOval(
                        child: ArtImage(
                          url: art,
                          size: 64,
                          radius: 0,
                        ),
                      ),
                      const SizedBox(width: 16),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _artista.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tema.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (_cifrasArtista.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            T(
                              _cifrasArtista.first,
                              style: tema.textTheme.bodyMedium?.copyWith(
                                color: colores.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (_verMasBio)
                  BiografiaTraducida(texto: bio)
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 68),
                    child: ClipRect(
                      child: SingleChildScrollView(
                        physics: const NeverScrollableScrollPhysics(),
                        child: BiografiaTraducida(texto: bio),
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                TextButton(
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => setState(() => _verMasBio = !_verMasBio),
                  child: T(_verMasBio ? 'Mostrar menos' : 'Ver más'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tilePopular(int i) {
    final t = _populares[i];
    return ListenableBuilder(
      listenable: Listenable.merge([widget.player.currentUri, widget.player]),
      builder: (context, _) {
        final currentUri = widget.player.currentUri.value;
        final sonando = widget.player.state.isPlaying;
        return TrackTile(
          track: t,
          likes: widget.likes,
          leadingNumber: i + 1,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: kPaddingPerfil),
          isCurrent: currentUri != null && currentUri == t.uri,
          isPlaying: sonando,
          actions: TrackActions(
            onPlay: () => widget.player.playLista(_urisPopulares, desde: i),
            onPause: () => unawaited(widget.player.togglePlay()),
            onQueue: () async {
              await widget.player.addToQueue(t.uri);
              _toast('Añadida a la cola');
            },
            onIrAlbum: widget.onAbrirAlbumDePista != null && t.album.isNotEmpty
                ? () => widget.onAbrirAlbumDePista!(t)
                : null,
            onIrArtista: widget.onAbrirArtista != null &&
                    t.listaDeArtistas.isNotEmpty
                ? () => widget.onAbrirArtista!(
                      t.listaDeArtistas.first.comoArtista,
                    )
                : null,
            onArtistaTap: widget.onAbrirArtista,
          ),
        );
      },
    );
  }

  Widget _cabecera(BuildContext context, {required bool dosColumnas}) {
    final theme = Theme.of(context);
    final estilo = EstiloNeoFy.de(context);
    final art = _artista.artGrande ?? _artista.art ?? widget.artist.art;
    final generos = _artista.genres.take(3).join(' · ');
    final bio = _artista.biografia?.trim();

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, c) {
              final ancho = c.maxWidth;
              if (!dosColumnas) {
                final anchoFoto = math.min(ancho, 640.0);
                final alto = (anchoFoto * 9 / 16).clamp(180.0, 280.0);
                return ArtImage(
                  url: art,
                  urlGrande: art,
                  size: alto,
                  ancho: anchoFoto,
                  radius: estilo.radio,
                );
              }

              final altoLista = 28.0 + 8 + 64.0 * math.max(_populares.length, 4);
              final alto = altoLista.clamp(220.0, 340.0);
              final anchoFoto = math.min(alto, ancho * 0.42);
              return SizedBox(
                height: alto,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ArtImage(
                      url: art,
                      urlGrande: art,
                      size: alto,
                      ancho: anchoFoto,
                      radius: estilo.radio,
                    ),
                    const SizedBox(width: 16),
                    Expanded(child: _panelDerecho(context, theme)),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 16),
          Text(
            _artista.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.headlineLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          if (_cifrasArtista.isNotEmpty) ...[
            const SizedBox(height: 6),
            for (final cifra in _cifrasArtista)
              T(
                cifra,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
          if (generos.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              generos,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (bio != null && bio.isNotEmpty) ...[
            const SizedBox(height: 12),
            BiografiaTraducida(texto: bio),
          ],
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: _aleatorio,
                icon: const Icon(Icons.shuffle, size: 18),
                label: T('Aleatorio'),
              ),
              OutlinedButton.icon(
                onPressed: _reproducir,
                icon: const Icon(Icons.play_arrow),
                label: T('Reproducir'),
              ),
              ArtistFavoriteButton(
                favoritos: widget.favoritos,
                artista: _artista,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _panelDerecho(BuildContext context, ThemeData theme) {
    if (_cargando) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: SingleChildScrollView(
          child: Text(
            _error!,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
      );
    }
    if (_populares.isEmpty) {
      return Center(
        child: T(
          'Sin canciones que enseñar aquí.',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(kPaddingPerfil, 0, kPaddingPerfil, 4),
          child: T(
            'Canciones más escuchadas',
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        Expanded(
          child: ListView.builder(
            addAutomaticKeepAlives: false,
            padding: EdgeInsets.zero,
            itemCount: _populares.length,
            itemBuilder: (context, i) => _tilePopular(i),
          ),
        ),
      ],
    );
  }

  Widget _errorDeCarga(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error!,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ),
      ),
    );
  }

  Widget _titulo(String texto) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(kPaddingPerfil, 20, kPaddingPerfil, 8),
        child: T(
          texto,
          style: Theme.of(context)
              .textTheme
              .titleLarge
              ?.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

class _TiraApaisada extends StatelessWidget {
  const _TiraApaisada({required this.albumes, required this.onAbrir});

  static const double _ancho = 196;
  static const double _altoFoto = 110;

  final List<Album> albumes;
  final void Function(Album) onAbrir;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final estilo = theme.textTheme.bodySmall ?? const TextStyle(fontSize: 12);
    final radio = EstiloNeoFy.de(context).radio;
    final altoTexto =
        MediaQuery.textScalerOf(context).scale(estilo.fontSize ?? 14) *
            (estilo.height ?? 1.4) *
            2;
    return TiraHorizontal(
      alto: 4 + _altoFoto + 6 + altoTexto.ceilToDouble() + 4,
      centroDeFlechas: 4 + _altoFoto / 2,
      itemCount: albumes.length,
      itemBuilder: (context, i) {
        final a = albumes[i];
        return RegionContextual(
          opciones: () => accionesContextualesDeAlbum(
            context,
            album: a,
            onAbrir: () => onAbrir(a),
          ),
          child: Pulsable(
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: SizedBox(
              width: _ancho,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  mouseCursor: WidgetStateMouseCursor.clickable,
                  onTap: () => onAbrir(a),
                  borderRadius: BorderRadius.circular(radio),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ArtImage(
                        url: a.art,
                        size: _altoFoto,
                        ancho: _ancho,
                        radius: radio,
                      ),
                      const SizedBox(height: 6),
                      Text(a.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              estilo.copyWith(fontWeight: FontWeight.w600)),
                      Text(
                        a.artists,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: estilo.copyWith(
                            color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        );
      },
    );
  }
}

Future<R> _suave<R>(Future<R> futuro, R vacio) async {
  try {
    return await futuro;
  } catch (_) {
    return vacio;
  }
}

@visibleForTesting
List<Playlist> playlistsDelArtista(List<Playlist> listas, String nombre) {
  final clave = nombre.trim().toLowerCase();
  if (clave.isEmpty) return const [];
  final vistos = <String>{};
  final out = <Playlist>[];
  for (final pl in listas) {
    if (pl.id.isEmpty || !vistos.add(pl.id)) continue;
    if (pl.owner.trim().toLowerCase() != clave) continue;
    out.add(pl);
  }
  return out;
}

class _ChipDiscografia extends StatelessWidget {
  const _ChipDiscografia({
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
    return SizedBox(
      height: 32,
      child: Material(
        color: activo ? colores.primary : colores.surfaceContainerHigh,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: WidgetStateMouseCursor.clickable,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: T(
                etiqueta,
                maxLines: 1,
                softWrap: false,
                style: tema.textTheme.labelMedium?.copyWith(
                  color: activo ? colores.onPrimary : colores.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
