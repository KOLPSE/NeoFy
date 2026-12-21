import 'package:flutter/material.dart';

import '../core/web_api.dart';
import 'app.dart';
import 'carpetas.dart';
import 'coleccion.dart';
import 'tema.dart';
import 'widgets.dart';

Future<void> _abrir(BuildContext context, Future<Item?> pedir) async {
  final mensajero = ScaffoldMessenger.of(context);
  try {
    final item = await pedir;
    if (item != null && context.mounted) abrirItem(context, item);
  } catch (e) {
    mensajero.showSnackBar(SnackBar(content: Text('$e')));
  }
}

/// Acciones de un elemento: el equivalente tactil del clic derecho de escritorio.
Future<void> mostrarMenu(BuildContext context, Item item, {VoidCallback? alQuitar}) {
  final s = ServiciosScope.de(context);
  s.gustos.consultar(item.uri);
  final navegador = context;
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (hoja) {
      Widget accion(IconData icono, String texto, VoidCallback hacer) => ListTile(
        leading: Icon(icono, color: Theme.of(hoja).colorScheme.onSurfaceVariant),
        title: Text(texto),
        onTap: () {
          Navigator.pop(hoja);
          hacer();
        },
      );
      final esPista = item.tipo == 'track';
      final propia = item.uri == kMeGustan.uri;
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            FilaItem.deItem(item, onTap: null),
            const Divider(),
            accion(Icons.play_arrow_rounded, 'Reproducir', () {
              if (esPista) {
                s.motor.reproducirPistas([item.uri]);
              } else {
                reproducirColeccion(s, item);
              }
            }),
            if (!propia)
              ListenableBuilder(
                listenable: s.gustos,
                builder: (_, _) {
                  final si = s.gustos.guardado(item.uri) ?? false;
                  return accion(
                    si ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                    switch ((esPista, si)) {
                      (true, true) => 'Quitar de Me gusta',
                      (true, false) => 'Me gusta',
                      (_, true) => 'Quitar de tu biblioteca',
                      _ => 'Guardar en tu biblioteca',
                    },
                    () async {
                      final mensajero = ScaffoldMessenger.of(navegador);
                      try {
                        await s.gustos.alternar(item.uri);
                      } catch (e) {
                        mensajero.showSnackBar(SnackBar(content: Text('No se pudo guardar: $e')));
                      }
                    },
                  );
                },
              ),
            if (item.albumId != null)
              accion(Icons.album_outlined, 'Ir al álbum', () => _abrir(navegador, s.api.album(item.albumId!))),
            if (item.artistaId != null)
              accion(Icons.person_outline_rounded, 'Ir al artista', () => _abrir(navegador, s.api.artista(item.artistaId!))),
            if (!esPista && !propia)
              accion(Icons.folder_outlined, 'Añadir a una carpeta', () => agregarACarpeta(navegador, item)),
            if (alQuitar != null)
              accion(Icons.folder_off_outlined, 'Quitar de la carpeta', alQuitar),
            const SizedBox(height: kMargen / 2),
          ],
        ),
      );
    },
  );
}
