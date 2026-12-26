import 'dart:async';

import 'package:flutter/material.dart';
import 'package:neofy_core/descargas.dart';

import '../core/idioma.dart';
import '../core/web_api.dart';
import '../core/youtube.dart';
import 'app.dart';
import 'coleccion.dart';
import 'menu.dart';
import 'tema.dart';
import 'widgets.dart';

/// Guarda en el móvil una playlist o un álbum. Solo sale sin Premium.
class BotonDescarga extends StatelessWidget {
  const BotonDescarga({super.key, required this.item});
  final Item item;

  Future<void> _descargar(BuildContext context, Servicios s, Descargas d) async {
    final avisos = ScaffoldMessenger.of(context);
    final aviso = await d.descargar(item.uri, () async {
      final pistas = <Item>[];
      await for (final pagina in s.api.pistasDe(contextoDe(s, item))) {
        pistas.addAll(pagina);
      }
      return [for (final p in pistas) if (p.tipo == 'track') pistaDe(p)];
    });
    if (aviso != null) avisos.showSnackBar(SnackBar(content: Text(tr(aviso))));
  }

  Future<void> _quitar(BuildContext context, Descargas d) async {
    if (await confirmar(context, tr('¿Quitar la descarga de este móvil?'), tr('Quitar'))) await d.quitar(item.uri);
  }

  @override
  Widget build(BuildContext context) {
    final s = ServiciosScope.de(context);
    final d = s.descargas;
    if (d == null || !s.motor.usaLibre) return const SizedBox.shrink();
    final c = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: d,
      builder: (context, _) {
        final e = d.enCurso(item.uri);
        if (e != null) {
          return IconButton(
            tooltip: tr('Detener la descarga'),
            iconSize: 28,
            icon: SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(value: e.progreso, strokeWidth: 2.5),
            ),
            onPressed: () => d.parar(item.uri),
          );
        }
        final guardada = d.tiene(item.uri);
        return IconButton(
          tooltip: tr(guardada ? 'Quitar la descarga' : 'Descargar'),
          iconSize: 28,
          icon: Icon(
            guardada ? Icons.download_done_rounded : Icons.download_for_offline_outlined,
            color: guardada ? c.primary : c.onSurfaceVariant,
          ),
          onPressed: () => unawaited(guardada ? _quitar(context, d) : _descargar(context, s, d)),
        );
      },
    );
  }
}

/// Todo lo guardado en este móvil: se reproduce sin preguntar a YouTube.
class PaginaDescargas extends StatelessWidget {
  const PaginaDescargas({super.key});

  void _menu(BuildContext context, Descargas d, Item item) => mostrarMenu(
    context,
    item,
    quitar: tr('Quitar la descarga'),
    alQuitar: () => unawaited(d.descartar(item.id)),
  );

  @override
  Widget build(BuildContext context) {
    final s = ServiciosScope.de(context);
    final d = s.descargas!;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Descargas'))),
      body: ListenableBuilder(
        listenable: d,
        builder: (context, _) {
          final items = [for (final t in d.pistas) itemDe(t)];
          if (items.isEmpty) {
            return Aviso(tr('Descarga una playlist o un álbum con el botón de su cabecera.'));
          }
          return ListView.builder(
            padding: const EdgeInsets.only(bottom: 24),
            itemCount: items.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(kMargen, 0, kMargen, 8),
                  child: Text(
                    '${trCuenta(items.length, '{n} canción', '{n} canciones')} • ${tamanoLegible(d.bytes)}',
                    style: TextStyle(fontSize: 14, color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                );
              }
              final item = items[i - 1];
              return FilaItem.deItem(
                item,
                conTipo: false,
                onTap: () => reproducirDesde(context, items, i - 1, nombre: tr('Descargas')),
                onLongPress: () => _menu(context, d, item),
                derecha: IconButton(
                  tooltip: tr('Más opciones'),
                  icon: const Icon(Icons.more_vert_rounded),
                  onPressed: () => _menu(context, d, item),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
