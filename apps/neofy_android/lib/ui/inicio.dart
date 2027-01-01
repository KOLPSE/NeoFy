import 'package:flutter/material.dart';
import 'package:neofy_core/podcasts.dart';

import '../core/idioma.dart';
import '../core/web_api.dart';
import '../core/youtube.dart' show itemDe;
import 'ajustes.dart';
import 'app.dart';
import 'coleccion.dart';
import 'episodio.dart';
import 'menu.dart';
import 'tema.dart';
import 'widgets.dart';

class PestanaInicio extends StatefulWidget {
  const PestanaInicio({super.key});

  @override
  State<PestanaInicio> createState() => _PestanaInicioState();
}

class _PestanaInicioState extends State<PestanaInicio> {
  final _y = ValueNotifier(0.0);
  final _conexion = ValueNotifier(false);

  @override
  void initState() {
    super.initState();
    final s = ServiciosScope.de(context);
    s.motor.addListener(_cargarAlConectar);
    WidgetsBinding.instance.addPostFrameCallback((_) => _cargarAlConectar());
  }

  // El token sale de la sesion: hasta que conecta no hay a quien preguntar.
  void _cargarAlConectar() {
    if (!mounted) return;
    final s = ServiciosScope.de(context);
    _conexion.value = s.motor.reconectando;
    // Con API key propia no hace falta esperar a la sesion de musica.
    if ((s.motor.conectado || s.api.conClave) && s.inicio.error == null) s.inicio.cargar();
  }

  @override
  void deactivate() {
    ServiciosScope.de(context).motor.removeListener(_cargarAlConectar);
    super.deactivate();
  }

