import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_config.dart';
import '../core/auth.dart';
import '../core/liked_store.dart';
import '../core/models.dart';
import '../core/player_state.dart';
import '../core/spotify_api.dart';
import '../core/temas.dart';
import 'boton_descarga.dart';
import 'cabecera_coleccion.dart';
import 'texto_traducido.dart';
import 'track_tile.dart';

class LikedScreen extends StatefulWidget {
  const LikedScreen({
    super.key,
    required this.api,
    required this.auth,
    required this.player,
    required this.playlists,
    required this.likes,
    required this.onReauth,
    this.onConectarWebCatalogo,
    this.onAbrirArtista,
    this.onAbrirAlbumDePista,
  });

  final SpotifyApi api;
  final SpotifyAuth auth;
  final PlayerController player;
  final List<Playlist> playlists;
  final LikedStore likes;
  final Future<void> Function() onReauth;
  final Future<void> Function()? onConectarWebCatalogo;
  final void Function(Artist)? onAbrirArtista;
  final void Function(Track)? onAbrirAlbumDePista;

  @override
  State<LikedScreen> createState() => _LikedScreenState();
}

class _LikedScreenState extends State<LikedScreen> {
  double get _altoFila => EstiloNeoFy.de(context).altoPista;

  static const int _radioPortadas = 25;

  final _scroll = ScrollController();
  final _filtro = TextEditingController();

  OrdenPistas _orden = OrdenPistas.defecto;
  bool _ascendente = true;

  final ValueNotifier<int> _centro = ValueNotifier(0);
  bool _conectandoWeb = false;

