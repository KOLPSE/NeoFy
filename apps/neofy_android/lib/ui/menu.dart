import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/idioma.dart';
import '../core/motor.dart';
import '../core/web_api.dart';
import '../core/youtube.dart' show pistaDe;
import 'app.dart';
import 'carpetas.dart';
import 'coleccion.dart';
import 'descargas.dart';
import 'hoja.dart';
import 'tema.dart';
import 'version_youtube.dart';
import 'widgets.dart';

/// Hace algo contra Spotify y, si falla, dice que no se pudo.
Future<bool> intentar(BuildContext context, Future<void> Function() hacer, {String? hecho}) async {
  final mensajero = ScaffoldMessenger.of(context);
  try {
    await hacer();
    if (hecho != null) mensajero.showSnackBar(SnackBar(content: Text(hecho)));
    return true;
  } catch (e) {
    mensajero.showSnackBar(SnackBar(content: Text('$e')));
    return false;
  }
}

Future<void> _abrir(BuildContext context, Future<Item?> Function() pedir) => intentar(context, () async {
  final item = await pedir();
  if (item != null && context.mounted) abrirItem(context, item);
});

Future<void> anadirACola(BuildContext context, Item item) async {
  final s = ServiciosScope.de(context);
  // Sin nada sonando no hay cola a la que añadir: suena ya.
  if (s.motor.pista == null || s.motor.estado == EstadoReproduccion.parado) {
    await s.motor.reproducirPistas([item.uri], primera: item.comoPista);
    return;
  }
  await intentar(context, () => s.api.anadirACola(item.uri), hecho: tr('Añadida a la cola'));
}

/// Playlists que el usuario puede editar.
bool esPropia(Servicios s, Item item) =>
    item.tipo == 'playlist' && item.propietario != null && item.propietario == s.motor.usuario;

Future<Item?> crearPlaylist(BuildContext context) async {
  final s = ServiciosScope.de(context);
  final nombre = (await pedirNombre(context, tr('Nueva playlist')))?.trim();
  if (nombre == null || nombre.isEmpty || !context.mounted) return null;
  Item? nueva;
  await intentar(context, () async {
    nueva = await s.api.crearPlaylist(nombre);
    await s.playlists.recargar();
  });
  return nueva;
}

Future<void> _anadirAPlaylist(BuildContext context, Item pista) async {
  final s = ServiciosScope.de(context);
  final todas = s.playlists.todo();
  final elegida = await mostrarHoja<Object>(
    context,
    titulo: tr('Añadir a una playlist'),
    opciones: (hoja) => [
      OpcionHoja(
        icono: Icons.add_rounded,
        texto: tr('Nueva playlist'),
        onTap: () => Navigator.pop(hoja, true),
      ),
      ListenableBuilder(
        listenable: s.playlists,
        builder: (_, _) => Column(
          children: [
            for (final p in s.playlists.items)
              if (esPropia(s, p))
                FilaItem.deItem(p, conTipo: false, onTap: () => Navigator.pop(hoja, p)),
            if (s.playlists.hayMas && s.playlists.error == null)
              FutureBuilder(
                future: todas,
                builder: (_, _) => const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ),
          ],
        ),
      ),
    ],
  );
  if (elegida == null || !context.mounted) return;
  final destino = elegida is Item ? elegida : await crearPlaylist(context);
  if (destino == null || !context.mounted) return;
  await intentar(
    context,
    () => s.api.anadirAPlaylist(destino.id, [pista.uri]),
    hecho: tr('Añadido a {nombre}', {'nombre': destino.nombre}),
  );
}

Future<void> _renombrar(BuildContext context, Item item) async {
  final s = ServiciosScope.de(context);
  final nombre = (await pedirNombre(context, tr('Cambiar nombre'), item.nombre))?.trim();
  if (nombre == null || nombre.isEmpty || nombre == item.nombre || !context.mounted) return;
  await intentar(context, () async {
    await s.api.renombrarPlaylist(item.id, nombre);
    await s.playlists.recargar();
  }, hecho: tr('Nombre cambiado'));
}

Future<bool> confirmar(BuildContext context, String pregunta, String accion) async =>
    await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        content: Text(pregunta),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('Cancelar'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(accion)),
        ],
      ),
    ) ??
    false;

/// Spotify da los papeles en ingles.
const kPapeles = {
  'Performed by': 'Interpretación',
  'Written by': 'Composición',
  'Produced by': 'Producción',
};