  @override
  void dispose() {
    _y.dispose();
    _conexion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ServiciosScope.de(context);
    final c = Theme.of(context).colorScheme;
    return Scaffold(
      body: NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) {
          if (n.metrics.axis == Axis.vertical) _y.value = n.metrics.pixels;
          return false;
        },
        child: Stack(
          children: [
            FondoAmbiental(y: _y, color: kColorInicio),
            RefreshIndicator(
              onRefresh: () {
                s.inicio.inicioLigero = false;
                return s.inicio.cargar(forzar: true);
              },
              child: ListenableBuilder(
                listenable: Listenable.merge([s.inicio, _conexion]),
                builder: (context, _) {
                  final i = s.inicio;
                  final accesos = i.accesosRapidos();
                  final enAccesos = {for (final a in accesos) a.uri};
                  final recientes = [
                    for (final t in i.recientes)
                      if (!enAccesos.contains(t.uri)) t,
                  ];
                  final lista = CustomScrollView(
                    key: const PageStorageKey('inicio'),
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverSafeArea(
                        bottom: false,
                        sliver: SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(kMargen, 12, 4, 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(tr('Inicio'), style: Theme.of(context).textTheme.headlineSmall),
                                ),
                                IconButton(
                                  tooltip: tr('Ajustes'),
                                  icon: Icon(Icons.settings_outlined, color: c.onSurface),
                                  onPressed: () => abrirPagina(context, const PaginaAjustes()),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (i.vacio && i.error != null)
                        SliverToBoxAdapter(
                          child: Aviso(
                            i.error!,
                            accion: tr('Reintentar'),
                            alPulsar: () => i.cargar(forzar: true),
                          ),
                        )
                      else if (i.vacio && s.motor.reconectando)
                        SliverToBoxAdapter(
                          child: Aviso(
                            tr('Inicio se cargará cuando vuelva la conexión. Tus carpetas están en Biblioteca.'),
                          ),
                        )
                      else if (i.vacio && (i.cargando || !s.motor.conectado))
                        const SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else ...[
                        if (i.inicioLigero)
                          SliverToBoxAdapter(child: Padding(
                            padding: const EdgeInsets.all(kMargen),
                            child: Text(tr('Inicio sin portadas tras un cierre. Desliza hacia abajo para recuperarlas.')),
                          )),
                        SliverToBoxAdapter(child: _Accesos(accesos)),
                        // Sus títulos ya vienen en el idioma de la app.
                        for (final (titulo, items) in i.secciones)
                          SliverToBoxAdapter(child: Estanteria(titulo: titulo, items: items)),
                        _seccion('Vuelve a escuchar', recientes),
                        _seccion('Tus artistas', i.artistas),
                        _seccion('Novedades', i.novedades),
                        _seccion('Lo que más escuchas', i.masEscuchadas),
                      ],
                      const SliverToBoxAdapter(child: SizedBox(height: 24)),
                    ],
                  );
                  return i.inicioLigero
                      ? SinPortadas(child: lista)
                      : lista;
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _seccion(String titulo, List<Item> items) => SliverToBoxAdapter(
    child: items.isEmpty ? null : Estanteria(titulo: tr(titulo), items: items),
  );
}

/// Tinte superior que se desvanece hacia el panel y sube con la lista.
class FondoAmbiental extends StatelessWidget {
  const FondoAmbiental({super.key, required this.y, required this.color, this.alto = 320, this.fuerza = 0.45});
  final ValueNotifier<double> y;
  final Color color;
  final double alto;
  final double fuerza;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final base = c.surfaceContainer;
    final f = c.brightness == Brightness.light ? fuerza * 0.4 : fuerza;
    return ValueListenableBuilder<double>(
      valueListenable: y,
      builder: (_, v, hijo) => v >= alto
          ? const SizedBox.shrink()
          : Positioned(top: -v.clamp(0.0, alto), left: 0, right: 0, height: alto, child: hijo!),
      child: IgnorePointer(
        child: AnimatedContainer(
          duration: duracionNeoFy(context, const Duration(milliseconds: 650)),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0, 0.55, 1],
              colors: [
                Color.lerp(base, color, f)!,
                Color.lerp(base, color, f * 0.4)!,
                base,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Accesos extends StatelessWidget {
  const _Accesos(this.items);
  final List<Item> items;

  @override
  Widget build(BuildContext context) {
    final tarjetas = [
      _Acceso(
        titulo: nombreDe(kMeGustan),
        portada: const PortadaMeGusta(tam: 56, radio: 0),
        uri: kMeGustan.uri,
        onTap: () => abrirItem(context, kMeGustan),
      ),
      for (final i in items)
        _Acceso(
          titulo: i.nombre,
          portada: Portada(i.imagen, tam: 56, radio: 0, semilla: i.uri, icono: iconoDe(i.tipo)),
          uri: i.uri,
          onTap: () => abrirItem(context, i),
          onLongPress: () => mostrarMenu(context, i),
        ),
    ];
    // Con letra grande en una pantalla estrecha, una sola columna.
    final escala = MediaQuery.textScalerOf(context).scale(13) / 13;
    final columnas = MediaQuery.sizeOf(context).width / escala < 260 ? 1 : 2;
    return Padding(
      padding: const EdgeInsets.fromLTRB(kMargen, 0, kMargen, 20),
      child: Column(
        children: [
          for (var f = 0; f < tarjetas.length; f += columnas)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(child: tarjetas[f]),
                  if (columnas == 2) ...[
                    const SizedBox(width: 8),
                    Expanded(child: f + 1 < tarjetas.length ? tarjetas[f + 1] : const SizedBox()),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Acceso extends StatelessWidget {
  const _Acceso({
    required this.titulo,
    required this.portada,
    required this.uri,
    required this.onTap,
    this.onLongPress,
  });
  final String titulo;
  final Widget portada;
  final String uri;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      child: Pulsable(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          height: 56,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: c.onSurface.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(kRadioCaratula),
          ),
          child: Row(
            children: [
              portada,
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  titulo,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, height: 1.15, fontWeight: FontWeight.w700),
                ),
              ),
              MarcaSonando(uri: uri),
              const SizedBox(width: 10),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fila horizontal de tarjetas con titulo de seccion.
class Estanteria extends StatelessWidget {
  const Estanteria({super.key, required this.titulo, required this.items, this.detalleDe, this.progresoDe});
  final String titulo;
  final List<Item> items;

  /// Segunda línea en lugar de la del elemento.
  final String? Function(Item)? detalleDe;

  /// Lo escuchado de un episodio, de 0 a 1: se ve sobre su carátula.
  final double? Function(Item)? progresoDe;

  static const _lado = 148.0;

  @override
  Widget build(BuildContext context) {
    final escala = MediaQuery.textScalerOf(context);
    final c = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(kMargen, 0, kMargen, 12),
            child: Text(titulo, style: Theme.of(context).textTheme.titleLarge),
          ),
          SizedBox(
            height: _lado + 10 + escala.scale(15) * 1.3 + 2 + escala.scale(13) * 1.3 + 4,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: kMargen),
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (context, n) {
                final i = items[n];
                final artista = i.tipo == 'artist';
                final detalle = detalleDe?.call(i) ?? i.subtitulo;
                final progreso = progresoDe?.call(i);
                return Semantics(
                  button: true,
                  child: Pulsable(
                    onTap: () => i.tipo == 'track'
                        ? reproducirDesde(context, items, n)
                        : abrirItem(context, i),
                    onLongPress: () => mostrarMenu(context, i),
                    child: SizedBox(
                      width: _lado,
                      child: Column(
                        crossAxisAlignment: artista
                            ? CrossAxisAlignment.center
                            : CrossAxisAlignment.start,
                        children: [
                          Stack(
                            children: [
                              Portada(
                                i.imagen,
                                tam: _lado,
                                radio: 6,
                                circular: artista,
                                semilla: i.uri,
                                icono: iconoDe(i.tipo),
                              ),
                              if (progreso != null)
                                Positioned(left: 8, right: 8, bottom: 8, child: BarraEpisodio(progreso)),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            i.nombre,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 15, height: 1.3, fontWeight: FontWeight.w500),
                          ),
                          if (detalle.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              detalle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13, height: 1.3, color: c.onSurfaceVariant),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Episodios a medias, el último primero.
class SeguirEscuchando extends StatelessWidget {
  const SeguirEscuchando({super.key});

  @override
  Widget build(BuildContext context) {
    final s = ServiciosScope.de(context);
    return ValueListenableBuilder(
      valueListenable: s.cambiosDeProgreso,
      builder: (context, _, _) {
        final items = [
          for (final e in s.progreso?.aMedias.take(20) ?? const <ProgresoEpisodio>[]) itemDe(e.track),
        ];
        if (items.isEmpty) return const SizedBox.shrink();
        return Estanteria(
          titulo: tr('Seguir escuchando'),
          items: items,
          detalleDe: (i) => estadoDelEpisodio(s.progreso!.de(i.uri)),
          progresoDe: (i) => s.progreso!.de(i.uri)?.fraccion,
        );
      },
    );
  }
}
