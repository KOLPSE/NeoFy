import 'package:flutter/material.dart';

import '../core/descargas_free.dart' show tamanoLegible;
import '../core/liked_store.dart';
import '../core/player_state.dart';
import 'boton_descarga.dart';
import 'texto_traducido.dart';
import 'track_tile.dart';

class DescargasScreen extends StatefulWidget {
  const DescargasScreen({super.key, required this.player, required this.likes});
  final PlayerController player;
  final LikedStore likes;

  @override
  State<DescargasScreen> createState() => _DescargasScreenState();
}

class _DescargasScreenState extends State<DescargasScreen> {
  final _filtro = TextEditingController();
  OrdenPistas _orden = OrdenPistas.defecto;
  bool _ascendente = true;

  void _cambiar(OrdenPistas columna) {
    final nuevo = alternarOrdenPistas(_orden, _ascendente, columna);
    setState(() {
      _orden = nuevo.orden;
      _ascendente = nuevo.ascendente;
    });
  }

  @override
  void dispose() {
    _filtro.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    final d = player.descargas;
    if (d == null) {
      return const Center(child: T('Descargas disponibles en modo Free.'));
    }
    final tema = Theme.of(context);
    return ListenableBuilder(
      listenable: d,
      builder: (context, _) {
        final visibles = filtrarYOrdenarPistas(
          d.pistas,
          consulta: _filtro.text,
          columna: _orden,
          ascendente: _ascendente,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 22, 24, 14),
              child: Wrap(
                spacing: 16,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      T('Descargas', style: tema.textTheme.headlineSmall),
                      T(
                        '${d.canciones == 1 ? '1 canción' : '${d.canciones} canciones'}, '
                        '${tamanoLegible(d.bytes)}',
                        style: tema.textTheme.bodySmall,
                      ),
                    ],
                  ),
                  AbrirCarpeta(descargas: d),
                ],
              ),
            ),
            if (d.canciones > 0) ...[
              BarraFiltroYOrdenPistas(
                controlador: _filtro,
                total: d.canciones,
                visibles: visibles.length,
                orden: _orden,
                onCambiarConsulta: (_) => setState(() {}),
                onInvertir: () => _cambiar(OrdenPistas.inverso),
                onRestablecerOrden: () => _cambiar(OrdenPistas.defecto),
              ),
              EncabezadoPistas(
                margenExterno: MedidasTablaPistas.margenExterno,
                totalFilas: visibles.length,
                orden: _orden,
                ascendente: _ascendente,
                onCambiarOrden: _cambiar,
              ),
            ],
            Expanded(
              child: visibles.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: T(
                          d.canciones == 0
                              ? 'Descarga una playlist o un álbum con el botón de su cabecera.'
                              : 'Sin coincidencias.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : ListenableBuilder(
                      listenable: Listenable.merge([player, player.currentUri]),
                      builder: (context, _) => ListView.builder(
                        itemCount: visibles.length,
                        itemBuilder: (context, i) {
                          final t = visibles[i];
                          return TrackTile(
                            key: ValueKey(t.uri),
                            track: t,
                            likes: widget.likes,
                            leadingNumber: i + 1,
                            totalFilas: visibles.length,
                            mostrarAlbum: true,
                            margenExterno: MedidasTablaPistas.margenExterno,
                            isCurrent: player.currentUri.value == t.uri,
                            isPlaying: player.state.isPlaying,
                            actions: TrackActions(
                              onPlay: () => player.playLista(
                                [for (final p in visibles) p.uri],
                                desde: i,
                                pistas: visibles,
                              ),
                              onPause: player.togglePlay,
                              onQueue: () => player.addToQueue(t.uri),
                              onRemove: () => d.descartar(t.id),
                              textoQuitar: 'Quitar descarga',
                              textoConfirmarQuitar:
                                  '¿Quitar la copia de «${t.name}» de todas las listas de este equipo?',
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}
