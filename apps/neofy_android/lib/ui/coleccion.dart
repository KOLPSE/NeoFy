import 'dart:async';

import 'package:flutter/material.dart';

import '../core/idioma.dart';
import '../core/motor.dart';
import '../core/paginador.dart';
import '../core/web_api.dart';
import 'app.dart';
import 'descargas.dart';
import 'episodio.dart';
import 'hoja.dart';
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

/// Abre dentro del armazon. Desde el reproductor, antes lo cierra.
Future<void> abrirPagina(BuildContext context, Widget pagina) {
  final dentro = ServiciosScope.de(context).navegador.currentState ?? Navigator.of(context);
  Navigator.of(context, rootNavigator: true).popUntil((r) => r.isFirst);
  return dentro.push(MaterialPageRoute<void>(builder: (_) => pagina));
}

/// Las listas, albumes y artistas se abren; una cancion suena.
void abrirItem(BuildContext context, Item item) {
  switch (item.tipo) {
    case 'playlist' || 'album' || 'show':
      abrirPagina(context, PaginaColeccion(item: item));
    case 'artist':
      abrirPagina(context, PaginaArtista(item: item));
    case 'episode':
      unawaited(reproducirEpisodio(ServiciosScope.de(context), item));
    default:
      ServiciosScope.de(context).motor.reproducirPistas([item.uri], primera: item.comoPista);
  }
}

/// Contexto que entiende el motor. «Me gusta» es la coleccion del usuario.
String contextoDe(Servicios s, Item item) =>
    item.uri == kMeGustan.uri ? 'spotify:user:${s.motor.usuario}:collection' : item.uri;

/// Solo «Canciones que te gustan» se traduce: los nombres de Spotify son suyos.
String nombreDe(Item i) => i.uri == kMeGustan.uri ? tr(i.nombre) : i.nombre;

Future<void> reproducirColeccion(Servicios s, Item item, {Item? pista, bool aleatorio = false}) =>
    s.motor.reproducirContexto(
      contextoDe(s, item),
      desde: pista?.comoPista,
      nombre: nombreDe(item),
      aleatorio: aleatorio,
    );

/// Reproduce `items` seguidos empezando por el pulsado.
void reproducirDesde(BuildContext context, List<Item> items, int desde, {String? nombre}) =>
    ServiciosScope.de(context).motor.reproducirPistas(
      [for (final i in items) i.uri],
      desde: desde,
      primera: items[desde].comoPista,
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
  const FilaPista({
    super.key,
    required this.pista,
    required this.onTap,
    this.numero,
    this.detalle,
    this.quitar,
    this.alQuitar,
  });
  final Item pista;

  /// Segunda linea en lugar del artista.
  final String? detalle;
  final String? quitar;
  final VoidCallback? alQuitar;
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
        detalle: detalle,
        numero: numero?.toString(),
        activa: motor.pista?.uri == pista.uri,
        sonando: motor.estado == EstadoReproduccion.sonando,
        onTap: onTap,
        onLongPress: () => mostrarMenu(context, pista, quitar: quitar, alQuitar: alQuitar),
        derecha: IconButton(
          tooltip: tr('Más opciones'),
          icon: Icon(Icons.more_vert_rounded, color: Theme.of(context).colorScheme.onSurfaceVariant),
          onPressed: () => mostrarMenu(context, pista, quitar: quitar, alQuitar: alQuitar),
        ),
      ),
    );
  }
}

/// Playlist, album, pódcast o «Canciones que te gustan».
class PaginaColeccion extends StatefulWidget {
  const PaginaColeccion({super.key, required this.item});
  final Item item;

  @override
  State<PaginaColeccion> createState() => _PaginaColeccionState();
}

enum _Orden { lista, inverso, titulo, artista, recientes, duracion }

class _PaginaColeccionState extends State<PaginaColeccion> {
  final _y = ValueNotifier(0.0);
  final _texto = TextEditingController();
  late final Paginador _pistas;
  late Item item = widget.item;
  bool _buscando = false;
  _Orden _orden = _Orden.lista;

  bool get _meGustan => item.uri == kMeGustan.uri;
  bool get _esShow => item.tipo == 'show';
  bool _sinEscuchar = false;
  bool get _reordenada => _orden != _Orden.lista || _texto.text.trim().isNotEmpty;
  bool get _tocada => _reordenada || _sinEscuchar;

  @override
  void initState() {
    super.initState();
    final api = ServiciosScope.de(context).api;
    _pistas = Paginador(despensa: ServiciosScope.de(context).despensa, clave: item.uri, switch (item.tipo) {
      'album' => (d) => api.pistasDeAlbum(item.id, d),
      'show' => (d) => api.episodiosDe(item.id, d, programa: item),
      _ when _meGustan => api.meGustan,
      _ => (d) => api.pistasDePlaylist(item.id, d),
    });
    // Lo que viene de una busqueda o de un enlace no trae la descripcion.
    if (_esShow && item.descripcion.isEmpty) {
      api.elemento(item.uri).then((i) {
        if (mounted && i != null) setState(() => item = i);
      }, onError: (_) {});
    }
  }

