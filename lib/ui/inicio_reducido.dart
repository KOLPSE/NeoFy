import 'dart:async';

import 'package:flutter/material.dart';

import '../core/home_store.dart';
import '../core/liked_store.dart';
import '../core/models.dart';
import '../core/player_state.dart';
import 'texto_traducido.dart';
import 'track_tile.dart';

/// Solo usa el historial y la biblioteca local, sin carruseles ni portadas.
class InicioReducido extends StatefulWidget {
  const InicioReducido({
    super.key,
    required this.home,
    required this.likes,
    required this.player,
    required this.onAbrirLiked,
    required this.onAbrirAlbum,
    required this.onArtista,
    required this.onBuscar,
  });

  final HomeStore home;
  final LikedStore likes;
  final PlayerController player;
  final VoidCallback onAbrirLiked;
  final ValueChanged<Track> onAbrirAlbum;
  final ValueChanged<Artist> onArtista;
  final VoidCallback onBuscar;

  @override
  State<InicioReducido> createState() => _InicioReducidoState();
}

class _InicioReducidoState extends State<InicioReducido> {
  @override
  void initState() {
    super.initState();
    unawaited(widget.home.cargarRecientes());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.home, widget.likes]),
    builder: (context, _) {
      final tema = Theme.of(context);
      final vistas = <String>{};
      final pistas = <Track>[];
      for (final pista in widget.home.recientes.followedBy(
        widget.likes.biblioteca,
      )) {
        if (pista.isEpisode || pista.uri.isEmpty || !vistas.add(pista.uri)) {
          continue;
        }
        pistas.add(pista);
        if (pistas.length == 20) break;
      }
      final recientes = widget.home.recientes.any(
        (t) => vistas.contains(t.uri),
      );
      return ListView.builder(
        key: const PageStorageKey('inicio-reducido'),
        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
        itemCount: pistas.length + 1,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  T('Inicio', style: tema.textTheme.headlineMedium),
                  const SizedBox(height: 8),
                  if (pistas.isEmpty)
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton.icon(
                          onPressed: widget.onAbrirLiked,
                          icon: const Icon(Icons.favorite_outline, size: 18),
                          label: const T('Me gusta'),
                        ),
                        TextButton.icon(
                          onPressed: widget.onBuscar,
                          icon: const Icon(Icons.search, size: 18),
                          label: const T('Buscar'),
                        ),
                      ],
                    ),
                  const SizedBox(height: 16),
                  if (pistas.isNotEmpty)
                    T(
                      recientes
                          ? 'Vuelve a escuchar'
                          : 'Canciones que te gustan',
                      style: tema.textTheme.titleMedium,
                    )
                  else
                    const T(
                      'Busca una canción o elige una playlist de tu biblioteca.',
                    ),
                ],
              ),
            );
          }
          final pista = pistas[i - 1];
          final player = widget.player;
          return ListenableBuilder(
            listenable: player,
            builder: (context, _) => TrackTile(
              track: pista,
              likes: widget.likes,
              leadingNumber: i,
              totalFilas: pistas.length,
              mostrarPortada: false,
              mostrarAlbum: true,
              isCurrent: player.currentUri.value == pista.uri,
              isPlaying: player.state.isPlaying,
              actions: TrackActions(
                onPlay: () => player.playLista(
                  [for (final p in pistas) p.uri],
                  desde: i - 1,
                  pistas: pistas,
                ),
                onPause: player.togglePlay,
                onQueue: () => player.addToQueue(pista.uri, pista: pista),
                onIrAlbum: pista.album.isEmpty
                    ? null
                    : () => widget.onAbrirAlbum(pista),
                onArtistaTap: widget.onArtista,
              ),
            ),
          );
        },
      );
    },
  );
}
