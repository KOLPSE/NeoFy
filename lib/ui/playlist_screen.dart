import 'dart:async';

import 'package:flutter/material.dart';

import '../core/followed_playlists_store.dart';
import '../core/liked_store.dart';
import '../core/metadata_sidecar.dart';
import '../core/models.dart';
import '../core/player_state.dart';
import '../core/spotify_api.dart';
import '../core/spotify_pathfinder.dart';
import '../core/temas.dart';
import 'art_image.dart';
import 'boton_descarga.dart';
import 'cabecera_coleccion.dart';
import 'fila_biblioteca_spotify.dart' show textoFijoVisible;
import 'menu_contextual.dart';
import 'playlist_follow_button.dart';
import 'texto_traducido.dart';
import 'track_tile.dart';

class PlaylistScreen extends StatefulWidget {
  const PlaylistScreen({
    super.key,
    required this.api,
    required this.player,
    required this.sidecar,
    required this.playlist,
    required this.likes,
    required this.followed,
    this.onCambioSeguimiento,
    this.onTotalConocido,
    this.onAbrirArtista,
    this.onAbrirAlbumDePista,
  });

  final SpotifyApi api;
  final PlayerController player;
  final MetadataSidecar sidecar;
  final Playlist playlist;
  final LikedStore likes;
  final FollowedPlaylistsStore followed;
  final void Function(Playlist, bool)? onCambioSeguimiento;

  /// Avisa del total real de pistas cuando la lista no lo traía (Free web).
  final void Function(Playlist, int)? onTotalConocido;
  final void Function(Artist)? onAbrirArtista;
  final void Function(Track)? onAbrirAlbumDePista;

  @override
  State<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends State<PlaylistScreen> {
  final _scroll = ScrollController();
  final _filtro = TextEditingController();
  final List<Track> _tracks = [];

  OrdenPistas _orden = OrdenPistas.defecto;
  bool _ascendente = true;

  bool _loading = false;
  bool _hasMore = true;
  String? _error;

  int _offset = 0;
  int? _total;

  bool _viaSidecar = false;

  /// Mayor número que puede salir en la columna «#»: el total anunciado por
  /// Spotify si ya se conoce, para que el ancho no cambie al paginar.
  int get _totalFilas => [
    _tracks.length,
    _total ?? 0,
    widget.playlist.trackCount,
  ].reduce((a, b) => a > b ? a : b);

  /// La columna «Fecha de adición» solo se muestra si al menos una pista la
  /// trae: los respaldos (embed web) y las listas generadas no la tienen y
  /// una columna entera de guiones solo ocupa sitio.
  bool get _hayFechas => _tracks.any((t) => t.addedAt != null);

  /// "Dueño · N canciones"; omite el número mientras no se conozca.
  String _detalleConteo({String extra = ''}) {
    final n = _total ?? (widget.playlist.trackCount > 0 ? widget.playlist.trackCount : null);
    final conteo = n == null ? null : (n == 1 ? '1 canción' : '$n canciones');
    final partes = [
      if (widget.playlist.owner.isNotEmpty) widget.playlist.owner,
      ?conteo,
    ];
    return '${partes.join(' · ')}$extra';
  }

  /// Línea de datos de la cabecera del tema Experimental:
  /// «Propietario • 42 canciones, 2 h 45 min». La duración solo sale cuando
  /// ya están leídas todas las pistas.
  Widget _lineaMeta(BuildContext context) {
    final n = _total ??
        (widget.playlist.trackCount > 0 ? widget.playlist.trackCount : null);
    final conteo = n == null
        ? ''
        : textoFijoVisible(context, n == 1 ? '1 canción' : '$n canciones');
    final completa = !_hasMore && !_loading && _tracks.isNotEmpty;
    final duracion = completa
        ? duracionLargaDeColeccion(
            _tracks.fold<int>(0, (suma, t) => suma + t.durationMs),
          )
        : '';
    return LineaMetaColeccion(
      nombre: widget.playlist.owner,
      partes: [
        if (conteo.isNotEmpty && duracion.isNotEmpty)
          '$conteo, $duracion'
        else
          conteo,
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_error == null && _scroll.position.pixels > _scroll.position.maxScrollExtent - 300) {
        unawaited(_loadMore());
      }
    });
    unawaited(_loadMore());
  }

  @override
  void dispose() {
    _scroll.dispose();
    _filtro.dispose();
    super.dispose();
  }