  @override
  void dispose() {
    _pistas.dispose();
    _y.dispose();
    _texto.dispose();
    super.dispose();
  }

  List<Item> _vista(List<Item> todas) {
    if (!_tocada) return todas;
    final q = sinAcentos(_texto.text.trim());
    final progreso = _sinEscuchar ? ServiciosScope.de(context).progreso : null;
    final l = [
      for (final t in todas)
        if (!(progreso?.escuchado(t.uri) ?? false) && (q.isEmpty || sinAcentos('${t.nombre} ${t.subtitulo}').contains(q))) t,
    ];
    int texto(String a, String b) => sinAcentos(a).compareTo(sinAcentos(b));
    switch (_orden) {
      case _Orden.lista:
        break;
      case _Orden.inverso:
        return l.reversed.toList();
      case _Orden.titulo:
        l.sort((a, b) => texto(a.nombre, b.nombre));
      case _Orden.artista:
        l.sort((a, b) => texto(a.subtitulo, b.subtitulo));
      case _Orden.recientes:
        l.sort((a, b) => b.fecha.compareTo(a.fecha));
      case _Orden.duracion:
        l.sort((a, b) => a.duracionMs.compareTo(b.duracionMs));
    }
    return l;
  }

  /// Filtrar u ordenar solo tiene sentido con la lista entera.
  void _aplicar(VoidCallback cambio) {
    setState(cambio);
    if (_reordenada) _pistas.todo();
  }

  Future<void> _elegirOrden() async {
    final nuevo = await mostrarHoja<_Orden>(
      context,
      titulo: tr('Ordenar por'),
      opciones: (hoja) => [
        for (final (o, t) in [
          (_Orden.lista, _esShow ? 'Más recientes' : 'Orden de la lista'),
          (_Orden.inverso, _esShow ? 'Más antiguos' : 'Últimas primero'),
          (_Orden.titulo, 'Título'),
          if (!_esShow) (_Orden.artista, 'Artista'),
          if (item.tipo == 'playlist') (_Orden.recientes, 'Añadidas recientemente'),
          (_Orden.duracion, 'Duración'),
        ])
          OpcionHoja(texto: tr(t), elegida: o == _orden, onTap: () => Navigator.pop(hoja, o)),
      ],
    );
    if (nuevo != null && mounted) _aplicar(() => _orden = nuevo);
  }

  void _reproducir(Servicios s, List<Item> visibles, int i) {
    if (!_tocada) {
      reproducirColeccion(s, item, pista: visibles[i]);
      return;
    }
    // Con otro orden suena lo que se ve. La peticion tiene un tope de canciones.
    final desde = visibles.length <= 300 ? 0 : i.clamp(0, visibles.length - 1);
    final tramo = visibles.skip(desde).take(300).toList();
    s.motor.reproducirPistas(
      [for (final t in tramo) t.uri],
      desde: i - desde,
      primera: visibles[i].comoPista,
      contexto: contextoDe(s, item),
      nombre: item.nombre,
    );
  }

