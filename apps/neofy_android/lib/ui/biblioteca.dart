import 'package:flutter/material.dart';

import '../core/almacen.dart';
import 'app.dart';
import 'carpetas.dart';
import 'coleccion.dart';
import 'menu.dart';
import 'tema.dart';
import 'widgets.dart';

/// Filtro y carpetas abiertas: se recuerdan al cambiar de pestaña.
int _filtro = 0;
final Set<String> _abiertas = {};

/// Biblioteca como la barra lateral de escritorio: «Me gusta», las carpetas
/// locales, que se despliegan en su sitio, y debajo las playlists.
class PestanaBiblioteca extends StatefulWidget {
  const PestanaBiblioteca({super.key});

  @override
  State<PestanaBiblioteca> createState() => _PestanaBibliotecaState();
}

class _PestanaBibliotecaState extends State<PestanaBiblioteca> {
  @override
  Widget build(BuildContext context) {
    final s = ServiciosScope.de(context);
    final lista = [s.playlists, s.artistas, s.albumes][_filtro];
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(kMargen, 12, 4, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Tu biblioteca', style: Theme.of(context).textTheme.headlineSmall),
                  ),
                  IconButton(
                    tooltip: 'Nueva carpeta',
                    icon: const Icon(Icons.create_new_folder_outlined),
                    onPressed: () => crearCarpeta(context),
                  ),
                ],
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: FilaDeChips(
                etiquetas: const ['Playlists', 'Artistas', 'Álbumes'],
                elegido: _filtro,
                onCambio: (i) => setState(() => _filtro = i),
              ),
            ),
            const SizedBox(height: 4),
            Expanded(
              child: RefreshIndicator(
                onRefresh: lista.recargar,
                child: CustomScrollView(
                  key: PageStorageKey('biblioteca-$_filtro'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    if (_filtro == 0) ...[
                      SliverToBoxAdapter(
                        child: FilaItem(
                          titulo: kMeGustan.nombre,
                          subtitulo: 'Playlist',
                          portada: const PortadaMeGusta(),
                          onTap: () => abrirItem(context, kMeGustan),
                          derecha: const _Marca(uri: 'spotify:collection:tracks'),
                        ),
                      ),
                      _carpetas(s),
                    ],
                    SliverPaginado(
                      lista: lista,
                      vacio: switch (_filtro) {
                        0 => 'Tus playlists de Spotify saldrán aquí.',
                        1 => 'Los artistas que sigas saldrán aquí.',
                        _ => 'Los álbumes que guardes saldrán aquí.',
                      },
                      fila: (context, i) {
                        final item = lista.items[i];
                        return FilaItem.deItem(
                          item,
                          onTap: () => abrirItem(context, item),
                          onLongPress: () => mostrarMenu(context, item),
                          derecha: _Marca(uri: item.uri),
                        );
                      },
                    ),
                    const SliverToBoxAdapter(child: SizedBox(height: 24)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _carpetas(Servicios s) => ListenableBuilder(
    listenable: s.carpetas,
    builder: (context, _) {
      final filas = <(Carpeta, int?)>[
        for (final c in s.carpetas.carpetas) ...[
          (c, null),
          if (_abiertas.contains(c.id)) for (var i = 0; i < c.items.length; i++) (c, i),
        ],
      ];
      return SliverList.builder(
        itemCount: filas.length,
        itemBuilder: (context, n) {
          final (c, i) = filas[n];
          final esquema = Theme.of(context).colorScheme;
          if (i == null) {
            final abierta = _abiertas.contains(c.id);
            return FilaItem(
              titulo: c.nombre,
              subtitulo: c.items.length == 1 ? 'Carpeta • 1 elemento' : 'Carpeta • ${c.items.length} elementos',
              portada: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: esquema.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(kRadioCaratula),
                ),
                child: Icon(
                  abierta ? Icons.folder_open_rounded : Icons.folder_rounded,
                  color: esquema.onSurfaceVariant,
                ),
              ),
              onTap: () => setState(() => abierta ? _abiertas.remove(c.id) : _abiertas.add(c.id)),
              onLongPress: () => menuCarpeta(context, c),
              derecha: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: AnimatedRotation(
                  turns: abierta ? 0.5 : 0,
                  duration: duracionNeoFy(context, kDuracionPanel),
                  curve: kCurvaNeoFy,
                  child: Icon(Icons.expand_more_rounded, color: esquema.onSurfaceVariant),
                ),
              ),
            );
          }
          final item = c.items[i];
          return FilaItem.deItem(
            item,
            sangria: 24,
            onTap: () => abrirItem(context, item),
            onLongPress: () => mostrarMenu(context, item, alQuitar: () => s.carpetas.quitar(c, item)),
            derecha: _Marca(uri: item.uri),
          );
        },
      );
    },
  );
}

class _Marca extends StatelessWidget {
  const _Marca({required this.uri});
  final String uri;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: kMargen - 4),
    child: MarcaSonando(uri: uri),
  );
}
