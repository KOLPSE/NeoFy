import 'package:flutter/material.dart';

import '../core/motor.dart';
import '../core/paginador.dart';
import '../core/web_api.dart';
import 'app.dart';
import 'inicio.dart' show Estanteria, FondoAmbiental;
import 'menu.dart';
import 'tema.dart';
import 'widgets.dart';

const kMeGustan = Item(
  uri: 'spotify:collection:tracks',
  id: 'me-gustan',
  tipo: 'playlist',
  nombre: 'Canciones que te gustan',
);

Future<void> abrirPagina(BuildContext context, Widget pagina) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => pagina));

/// Las listas, albumes y artistas se abren; una cancion suena.
void abrirItem(BuildContext context, Item item) {
  switch (item.tipo) {
    case 'playlist' || 'album':
      abrirPagina(context, PaginaColeccion(item: item));
    case 'artist':
      abrirPagina(context, PaginaArtista(item: item));
    default:
      ServiciosScope.de(context).motor.reproducirPistas([item.uri]);
  }
}

/// Contexto que entiende el motor. «Me gusta» es la coleccion del usuario.
String contextoDe(Servicios s, Item item) =>
    item.uri == kMeGustan.uri ? 'spotify:user:${s.motor.usuario}:collection' : item.uri;

Future<void> reproducirColeccion(Servicios s, Item item, {String? pista, bool aleatorio = false}) =>
    s.motor.reproducirContexto(
      contextoDe(s, item),
      pista: pista,
      nombre: item.nombre,
      aleatorio: aleatorio,
    );

/// Reproduce `items` seguidos empezando por el pulsado.
void reproducirDesde(BuildContext context, List<Item> items, int desde, {String? nombre}) =>
    ServiciosScope.de(context).motor.reproducirPistas(
      [for (final i in items) i.uri],
      desde: desde,
      nombre: nombre,
    );

/// Ecualizador si `uri` es la cancion o la lista que suena; si no, nada.
class MarcaSonando extends StatelessWidget {
  const MarcaSonando({super.key, required this.uri});
  final String uri;

  @override
  Widget build(BuildContext context) {
    final s = ServiciosScope.de(context);
    final contexto = uri == kMeGustan.uri ? contextoDe(s, kMeGustan) : uri;
    return ListenableBuilder(
      listenable: s.motor,
      builder: (_, _) => s.motor.pista?.uri == uri || s.motor.contextoUri == contexto
          ? Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Ecualizador(sonando: s.motor.estado == EstadoReproduccion.sonando),
            )
          : const SizedBox.shrink(),
    );
  }
}

/// Fila de cancion que se marca sola cuando es la que suena.
class FilaPista extends StatelessWidget {
  const FilaPista({super.key, required this.pista, required this.onTap, this.numero});
  final Item pista;
  final VoidCallback onTap;
  final int? numero;

  @override
  Widget build(BuildContext context) {
    final motor = ServiciosScope.de(context).motor;
    return ListenableBuilder(
      listenable: motor,
      builder: (context, _) => FilaItem.deItem(
        pista,
        conTipo: false,
        numero: numero?.toString(),
        activa: motor.pista?.uri == pista.uri,
        sonando: motor.estado == EstadoReproduccion.sonando,
        onTap: onTap,
        onLongPress: () => mostrarMenu(context, pista),
        derecha: IconButton(
          tooltip: 'Más opciones',
          icon: Icon(Icons.more_vert_rounded, color: Theme.of(context).colorScheme.onSurfaceVariant),
          onPressed: () => mostrarMenu(context, pista),
        ),
      ),
    );
  }
}

/// Playlist, album o «Canciones que te gustan».
class PaginaColeccion extends StatefulWidget {
  const PaginaColeccion({super.key, required this.item});
  final Item item;

  @override
  State<PaginaColeccion> createState() => _PaginaColeccionState();
}

class _PaginaColeccionState extends State<PaginaColeccion> {
  final _y = ValueNotifier(0.0);
  late final Paginador _pistas;

  Item get item => widget.item;
  bool get _meGustan => item.uri == kMeGustan.uri;

  @override
  void initState() {
    super.initState();
    final api = ServiciosScope.de(context).api;
    _pistas = Paginador(switch (item.tipo) {
      'album' => (d) => api.pistasDeAlbum(item.id, d),
      _ when _meGustan => api.meGustan,
      _ => (d) => api.pistasDePlaylist(item.id, d),
    });
  }

