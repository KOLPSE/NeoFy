import 'dart:async';

import 'package:flutter/material.dart';

import '../core/descargas_free.dart';
import '../core/models.dart';
import '../core/player_state.dart';
import 'cabecera_coleccion.dart' show BotonAccionColeccion;
import 'texto_traducido.dart';

/// Guarda en el equipo todas las canciones de una playlist o un álbum. Solo sale
/// sin Premium, que es cuando el audio tarda en llegar.
class BotonDescarga extends StatelessWidget {
  const BotonDescarga({
    super.key,
    required this.player,
    required this.lista,
    required this.pistas,
    this.todas,
    this.tamano = 28,
  });

  final PlayerController player;

  /// Identifica la lista: su URI de Spotify.
  final String lista;

  /// Las canciones ya leídas.
  final List<Track> pistas;

  /// Termina de leer la lista si Spotify la entrega por páginas.
  final Future<List<Track>> Function()? todas;
  final double tamano;

  Future<void> _descargar(BuildContext context, DescargasFree d) async {
    final avisos = ScaffoldMessenger.maybeOf(context);
    final aviso = await d.descargar(lista, todas ?? () async => pistas);
    if (aviso == null) return;
    avisos?.showSnackBar(SnackBar(content: T(aviso)));
  }

  Future<void> _quitar(BuildContext context, DescargasFree d) async {
    final si = await confirmarBorrado(
      context,
      titulo: '¿Quitar la descarga?',
      detalle: 'Se borran de este equipo ${tamanoLegible(d.bytesDe(lista))}. '
          'Podrás seguir escuchando las canciones por internet.',
    );
    if (si) await d.quitar(lista);
  }

  @override
  Widget build(BuildContext context) {
    final d = player.descargas;
    if (d == null || lista.isEmpty) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: d,
      builder: (context, _) {
        final curso = d.enCurso(lista);
        if (curso != null) {
          return Stack(
            alignment: Alignment.center,
            children: [
              SizedBox.square(
                dimension: tamano,
                child: CircularProgressIndicator(
                  value: curso.progreso,
                  strokeWidth: 2.5,
                ),
              ),
              BotonAccionColeccion(
                icono: Icons.stop_rounded,
                tamanoIcono: tamano * 0.55,
                tooltip: curso.total == 0
                    ? 'Parar la descarga'
                    : 'Descargando ${curso.hechas} de ${curso.total}. Pulsa para parar',
                onPressed: () => d.parar(lista),
              ),
            ],
          );
        }
        if (d.completa(lista, pistas)) {
          return BotonAccionColeccion(
            icono: Icons.download_done_rounded,
            tamanoIcono: tamano,
            activo: true,
            tooltip: 'Quitar la descarga',
            onPressed: () => unawaited(_quitar(context, d)),
          );
        }
        return BotonAccionColeccion(
          icono: Icons.download_rounded,
          tamanoIcono: tamano,
          tooltip: d.guardadasDe(lista, pistas) > 0
              ? 'Descargar las que faltan'
              : 'Descargar todas las canciones',
          onPressed: pistas.isEmpty
              ? null
              : () => unawaited(_descargar(context, d)),
        );
      },
    );
  }
}

/// Espacio que ocupan las canciones descargadas, en Ajustes.
class EspacioDeDescargas extends StatelessWidget {
  const EspacioDeDescargas({super.key, required this.descargas});

  final DescargasFree descargas;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: descargas,
      builder: (context, _) {
        final n = descargas.canciones;
        return Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  T('Canciones descargadas', style: theme.textTheme.bodyMedium),
                  const SizedBox(height: 2),
                  T(
                    n == 0
                        ? 'Descarga una playlist o un álbum con el botón de su cabecera.'
                        : '${n == 1 ? '1 canción' : '$n canciones'}, '
                            '${tamanoLegible(descargas.bytes)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton(
              onPressed: n == 0
                  ? null
                  : () async {
                      final si = await confirmarBorrado(
                        context,
                        titulo: '¿Borrar todas las descargas?',
                        detalle:
                            'Se borran de este equipo ${tamanoLegible(descargas.bytes)}.',
                      );
                      if (si) await descargas.quitarTodo();
                    },
              child: const T('Borrar'),
            ),
          ],
        );
      },
    );
  }
}

Future<bool> confirmarBorrado(
  BuildContext context, {
  required String titulo,
  required String detalle,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: T(titulo),
        content: T(detalle),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const T('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const T('Borrar'),
          ),
        ],
      ),
    ) ??
    false;