  Future<void> _conectarWebYRecargar() async {
    final cb = widget.onConectarWebCatalogo;
    if (cb == null || _conectandoWeb) return;
    setState(() => _conectandoWeb = true);
    try {
      await cb();
      await widget.likes.cargarBiblioteca(forzar: true);
    } finally {
      if (mounted) setState(() => _conectandoWeb = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_alHacerScroll);
    if (widget.auth.hasScope(kScopeLibraryRead)) {
      unawaited(widget.likes.cargarBiblioteca());
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _filtro.dispose();
    _centro.dispose();
    super.dispose();
  }

  void _cambiarOrden(OrdenPistas col) {
    final next = alternarOrdenPistas(_orden, _ascendente, col);
    setState(() {
      _orden = next.orden;
      _ascendente = next.ascendente;
    });
  }

  void _alHacerScroll() {
    if (!_scroll.hasClients) return;
    final desplazamiento = EstiloNeoFy.de(context).esExperimental
        ? (_scroll.offset - 280).clamp(0.0, double.infinity)
        : _scroll.offset;
    final centro =
        ((desplazamiento + _scroll.position.viewportDimension / 2) / _altoFila)
            .round();
    if ((centro - _centro.value).abs() >= 5) _centro.value = centro;
  }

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

  Future<void> _addToPlaylist(Track track) async {
    final pl = await pickPlaylist(context, widget.playlists);
    if (pl == null) return;
    try {
      await widget.api.addToPlaylist(pl.id, [track.uri]);
      _toast('Añadida a ${pl.name}');
    } catch (e) {
      _toast('No se pudo añadir: $e');
    }
  }

  Future<void> _play({int? offset}) async {
    final likes = widget.likes;
    final userId = widget.player.currentUserId;
    final pistaDeInicio = (offset != null &&
            offset >= 0 &&
            offset < likes.biblioteca.length)
        ? likes.biblioteca[offset]
        : null;
    final uriDeInicio = pistaDeInicio?.uri;

    // Usamos el contexto oficial de "Canciones que te gustan" con offset por
    // URI para que arranque en la pista exacta y siga el orden de la lista.
    if (userId != null) {
      await widget.player.playContext(
        SpotifyApi.likedContextUri(userId),
        offset: offset,
        offsetUri: uriDeInicio,
        pista: pistaDeInicio,
      );
      return;
    }

    if (likes.biblioteca.isNotEmpty) {
      final desde = (offset ?? 0).clamp(0, likes.biblioteca.length - 1);
      const maxUris = 100;
      final fin = (desde + maxUris > likes.biblioteca.length)
          ? likes.biblioteca.length
          : desde + maxUris;
      final pistas = likes.biblioteca.sublist(desde, fin);
      await widget.player.playLista(
        [for (final t in pistas) t.uri],
        desde: 0,
        pistas: pistas,
      );
      return;
    }
    _toast('Todavía no sé el id de tu cuenta; espera un momento.');
  }

  String _textoProgreso(LikedStore likes) {
    if (likes.biblioteca.isEmpty) {
      return likes.cargandoBiblioteca ? 'Cargando…' : 'Tu biblioteca guardada';
    }
    if (!likes.cargandoBiblioteca) {
      return '${likes.biblioteca.length} canciones';
    }
    final total = likes.totalBiblioteca;
    return total == null
        ? 'Cargando… ${likes.biblioteca.length}'
        : 'Cargando… ${likes.biblioteca.length} de $total';
  }

  /// Oculta la columna «Fecha de adición» si ninguna canción la trae.
  bool _hayFechas(LikedStore likes) =>
      likes.biblioteca.any((t) => t.addedAt != null);

  /// Mayor número de la columna «#»; usa el total anunciado mientras carga
  /// para que el ancho no salte al pasar de 99 a 100 canciones.
  int _totalFilas(LikedStore likes) {
    final anunciado = likes.totalBiblioteca ?? 0;
    final leidas = likes.biblioteca.length;
    return anunciado > leidas ? anunciado : leidas;
  }

  Widget _construirTile(
    int i,
    LikedStore likes,
    List<Track> visibles,
    String? currentUri,
    bool sonando,
    bool esOrdenOriginal,
    bool mostrarAlbum,
  ) {
    final t = visibles[i];
    final tile = TrackActions(
      onPlay: () {
        if (esOrdenOriginal) {
          unawaited(_play(offset: i));
        } else if (_orden == OrdenPistas.defecto &&
            widget.player.currentUserId != null) {
          final idxOriginal = likes.biblioteca.indexOf(t);
          unawaited(_play(offset: idxOriginal >= 0 ? idxOriginal : null));
        } else {
          final fin =
              (i + 100 > visibles.length) ? visibles.length : i + 100;
          final pistas = visibles.sublist(i, fin);
          unawaited(
            widget.player.playLista(
              [for (final t in pistas) t.uri],
              desde: 0,
              pistas: pistas,
            ),
          );
        }
      },
      onPause: () => unawaited(widget.player.togglePlay()),
      onQueue: () async {
        await widget.player.addToQueue(t.uri);
        _toast('Añadida a la cola');
      },
      onAddToPlaylist: () => _addToPlaylist(t),
      onIrAlbum: widget.onAbrirAlbumDePista != null && t.album.isNotEmpty
          ? () => widget.onAbrirAlbumDePista!(t)
          : null,
      onIrArtista: widget.onAbrirArtista != null &&
              t.listaDeArtistas.isNotEmpty
          ? () => widget.onAbrirArtista!(t.listaDeArtistas.first.comoArtista)
          : null,
      onArtistaTap: widget.onAbrirArtista,
    );
    return ValueListenableBuilder<int>(
      valueListenable: _centro,
      builder: (context, centro, _) => TrackTile(
        key: ValueKey(t.uri),
        track: t,
        likes: likes,
        leadingNumber: i + 1,
        totalFilas: _totalFilas(likes),
        mostrarAlbum: mostrarAlbum,
        mostrarFecha: EstiloNeoFy.de(context).esExperimental &&
            _hayFechas(likes),
        margenExterno: EstiloNeoFy.de(context).esExperimental
            ? MedidasTablaPistas.margenExterno
            : 0,
        isCurrent: currentUri != null && currentUri == t.uri,
        isPlaying: sonando,
        showArt: (i - centro).abs() <= _radioPortadas,
        actions: tile,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final estilo = EstiloNeoFy.de(context);
    final nocturno = estilo.usaInterfazNocturna;
    final experimental = estilo.esExperimental;

    if (!widget.auth.hasScope(kScopeLibraryRead)) return _reauthNotice(theme);

    return AnimatedBuilder(
      animation: widget.likes,
      builder: (context, _) {
        final likes = widget.likes;
        final visibles = experimental
            ? filtrarYOrdenarPistas(
                likes.biblioteca,
                consulta: _filtro.text,
                columna: _orden,
                ascendente: _ascendente,
              )
            : likes.biblioteca;
        final esOrdenOriginal =
            _orden == OrdenPistas.defecto && _filtro.text.trim().isEmpty;

        final descargar = BotonDescarga(
          player: widget.player,
          lista: 'favoritas',
          pistas: likes.biblioteca,
          todas: () async {
            while (likes.cargandoBiblioteca) {
              await Future<void>.delayed(const Duration(milliseconds: 100));
            }
            await likes.cargarBiblioteca();
            return List.of(likes.biblioteca);
          },
          tamano: experimental ? 30 : 22,
        );

        if (experimental) {
          final refrescar = BotonAccionColeccion(
            tooltip: 'Volver a leer la biblioteca desde Spotify',
            icono: Icons.refresh_rounded,
            tamanoIcono: 28,
            onPressed: likes.cargandoBiblioteca
                ? null
                : () => unawaited(likes.cargarBiblioteca(forzar: true)),
          );
          return ListenableBuilder(
            listenable: Listenable.merge([
              widget.player.currentUri,
              widget.player,
            ]),
            builder: (context, _) {
              final currentUri = widget.player.currentUri.value;
              final sonando = widget.player.state.isPlaying;
              return CustomScrollView(
                controller: _scroll,
                slivers: [
                  SliverToBoxAdapter(
                    child: CabeceraColeccion(
                      etiquetaTipo: 'Playlist',
                      colorAcentoFondo: const Color(0xFF5038A0),
                      caratula: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Color(0xFF450AF5),
                              Color(0xFF8E8EE5),
                              Color(0xFFC4EFD9),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: LayoutBuilder(
                          builder: (context, c) => Icon(
                            Icons.favorite_rounded,
                            size: c.maxWidth * 0.4,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      titulo: const T('Canciones que te gustan'),
                      detalle: T(_textoProgreso(likes)),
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
                        tituloCompacto: 'Canciones que te gustan',
                        traducirTituloCompacto: true,
                        onPlay: () => _play(),
                        onShuffle: () => unawaited(
                          widget.player.ciclarModoAleatorio(likes: likes),
                        ),
                        acciones: [descargar, refrescar],
                      ),
                    ),
                  ),
                  if (likes.cargandoBiblioteca)
                    SliverToBoxAdapter(
                      child: LinearProgressIndicator(
                        minHeight: 2,
                        value: (likes.totalBiblioteca ?? 0) > 0
                            ? (likes.biblioteca.length /
                                    likes.totalBiblioteca!)
                                .clamp(0.0, 1.0)
                            : null,
                      ),
                    ),
                  if (likes.biblioteca.isNotEmpty)
                    SliverToBoxAdapter(
                      child: BarraFiltroYOrdenPistas(
                        controlador: _filtro,
                        total: likes.biblioteca.length,
                        visibles: visibles.length,
                        orden: _orden,
                        onCambiarConsulta: (_) => setState(() {}),
                        onRestablecerOrden: () =>
                            _cambiarOrden(OrdenPistas.defecto),
                      ),
                    ),
                  SliverPersistentHeader(
                    pinned: true,
                    delegate: SliverCabeceraFijaDelegate(
                      alto: altoEncabezadoPistas(context),
                      builder: (context, _, _) => EncabezadoPistas(
                        margenExterno: MedidasTablaPistas.margenExterno,
                        mostrarFecha: _hayFechas(likes),
                        totalFilas: _totalFilas(likes),
                        orden: _orden,
                        ascendente: _ascendente,
                        onCambiarOrden: _cambiarOrden,
                      ),
                    ),
                  ),
                  if (likes.errorBiblioteca != null && likes.biblioteca.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: _errorLikes(context, theme, likes),
                    )
                  else if (likes.biblioteca.isNotEmpty && visibles.isEmpty)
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
                    SliverFixedExtentList.builder(
                      itemExtent: _altoFila,
                      itemCount: visibles.length,
                      itemBuilder: (context, i) => _construirTile(
                        i,
                        likes,
                        visibles,
                        currentUri,
                        sonando,
                        esOrdenOriginal,
                        true,
                      ),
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
                caratula: DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.favorite_rounded,
                    size: 42,
                    color: theme.colorScheme.primary,
                  ),
                ),
                titulo: const T('Canciones que te gustan'),
                detalle: T(_textoProgreso(likes)),
                onPlay: () => _play(),
                acciones: [
                  descargar,
                  IconButton(
                    tooltip: 'Volver a leer la biblioteca desde Spotify',
                    icon: const Icon(Icons.refresh),
                    onPressed: likes.cargandoBiblioteca
                        ? null
                        : () => unawaited(likes.cargarBiblioteca(forzar: true)),
                  ),
                ],
              ),
              EncabezadoPistas(totalFilas: _totalFilas(likes)),
            ] else
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                child: Row(
                  children: [
                    Container(
                      width: 96,
                      height: 96,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            theme.colorScheme.primary,
                            theme.colorScheme.tertiary,
                          ],
                        ),
                      ),
                      child: const Icon(
                        Icons.favorite,
                        color: Colors.white,
                        size: 40,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          T(
                            'Canciones que te gustan',
                            style: theme.textTheme.headlineSmall,
                          ),
                          const SizedBox(height: 4),
                          T(
                            _textoProgreso(likes),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              FilledButton.icon(
                                onPressed: () => _play(),
                                icon: const Icon(Icons.play_arrow),
                                label: T('Reproducir'),
                              ),
                              const SizedBox(width: 8),
                              descargar,
                              IconButton(
                                tooltip:
                                    'Volver a leer la biblioteca desde Spotify',
                                icon: const Icon(Icons.refresh),
                                onPressed: likes.cargandoBiblioteca
                                    ? null
                                    : () => unawaited(
                                        likes.cargarBiblioteca(forzar: true),
                                      ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            if (likes.cargandoBiblioteca)
              LinearProgressIndicator(
                minHeight: 2,
                value: (likes.totalBiblioteca ?? 0) > 0
                    ? (likes.biblioteca.length / likes.totalBiblioteca!).clamp(
                        0.0,
                        1.0,
                      )
                    : null,
              )
            else if (!nocturno)
              const Divider(height: 1),
            Expanded(
              child: likes.errorBiblioteca != null && likes.biblioteca.isEmpty
                  ? _errorLikes(context, theme, likes)
                  : _lista(likes, visibles),
            ),
          ],
        );
      },
    );
  }

  Widget _errorLikes(BuildContext context, ThemeData theme, LikedStore likes) {
    final err = likes.errorBiblioteca ?? '';
    final esWeb403 = (widget.auth.webCatalogRequired.value ||
            err.contains('403') ||
            err.toLowerCase().contains('forbidden')) &&
        widget.onConectarWebCatalogo != null;
    if (!esWeb403) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            err,
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.colorScheme.error),
          ),
        ),
      );
    }
    final colores = theme.colorScheme;
    return Center(
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.public_outlined, size: 32, color: colores.primary),
                const SizedBox(height: 8),
                T(
                  'Conecta la sesión web para tu biblioteca Free',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                T(
                  'Spotify limita esta lectura en cuentas Free. Conecta la sesión web una vez para cargar tus listas, Me gusta e Inicio.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colores.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: _conectandoWeb ? null : _conectarWebYRecargar,
                      icon: _conectandoWeb
                          ? const SizedBox.square(
                              dimension: 15,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.login, size: 17),
                      label: T(
                        _conectandoWeb ? 'Conectando…' : 'Conectar sesión web',
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => unawaited(likes.cargarBiblioteca(forzar: true)),
                      icon: const Icon(Icons.refresh, size: 17),
                      label: const T('Reintentar'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _lista(LikedStore likes, List<Track> visibles) {
    final esOrdenOriginal =
        _orden == OrdenPistas.defecto && _filtro.text.trim().isEmpty;
    return ListenableBuilder(
      listenable: Listenable.merge([widget.player.currentUri, widget.player]),
      builder: (context, _) {
        final currentUri = widget.player.currentUri.value;
        final sonando = widget.player.state.isPlaying;
        return ListView.builder(
          controller: _scroll,
          itemExtent: _altoFila,
          itemCount: visibles.length,
          itemBuilder: (context, i) => _construirTile(
            i,
            likes,
            visibles,
            currentUri,
            sonando,
            esOrdenOriginal,
            EstiloNeoFy.de(context).usaInterfazNocturna,
          ),
        );
      },
    );
  }

  Widget _reauthNotice(ThemeData theme) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.lock_outline,
                size: 40,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 16),
              T('Hace falta un permiso más', style: theme.textTheme.titleLarge),
              const SizedBox(height: 8),
              T(
                'Para ver tus canciones guardadas necesitas dar el permiso «user-library-read».\n\n'
                'Solo tienes que volver a iniciar sesión en Spotify. No perderás nada.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: widget.onReauth,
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
