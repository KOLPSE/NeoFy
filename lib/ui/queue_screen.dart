import 'dart:async';

import 'package:flutter/material.dart';

import '../core/home_store.dart';
import '../core/liked_store.dart';
import '../core/models.dart';
import '../core/player_state.dart';
import '../core/spotify_api.dart';
import '../core/temas.dart';
import 'controles_neofy.dart';
import 'fila_biblioteca_spotify.dart' show textoFijoVisible;
import 'texto_traducido.dart';
import 'track_tile.dart';

class QueueScreen extends StatefulWidget {
  const QueueScreen({
    super.key,
    required this.api,
    required this.player,
    required this.likes,
    this.onClose,
    this.home,
    this.playlists = const [],
    this.contextoTitulo,
    this.onAbrirContexto,
    this.onAbrirArtista,
    this.onAbrirAlbumDePista,
  });

  final SpotifyApi api;
  final PlayerController player;
  final LikedStore likes;
  final VoidCallback? onClose;
  final HomeStore? home;
  final List<Playlist> playlists;
  final String? contextoTitulo;
  final VoidCallback? onAbrirContexto;
  final void Function(Artist)? onAbrirArtista;
  final void Function(Track)? onAbrirAlbumDePista;

  @override
  State<QueueScreen> createState() => _QueueScreenState();
}

class _QueueScreenState extends State<QueueScreen> {
  List<Track> _queue = const [];
  bool _loading = true;
  String? _error;
  bool _verRecientes = false;
  int _peticion = 0;
  String? _lastTrackUri;
  int _lastManualCount = 0;
  int _lastQueueVersion = 0;

  @override
  void initState() {
    super.initState();
    _lastTrackUri =
        widget.player.currentUri.value ?? widget.player.state.track?.uri;
    _lastManualCount = widget.player.colaManual.length;
    _lastQueueVersion = widget.player.versionCola;
    if (widget.player.usaMotorYouTube) {
      _loading = false;
      _error = null;
      _queue = List<Track>.of(widget.player.colaFallback);
    } else {
      unawaited(_load());
    }
    widget.player.currentUri.addListener(_onPlayerChanged);
    widget.player.addListener(_onColaManualCambio);
  }

