import 'package:flutter/material.dart';

import '../core/web_api.dart';
import 'app.dart';
import 'carpetas.dart';
import 'widgets.dart';

/// Abre un elemento del catalogo: las listas y albumes se abren, el resto suena.
void abrirItem(BuildContext context, Item item) {
  final s = ServiciosScope.de(context);
  switch (item.tipo) {
    case 'playlist' || 'album':
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ServiciosScope(servicios: s, child: PaginaLista(item: item)),
        ),
      );
    case 'artist':
      s.motor.reproducirContexto(item.uri);
    default:
      s.motor.reproducirPistas([item.uri]);
  }
}

class PestanaBiblioteca extends StatelessWidget {
  const PestanaBiblioteca({super.key});

  @override
  Widget build(BuildContext context) {
    final s = ServiciosScope.de(context);
    final meGustan = Item(
      uri: 'spotify:collection:tracks',
      id: 'me-gustan',
      tipo: 'playlist',
      nombre: 'Canciones que me gustan',
    );
    return ListaPaginada(
      cargar: s.api.misPlaylists,
      cabecera: ListTile(
        leading: const Portada(null, icono: Icons.favorite),
        title: const Text('Canciones que me gustan'),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ServiciosScope(servicios: s, child: PaginaLista(item: meGustan)),
          ),
        ),
      ),
      fila: (context, item, _) => FilaItem(
        item: item,
        alPulsar: () => abrirItem(context, item),
        alMantener: () => agregarACarpeta(context, item),
      ),
    );
  }
}

/// Playlist o album con sus pistas, cargadas por paginas.
class PaginaLista extends StatelessWidget {
  const PaginaLista({super.key, required this.item});
  final Item item;

  @override
  Widget build(BuildContext context) {
    final s = ServiciosScope.de(context);
    final Future<Pagina> Function(int) cargar = switch (item.tipo) {
      'album' => (d) => s.api.pistasDeAlbum(item.id, d),
      _ when item.id == 'me-gustan' => s.api.meGustan,
      _ => (d) => s.api.pistasDePlaylist(item.id, d),
    };
    return Scaffold(
      appBar: AppBar(
        title: Text(item.nombre),
        actions: [
          IconButton(
            tooltip: 'Reproducir',
            icon: const Icon(Icons.play_circle),
            onPressed: () => s.motor.reproducirContexto(item.uri),
          ),
        ],
      ),
      body: ListaPaginada(
        cargar: cargar,
        fila: (context, pista, _) => FilaItem(
          item: pista,
          alPulsar: () => item.id == 'me-gustan'
              ? s.motor.reproducirPistas([pista.uri])
              : s.motor.reproducirContexto(item.uri, pista: pista.uri),
        ),
      ),
    );
  }
}
