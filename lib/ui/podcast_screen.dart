import 'dart:async';

import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/player_state.dart';
import '../core/podcasts.dart';
import '../core/spotify_api.dart';
import '../core/temas.dart';
import 'art_image.dart';
import 'boton_descarga.dart';
import 'cabecera_coleccion.dart';
import 'controles_neofy.dart';
import 'desplegable_en_sitio.dart' show OpcionEnSitio;
import 'episodio.dart';
import 'fila_biblioteca_spotify.dart' show textoFijoVisible;
import 'menu_contextual.dart';
import 'texto_traducido.dart';
import 'version_audio.dart';

class PodcastScreen extends StatefulWidget {
  const PodcastScreen({
    super.key,
    required this.podcast,
    required this.api,
    required this.player,
  });

  final Podcast podcast;
  final SpotifyApi api;
  final PlayerController player;

  @override
  State<PodcastScreen> createState() => _PodcastScreenState();
}

class _PodcastScreenState extends State<PodcastScreen> {
  final _episodes = <PodcastEpisode>[];
  final _busqueda = TextEditingController();
  var _offset = 0;
  var _loading = false;
  var _hasMore = true;
  var _antiguos = false;
  var _sinEscuchar = false;
  int? _total;
  String? _error;
  String _descripcion = '';

  String get _programaUri => 'spotify:show:${widget.podcast.id}';