  @override
  void didUpdateWidget(covariant QueueScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      oldWidget.player.currentUri.removeListener(_onPlayerChanged);
      oldWidget.player.removeListener(_onColaManualCambio);
      widget.player.currentUri.addListener(_onPlayerChanged);
      widget.player.addListener(_onColaManualCambio);
      _onPlayerChanged();
    }
  }

  @override
  void dispose() {
    widget.player.currentUri.removeListener(_onPlayerChanged);
    widget.player.removeListener(_onColaManualCambio);
    super.dispose();
  }

  void _onPlayerChanged() {
    final uri = widget.player.currentUri.value ?? widget.player.state.track?.uri;
    if (uri != _lastTrackUri) {
      _lastTrackUri = uri;
      unawaited(_load());
    }
  }

  void _onColaManualCambio() {
    if (widget.player.usaMotorYouTube) {
      final version = widget.player.versionCola;
      if (version != _lastQueueVersion) {
        _lastQueueVersion = version;
        unawaited(_load());
      }
      return;
    }
    final total = widget.player.colaManual.length;
    if (total != _lastManualCount) {
      _lastManualCount = total;
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    if (widget.player.usaMotorYouTube) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = null;
          _queue = List<Track>.of(widget.player.colaFallback);
        });
      }
      return;
    }
    if (!widget.player.isPremium) return;
    final peticion = ++_peticion;
    try {
      final q = await widget.api.queue();
      if (!mounted || peticion != _peticion) return;
      setState(() {
        _queue = q;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (mounted && peticion == _peticion) {
        setState(() {
          _error = '$e';
          _loading = false;
        });
      }
    }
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

  TrackActions _accionesPista(Track t, {bool incluirPlay = true}) {
    final experimental = EstiloNeoFy.de(context).esExperimental;
    return TrackActions(
      onPlay: incluirPlay && widget.player.puedeReproducir
          ? () => widget.player.playTrack(t.uri)
          : null,
      onPause: experimental && widget.player.puedeReproducir
          ? () => unawaited(widget.player.togglePlay())
          : null,
      onQueue: experimental && widget.player.puedeReproducir && t.uri.isNotEmpty
          ? () async {
              await widget.player.addToQueue(t.uri);
              _toast('Añadida a la cola');
            }
          : null,
      onAddToPlaylist:
          experimental && !t.isEpisode && widget.playlists.isNotEmpty
          ? () => _addToPlaylist(t)
          : null,
      onIrAlbum: experimental &&
              widget.onAbrirAlbumDePista != null &&
              t.album.isNotEmpty
          ? () => widget.onAbrirAlbumDePista!(t)
          : null,
      onIrArtista: experimental &&
              widget.onAbrirArtista != null &&
              t.listaDeArtistas.isNotEmpty
          ? () => widget.onAbrirArtista!(t.listaDeArtistas.first.comoArtista)
          : null,
      onArtistaTap: experimental ? widget.onAbrirArtista : null,
    );
  }

  Widget _recientes(HomeStore home) => AnimatedBuilder(
    animation: home,
    builder: (context, _) {
      if (home.recientes.isEmpty) {
        return const Center(child: T('Aún no hay escuchas recientes.'));
      }
      final experimental = EstiloNeoFy.de(context).esExperimental;
      return ListView.builder(
        addAutomaticKeepAlives: false,
        itemCount: home.recientes.length,
        itemBuilder: (context, index) {
          final track = home.recientes[index];
          return TrackTile(
            track: track,
            likes: experimental && !track.isEpisode ? widget.likes : null,
            actions: _accionesPista(track),
          );
        },
      );
    },
  );

  void _borrarColaManual() {
    final urisManuales = Set<String>.from(widget.player.colaManual);
    widget.player.limpiarColaManual();
    setState(() {
      _queue = _queue
          .where((t) => !urisManuales.contains(t.uri))
          .toList(growable: false);
    });
  }

  Widget _cabeceraSeccionCola(
    ThemeData theme,
    String texto, {
    bool mostrarBorrarCola = false,
    String? nombreContextoEnlace,
    VoidCallback? onAbrirOrigen,
  }) {
    final estiloTitulo = theme.textTheme.titleMedium?.copyWith(
      fontSize: 16,
      fontWeight: FontWeight.w700,
      color: theme.colorScheme.onSurface,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Row(
        children: [
          Expanded(
            child: nombreContextoEnlace != null && onAbrirOrigen != null
                ? InkWell(
                  mouseCursor: WidgetStateMouseCursor.clickable,
                    key: const ValueKey('enlace-origen-cola'),
                    onTap: onAbrirOrigen,
                    borderRadius: BorderRadius.circular(4),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: textoFijoVisible(context, 'Siguiente de: '),
                          ),
                          TextSpan(
                            text: nombreContextoEnlace,
                            style: TextStyle(
                              decoration: TextDecoration.underline,
                              decorationColor: theme.colorScheme.onSurface
                                  .withValues(alpha: 0.55),
                            ),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: estiloTitulo,
                    ),
                  )
                : T(
                    texto,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: estiloTitulo,
                  ),
          ),
          if (mostrarBorrarCola) ...[
            const SizedBox(width: 8),
            OutlinedButton(
              key: const ValueKey('boton-borrar-cola'),
              onPressed: _borrarColaManual,
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                minimumSize: const Size(0, 28),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                side: BorderSide(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.30),
                ),
                shape: const StadiumBorder(),
                textStyle: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: const T('Borrar cola'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _listaColaExperimental(ThemeData theme) {
    final pendientesManual = List<String>.from(widget.player.colaManual);
    final manuales = <Track>[];
    final contexto = <Track>[];
    for (final t in _queue) {
      final pos = pendientesManual.indexOf(t.uri);
      if (pos >= 0) {
        pendientesManual.removeAt(pos);
        manuales.add(t);
      } else {
        contexto.add(t);
      }
    }

    final tituloContexto = widget.contextoTitulo?.trim();
    final tieneContexto = tituloContexto != null &&
        tituloContexto.isNotEmpty &&
        tituloContexto != 'Reproduciendo';
    final current = widget.player.state.track;
    final onAbrirOrigen = widget.onAbrirContexto ??
        (current != null &&
                current.album.isNotEmpty &&
                widget.onAbrirAlbumDePista != null
            ? () => widget.onAbrirAlbumDePista!(current)
            : null);

    final entradas = <_EntradaCola>[];
    if (manuales.isNotEmpty) {
      entradas.add(
        const _EntradaHeaderCola(
          'Siguiente en la cola',
          mostrarBorrarCola: true,
        ),
      );
      for (var i = 0; i < manuales.length; i++) {
        entradas.add(_EntradaPistaCola(manuales[i], i + 1));
      }
    }
    if (contexto.isNotEmpty) {
      entradas.add(
        _EntradaHeaderCola(
          tieneContexto ? 'Siguiente de: $tituloContexto' : 'A continuación',
          nombreContextoEnlace: tieneContexto ? tituloContexto : null,
        ),
      );
      for (var i = 0; i < contexto.length; i++) {
        entradas.add(_EntradaPistaCola(contexto[i], manuales.length + i + 1));
      }
    }

    return ListView.builder(
      addAutomaticKeepAlives: false,
      itemCount: entradas.length,
      itemBuilder: (context, i) => switch (entradas[i]) {
        _EntradaHeaderCola(
          :final texto,
          :final mostrarBorrarCola,
          :final nombreContextoEnlace,
        ) =>
          _cabeceraSeccionCola(
            theme,
            texto,
            mostrarBorrarCola: mostrarBorrarCola,
            nombreContextoEnlace: nombreContextoEnlace,
            onAbrirOrigen: onAbrirOrigen,
          ),
        _EntradaPistaCola(:final track, :final numero) => TrackTile(
          track: track,
          likes: track.isEpisode ? null : widget.likes,
          leadingNumber: numero,
          totalFilas: _queue.length,
          actions: _accionesPista(track),
        ),
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final experimental = EstiloNeoFy.de(context).esExperimental;
    final current = widget.player.state.track;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: experimental
              ? const EdgeInsets.fromLTRB(16, 14, 12, 6)
              : const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Row(
            children: [
              T(
                'Cola',
                style: experimental
                    ? theme.textTheme.titleMedium?.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      )
                    : theme.textTheme.headlineSmall,
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Actualizar',
                iconSize: experimental ? 18 : null,
                icon: const Icon(Icons.refresh),
                onPressed: widget.player.puedeReproducir ? _load : null,
              ),
              if (widget.onClose != null)
                IconButton(
                  tooltip: 'Cerrar cola',
                  iconSize: experimental ? 18 : null,
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.close),
                ),
            ],
          ),
        ),
        if (widget.home != null)
          experimental
              ? _pestanasColaExperimental(theme)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: SegmentadoNeoFy<bool>(
                    seleccion: _verRecientes,
                    onChanged: (recientes) {
                      setState(() => _verRecientes = recientes);
                      if (_verRecientes) unawaited(widget.home!.cargar());
                    },
                    segmentos: const [
                      SegmentoNeoFy(valor: false, etiqueta: 'A continuación'),
                      SegmentoNeoFy(valor: true, etiqueta: 'Recientes'),
                    ],
                  ),
                ),
        if (!_verRecientes && current != null) ...[
          Padding(
            padding: experimental
                ? const EdgeInsets.fromLTRB(16, 8, 16, 4)
                : const EdgeInsets.symmetric(horizontal: 20),
            child: T(
              experimental ? 'Sonando ahora' : 'SONANDO AHORA',
              style: experimental
                  ? theme.textTheme.titleMedium?.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.onSurface,
                    )
                  : theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
            ),
          ),
          TrackTile(
            track: current,
            likes: current.isEpisode ? null : widget.likes,
            isCurrent: true,
            isPlaying: widget.player.state.isPlaying,
            actions: experimental
                ? _accionesPista(current, incluirPlay: false)
                : const TrackActions(),
          ),
          const Divider(height: 16),
          if (!experimental)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: T(
                'A CONTINUACIÓN',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
        Expanded(
          child: _verRecientes && widget.home != null
              ? _recientes(widget.home!)
              : !widget.player.puedeReproducir
              ? const Center(
                  child: T('La reproducción en NeoFy requiere Spotify Premium.'),
                )
              : _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                )
              : _queue.isEmpty
              ? Center(
                  child: T(
                    'La cola está vacía.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              : experimental
              ? _listaColaExperimental(theme)
              : ListView.builder(
                  addAutomaticKeepAlives: false,
                  itemCount: _queue.length,
                  itemBuilder: (context, i) => TrackTile(
                    track: _queue[i],
                    likes: _queue[i].isEpisode ? null : widget.likes,
                    leadingNumber: i + 1,
                    totalFilas: _queue.length,
                    actions: _accionesPista(_queue[i]),
                  ),
                ),
        ),
      ],
    );
  }

  /// Pestañas de texto subrayadas al estilo Spotify («Cola» y
  /// «Reproducidas recientemente»), sin selector segmentado.
  Widget _pestanasColaExperimental(ThemeData theme) {
    final colores = theme.colorScheme;
    Widget pestana(String etiqueta, bool esRecientes) {
      final activa = _verRecientes == esRecientes;
      return InkWell(
        mouseCursor: WidgetStateMouseCursor.clickable,
        onTap: () {
          if (_verRecientes == esRecientes) return;
          setState(() => _verRecientes = esRecientes);
          if (esRecientes) unawaited(widget.home!.cargar());
        },
        borderRadius: BorderRadius.circular(4),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: activa ? colores.primary : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: T(
            etiqueta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: activa ? colores.onSurface : colores.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: colores.onSurface.withValues(alpha: 0.10),
            ),
          ),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              pestana('Cola', false),
              const SizedBox(width: 18),
              pestana('Reproducidas recientemente', true),
            ],
          ),
        ),
      ),
    );
  }
}

sealed class _EntradaCola {
  const _EntradaCola();
}

class _EntradaHeaderCola extends _EntradaCola {
  const _EntradaHeaderCola(
    this.texto, {
    this.mostrarBorrarCola = false,
    this.nombreContextoEnlace,
  });
  final String texto;
  final bool mostrarBorrarCola;
  final String? nombreContextoEnlace;
}

class _EntradaPistaCola extends _EntradaCola {
  const _EntradaPistaCola(this.track, this.numero);
  final Track track;
  final int numero;
}
