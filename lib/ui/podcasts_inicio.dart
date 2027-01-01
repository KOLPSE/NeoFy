import 'dart:async';

import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/player_state.dart';
import '../core/podcasts.dart';
import '../core/spotify_api.dart';
import 'episodio.dart';
import 'home_screen.dart';
import 'texto_traducido.dart';

/// Lo primero que se ve en Pódcasts: lo que está a medias y los programas que
/// se siguen en Spotify.
class PodcastsInicio extends StatefulWidget {
  const PodcastsInicio({
    super.key,
    required this.api,
    required this.player,
    required this.onAbrir,
  });

  final SpotifyApi api;
  final PlayerController player;
  final ValueChanged<Podcast> onAbrir;

  @override
  State<PodcastsInicio> createState() => _PodcastsInicioState();
}

class _PodcastsInicioState extends State<PodcastsInicio> {
  List<Podcast>? _guardados;
  bool _fallo = false;

  @override
  void initState() {
    super.initState();
    unawaited(_cargar());
  }

  Future<void> _cargar() async {
    try {
      final lista = await widget.api.misProgramas();
      if (mounted) setState(() => _guardados = lista);
    } catch (_) {
      if (mounted) setState(() => _fallo = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final guardados = _guardados;
    final suave = tema.textTheme.bodyMedium?.copyWith(
      color: tema.colorScheme.onSurfaceVariant,
    );
    Widget titulo(String texto) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: T(texto, style: tema.textTheme.titleLarge),
    );
    Widget nota(Widget hijo) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: Align(alignment: AlignmentDirectional.centerStart, child: hijo),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ConProgresoDePodcasts(
          progreso: widget.player.progreso,
          builder: (context) {
            final aMedias =
                widget.player.progreso?.aMedias.take(20).toList() ?? const [];
            if (aMedias.isEmpty) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                titulo('Seguir escuchando'),
                TiraDeCanciones(
                  tracks: [for (final e in aMedias) e.track],
                  subtituloDe: (i, _) => estadoDeEpisodio(aMedias[i]) ?? '',
                  progresoDe: (i) => aMedias[i].fraccion,
                  opcionesDe: (t) => opcionesDeEpisodio(
                    context,
                    episodio: t,
                    player: widget.player,
                    api: widget.api,
                  ),
                  onPlay: (i) {
                    final e = aMedias[i];
                    if (widget.player.currentUri.value == e.track.uri) {
                      unawaited(widget.player.togglePlay());
                      return;
                    }
                    unawaited(
                      widget.player.playEpisodio(
                        e.track,
                        programaUri: e.programaId.isEmpty
                            ? null
                            : 'spotify:show:${e.programaId}',
                      ),
                    );
                  },
                ),
              ],
            );
          },
        ),
        titulo('Tus pódcasts'),
        if (_fallo)
          nota(
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                T('No se han podido cargar tus pódcasts.', style: suave),
                TextButton(
                  onPressed: () {
                    setState(() => _fallo = false);
                    unawaited(_cargar());
                  },
                  child: const T('Reintentar'),
                ),
              ],
            ),
          )
        else if (guardados == null)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: LinearProgressIndicator(),
          )
        else if (guardados.isEmpty)
          nota(T('No sigues ningún pódcast en Spotify.', style: suave))
        else
          TiraDePodcasts(podcasts: guardados, onAbrir: widget.onAbrir),
      ],
    );
  }
}
