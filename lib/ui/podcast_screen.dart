import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/models.dart';
import '../core/player_state.dart';
import '../core/spotify_api.dart';
import '../core/temas.dart';
import 'art_image.dart';
import 'cabecera_coleccion.dart';
import 'movimiento.dart' show Plegable;
import 'now_playing_bar.dart' show formatMs;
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
  var _offset = 0;
  var _loading = false;
  var _hasMore = true;
  String? _error;
  String _descripcion = '';

  @override
  void initState() {
    super.initState();
    _descripcion = widget.podcast.description;
    unawaited(_load());
    if (_descripcion.isEmpty) unawaited(_cargarDescripcion());
  }

  /// La búsqueda no devuelve la descripción del pódcast: se pide aparte.
  Future<void> _cargarDescripcion() async {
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
      final page = await widget.api.podcastEpisodes(
        widget.podcast.id,
        offset: _offset,
      );
      if (!mounted) return;
      setState(() {
        _episodes.addAll(page.items);
        _offset += page.rawCount;
        _hasMore = page.hasMore;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Reproduce el episodio dentro de su programa: enviarlo como URI suelta
  /// hace que Spotify responda «Restriction violated» en muchos pódcasts.
  Future<void> _reproducir(Track track) => widget.player.playEpisodio(
    track,
    programaUri: 'spotify:show:${widget.podcast.id}',
  );

  Future<void> _abrirEnSpotify(Track track) async {
    try {
      if (await launchUrl(
        Uri.parse(track.uri),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {
      // El protocolo puede no estar registrado, así que probamos el enlace web.
    }
    final id = track.uri.split(':').last;
    final abierta = await launchUrl(
      Uri.https('open.spotify.com', '/episode/$id'),
      mode: LaunchMode.externalApplication,
    );
    if (!abierta && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: T('No se pudo abrir el episodio en Spotify.')),
      );
    }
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
            padding: const EdgeInsets.all(24),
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
                const SizedBox(height: 28),
                T('Episodios', style: theme.textTheme.titleLarge),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList.builder(
            itemCount: _episodes.length,
            itemBuilder: (context, i) {
              final episode = _episodes[i];
              final track = episode.track.artists.isEmpty
                  ? episode.track.copyWith(artists: podcast.name)
                  : episode.track;
              final versiones = VersionesAudio.de(context, track);
              final date = DateTime.tryParse(episode.releaseDate);
              final release = date == null || episode.releaseDate.length < 10
                  ? episode.releaseDate
                  : MaterialLocalizations.of(context).formatShortDate(date);
              if (experimental) {
                final puedeReproducirAqui = episode.playable &&
                    widget.player.puedeReproducir &&
                    !widget.player.enModoFallback;
                final colores = theme.colorScheme;
                return Padding(
                  key: PageStorageKey(track.uri),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(
                          color: colores.onSurface.withValues(alpha: 0.08),
                        ),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.only(top: 14, bottom: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ArtImage(
                            url: track.artSmall ?? podcast.art,
                            size: 84,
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
                                  ),
                                ),
                                if (episode.description.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    episode.description,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colores.onSurfaceVariant,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    Tooltip(
                                      message: puedeReproducirAqui
                                          ? 'Reproducir aquí'
                                          : 'Abrir episodio en Spotify',
                                      child: Material(
                                        key: ValueKey(
                                          'play-episodio-${track.uri}',
                                        ),
                                        color: colores.onSurface,
                                        shape: const CircleBorder(),
                                        clipBehavior: Clip.antiAlias,
                                        child: InkWell(
                                          mouseCursor: WidgetStateMouseCursor.clickable,
                                          onTap: () => puedeReproducirAqui
                                              ? _reproducir(track)
                                              : _abrirEnSpotify(track),
                                          child: SizedBox.square(
                                            dimension: 32,
                                            child: Icon(
                                              Icons.play_arrow_rounded,
                                              size: 20,
                                              color: colores.surface,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        [
                                          release,
                                          formatMs(track.durationMs),
                                        ].where((s) => s.isNotEmpty).join(' · '),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: colores.onSurfaceVariant,
                                            ),
                                      ),
                                    ),
                                    if (versiones != null)
                                      IconButton(
                                        tooltip: 'Elegir en YouTube',
                                        icon: const Icon(Icons.video_library_outlined),
                                        onPressed: () => versiones.mostrar(context, track),
                                      ),
                                    IconButton(
                                      tooltip: 'Abrir episodio en Spotify',
                                      iconSize: 18,
                                      onPressed: () => _abrirEnSpotify(track),
                                      icon: const Icon(Icons.open_in_new),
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
                );
              }
              return _EpisodioPlegable(
                key: PageStorageKey(track.uri),
                portada: track.artSmall ?? podcast.art,
                titulo: track.name,
                detalle: [
                  release,
                  formatMs(track.durationMs),
                ].where((s) => s.isNotEmpty).join(' · '),
                contenido: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (versiones != null)
                          OutlinedButton.icon(
                            onPressed: () => versiones.mostrar(context, track),
                            icon: const Icon(Icons.video_library_outlined),
                            label: const T('Elegir en YouTube'),
                          ),
                        if (episode.playable &&
                            widget.player.puedeReproducir &&
                            !widget.player.enModoFallback)
                          FilledButton.tonalIcon(
                            onPressed: () => _reproducir(track),
                            icon: const Icon(Icons.play_arrow),
                            label: const T('Reproducir aquí'),
                          ),
                        OutlinedButton.icon(
                          onPressed: () => _abrirEnSpotify(track),
                          icon: const Icon(Icons.open_in_new),
                          label: const T('Abrir episodio en Spotify'),
                        ),
                      ],
                    ),
                    if (episode.description.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(episode.description),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Center(
              child: _loading
                  ? const CircularProgressIndicator()
                  : _error != null
                  ? Column(
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        TextButton(
                          onPressed: _load,
                          child: const T('Reintentar'),
                        ),
                      ],
                    )
                  : _hasMore
                  ? OutlinedButton(
                      onPressed: _load,
                      child: const T('Más episodios'),
                    )
                  : _episodes.isEmpty
                  ? const T('No hay episodios disponibles.')
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ],
    );
  }
}

/// Episodio plegable de los temas clásicos: cabecera con portada, título y
/// fecha, y al pulsar se despliega con la animación propia ([Plegable]) en
/// vez del ExpansionTile de Material.
class _EpisodioPlegable extends StatefulWidget {
  const _EpisodioPlegable({
    super.key,
    required this.portada,
    required this.titulo,
    required this.detalle,
    required this.contenido,
  });

  final String? portada;
  final String titulo;
  final String detalle;
  final Widget contenido;

  @override
  State<_EpisodioPlegable> createState() => _EpisodioPlegableState();
}

class _EpisodioPlegableState extends State<_EpisodioPlegable> {
  late bool _abierto =
      PageStorage.maybeOf(context)?.readState(context) as bool? ?? false;

  void _alternar() {
    setState(() => _abierto = !_abierto);
    PageStorage.maybeOf(context)?.writeState(context, _abierto);
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          mouseCursor: WidgetStateMouseCursor.clickable,
          onTap: _alternar,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                ArtImage(url: widget.portada, size: 48),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.titulo,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: tema.textTheme.bodyLarge,
                      ),
                      if (widget.detalle.isNotEmpty)
                        Text(
                          widget.detalle,
                          style: tema.textTheme.bodySmall?.copyWith(
                            color: colores.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                AnimatedRotation(
                  turns: _abierto ? 0.5 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: Icon(
                    Icons.expand_more,
                    color: colores.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        Plegable(
          abierto: _abierto,
          contenidoCerrado: const SizedBox(width: double.infinity),
          contenidoAbierto: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: widget.contenido,
          ),
        ),
      ],
    );
  }
}