  @override
  void dispose() {
    _pistas.dispose();
    _y.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ServiciosScope.de(context);
    return Scaffold(
      body: NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) {
          _y.value = n.metrics.pixels;
          return false;
        },
        child: ColorAmbiental(
          url: item.imagen,
          semilla: item.uri,
          fijo: _meGustan ? kColorMeGusta : null,
          builder: (context, color) => Stack(
            children: [
              FondoAmbiental(y: _y, color: color, alto: 440, fuerza: 0.85),
              CustomScrollView(
                slivers: [
                  CabeceraPlegable(desplazamiento: _y, titulo: item.nombre),
                  SliverToBoxAdapter(child: _cabecera(context, s)),
                  SliverPaginado(
                    lista: _pistas,
                    vacio: 'Esta lista no tiene canciones.',
                    fila: (context, i) => FilaPista(
                      pista: _pistas.items[i],
                      numero: item.tipo == 'album' ? i + 1 : null,
                      onTap: () => reproducirColeccion(s, item, pista: _pistas.items[i].uri),
                    ),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 24)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cabecera(BuildContext context, Servicios s) {
    final c = Theme.of(context).colorScheme;
    final lado = (MediaQuery.sizeOf(context).width * 0.52).clamp(150.0, 240.0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(kMargen, 0, kMargen, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: _meGustan
                ? PortadaMeGusta(tam: lado)
                : Portada(item.imagen, tam: lado, semilla: item.uri, icono: iconoDe(item.tipo), sombra: true),
          ),
          const SizedBox(height: 20),
          Text(
            item.nombre,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(height: 1.1),
          ),
          const SizedBox(height: 8),
          ListenableBuilder(
            listenable: _pistas,
            builder: (_, _) {
              final n = _pistas.total;
              return Text(
                [
                  if (item.subtitulo.isNotEmpty) item.subtitulo else if (!_meGustan) nombreTipo(item.tipo),
                  if (n != null) n == 1 ? '1 canción' : '$n canciones',
                ].join(' • '),
                style: TextStyle(fontSize: 14, color: c.onSurface.withValues(alpha: 0.75)),
              );
            },
          ),
          const SizedBox(height: 12),
          BarraColeccion(item: item, conGuardar: !_meGustan),
        ],
      ),
    );
  }
}

/// Reproducir, aleatorio, guardar y mas, en el mismo orden que escritorio.
class BarraColeccion extends StatelessWidget {
  const BarraColeccion({super.key, required this.item, this.conGuardar = true});
  final Item item;
  final bool conGuardar;

  @override
  Widget build(BuildContext context) {
    final s = ServiciosScope.de(context);
    final gris = Theme.of(context).colorScheme.onSurfaceVariant;
    return ListenableBuilder(
      listenable: s.motor,
      builder: (context, _) {
        final esta = s.motor.contextoUri == contextoDe(s, item);
        return Row(
          children: [
            BotonPlay(
              sonando: esta && s.motor.estado == EstadoReproduccion.sonando,
              onPressed: () => esta && s.motor.estado != EstadoReproduccion.parado
                  ? s.motor.alternar()
                  : reproducirColeccion(s, item),
            ),
            const SizedBox(width: 12),
            IconButton(
              tooltip: 'Reproducir en aleatorio',
              iconSize: 28,
              icon: Icon(Icons.shuffle_rounded, color: gris),
              onPressed: () => reproducirColeccion(s, item, aleatorio: true),
            ),
            if (conGuardar) ...[
              BotonMeGusta(uri: item.uri, tam: 28),
              IconButton(
                tooltip: 'Más opciones',
                iconSize: 28,
                icon: Icon(Icons.more_horiz_rounded, color: gris),
                onPressed: () => mostrarMenu(context, item),
              ),
            ],
          ],
        );
      },
    );
  }
}

class PaginaArtista extends StatefulWidget {
  const PaginaArtista({super.key, required this.item});
  final Item item;

  @override
  State<PaginaArtista> createState() => _PaginaArtistaState();
}

class _PaginaArtistaState extends State<PaginaArtista> {
  final _y = ValueNotifier(0.0);
  List<Item> _populares = const [];
  List<Item> _discos = const [];
  bool _cargando = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final api = ServiciosScope.de(context).api;
    Object? fallo;
    Future<List<Item>> tolerar(Future<List<Item>> f) async {
      try {
        return await f;
      } catch (e) {
        fallo ??= e;
        return const [];
      }
    }

    final r = await Future.wait([
      tolerar(api.popularesDe(widget.item.id)),
      tolerar(api.discosDe(widget.item.id)),
    ]);
    if (!mounted) return;
    setState(() {
      _populares = r[0];
      _discos = r[1];
      _cargando = false;
      _error = r[0].isEmpty && r[1].isEmpty ? fallo : null;
    });
  }

  @override
  void dispose() {
    _y.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final textos = Theme.of(context).textTheme;
    return Scaffold(
      body: NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) {
          if (n.metrics.axis == Axis.vertical) _y.value = n.metrics.pixels;
          return false;
        },
        child: ColorAmbiental(
          url: item.imagen,
          semilla: item.uri,
          builder: (context, color) => Stack(
            children: [
              FondoAmbiental(y: _y, color: color, alto: 440, fuerza: 0.85),
              CustomScrollView(
                slivers: [
                  CabeceraPlegable(desplazamiento: _y, titulo: item.nombre, umbral: 220),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(kMargen, 0, kMargen, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Center(
                            child: Portada(
                              item.imagen,
                              tam: 190,
                              circular: true,
                              sombra: true,
                              semilla: item.uri,
                              icono: Icons.person_rounded,
                            ),
                          ),
                          const SizedBox(height: 20),
                          Text(
                            item.nombre,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: textos.headlineMedium?.copyWith(height: 1.1),
                          ),
                          const SizedBox(height: 12),
                          BarraColeccion(item: item),
                        ],
                      ),
                    ),
                  ),
                  if (_cargando)
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                    ),
                  if (_error != null)
                    SliverToBoxAdapter(
                      child: Aviso(
                        '$_error',
                        accion: 'Reintentar',
                        alPulsar: () {
                          setState(() {
                            _cargando = true;
                            _error = null;
                          });
                          _cargar();
                        },
                      ),
                    ),
                  if (_populares.isNotEmpty) ...[
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(kMargen, 8, kMargen, 4),
                        child: Text('Populares', style: textos.titleLarge),
                      ),
                    ),
                    SliverList.builder(
                      itemCount: _populares.length,
                      itemBuilder: (context, i) => FilaPista(
                        pista: _populares[i],
                        onTap: () => reproducirDesde(context, _populares, i, nombre: item.nombre),
                      ),
                    ),
                    const SliverToBoxAdapter(child: SizedBox(height: 16)),
                  ],
                  if (_discos.isNotEmpty)
                    SliverToBoxAdapter(child: Estanteria(titulo: 'Discografía', items: _discos)),
                  const SliverToBoxAdapter(child: SizedBox(height: 24)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