  /// Spotify entrega los episodios de nuevo a antiguo y por páginas: para
  /// empezar por el principio o buscar en ellos hay que tenerlos todos.
  bool get _hacenFaltaTodos => _antiguos || _busqueda.text.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _descripcion = widget.podcast.description;
    unawaited(_load());
    unawaited(_cargarFicha());
    if (widget.player.enModoFallback) {
      context
          .getInheritedWidgetOfExactType<VersionesAudio>()
          ?.matcher
          .podcasts
          ?.preparar(widget.podcast);
    }
  }

  @override
  void dispose() {
    _busqueda.dispose();
    super.dispose();
  }

  /// La búsqueda no devuelve la descripción del pódcast: se pide aparte.
  Future<void> _cargarFicha() async {
    if (_descripcion.isNotEmpty) return;
    try {
      final ficha = await widget.api.podcast(widget.podcast.id);
      if (!mounted || ficha == null || ficha.description.isEmpty) return;
      setState(() => _descripcion = ficha.description);
    } catch (_) {
      // La descripción es opcional: sin ella la pantalla sigue igual.
    }
  }

  Future<void> _load() async {
    if (_loading || !_hasMore) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      do {
        final page = await widget.api.podcastEpisodes(
          widget.podcast.id,
          offset: _offset,
        );
        if (!mounted) return;
        setState(() {
          _episodes.addAll([
            for (final e in page.items)
              PodcastEpisode(
                track: FichasDeEpisodios.conPrograma(
                  e.track,
                  widget.podcast.name,
                ),
                releaseDate: e.releaseDate,
                description: e.description,
                playable: e.playable,
              ),
          ]);
          _offset += page.rawCount;
          _hasMore = page.hasMore && page.rawCount > 0;
          _total = page.total ?? _total;
        });
      } while (_hasMore && _hacenFaltaTodos);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _cambiarVista(VoidCallback cambio) {
    setState(cambio);
    if (_hacenFaltaTodos) unawaited(_load());
  }

  /// La lista tal como se ve, sin la búsqueda: es lo que sonará después.
  List<PodcastEpisode> get _ordenados => [
    for (final e in _antiguos ? _episodes.reversed : _episodes)
      if (!_sinEscuchar ||
          e.track.uri == widget.player.currentUri.value ||
          !(widget.player.progreso?.escuchado(e.track.uri) ?? false))
        e,
  ];

  List<PodcastEpisode> get _visibles {
    if (_antiguos && _hasMore) return const [];
    final palabras = _plano(
      _busqueda.text,
    ).split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    if (palabras.isEmpty) return _ordenados;
    return [
      for (final e in _ordenados)
        if (_plano('${e.track.name} ${e.description}') case final texto
            when palabras.every(texto.contains))
          e,
    ];
  }

  static String _plano(String s) {
    const con = 'áàäâéèëêíìïîóòöôúùüûñç';
    const sin = 'aaaaeeeeiiiioooouuuunc';
    final salida = StringBuffer();
    for (final c in s.toLowerCase().split('')) {
      final i = con.indexOf(c);
      salida.write(i < 0 ? c : sin[i]);
    }
    return salida.toString();
  }

  void _reproducir(PodcastEpisode episodio) {
    final player = widget.player;
    if (player.currentUri.value == episodio.track.uri) {
      unawaited(player.togglePlay());
      return;
    }
    final orden = [for (final e in _ordenados) e.track];
    // Del último que se ha leído no se sabe cuál va después: entonces es el
    // propio programa quien pone el orden.
    final sirve =
        !_hasMore ||
        orden.indexWhere((t) => t.uri == episodio.track.uri) <
            orden.length - 1;
    unawaited(
      player.playEpisodio(
        episodio.track,
        programaUri: _programaUri,
        orden: sirve ? orden : null,
        bloqueado: !episodio.playable,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final podcast = widget.podcast;
    final estilo = EstiloNeoFy.de(context);
    final nocturno = estilo.usaInterfazNocturna;
    final experimental = estilo.esExperimental;
    return CustomScrollView(
      slivers: [
        if (nocturno)
          SliverToBoxAdapter(
            child: CabeceraColeccion(
              portada: podcast.art,
              etiquetaTipo: experimental ? 'Pódcast' : null,
              titulo: Text(podcast.name),
              detalle: experimental
                  ? Text(podcast.publisher)
                  : (podcast.publisher.isEmpty
                        ? const T('Pódcast')
                        : T('Pódcast · ${podcast.publisher}')),
              mostrarBarraAcciones: !experimental,
            ),
          ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!nocturno)
                  Row(
                    children: [
                      ArtImage(url: podcast.art, size: 110),
                      const SizedBox(width: 20),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            T('Pódcast', style: theme.textTheme.labelLarge),
                            Text(
                              podcast.name,
                              style: theme.textTheme.headlineMedium,
                            ),
                            Text(
                              podcast.publisher,
                              style: theme.textTheme.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                if (_descripcion.isNotEmpty) ...[
                  if (!nocturno) const SizedBox(height: 16),
                  Text(
                    _descripcion,
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                const SizedBox(height: 24),
                T('Episodios', style: theme.textTheme.titleLarge),
                const SizedBox(height: 12),
                _barraDeFiltros(theme, experimental),
              ],
            ),
          ),
        ),
        ListenableBuilder(
          listenable: Listenable.merge([
            widget.player,
            widget.player.currentUri,
          ]),
          builder: (context, _) => ConProgresoDePodcasts(
            progreso: widget.player.progreso,
            builder: (context) {
              final visibles = _visibles;
              return SliverMainAxisGroup(
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverList.builder(
                      itemCount: visibles.length,
                      itemBuilder: (context, i) => _FilaEpisodio(
                        key: PageStorageKey(visibles[i].track.uri),
                        episodio: visibles[i],
                        podcast: podcast,
                        player: widget.player,
                        api: widget.api,
                        onPlay: () => _reproducir(visibles[i]),
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(child: _pie(visibles.isEmpty)),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _barraDeFiltros(ThemeData theme, bool experimental) {
    final forma = experimental ? const StadiumBorder() : null;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
          child: SizedBox(
            height: 36,
            child: TextField(
              key: const ValueKey('buscar-en-podcast'),
              controller: _busqueda,
              onChanged: (_) => _cambiarVista(() {}),
              style: theme.textTheme.bodyMedium,
              decoration: InputDecoration(
                hintText: textoFijoVisible(context, 'Buscar en este pódcast'),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 6),
                prefixIcon: const Icon(Icons.search, size: 18),
                suffixIcon: _busqueda.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: textoFijoVisible(context, 'Borrar filtro'),
                        iconSize: 16,
                        padding: EdgeInsets.zero,
                        onPressed: () => _cambiarVista(_busqueda.clear),
                        icon: const Icon(Icons.close),
                      ),
                filled: true,
                fillColor: theme.colorScheme.onSurface.withValues(alpha: 0.10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(4),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
        ),
        FiltroNeoFy(
          forma: forma,
          etiqueta: 'Más recientes',
          seleccionado: !_antiguos,
          onSelected: (_) => _cambiarVista(() => _antiguos = false),
        ),
        FiltroNeoFy(
          forma: forma,
          etiqueta: 'Más antiguos',
          seleccionado: _antiguos,
          onSelected: (_) => _cambiarVista(() => _antiguos = true),
        ),
        if (widget.player.progreso != null)
          FiltroNeoFy(
            forma: forma,
            etiqueta: 'Sin escuchar',
            seleccionado: _sinEscuchar,
            onSelected: (si) => _cambiarVista(() => _sinEscuchar = si),
          ),
      ],
    );
  }

  Widget _pie(bool vacio) {
    final total = _total;
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: _loading
            ? Column(
                children: [
                  const CircularProgressIndicator(),
                  if (_hacenFaltaTodos && total != null && total > 0) ...[
                    const SizedBox(height: 12),
                    T('Leyendo episodios: ${_episodes.length} de $total'),
                  ],
                ],
              )
            : _error != null
            ? Column(
                children: [
                  Text(_error!, textAlign: TextAlign.center),
                  TextButton(onPressed: _load, child: const T('Reintentar')),
                ],
              )
            : _hasMore
            ? OutlinedButton(
                onPressed: _load,
                child: const T('Más episodios'),
              )
            : vacio
            ? T(
                _episodes.isEmpty
                    ? 'No hay episodios disponibles.'
                    : _busqueda.text.trim().isNotEmpty
                    ? 'Sin coincidencias.'
                    : 'Ya has escuchado todos los episodios.',
              )
            : const SizedBox.shrink(),
      ),
    );
  }
}

/// Un episodio: al pulsar la fila se lee la descripción entera y el botón lo
/// reproduce por donde se quedó.
class _FilaEpisodio extends StatefulWidget {
  const _FilaEpisodio({
    super.key,
    required this.episodio,
    required this.podcast,
    required this.player,
    required this.api,
    required this.onPlay,
  });

  final PodcastEpisode episodio;
  final Podcast podcast;
  final PlayerController player;
  final SpotifyApi api;
  final VoidCallback onPlay;

  @override
  State<_FilaEpisodio> createState() => _FilaEpisodioState();
}

class _FilaEpisodioState extends State<_FilaEpisodio> {
  late bool _abierto =
      PageStorage.maybeOf(context)?.readState(context) as bool? ?? false;

  void _alternar() {
    setState(() => _abierto = !_abierto);
    PageStorage.maybeOf(context)?.writeState(context, _abierto);
  }

  List<OpcionEnSitio> _opciones() => opcionesDeEpisodio(
    context,
    episodio: widget.episodio.track,
    player: widget.player,
    api: widget.api,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colores = theme.colorScheme;
    final experimental = EstiloNeoFy.de(context).esExperimental;
    final episodio = widget.episodio;
    final track = episodio.track;
    final player = widget.player;
    final actual = player.currentUri.value == track.uri;
    final sonando = actual && player.state.isPlaying;
    final progreso = player.progreso?.de(track.uri);
    final estado = estadoDeEpisodio(progreso);
    final date = DateTime.tryParse(episodio.releaseDate);
    final fecha = date == null || episodio.releaseDate.length < 10
        ? episodio.releaseDate
        : MaterialLocalizations.of(context).formatShortDate(date);
    final suave = theme.textTheme.bodySmall?.copyWith(
      color: colores.onSurfaceVariant,
    );
    return RegionContextual(
      soloExperimental: false,
      opciones: _opciones,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: actual && !experimental
              ? colores.primary.withValues(alpha: 0.08)
              : null,
          border: Border(
            top: BorderSide(color: colores.onSurface.withValues(alpha: 0.08)),
          ),
        ),
        child: InkWell(
          mouseCursor: WidgetStateMouseCursor.clickable,
          onTap: episodio.description.isEmpty ? null : _alternar,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 14, 8, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ArtImage(
                  url: track.artSmall ?? widget.podcast.art,
                  size: experimental ? 84 : 64,
                  radius: 6,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: actual ? colores.primary : null,
                        ),
                      ),
                      if (episodio.description.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          episodio.description,
                          maxLines: _abierto ? null : 2,
                          overflow: _abierto ? null : TextOverflow.ellipsis,
                          style: suave?.copyWith(height: 1.4),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          _BotonPlay(
                            uri: track.uri,
                            sonando: sonando,
                            onPressed: player.puedeReproducir
                                ? widget.onPlay
                                : null,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Wrap(
                              spacing: 10,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  [
                                    fecha,
                                    duracionDeEpisodio(track.durationMs),
                                  ].where((s) => s.isNotEmpty).join(' · '),
                                  style: suave,
                                ),
                                if (progreso != null && progreso.empezado)
                                  BarraDeEpisodio(
                                    fraccion: progreso.fraccion,
                                    ancho: 120,
                                  ),
                                if (progreso?.escuchado ?? false)
                                  Icon(
                                    Icons.check_circle,
                                    size: 16,
                                    color: colores.primary,
                                  ),
                                if (estado != null) T(estado, style: suave),
                              ],
                            ),
                          ),
                          BotonDescarga.episodio(
                            player: player,
                            episodio: track,
                          ),
                          Builder(
                            builder: (boton) => IconButton(
                              tooltip: 'Más opciones',
                              onPressed: () {
                                final caja =
                                    boton.findRenderObject()! as RenderBox;
                                unawaited(
                                  mostrarMenuContextual(
                                    context,
                                    caja.localToGlobal(
                                      caja.size.bottomLeft(Offset.zero),
                                    ),
                                    _opciones(),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.more_horiz),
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
        ),
      ),
    );
  }
}

class _BotonPlay extends StatelessWidget {
  const _BotonPlay({
    required this.uri,
    required this.sonando,
    required this.onPressed,
  });

  final String uri;
  final bool sonando;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    return Tooltip(
      message: sonando ? 'Pausar' : 'Reproducir',
      child: Material(
        key: ValueKey('play-episodio-$uri'),
        color: colores.onSurface.withValues(alpha: onPressed == null ? .3 : 1),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: WidgetStateMouseCursor.clickable,
          onTap: onPressed,
          child: SizedBox.square(
            dimension: 32,
            child: Icon(
              sonando ? Icons.pause_rounded : Icons.play_arrow_rounded,
              size: 20,
              color: colores.surface,
            ),
          ),
        ),
      ),
    );
  }
}
