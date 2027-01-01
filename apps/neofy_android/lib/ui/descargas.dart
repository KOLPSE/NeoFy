import 'dart:async';

import 'package:flutter/material.dart';
import 'package:neofy_core/descargas.dart';

import '../core/idioma.dart';
import '../core/web_api.dart';
import '../core/youtube.dart';
import 'app.dart';
import 'coleccion.dart';
import 'episodio.dart';
import 'menu.dart';
import 'tema.dart';
import 'widgets.dart';

/// Hay algo que hacer en Descargas: las canciones, sin Premium; los episodios,
/// con cualquier cuenta.
bool conDescargas(Servicios s) =>
    s.descargas != null && (s.motor.sinPremium || s.descargas!.episodios > 0);

/// Guarda en el móvil una playlist, un álbum o un episodio. De un episodio avisa
/// antes de lo que ocupa.
Future<void> descargarItem(BuildContext context, Item item) async {
  final s = ServiciosScope.de(context);
  final d = s.descargas!;
  final episodio = item.tipo == 'episode';
  final avisos = ScaffoldMessenger.of(context);
  if (episodio) {
    final ocupa = tamanoLegible(Descargas.bytesEstimados(item.duracionMs));
    final si = await confirmar(context, tr('El episodio ocupará unos {t} en este móvil.', {'t': ocupa}), tr('Descargar'));
    if (!si) return;
  }
  final aviso = await d.descargar(item.uri, () async {
    if (episodio) return [pistaDe(item)];
    final pistas = <Item>[];
    await for (final pagina in s.api.pistasDe(contextoDe(s, item))) {
      pistas.addAll(pagina);
    }
    return [for (final p in pistas) if (p.tipo == 'track') pistaDe(p)];
  });
  if (aviso != null) avisos.showSnackBar(SnackBar(content: Text(tr(aviso))));
}

Future<void> quitarDescarga(BuildContext context, Item item) async {
  final d = ServiciosScope.de(context).descargas!;
  if (await confirmar(context, tr('¿Quitar la descarga de este móvil?'), tr('Quitar'))) await d.quitar(item.uri);
}

class BotonDescarga extends StatelessWidget {
  const BotonDescarga({super.key, required this.item, this.tam = 28});
  final Item item;
  final double tam;

  @override
  Widget build(BuildContext context) {
    final s = ServiciosScope.de(context);
    final d = s.descargas;
    if (d == null || (!s.motor.sinPremium && item.tipo != 'episode')) return const SizedBox.shrink();
    final c = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: d,
      builder: (context, _) {
        final e = d.enCurso(item.uri);
        if (e != null) {
          return IconButton(
            tooltip: tr('Detener la descarga'),
            iconSize: tam,
            icon: SizedBox.square(
              dimension: tam - 4,
              child: CircularProgressIndicator(value: e.progreso, strokeWidth: 2.5),
            ),
            onPressed: () => d.parar(item.uri),
          );
        }
        final guardada = d.tiene(item.uri);
        return IconButton(
          tooltip: tr(guardada ? 'Quitar la descarga' : 'Descargar'),
          iconSize: tam,
          icon: Icon(
            guardada ? Icons.download_done_rounded : Icons.download_for_offline_outlined,
            color: guardada ? c.primary : c.onSurfaceVariant,
          ),
          onPressed: () => unawaited(guardada ? quitarDescarga(context, item) : descargarItem(context, item)),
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
          final canciones = [for (final i in items) if (i.tipo == 'track') i];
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
                    [
                      if (d.canciones > 0) trCuenta(d.canciones, '{n} canción', '{n} canciones'),
                      if (d.episodios > 0) trCuenta(d.episodios, '{n} episodio', '{n} episodios'),
                      tamanoLegible(d.bytes),
                    ].join(' • '),
                    style: TextStyle(fontSize: 14, color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                );
              }
              final item = items[i - 1];
              if (item.tipo == 'episode') {
                return FilaEpisodio(pista: item, onTap: () => unawaited(reproducirEpisodio(s, item)));
              }
              return FilaItem.deItem(
                item,
                conTipo: false,
                onTap: () => reproducirDesde(
                  context,
                  canciones,
                  canciones.indexOf(item),
                  nombre: tr('Descargas'),
                ),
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
