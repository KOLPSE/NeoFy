import 'dart:async';

import 'package:flutter/material.dart';

import '../core/artistas_favoritos_store.dart';
import '../core/liked_store.dart';
import '../core/metadata_sidecar.dart';
import '../core/models.dart';
import '../core/player_state.dart';
import '../core/spotify_api.dart';
import '../core/temas.dart';
import 'art_image.dart';
import 'artist_favorite_button.dart';
import 'boton_descarga.dart';
import 'cabecera_coleccion.dart';
import 'fila_biblioteca_spotify.dart' show textoFijoVisible;
import 'linea_de_artistas.dart';
import 'texto_traducido.dart';
import 'track_tile.dart';

class AlbumScreen extends StatefulWidget {
  const AlbumScreen({
    super.key,
    required this.api,
    required this.player,
    required this.likes,
    required this.favoritos,
    required this.album,
    this.sidecar,
    this.artistaOrigen,
    this.onAbrirArtista,
  });

  final SpotifyApi api;
  final PlayerController player;
  final LikedStore likes;
  final ArtistasFavoritosStore favoritos;
  final Album album;
  final MetadataSidecar? sidecar;
  final Artist? artistaOrigen;
  final void Function(Artist artista)? onAbrirArtista;

  @override
  State<AlbumScreen> createState() => _AlbumScreenState();
}

class _AlbumScreenState extends State<AlbumScreen> {
  final _scroll = ScrollController();
  List<Track> _tracks = const [];
  final _filtro = TextEditingController();
  OrdenPistas _orden = OrdenPistas.defecto;
  bool _ascendente = true;

  void _cambiarOrden(OrdenPistas columna) {
    final nuevo = alternarOrdenPistas(_orden, _ascendente, columna);
    setState(() {
      _orden = nuevo.orden;
      _ascendente = nuevo.ascendente;
    });
  }
  bool _cargando = true;
  String? _error;
  bool _guardado = false;
  bool _guardando = false;

  @override
  void initState() {
    super.initState();
    unawaited(_cargar());
    unawaited(_comprobarGuardado());
  }

  Future<void> _comprobarGuardado() async {
    if (widget.album.id.isEmpty) return;
    try {
      final si = await widget.api.isAlbumSaved(widget.album.id);
      if (!mounted) return;
      setState(() => _guardado = si);
    } catch (_) {}
  }

