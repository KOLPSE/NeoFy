import 'package:flutter/material.dart';

import '../core/almacen.dart';
import '../core/canal.dart';
import 'app.dart';
import '../core/idioma.dart';
import '../core/web_api.dart';
import 'carpetas.dart';
import 'coleccion.dart';
import 'descargas.dart';
import 'hoja.dart';
import 'inicio.dart' show SeguirEscuchando;
import 'menu.dart';
import 'tema.dart';
import 'widgets.dart';

/// Filtro y carpetas abiertas: se recuerdan al cambiar de pestaña.
int _filtro = 0;
final Set<String> _abiertas = {};

void olvidarBiblioteca() {
  _filtro = 0;
  _abiertas.clear();
}

/// Biblioteca como la barra lateral de escritorio: «Me gusta», las carpetas
/// locales, que se despliegan en su sitio, y debajo las playlists.
class PestanaBiblioteca extends StatefulWidget {
  const PestanaBiblioteca({super.key});

  @override
  State<PestanaBiblioteca> createState() => _PestanaBibliotecaState();
}

class _PestanaBibliotecaState extends State<PestanaBiblioteca> {
  final _texto = TextEditingController();
  bool _buscando = false;

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  String get _q => sinAcentos(_texto.text.trim());

  /// Fijados arriba, en el orden en que se fijaron, y lo demas segun el orden.
  List<Item> _vista(Ajustes a, List<Item> todos) {
    final l = _q.isEmpty
        ? [...todos]
        : [
            for (final i in todos)
              if (sinAcentos('${i.nombre} ${i.subtitulo}').contains(_q)) i,
          ];
    if (a.orden == OrdenBiblioteca.alfabetico) {
      l.sort((x, y) => sinAcentos(x.nombre).compareTo(sinAcentos(y.nombre)));
    }
    final arriba = [
      for (final uri in a.fijados)
        for (final i in l)
          if (i.uri == uri) i,
    ];
    return [
      ...arriba,
      for (final i in l)
        if (!a.fijados.contains(i.uri)) i,
    ];
  }

  Future<void> _crear() async {
    final playlist = await mostrarHoja<bool>(
      context,
      titulo: tr('Crear'),
      opciones: (hoja) => [
        OpcionHoja(
          icono: Icons.queue_music_rounded,
          texto: tr('Nueva playlist'),
          onTap: () => Navigator.pop(hoja, true),
        ),
        OpcionHoja(
          icono: Icons.create_new_folder_outlined,
          texto: tr('Nueva carpeta'),
          detalle: tr('Solo en este móvil'),
          onTap: () => Navigator.pop(hoja, false),
        ),
      ],
    );
    if (playlist == null || !mounted) return;
    if (!playlist) {
      await crearCarpeta(context);
      return;
    }
    final nueva = await crearPlaylist(context);
    if (nueva != null && mounted) abrirItem(context, nueva);
  }

  Future<void> _ordenar(Ajustes a) async {
    final o = await mostrarHoja<OrdenBiblioteca>(
      context,
      titulo: tr('Ordenar por'),
      opciones: (hoja) => [
        for (final (o, t) in const [
          (OrdenBiblioteca.recientes, 'Recientes'),
          (OrdenBiblioteca.alfabetico, 'Orden alfabético'),
        ])
          OpcionHoja(texto: tr(t), elegida: o == a.orden, onTap: () => Navigator.pop(hoja, o)),
      ],
    );
    if (o != null) await a.fijarOrden(o);
  }

  @override
  Widget build(BuildContext context) {
    final s = ServiciosScope.de(context);
    final lista = [s.playlists, s.artistas, s.albumes, s.programas][_filtro];
    // Para ordenar, filtrar o subir un fijado hace falta la lista entera.
    if (_q.isNotEmpty || s.ajustes.orden != OrdenBiblioteca.recientes || s.ajustes.fijados.isNotEmpty) {
      Future.microtask(lista.todo);
    }
    return ListenableBuilder(
      listenable: s.ajustes,
      builder: (context, _) => Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(kMargen, 12, 4, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(tr('Tu biblioteca'), style: Theme.of(context).textTheme.headlineSmall),
                  ),
                  if (conDescargas(s))
                    IconButton(
                      tooltip: tr('Descargas'),
                      icon: const Icon(Icons.download_done_rounded),
                      onPressed: () => abrirPagina(context, const PaginaDescargas()),
                    ),
                  IconButton(
                    tooltip: tr(_buscando ? 'Cerrar búsqueda' : 'Buscar en tu biblioteca'),
                    icon: Icon(_buscando ? Icons.close_rounded : Icons.search_rounded),
                    onPressed: () => setState(() {
                      _buscando = !_buscando;
                      if (!_buscando) _texto.clear();
                    }),
                  ),
                  IconButton(
                    tooltip: tr('Ordenar'),
                    icon: const Icon(Icons.sort_rounded),
                    onPressed: () => _ordenar(s.ajustes),
                  ),
                  IconButton(
                    tooltip: tr('Crear'),
                    icon: const Icon(Icons.add_rounded),
                    onPressed: _crear,
                  ),
                ],
              ),
            ),
            if (_buscando)
              Padding(
                padding: const EdgeInsets.fromLTRB(kMargen, 0, kMargen, 6),
                child: CampoFiltro(
                  controlador: _texto,
                  pista: tr('Buscar en tu biblioteca'),
                  alCambiar: (_) => setState(() {}),
                ),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: FilaDeChips(
                etiquetas: [for (final t in ['Playlists', 'Artistas', 'Álbumes', if (conPodcasts) 'Pódcasts']) tr(t)],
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
                    if (_filtro == 0 && _q.isEmpty) ...[
                      SliverToBoxAdapter(
                        child: FilaItem(
                          titulo: nombreDe(kMeGustan),
                          subtitulo: tr('Playlist'),
                          portada: const PortadaMeGusta(),
                          onTap: () => abrirItem(context, kMeGustan),
                          derecha: const _Marca(uri: 'spotify:collection:tracks'),
                        ),
                      ),
                      _carpetas(s),
                    ],
                    if (_filtro == 3 && _q.isEmpty) const SliverToBoxAdapter(child: SeguirEscuchando()),
                    SliverPaginado(
                      lista: lista,
                      vista: (l) => _vista(s.ajustes, l),
                      vacio: tr(switch (_filtro) {
                        _ when _q.isNotEmpty => 'Nada coincide con esa búsqueda.',
                        0 => 'Tus playlists de Spotify saldrán aquí.',
                        1 => 'Los artistas que sigas saldrán aquí.',
                        2 => 'Los álbumes que guardes saldrán aquí.',
                        _ => 'Los pódcasts que guardes saldrán aquí.',
                      }),
                      fila: (context, item, i) {
                        return FilaItem.deItem(
                          item,
                          onTap: () => abrirItem(context, item),
                          onLongPress: () => mostrarMenu(context, item),
                          derecha: _Marca(uri: item.uri, fijado: s.ajustes.fijados.contains(item.uri)),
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
              subtitulo: '${tr('Carpeta')} • ${trCuenta(c.items.length, '{n} elemento', '{n} elementos')}',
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
  const _Marca({required this.uri, this.fijado = false});
  final String uri;
  final bool fijado;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: kMargen - 4),
    child: Row(
      children: [
        if (fijado)
          Icon(
            Icons.push_pin_rounded,
            size: 16,
            color: Theme.of(context).colorScheme.primary,
            semanticLabel: tr('Fijado'),
          ),
        MarcaSonando(uri: uri),
      ],
    ),
  );
}