/// Quien canta, compone y produce, segun Spotify.
List<(String, List<String>)> leerCreditos(String json) {
  try {
    final j = jsonDecode(json) as Map<String, dynamic>;
    return [
      for (final g in (j['roleCredits'] as List? ?? const []).whereType<Map>())
        if ([
              for (final a in (g['artists'] as List? ?? const []).whereType<Map>())
                if ((a['name'] as String? ?? '').trim().isNotEmpty) (a['name'] as String).trim(),
            ]
            case final nombres when nombres.isNotEmpty)
          (kPapeles[g['roleTitle']] ?? g['roleTitle'] as String? ?? '', nombres),
    ];
  } catch (_) {
    return const [];
  }
}

Future<void> _creditos(BuildContext context, Item item) {
  final pedido = ServiciosScope.de(context).motor.creditos(item.id).then(leerCreditos, onError: (_) => const <(String, List<String>)>[]);
  return mostrarHoja<void>(
    context,
    titulo: tr('Créditos'),
    opciones: (hoja) => [
      FilaItem.deItem(item, conTipo: false, onTap: null),
      FutureBuilder(
        future: pedido,
        builder: (context, r) {
          final grupos = r.data;
          if (grupos == null) {
            return const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          if (grupos.isEmpty) return Aviso(tr('Spotify no da los créditos de esta canción.'));
          return Column(
            children: [
              for (final (papel, nombres) in grupos)
                ListTile(
                  title: Text(nombres.join(', ')),
                  subtitle: papel.isEmpty ? null : Text(tr(papel)),
                ),
            ],
          );
        },
      ),
    ],
  );
}

/// Acciones de un elemento: el equivalente tactil del clic derecho de
/// escritorio. [alQuitar] y [quitar] añaden la de sacarlo de donde esta.
Future<void> mostrarMenu(BuildContext context, Item item, {String? quitar, VoidCallback? alQuitar}) {
  final s = ServiciosScope.de(context);
  s.gustos.consultar(item.uri);
  final pagina = context;
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
    builder: (hoja) {
      Widget accion(IconData icono, String texto, VoidCallback hacer) => ListTile(
        leading: Icon(icono, color: Theme.of(hoja).colorScheme.onSurfaceVariant),
        title: Text(tr(texto)),
        onTap: () {
          Navigator.pop(hoja);
          hacer();
        },
      );
      final esPista = item.tipo == 'track';
      final esEpisodio = item.tipo == 'episode';
      final d = s.descargas;
      final escuchado = s.progreso?.escuchado(item.uri) ?? false;
      final meGustan = item.uri == kMeGustan.uri;
      final propia = esPropia(s, item);
      // La que suena llega sin disco ni artista: se piden al pulsar.
      Future<Item?> album() async {
        final id = item.albumId ?? (await s.api.elemento(item.uri))?.albumId;
        return id == null ? null : s.api.album(id);
      }

      Future<Item?> artista() async {
        final id = item.artistaId ?? (await s.api.elemento(item.uri))?.artistaId;
        return id == null ? null : s.api.artista(id);
      }

      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              FilaItem.deItem(item, onTap: null),
              const Divider(),
              if (s.motor.pista?.uri != item.uri)
                accion(Icons.play_arrow_rounded, 'Reproducir', () {
                  if (item.suena) {
                    abrirItem(pagina, item);
                  } else {
                    reproducirColeccion(s, item);
                  }
                }),
              if (item.suena)
                accion(Icons.queue_music_rounded, 'Añadir a la cola', () => anadirACola(pagina, item)),
              if (item.suena)
                accion(Icons.playlist_add_rounded, 'Añadir a una playlist', () => _anadirAPlaylist(pagina, item)),
              if (!meGustan && !propia)
                ListenableBuilder(
                  listenable: s.gustos,
                  builder: (_, _) {
                    final si = s.gustos.guardado(item.uri) ?? false;
                    return accion(
                      si ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                      switch ((item.tipo, si)) {
                        ('track', true) => 'Quitar de Me gusta',
                        ('track', false) => 'Me gusta',
                        ('artist', true) => 'Dejar de seguir',
                        ('artist', false) => 'Seguir',
                        (_, true) => 'Quitar de tu biblioteca',
                        _ => 'Guardar en tu biblioteca',
                      },
                      () => alternarGuardado(pagina, item.uri),
                    );
                  },
                ),
              if (esEpisodio && s.progreso != null)
                accion(
                  escuchado ? Icons.remove_done_rounded : Icons.done_all_rounded,
                  escuchado ? 'Marcar como no escuchado' : 'Marcar como escuchado',
                  () => unawaited(
                    s.progreso!.marcar(pistaDe(item), escuchado: !escuchado, ficha: s.api.fichas.conocida(item.uri)),
                  ),
                ),
              if (esEpisodio && d != null)
                if (d.enCurso(item.uri) != null)
                  accion(Icons.stop_circle_outlined, 'Detener la descarga', () => d.parar(item.uri))
                else if (d.tiene(item.uri))
                  accion(Icons.download_done_rounded, 'Quitar la descarga', () => unawaited(quitarDescarga(pagina, item)))
                else
                  accion(
                    Icons.download_for_offline_outlined,
                    'Descargar',
                    () => unawaited(descargarItem(pagina, item)),
                  ),
              if ((esEpisodio || esPista && s.motor.sinPremium) && s.youtube != null)
                accion(
                  Icons.video_library_outlined,
                  'Elegir en YouTube',
                  () => abrirPagina(pagina, PaginaVersionYouTube(pista: item)),
                ),
              if (esPista) ...[
                accion(Icons.album_outlined, 'Ir al álbum', () => _abrir(pagina, album)),
                accion(Icons.person_outline_rounded, 'Ir al artista', () => _abrir(pagina, artista)),
                accion(Icons.info_outline_rounded, 'Créditos', () => _creditos(pagina, item)),
              ],
              if (esEpisodio) ...[
                accion(
                  Icons.podcasts_rounded,
                  'Ir al pódcast',
                  () => _abrir(pagina, () async {
                    final uri = await s.api.programaDeEpisodio(item.uri);
                    return uri == null ? null : s.api.elemento(uri);
                  }),
                ),
                if (item.enlace case final enlace?)
                  accion(Icons.open_in_new_rounded, 'Abrir en Spotify', () => s.motor.abrirUrl(enlace)),
              ],
              if (item.tipo == 'album' && item.artistaId != null)
                accion(Icons.person_outline_rounded, 'Ir al artista', () => _abrir(pagina, artista)),
              if (propia) accion(Icons.edit_outlined, 'Cambiar nombre', () => _renombrar(pagina, item)),
              if (!item.suena && !meGustan) ...[
                ListenableBuilder(
                  listenable: s.ajustes,
                  builder: (_, _) => accion(
                    Icons.push_pin_outlined,
                    s.ajustes.fijados.contains(item.uri) ? 'No fijar' : 'Fijar arriba en Biblioteca',
                    () => s.ajustes.alternarFijado(item.uri),
                  ),
                ),
                accion(Icons.folder_outlined, 'Añadir a una carpeta', () => agregarACarpeta(pagina, item)),
              ],
              if (alQuitar != null)
                accion(Icons.remove_circle_outline_rounded, quitar ?? 'Quitar de la carpeta', alQuitar),
              if (item.enlace case final enlace? when !meGustan)
                accion(Icons.share_outlined, 'Compartir', () => s.motor.compartir(enlace)),
              if (propia)
                accion(Icons.delete_outline_rounded, 'Eliminar playlist', () async {
                  final si = await confirmar(
                    pagina,
                    tr('¿Eliminar «{nombre}» de tu biblioteca?', {'nombre': item.nombre}),
                    tr('Eliminar'),
                  );
                  if (!si || !pagina.mounted) return;
                  await intentar(pagina, () async {
                    await s.api.guardar(item.uri, false);
                    await s.playlists.recargar();
                  }, hecho: tr('Playlist eliminada'));
                }),
              const SizedBox(height: kMargen / 2),
            ],
          ),
        ),
      );
    },
  );
}

/// Cambia «Me gusta» o la biblioteca y refresca la lista donde deberia verse.
Future<void> alternarGuardado(BuildContext context, String uri) => intentar(context, () async {
  final s = ServiciosScope.de(context);
  await s.gustos.alternar(uri);
  final lista = switch (uri.split(':')[1]) {
    'playlist' => s.playlists,
    'album' => s.albumes,
    'artist' => s.artistas,
    'show' => s.programas,
    _ => null,
  };
  await lista?.recargar();
});
