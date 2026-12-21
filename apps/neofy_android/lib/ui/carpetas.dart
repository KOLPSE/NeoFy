import 'package:flutter/material.dart';

import '../core/almacen.dart';
import '../core/web_api.dart';
import 'app.dart';
import 'biblioteca.dart';
import 'widgets.dart';

Future<String?> _pedirNombre(BuildContext context, String titulo, [String inicial = '']) {
  final c = TextEditingController(text: inicial);
  return showDialog<String>(
    context: context,
    builder: (_) => AlertDialog(
      title: Text(titulo),
      content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(hintText: 'Nombre')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, c.text), child: const Text('Aceptar')),
      ],
    ),
  );
}

/// Hoja inferior para guardar una playlist en una carpeta local.
Future<void> agregarACarpeta(BuildContext context, Item item) async {
  final s = ServiciosScope.de(context);
  final mensajero = ScaffoldMessenger.of(context);
  await showModalBottomSheet<void>(
    context: context,
    builder: (sheet) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          const ListTile(title: Text('Añadir a carpeta')),
          for (final c in s.carpetas.carpetas)
            ListTile(
              leading: const Icon(Icons.folder),
              title: Text(c.nombre),
              onTap: () async {
                final nueva = await s.carpetas.agregar(c, item);
                if (sheet.mounted) Navigator.pop(sheet);
                mensajero.showSnackBar(
                  SnackBar(content: Text(nueva ? 'Añadida a ${c.nombre}' : 'Ya estaba en ${c.nombre}')),
                );
              },
            ),
          ListTile(
            leading: const Icon(Icons.create_new_folder),
            title: const Text('Nueva carpeta'),
            onTap: () async {
              final nombre = await _pedirNombre(sheet, 'Nueva carpeta');
              if (nombre == null || nombre.trim().isEmpty) return;
              final c = await s.carpetas.crear(nombre);
              await s.carpetas.agregar(c, item);
              if (sheet.mounted) Navigator.pop(sheet);
            },
          ),
        ],
      ),
    ),
  );
}

class PestanaCarpetas extends StatelessWidget {
  const PestanaCarpetas({super.key});

  @override
  Widget build(BuildContext context) {
    final s = ServiciosScope.de(context);
    return ListenableBuilder(
      listenable: s.carpetas,
      builder: (context, _) {
        final lista = s.carpetas.carpetas;
        return Scaffold(
          backgroundColor: Colors.transparent,
          floatingActionButton: FloatingActionButton(
            tooltip: 'Nueva carpeta',
            onPressed: () async {
              final n = await _pedirNombre(context, 'Nueva carpeta');
              if (n != null && n.trim().isNotEmpty) await s.carpetas.crear(n);
            },
            child: const Icon(Icons.create_new_folder),
          ),
          body: lista.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      'Crea una carpeta y añade playlists con una pulsación larga en Biblioteca o Buscar. '
                      'Las carpetas se guardan solo en este móvil.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView.builder(
                  itemCount: lista.length,
                  itemBuilder: (context, i) {
                    final c = lista[i];
                    return ListTile(
                      leading: const Icon(Icons.folder),
                      title: Text(c.nombre),
                      subtitle: Text('${c.items.length} elementos'),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ServiciosScope(servicios: s, child: PaginaCarpeta(carpeta: c)),
                        ),
                      ),
                      trailing: PopupMenuButton<String>(
                        onSelected: (v) async {
                          if (v == 'borrar') {
                            await s.carpetas.borrar(c);
                            return;
                          }
                          if (v == 'renombrar') {
                            final n = await _pedirNombre(context, 'Renombrar', c.nombre);
                            if (!context.mounted) return;
                            if (n != null && n.trim().isNotEmpty) await s.carpetas.renombrar(c, n);
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'renombrar', child: Text('Renombrar')),
                          PopupMenuItem(value: 'borrar', child: Text('Eliminar')),
                        ],
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}

class PaginaCarpeta extends StatelessWidget {
  const PaginaCarpeta({super.key, required this.carpeta});
  final Carpeta carpeta;

  @override
  Widget build(BuildContext context) {
    final s = ServiciosScope.de(context);
    return ListenableBuilder(
      listenable: s.carpetas,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: Text(carpeta.nombre)),
        body: ListView.builder(
          itemCount: carpeta.items.length,
          itemBuilder: (context, i) {
            final it = carpeta.items[i];
            return FilaItem(
              item: it,
              alPulsar: () => abrirItem(context, it),
              trailing: IconButton(
                tooltip: 'Quitar de la carpeta',
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: () => s.carpetas.quitar(carpeta, it),
              ),
            );
          },
        ),
      ),
    );
  }
}