  Future<void> _alternarGuardado() async {
    if (_guardando || widget.album.id.isEmpty) return;
    final destino = !_guardado;
    setState(() {
      _guardando = true;
      _guardado = destino;
    });
    try {
      if (destino) {
        await widget.api.saveAlbum(widget.album.id);
        _toast('Álbum guardado en tu biblioteca');
      } else {
        await widget.api.removeSavedAlbum(widget.album.id);
        _toast('Álbum quitado de tu biblioteca');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _guardado = !destino);
      _toast('No se pudo actualizar tu biblioteca: $e');
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  void dispose() {
    _filtro.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    try {
      List<Track> t;
      final sidecar = widget.sidecar;
      if (sidecar != null &&
          sidecar.puedeUsarse &&
          widget.api.esperaDe('/albums') != null &&
          await sidecar.asegurarListo()) {
        t = await sidecar.albumTracks(widget.album.id);
      } else {
        try {
          t = await widget.api.albumTracks(widget.album.id);
        } catch (e) {
          if (sidecar != null &&
              sidecar.puedeUsarse &&
              await sidecar.asegurarListo()) {
            t = await sidecar.albumTracks(widget.album.id);
          } else {
            rethrow;
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _tracks = t;
        _cargando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is ApiException && e.isForbidden
            ? 'Spotify no permite ver las canciones de este álbum (límite de Modo Desarrollo).'
            : 'No se pueden cargar las canciones.\n$e';
        _cargando = false;
      });
    }
  }

  Widget _descargar({double tamano = 22}) => BotonDescarga(
        player: widget.player,
        lista: 'spotify:album:${widget.album.id}',
        pistas: _tracks,
        tamano: tamano,
      );

  bool get _usarContexto => widget.album.uri.isNotEmpty &&
      _orden == OrdenPistas.defecto && _filtro.text.trim().isEmpty;

  Future<void> _reproducir(List<Track> pistas, [int desde = 0]) =>
      widget.player.playLista([for (final t in pistas) t.uri], desde: desde, pistas: pistas);

  Artist? get _artistaDelDisco {
    final origen = widget.artistaOrigen;
    if (origen != null && origen.id.isNotEmpty) return origen;
    final principal = widget.album.artistaPrincipal;
    if (principal != null && principal.sePuedeAbrir) {
      return principal.comoArtista;
    }
    if (_tracks.isNotEmpty) {
      for (final a in _tracks.first.listaDeArtistas) {
        if (a.sePuedeAbrir) return a.comoArtista;
      }
    }
    return null;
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

  void _abrirArtista(Artist a) {
    widget.onAbrirArtista?.call(a);
  }

  String get _subtitulo {
    final partes = <String>[
      if (widget.album.anio != null) widget.album.anio!,
      if (_cargando)
        'Cargando…'
      else if (_tracks.isNotEmpty)
        _tracks.length == 1 ? '1 canción' : '${_tracks.length} canciones',
    ];
    return partes.join(' · ');
  }

  /// Datos de la cabecera del tema Experimental tras el artista:
  /// «1982», «9 canciones, 42 min».
  List<String> _partesMeta(BuildContext context) {
    final conteo = _tracks.isEmpty
        ? ''
        : textoFijoVisible(
            context,
            _tracks.length == 1 ? '1 canción' : '${_tracks.length} canciones',
          );
    final duracion = _cargando || _tracks.isEmpty
        ? ''
        : duracionLargaDeColeccion(
            _tracks.fold<int>(0, (suma, t) => suma + t.durationMs),
          );
    return [
      if (widget.album.anio != null) widget.album.anio!,
      if (conteo.isNotEmpty && duracion.isNotEmpty)
        '$conteo, $duracion'
      else if (conteo.isNotEmpty)
        conteo
      else if (_cargando)
        textoFijoVisible(context, 'Cargando…'),
    ];
  }

  Widget _construirTile(int i, List<Track> visibles, String? currentUri, bool sonando) {
    final t = visibles[i];
    final experimental = EstiloNeoFy.de(context).esExperimental;
    return TrackTile(
      track: t,
      likes: widget.likes,
      mostrarPortada: false,
      margenExterno: experimental ? MedidasTablaPistas.margenExterno : 0,
      leadingNumber: i + 1,
      totalFilas: _tracks.length,
      isCurrent: currentUri != null && currentUri == t.uri,
      isPlaying: sonando,
      actions: TrackActions(
        onPlay: () => _usarContexto
            ? widget.player.playContext(
                widget.album.uri,
                offset: i,
                offsetUri: t.uri,
                pista: t,
              )
            : _reproducir(visibles, i),
        onPause: () => unawaited(widget.player.togglePlay()),
        onQueue: () async {
          await widget.player.addToQueue(t.uri);
          _toast('Añadida a la cola');
        },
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
    final experimental = EstiloNeoFy.de(context).esExperimental;
    final artista = _artistaDelDisco;
    final listaArtistas = widget.album.listaDeArtistas.isNotEmpty
        ? widget.album.listaDeArtistas
        : (artista != null
            ? [
                ArtistaDePista(
                  id: artista.id,
                  uri: artista.uri,
                  name: artista.name,
                ),
              ]
            : const <ArtistaDePista>[]);
    final visibles = filtrarYOrdenarPistas(_tracks,
        consulta: _filtro.text, columna: _orden, ascendente: _ascendente);
    final barra = BarraFiltroYOrdenPistas(
      controlador: _filtro, total: _tracks.length, visibles: visibles.length,
      orden: _orden, onCambiarConsulta: (_) => setState(() {}),
      onInvertir: () => _cambiarOrden(OrdenPistas.inverso),
      onRestablecerOrden: () => _cambiarOrden(OrdenPistas.defecto),
    );
    final onReproducir = visibles.isEmpty && !_usarContexto
        ? null
        : () => _usarContexto
            ? widget.player.playContext(widget.album.uri)
            : _reproducir(visibles);

    if (experimental) {
      final artistasWidget = listaArtistas.isNotEmpty
          ? LineaDeArtistas(
              artistas: listaArtistas,
              texto: widget.album.artists,
              estilo: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurface,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
              onAbrir: widget.onAbrirArtista == null
                  ? null
                  : (a) => _abrirArtista(a.comoArtista),
            )
          : null;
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
                  portada: widget.album.art,
                  etiquetaTipo: 'Álbum',
                  superior: widget.artistaOrigen == null
                      ? null
                      : TextButton.icon(
                          onPressed: () =>
                              _abrirArtista(widget.artistaOrigen!),
                          icon: const Icon(Icons.arrow_back, size: 18),
                          label: T('Volver a ${widget.artistaOrigen!.name}'),
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                  titulo: Text(widget.album.name),
                  detalle: LineaMetaColeccion(
                    nombre: widget.album.artists,
                    nombreWidget: artistasWidget,
                    partes: _partesMeta(context),
                  ),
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
                    tituloCompacto: widget.album.name,
                    onPlay: onReproducir,
                    onShuffle: () => unawaited(
                      widget.player.ciclarModoAleatorio(likes: widget.likes),
                    ),
                    acciones: [
                      BotonAccionColeccion(
                        tooltip: _guardado
                            ? 'Quitar álbum de tu biblioteca'
                            : 'Guardar álbum en tu biblioteca',
                        icono: _guardado
                            ? Icons.check_circle_rounded
                            : Icons.add_circle_outline_rounded,
                        activo: _guardado,
                        tamanoIcono: 30,
                        onPressed: _guardando ? null : _alternarGuardado,
                      ),
                      _descargar(tamano: 30),
                      if (artista != null)
                        ArtistFavoriteButton(
                          favoritos: widget.favoritos,
                          artista: artista,
                        ),
                    ],
                  ),
                ),
              ),
              if (_tracks.isNotEmpty) SliverToBoxAdapter(child: barra),
              SliverPersistentHeader(
                pinned: true,
                delegate: SliverCabeceraFijaDelegate(
                  alto: altoEncabezadoPistas(context),
                  builder: (context, _, _) => EncabezadoPistas(
                    margenExterno: MedidasTablaPistas.margenExterno,
                    mostrarAlbum: false,
                    orden: _orden,
                    ascendente: _ascendente,
                    onCambiarOrden: _cambiarOrden,
                    totalFilas: _tracks.length,
                  ),
                ),
              ),
              if (_cargando)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                )
              else if (visibles.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: T(
                        _tracks.isEmpty ? 'Este disco no tiene canciones que enseñar.' : 'Sin coincidencias.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                )
              else ...[
                SliverList.builder(
                  addAutomaticKeepAlives: false,
                  itemCount: visibles.length,
                  itemBuilder: (context, i) =>
                      _construirTile(i, visibles, currentUri, sonando),
                ),
                if ((widget.album.releaseDate?.isNotEmpty ?? false) ||
                    widget.album.copyrights.isNotEmpty ||
                    (widget.album.label?.isNotEmpty ?? false))
                  SliverToBoxAdapter(
                    child: Padding(
                      key: const ValueKey('pie-album-experimental'),
                      padding: const EdgeInsets.fromLTRB(32, 24, 32, 36),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (widget.album.releaseDate?.isNotEmpty ?? false)
                            Text(
                              () {
                                final raw = widget.album.releaseDate!;
                                final fecha = DateTime.tryParse(raw);
                                if (fecha != null && raw.length >= 10) {
                                  return MaterialLocalizations.of(
                                    context,
                                  ).formatMediumDate(fecha);
                                }
                                return raw;
                              }(),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          for (final c in widget.album.copyrights)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                c,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          if (widget.album.copyrights.isEmpty &&
                              (widget.album.label?.isNotEmpty ?? false))
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                '© ${widget.album.anio ?? ''} ${widget.album.label!}'
                                    .trim(),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ],
          );
        },
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ArtImage(url: widget.album.art, size: 96),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.artistaOrigen != null) ...[
                      TextButton.icon(
                        onPressed: () => _abrirArtista(widget.artistaOrigen!),
                        icon: const Icon(Icons.arrow_back, size: 18),
                        label: T('Volver a ${widget.artistaOrigen!.name}'),
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                      const SizedBox(height: 4),
                    ],
                    Text(widget.album.name,
                        style: theme.textTheme.headlineSmall,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 4),
                    if (listaArtistas.isNotEmpty)
                      LineaDeArtistas(
                        artistas: listaArtistas,
                        texto: widget.album.artists,
                        estilo: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        onAbrir: widget.onAbrirArtista == null
                            ? null
                            : (a) => _abrirArtista(a.comoArtista),
                      )
                    else if (widget.album.artists.isNotEmpty)
                      Text(
                        widget.album.artists,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    if (_subtitulo.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      T(
                        _subtitulo,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FilledButton.icon(
                          onPressed: onReproducir,
                          icon: const Icon(Icons.play_arrow),
                          label: T('Reproducir'),
                        ),
                        _descargar(),
                        if (artista != null)
                          ArtistFavoriteButton(
                            favoritos: widget.favoritos,
                            artista: artista,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        if (_tracks.isNotEmpty) barra,
        Expanded(child: _lista(theme, visibles)),
      ],
    );
  }

  Widget _lista(ThemeData theme, List<Track> visibles) {
    if (_cargando) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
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
    if (_tracks.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: T('Este disco no tiene canciones que enseñar.',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ),
      );
    }

    return ListenableBuilder(
      listenable: Listenable.merge([widget.player.currentUri, widget.player]),
      builder: (context, _) {
        final currentUri = widget.player.currentUri.value;
        final sonando = widget.player.state.isPlaying;
        return ListView.builder(
          addAutomaticKeepAlives: false,
          itemCount: visibles.length,
          itemBuilder: (context, i) => _construirTile(i, visibles, currentUri, sonando),
        );
      },
    );
  }
}