  void _cambiarOrden(OrdenPistas col) {
    final next = alternarOrdenPistas(_orden, _ascendente, col);
    setState(() {
      _orden = next.orden;
      _ascendente = next.ascendente;
    });
    if (_orden != OrdenPistas.defecto && _hasMore) unawaited(_loadMore());
  }

  Future<void> _loadMore() async {
    if (_loading || !_hasMore) return;
    setState(() => _loading = true);
    try {
      final page = await _pedirPagina();
      if (!mounted) return;
      setState(() {
        _tracks.addAll(page.items);
        _offset += page.rawCount;
        _hasMore = page.hasMore && page.rawCount > 0;
        _error = null;
        final total = page.total;
        if (total != null && total != _total) {
          _total = total;
          if (total != widget.playlist.trackCount) {
            widget.onTotalConocido?.call(widget.playlist, total);
          }
        }
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = switch (e.status) {
        401 => 'Vuelve a conectar tu sesión de Spotify para cargar la playlist.',
        403 => 'Spotify no permite leer esta playlist con la sesión actual.',
        404 => 'No se encontró la playlist o no tienes acceso a ella.',
        _ => '$e',
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) {
        setState(() => _loading = false);
        if (_hasMore && _error == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _scroll.hasClients &&
                (_orden != OrdenPistas.defecto || _filtro.text.trim().isNotEmpty ||
                    _tracks.isEmpty || _scroll.position.maxScrollExtent == 0)) {
              unawaited(_loadMore());
            }
          });
        }
      }
    }
  }

  /// Lee las páginas que falten sin esperar a que se baje por la lista.
  Future<List<Track>> _todasLasPistas() async {
    while (mounted && _hasMore) {
      if (_loading) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        continue;
      }
      await _loadMore();
      if (_error != null) break;
    }
    if (_hasMore) throw StateError('La playlist está incompleta.');
    return List.of(_tracks);
  }

  Future<ApiPage<Track>> _cargarFallbackPlaylist(int errorStatus) async {
    if (widget.sidecar.puedeUsarse && await widget.sidecar.asegurarListo()) {
      final page = await widget.sidecar.playlistItems(
        widget.playlist.id,
        offset: _offset,
        limit: 50,
      );
      if (mounted) setState(() => _viaSidecar = true);
      return page;
    }
    throw ApiException(errorStatus, 'HTTP $errorStatus');
  }

  Future<ApiPage<Track>> _pedirPagina() async {
    if (_viaSidecar) {
      return widget.sidecar.playlistItems(
        widget.playlist.id,
        offset: _offset,
        limit: 50,
      );
    }
    try {
      return await widget.api.playlistItems(
        widget.playlist.id,
        limit: 50,
        offset: _offset,
      );
    } on ApiException catch (e) {
      if (!e.isForbidden && e.status != 401 && e.status != 404) rethrow;
      return _cargarFallbackPlaylist(e.status);
    } on SpotifyPathfinderException catch (e) {
      if (e.status != 403 && e.status != 401) rethrow;
      return _cargarFallbackPlaylist(403);
    }
  }

  Future<void> _remove(Track track) async {
    try {
      await widget.api.removeFromPlaylist(widget.playlist.id, [track.uri]);
      if (!mounted) return;
      setState(() => _tracks.removeWhere((t) => t.uri == track.uri));
      _toast('Quitada de ${widget.playlist.name}');
    } catch (e) {
      _toast('No se pudo quitar: $e');
    }
  }

  Widget _errorConReintento(ThemeData theme) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        _error!,
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      TextButton(
        onPressed: _loading ? null : _loadMore,
        child: const T('Reintentar'),
      ),
    ],
  );

  void _toast(String message) {
    if (!mounted) return;
    unawaited(() async {
      final t = await traducirTexto(context, message);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t), duration: const Duration(seconds: 2)),
      );
    }());
  }

  bool get _ordenOriginal =>
      _orden == OrdenPistas.defecto && _filtro.text.trim().isEmpty;

  Future<void> _reproducir(List<Track> visibles, {int? indice}) async {
    if (_ordenOriginal || (_orden == OrdenPistas.defecto && indice != null)) {
      final t = indice == null ? null : visibles[indice];
      final posicion = t == null ? null : _tracks.indexOf(t);
      return widget.player.playContext(widget.playlist.uri, offset: posicion,
          offsetUri: t?.uri, pista: t);
    }
    if (_hasMore) {
      _toast(_error == null ? 'Espera a que termine de cargar la lista.' :
          'No se ha podido leer la lista de canciones.');
      return;
    }
    await widget.player.playLista([for (final p in visibles) p.uri],
        desde: indice ?? 0, pistas: visibles);
  }

  Widget _construirTile(
    int i,
    List<Track> visibles,
    String? currentUri,
    bool sonando,
    bool nocturno,
  ) {
    final t = visibles[i];
    return TrackTile(
      track: t,
      likes: widget.likes,
      mostrarAlbum: nocturno,
      mostrarFecha: EstiloNeoFy.de(context).esExperimental && _hayFechas,
      margenExterno: EstiloNeoFy.de(context).esExperimental
          ? MedidasTablaPistas.margenExterno
          : 0,
      leadingNumber: i + 1,
      totalFilas: _totalFilas,
      isCurrent: currentUri != null && currentUri == t.uri,
      isPlaying: sonando,
      actions: TrackActions(
        onPlay: () => unawaited(_reproducir(visibles, indice: i)),
        onPause: () => unawaited(widget.player.togglePlay()),
        onQueue: () async {
          await widget.player.addToQueue(t.uri);
          _toast('Añadida a la cola');
        },
        onRemove: () => _remove(t),
        onIrAlbum: widget.onAbrirAlbumDePista != null && t.album.isNotEmpty
            ? () => widget.onAbrirAlbumDePista!(t)
            : null,
        onIrArtista: widget.onAbrirArtista != null &&
                t.listaDeArtistas.isNotEmpty
            ? () => widget.onAbrirArtista!(t.listaDeArtistas.first.comoArtista)
            : null,
        onArtistaTap: widget.onAbrirArtista,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final estilo = EstiloNeoFy.de(context);
    final nocturno = estilo.usaInterfazNocturna;
    final experimental = estilo.esExperimental;
    final visibles = filtrarYOrdenarPistas(_tracks,
        consulta: _filtro.text, columna: _orden, ascendente: _ascendente);
    final barra = BarraFiltroYOrdenPistas(
      controlador: _filtro, total: _tracks.length, visibles: visibles.length,
      orden: _orden,
      onCambiarConsulta: (_) {
        setState(() {});
        if (_filtro.text.trim().isNotEmpty && _hasMore) unawaited(_loadMore());
      },
      onInvertir: () => _cambiarOrden(OrdenPistas.inverso),
      onRestablecerOrden: () => _cambiarOrden(OrdenPistas.defecto),
    );
    final seguir = PlaylistFollowButton(
      estiloSpotify: experimental,
      followed: widget.followed,
      playlist: widget.playlist,
      esPropia:
          widget.playlist.ownerId.isNotEmpty &&
          widget.playlist.ownerId == widget.player.currentUserId,
      onCambio: widget.onCambioSeguimiento,
    );
    final descargar = BotonDescarga(
      player: widget.player,
      lista: widget.playlist.uri,
      pistas: _tracks,
      todas: _todasLasPistas,
      listaCompleta: !_hasMore,
      tamano: experimental ? 30 : 22,
    );

    if (experimental) {
      final mostrarSpinner = _loading;
      return ListenableBuilder(
        listenable: Listenable.merge([widget.player.currentUri, widget.player]),
        builder: (context, _) {
          final currentUri = widget.player.currentUri.value;
          final sonando = widget.player.state.isPlaying;
          return CustomScrollView(
            controller: _scroll,
            slivers: [
              SliverToBoxAdapter(
                child: CabeceraColeccion(
                  portada: widget.playlist.art,
                  etiquetaTipo: 'Playlist',
                  titulo: Text(widget.playlist.name),
                  detalle: _lineaMeta(context),
                  mostrarBarraAcciones: false,
                ),
              ),
              SliverPersistentHeader(
                pinned: true,
                delegate: SliverCabeceraFijaDelegate(
                  alto: BarraAccionesColeccionSticky.altura,
                  builder: (context, encogimiento, _) => BarraAccionesColeccionSticky(
                    scroll: _scroll,
                    fijaArriba: encogimiento > 0,
                    tituloCompacto: widget.playlist.name,
                    onPlay: () => unawaited(
                      _reproducir(visibles),
                    ),
                    onShuffle: () => unawaited(
                      widget.player.ciclarModoAleatorio(likes: widget.likes),
                    ),
                    acciones: [
                      seguir,
                      descargar,
                      Builder(
                        builder: (btnCtx) => IconButton(
                          key: const ValueKey('menu-cabecera-playlist'),
                          tooltip: textoFijoVisible(btnCtx, 'Más opciones'),
                          icon: const Icon(Icons.more_horiz),
                          color: theme.colorScheme.onSurfaceVariant,
                          onPressed: () {
                            final box =
                                btnCtx.findRenderObject() as RenderBox?;
                            final pos = box == null
                                ? Offset.zero
                                : box.localToGlobal(
                                    Offset(0, box.size.height),
                                  );
                            final opciones = accionesContextualesDePlaylist(
                              btnCtx,
                              playlist: widget.playlist,
                              onPlay: widget.playlist.uri.isNotEmpty
                                  ? () => unawaited(
                                        _reproducir(visibles),
                                      )
                                  : null,
                            );
                            unawaited(
                              mostrarMenuContextual(btnCtx, pos, opciones),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_tracks.isNotEmpty)
                SliverToBoxAdapter(
                  child: barra,
                ),
              if (_loading && !_ordenOriginal)
                const SliverToBoxAdapter(child: LinearProgressIndicator(minHeight: 2)),
              SliverPersistentHeader(
                pinned: true,
                delegate: SliverCabeceraFijaDelegate(
                  alto: altoEncabezadoPistas(context),
                  builder: (context, _, _) => EncabezadoPistas(
                    margenExterno: MedidasTablaPistas.margenExterno,
                    mostrarFecha: _hayFechas,
                    totalFilas: _totalFilas,
                    orden: _orden,
                    ascendente: _ascendente,
                    onCambiarOrden: _cambiarOrden,
                  ),
                ),
              ),
              if (_error != null && visibles.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: _errorConReintento(theme),
                    ),
                  ),
                )
              else if (!_loading && _tracks.isNotEmpty && visibles.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: T(
                        'Sin coincidencias para «${_filtro.text.trim()}».',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                )
              else
                SliverList.builder(
                  addAutomaticKeepAlives: false,
                  itemCount: visibles.length + (mostrarSpinner || _error != null ? 1 : 0),
                  itemBuilder: (context, i) {
                    if (i >= visibles.length) {
                      if (_error != null) return _errorConReintento(theme);
                      return const Padding(
                        padding: EdgeInsets.all(16),
                        child: Center(
                          child: SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      );
                    }
                    return _construirTile(
                      i,
                      visibles,
                      currentUri,
                      sonando,
                      true,
                    );
                  },
                ),
            ],
          );
        },
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (nocturno) ...[
          CabeceraColeccion(
            portada: widget.playlist.art,
            titulo: Text(widget.playlist.name),
            detalle: T(_detalleConteo()),
            onPlay: () => _reproducir(visibles),
            acciones: [seguir, descargar],
          ),
          if (_tracks.isNotEmpty) barra,
          EncabezadoPistas(totalFilas: _totalFilas),
        ] else
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                ArtImage(url: widget.playlist.art, size: 96),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.playlist.name,
                        style: theme.textTheme.headlineSmall,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      T(
                        _detalleConteo(
                          extra: _viaSidecar ? ' · leída vía librespot' : '',
                        ),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FilledButton.icon(
                            onPressed: () =>
                                _reproducir(visibles),
                            icon: const Icon(Icons.play_arrow),
                            label: T('Reproducir'),
                          ),
                          const SizedBox(width: 8),
                          seguir,
                          descargar,
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (!nocturno && _tracks.isNotEmpty) barra,
        if (!nocturno) const Divider(height: 1),
        if (_loading && !_ordenOriginal) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: _error != null && _tracks.isEmpty
              ? Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: _errorConReintento(theme),
                    ),
                  ),
                )
              : ListenableBuilder(
                  listenable: Listenable.merge([
                    widget.player.currentUri,
                    widget.player,
                  ]),
                  builder: (context, _) {
                    final currentUri = widget.player.currentUri.value;
                    final sonando = widget.player.state.isPlaying;
                    return ListView.builder(
                      addAutomaticKeepAlives: false,
                      controller: _scroll,
                      itemCount: visibles.length + (_loading || _error != null ? 1 : 0),
                      itemBuilder: (context, i) {
                        if (i >= visibles.length) {
                          if (_error != null) return _errorConReintento(theme);
                          return const Padding(
                            padding: EdgeInsets.all(16),
                            child: Center(
                              child: SizedBox(
                                width: 20,
                                height: 20,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              ),
                            ),
                          );
                        }
                        return _construirTile(
                          i,
                          visibles,
                          currentUri,
                          sonando,
                          nocturno,
                        );
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }
}
