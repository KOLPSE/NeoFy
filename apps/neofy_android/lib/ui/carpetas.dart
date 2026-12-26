import 'package:flutter/material.dart';

import '../core/almacen.dart';
import '../core/idioma.dart';
import '../core/web_api.dart';
import 'app.dart';

Future<String?> pedirNombre(BuildContext context, String titulo, [String inicial = '']) {
  final c = TextEditingController(text: inicial);
  return showDialog<String>(
    context: context,
    builder: (dialogo) => AlertDialog(
      title: Text(titulo),
      content: TextField(
        controller: c,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        onSubmitted: (v) => Navigator.pop(dialogo, v),
        decoration: InputDecoration(labelText: tr('Nombre')),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogo), child: Text(tr('Cancelar'))),
        FilledButton(onPressed: () => Navigator.pop(dialogo, c.text), child: Text(tr('Guardar'))),
      ],
    ),
  );
}

Future<Carpeta?> crearCarpeta(BuildContext context) async {
  final carpetas = ServiciosScope.de(context).carpetas;
  final nombre = await pedirNombre(context, tr('Nueva carpeta'));
  if (nombre == null || nombre.trim().isEmpty) return null;
  return carpetas.crear(nombre);
}

Future<void> menuCarpeta(BuildContext context, Carpeta carpeta) async {
  final carpetas = ServiciosScope.de(context).carpetas;
  final accion = await showModalBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    builder: (hoja) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: Text(tr('Cambiar nombre')),
            onTap: () => Navigator.pop(hoja, 'renombrar'),
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline_rounded),
            title: Text(tr('Eliminar carpeta')),
            subtitle: Text(tr('Las playlists no se borran')),
            onTap: () => Navigator.pop(hoja, 'borrar'),
          ),
        ],
      ),
    ),
  );
  if (accion == 'borrar') await carpetas.borrar(carpeta);
  if (accion == 'renombrar' && context.mounted) {
    final n = await pedirNombre(context, tr('Cambiar nombre'), carpeta.nombre);
    if (n != null && n.trim().isNotEmpty) await carpetas.renombrar(carpeta, n);
  }
}

/// Guarda una playlist, album o artista en una carpeta de este movil.
Future<void> agregarACarpeta(BuildContext context, Item item) async {
  final s = ServiciosScope.de(context);
  final mensajero = ScaffoldMessenger.of(context);
  const nueva = Object();
  final elegida = await showModalBottomSheet<Object>(
    context: context,
    useRootNavigator: true,
    builder: (hoja) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          ListTile(
            leading: const Icon(Icons.create_new_folder_outlined),
            title: Text(tr('Nueva carpeta')),
            onTap: () => Navigator.pop(hoja, nueva),
          ),
          for (final c in s.carpetas.carpetas)
            ListTile(
              leading: const Icon(Icons.folder_rounded),
              title: Text(c.nombre),
              onTap: () => Navigator.pop(hoja, c),
            ),
        ],
      ),
    ),
  );
  if (elegida == null || !context.mounted) return;
  final carpeta = elegida is Carpeta ? elegida : await crearCarpeta(context);
  if (carpeta == null) return;
  final anadida = await s.carpetas.agregar(carpeta, item);
  mensajero.showSnackBar(
    SnackBar(content: Text(tr(anadida ? 'Añadido a {nombre}' : 'Ya estaba en {nombre}', {'nombre': carpeta.nombre}))),
  );
}