  Future<void> _quitar(Item pista) => intentar(context, () async {
    await ServiciosScope.de(context).api.quitarDePlaylist(item.id, pista.uri);
    _pistas.quitar(pista);
  }, hecho: tr('Quitada de {nombre}', {'nombre': item.nombre}));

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
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  CabeceraPlegable(desplazamiento: _y, titulo: nombreDe(item)),
                  SliverToBoxAdapter(child: _cabecera(context, s)),
                  SliverPaginado(
                    lista: _pistas,
                    vista: _vista,
                    vacio: tr(
                      _texto.text.trim().isNotEmpty
                          ? 'Nada coincide con esa búsqueda.'
                          : _sinEscuchar
                          ? 'Ya has escuchado todos los episodios.'
                          : _esShow
                          ? 'Este pódcast no tiene episodios.'
                          : 'Esta lista no tiene canciones.',
                    ),
                    fila: (context, pista, i) => _esShow
                        ? FilaEpisodio(
                            key: ValueKey('$i-${pista.uri}'),
                            pista: pista,
                            onTap: () => _reproducir(s, _vista(_pistas.items), i),
                          )
                        : FilaPista(
                            key: ValueKey('$i-${pista.uri}'),
                            pista: pista,
                            numero: item.tipo == 'album' ? i + 1 : null,
                            onTap: () => _reproducir(s, _vista(_pistas.items), i),
                            quitar: esPropia(s, item) ? 'Quitar de esta playlist' : null,
                            alQuitar: esPropia(s, item) ? () => _quitar(pista) : null,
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
            nombreDe(item),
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
                  if (n != null)
                    _esShow ? trCuenta(n, '{n} episodio', '{n} episodios') : trCuenta(n, '{n} canción', '{n} canciones'),
                ].join(' • '),
                style: TextStyle(fontSize: 14, color: c.onSurface.withValues(alpha: 0.75)),
              );
            },
          ),
          if (_esShow && item.descripcion.isNotEmpty) ...[
            const SizedBox(height: 10),
            _Descripcion(item.descripcion),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: BarraColeccion(
                  item: item,
                  conGuardar: !_meGustan && !esPropia(s, item),
                  conMenu: !_meGustan,
                  conAleatorio: !_esShow,
                  reproducirVista: !_tocada ? null : () async {
                    await _pistas.todo();
                    if (!mounted || _pistas.error != null) return;
                    final visibles = _vista(_pistas.items);
                    if (visibles.isNotEmpty) _reproducir(s, visibles, 0);
                  },
                ),
              ),
              IconButton(
                tooltip: tr(
                  _buscando
                      ? 'Cerrar búsqueda'
                      : _esShow
                      ? 'Buscar en este pódcast'
                      : 'Buscar en la lista',
                ),
                icon: Icon(_buscando ? Icons.close_rounded : Icons.search_rounded, color: c.onSurfaceVariant),
                onPressed: () => _aplicar(() {
                  _buscando = !_buscando;
                  if (!_buscando) _texto.clear();
                }),
              ),
              IconButton(
                tooltip: tr('Ordenar'),
                icon: Icon(
                  Icons.sort_rounded,
                  color: _orden == _Orden.lista ? c.onSurfaceVariant : c.primary,
                ),
                onPressed: _elegirOrden,
              ),
            ],
          ),
          if (_buscando)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: CampoFiltro(
                controlador: _texto,
                pista: tr(_esShow ? 'Buscar en este pódcast' : 'Buscar en la lista'),
                alCambiar: (_) => _aplicar(() {}),
              ),
            ),
          if (_esShow && s.progreso != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  for (final (i, t) in ['Todos', 'Sin escuchar'].indexed) ...[
                    if (i > 0) const SizedBox(width: 8),
                    ChipNeoFy(
                      etiqueta: tr(t),
                      elegido: _sinEscuchar == (i == 1),
                      onTap: () => _aplicar(() => _sinEscuchar = i == 1),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Texto largo que se despliega al tocarlo.
class _Descripcion extends StatefulWidget {
  const _Descripcion(this.texto);
  final String texto;
  @override
  State<_Descripcion> createState() => _DescripcionState();
}

class _DescripcionState extends State<_Descripcion> {
  bool _entera = false;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => setState(() => _entera = !_entera),
    child: Container(
      constraints: const BoxConstraints(minHeight: 48),
      width: double.infinity,
      child: Text(
        widget.texto,
        maxLines: _entera ? null : 3,
        overflow: _entera ? null : TextOverflow.ellipsis,
        style: TextStyle(fontSize: 14, height: 1.4, color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ),
  );
}

/// Reproducir, aleatorio, guardar y mas, en el mismo orden que escritorio.
class BarraColeccion extends StatelessWidget {
  const BarraColeccion({
    super.key,
    required this.item,
    this.conGuardar = true,
    this.conMenu = true,
    this.conAleatorio = true,
    this.reproducirVista,
  });
  final Item item;
  final bool conGuardar;
  final bool conMenu;
  final bool conAleatorio;
  final VoidCallback? reproducirVista;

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
                  : (reproducirVista ?? () => reproducirColeccion(s, item))(),
            ),
            const SizedBox(width: 8),
            if (conAleatorio)
              IconButton(
                tooltip: tr('Reproducir en aleatorio'),
                iconSize: 28,
                icon: Icon(Icons.shuffle_rounded, color: gris),
                onPressed: () => reproducirColeccion(s, item, aleatorio: true),
              ),
            if (conGuardar) BotonMeGusta(uri: item.uri, tam: 28),
            if (item.tipo == 'playlist' || item.tipo == 'album') BotonDescarga(item: item),
            if (conMenu)
              IconButton(
                tooltip: tr('Más opciones'),
                iconSize: 28,
                icon: Icon(Icons.more_horiz_rounded, color: gris),
                onPressed: () => mostrarMenu(context, item),
              ),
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
  List<Item> _sencillos = const [];
  List<Item> _aparece = const [];
  List<Item> _parecidos = const [];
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
      tolerar(api.discosDe(widget.item.id, grupos: 'album')),
      tolerar(api.discosDe(widget.item.id, grupos: 'single')),
      tolerar(api.discosDe(widget.item.id, grupos: 'appears_on')),
      api.parecidosA(widget.item.id),
    ]);
    if (!mounted) return;
    setState(() {
      _populares = r[0];
      _discos = r[1];
      _sencillos = r[2];
      _aparece = r[3];
      _parecidos = r[4];
      _cargando = false;
      _error = r.every((l) => l.isEmpty) ? fallo : null;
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
                        accion: tr('Reintentar'),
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
                        child: Text(tr('Populares'), style: textos.titleLarge),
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
                  for (final (titulo, items) in [
                    ('Álbumes', _discos),
                    ('Sencillos y EP', _sencillos),
                    ('Aparece en', _aparece),
                    ('Artistas parecidos', _parecidos),
                  ])
                    if (items.isNotEmpty)
                      SliverToBoxAdapter(child: Estanteria(titulo: tr(titulo), items: items)),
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
