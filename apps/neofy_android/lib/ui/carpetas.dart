import 'package:flutter/material.dart';

import '../core/almacen.dart';
import '../core/web_api.dart';
import 'app.dart';

Future<String?> _pedirNombre(BuildContext context, String titulo, [String inicial = '']) {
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
        decoration: const InputDecoration(labelText: 'Nombre de la carpeta'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogo), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(dialogo, c.text), child: const Text('Guardar')),
      ],
    ),
  );
}

Future<Carpeta?> crearCarpeta(BuildContext context) async {
  final carpetas = ServiciosScope.de(context).carpetas;
  final nombre = await _pedirNombre(context, 'Nueva carpeta');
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
            title: const Text('Cambiar nombre'),
            onTap: () => Navigator.pop(hoja, 'renombrar'),
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline_rounded),
            title: const Text('Eliminar carpeta'),
            subtitle: const Text('Las playlists no se borran'),
            onTap: () => Navigator.pop(hoja, 'borrar'),
          ),
        ],
      ),
    ),
  );
  if (accion == 'borrar') await carpetas.borrar(carpeta);
  if (accion == 'renombrar' && context.mounted) {
    final n = await _pedirNombre(context, 'Cambiar nombre', carpeta.nombre);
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
            title: const Text('Nueva carpeta'),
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
    SnackBar(content: Text(anadida ? 'Añadido a ${carpeta.nombre}' : 'Ya estaba en ${carpeta.nombre}')),
  );
}
