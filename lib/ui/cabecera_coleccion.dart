import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/settings.dart';
import '../core/temas.dart';
import 'art_image.dart';
import 'botones_transporte.dart' show estiloBotonBarraSpotify;
import 'fila_biblioteca_spotify.dart' show textoFijoVisible;
import 'texto_traducido.dart';
import 'track_tile.dart' show MedidasTablaPistas;

class CabeceraColeccion extends StatelessWidget {
  const CabeceraColeccion({
    super.key,
    required this.titulo,
    required this.detalle,
    this.portada,
    this.caratula,
    this.onPlay,
    this.onShuffle,
    this.etiquetaTipo,
    this.superior,
    this.colorAcentoFondo,
    this.mostrarBarraAcciones = true,
    this.acciones = const [],
  });

  final String? portada;
  final Widget? caratula;
  final Widget titulo;
  final Widget detalle;
  final VoidCallback? onPlay;
  final VoidCallback? onShuffle;
  final String? etiquetaTipo;
  final Widget? superior;

  /// Color opcional para teñir el degradado superior en Experimental (p. ej.
  /// morado en «Canciones que te gustan»).
  final Color? colorAcentoFondo;
  final bool mostrarBarraAcciones;
  final List<Widget> acciones;

  /// Texto plano del título cuando es un [Text] o un [T]; `null` si es otro
  /// widget (entonces no se puede medir para autoajustarlo).
  String? _textoDelTitulo(BuildContext context) => switch (titulo) {
    Text(:final data?) => data,
    T(:final data) => textoFijoVisible(context, data),
    _ => null,
  };

  Widget _columnaExperimental(BuildContext context, bool compacta) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final texto = _textoDelTitulo(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (etiquetaTipo != null)
          T(
            etiquetaTipo!,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurface.withValues(alpha: 0.9),
              fontWeight: FontWeight.w400,
              fontSize: 14,
            ),
          ),
        if (texto != null)
          TituloAjustableColeccion(
            texto: texto,
            color: colors.onSurface,
            tamanos: EstiloNeoFy.de(context).esReducido ? const [28.0, 22.0, 18.0] : compacta
                ? TituloAjustableColeccion.tamanosCompactos
                : TituloAjustableColeccion.tamanosAnchos,
          )
        else
          DefaultTextStyle.merge(
            style: theme.textTheme.headlineLarge?.copyWith(
              fontWeight: FontWeight.w900,
              height: 1.1,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            child: titulo,
          ),
        const SizedBox(height: 8),
        DefaultTextStyle.merge(
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurface.withValues(alpha: 0.75),
            fontSize: 14,
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          child: detalle,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final experimental = EstiloNeoFy.de(context).esExperimental;
    return LayoutBuilder(
      builder: (context, constraints) {
        final reducida = EstiloNeoFy.de(context).esReducido;
        final compacta = reducida || constraints.maxWidth < 600 || EstiloNeoFy.de(context).densidadCompacta;
        final size = reducida ? 64.0 : experimental
            ? (compacta
                  ? 104.0
                  : (constraints.maxWidth * 0.22).clamp(128.0, 232.0).toDouble())
            : (compacta ? 88.0 : 152.0);
        final fondo = colors.surfaceContainer;
        final fondoSuave = colorAcentoFondo != null
            ? Color.lerp(colors.surfaceContainerHigh, colorAcentoFondo!, theme.brightness == Brightness.light ? 0.22 : 0.62)!
            : Color.lerp(colors.surfaceContainerHigh, colors.primary, 0.14)!;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              children: [
                Positioned.fill(
                  child: reducida ? ColoredBox(color: colors.surface) : experimental
                      ? DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [0.0, 0.72, 1.0],
                              colors: [
                                fondoSuave,
                                colors.surfaceContainer.withValues(alpha: 0.92),
                                colors.surface,
                              ],
                            ),
                          ),
                        )
                      : ColoredBox(color: colors.surfaceContainerHigh),
                ),
                if (portada != null && !reducida)
                  Positioned.fill(
                    left: experimental ? 0 : constraints.maxWidth * .42,
                    child: _ResplandorAmbientalPortada(
                      url: portada!,
                      experimental: experimental,
                    ),
                  ),
                if (!experimental)
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.bottomRight,
                          colors: [fondo, fondo.withValues(alpha: 0.72)],
                        ),
                      ),
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.all(compacta ? 16 : 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (superior != null) ...[
                        superior!,
                        const SizedBox(height: 8),
                      ],
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          experimental && !reducida
                              ? _PortadaConSombra(
                                  lado: size,
                                  child: caratula ??
                                      ArtImage(url: portada, size: size),
                                )
                              : SizedBox.square(
                                  dimension: size,
                                  child: caratula ??
                                      ArtImage(url: portada, size: size),
                                ),
                          SizedBox(width: experimental ? 24 : 18),
                          Expanded(
                            child: experimental
                                ? _columnaExperimental(context, compacta)
                                : Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      DefaultTextStyle.merge(
                                        style:
                                            (compacta
                                                    ? theme
                                                          .textTheme
                                                          .headlineSmall
                                                    : theme
                                                          .textTheme
                                                          .headlineLarge)
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w800,
                                                  height: 1.1,
                                                  letterSpacing: -0.6,
                                                ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        child: titulo,
                                      ),
                                      const SizedBox(height: 8),
                                      DefaultTextStyle.merge(
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                              color: colors.onSurfaceVariant,
                                            ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        child: detalle,
                                      ),
                                    ],
                                  ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (mostrarBarraAcciones &&
                (onPlay != null || onShuffle != null || acciones.isNotEmpty))
              Padding(
                padding: EdgeInsets.fromLTRB(
                  experimental ? 24 : 20,
                  4,
                  experimental ? 24 : 20,
                  12,
                ),
                child: Row(
                  children: [
                    if (onPlay != null)
                      experimental
                          ? _BotonPlayCircular(
                              onPressed: onPlay!,
                              tamano: 56,
                              icono: 32,
                              estiloSpotify: true,
                            )
                          : FilledButton.icon(
                              onPressed: onPlay,
                              icon: const Icon(Icons.play_arrow_rounded),
                              label: const T('Reproducir'),
                            ),
                    if (experimental && onShuffle != null) ...[
                      const SizedBox(width: 12),
                      BotonAccionColeccion(
                        tooltip: 'Reproducción aleatoria',
                        onPressed: onShuffle,
                        icono: Icons.shuffle_rounded,
                      ),
                    ],
                    if ((onPlay != null || onShuffle != null) &&
                        acciones.isNotEmpty)
                      const SizedBox(width: 8),
                    ...acciones,
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Resplandor ambiental ligero basado en el color dominante de la portada (8x8)
/// sin crear capas `ImageFilter.blur` ni `ShaderMask` (`saveLayer`) a tamaño completo.
class _ResplandorAmbientalPortada extends StatefulWidget {
  const _ResplandorAmbientalPortada({
    required this.url,
    required this.experimental,
  });

  final String url;
  final bool experimental;

  @override
  State<_ResplandorAmbientalPortada> createState() =>
      _ResplandorAmbientalPortadaState();
}

class _ResplandorAmbientalPortadaState
    extends State<_ResplandorAmbientalPortada> {
  static final Map<String, Color> _cacheColores = <String, Color>{};

  Color? _color;

  @override
  void initState() {
    super.initState();
    _resolverColor();
  }

  @override
  void didUpdateWidget(covariant _ResplandorAmbientalPortada oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _resolverColor();
    }
  }

  void _resolverColor() {
    final url = widget.url;
    final enCache = _cacheColores[url];
    if (enCache != null) {
      _color = enCache;
      return;
    }
    _color = colorFallbackParaSemilla(url);
    if (modoRendimiento.value) return;
    unawaited(() async {
      final extraido = await extraerColorCaratula(url);
      if (extraido == null) return;
      final limpio = normalizarColorAmbiental(extraido);
      if (_cacheColores.length >= 32 && !_cacheColores.containsKey(url)) {
        _cacheColores.remove(_cacheColores.keys.first);
      }
      _cacheColores[url] = limpio;
      if (mounted && widget.url == url) {
        setState(() => _color = limpio);
      }
    }());
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: modoRendimiento,
      builder: (context, rendimiento, _) {
        if (rendimiento) return const SizedBox.shrink();
        final base = _color ?? colorFallbackParaSemilla(widget.url);
        if (!widget.experimental) {
          return DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [
                  base.withValues(alpha: 0.42),
                  Colors.transparent,
                ],
              ),
            ),
          );
        }
        return IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0.55, -0.65),
                radius: 1.25,
                colors: [
                  base.withValues(alpha: 0.34),
                  base.withValues(alpha: 0.12),
                  Colors.transparent,
                ],
                stops: const [0.0, 0.52, 1.0],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _BotonPlayCircular extends StatefulWidget {
  const _BotonPlayCircular({
    required this.onPressed,
    this.tamano = 48,
    this.icono = 28,
    this.estiloSpotify = false,
  });

  final VoidCallback? onPressed;
  final double tamano;
  final double icono;

  /// Tema Experimental: botón de 56 px que crece un 4 % al pasar el ratón.
  final bool estiloSpotify;

  @override
  State<_BotonPlayCircular> createState() => _BotonPlayCircularState();
}

class _BotonPlayCircularState extends State<_BotonPlayCircular> {
  bool _encima = false;

  @override
  Widget build(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    final habilitado = widget.onPressed != null;
    final crece = widget.estiloSpotify &&
        habilitado &&
        _encima &&
        !modoRendimiento.value &&
        !MediaQuery.disableAnimationsOf(context);
    final boton = Tooltip(
      message: 'Reproducir',
      child: Material(
        color: habilitado ? colores.primary : colores.surfaceContainerHighest,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: WidgetStateMouseCursor.clickable,
          onTap: widget.onPressed,
          customBorder: const CircleBorder(),
          child: SizedBox.square(
            dimension: widget.tamano,
            child: Icon(
              Icons.play_arrow_rounded,
              size: widget.icono,
              color: habilitado ? colores.onPrimary : colores.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
    if (!widget.estiloSpotify) return boton;
    return MouseRegion(
      onEnter: (_) => setState(() => _encima = true),
      onExit: (_) => setState(() => _encima = false),
      child: AnimatedScale(
        scale: crece ? 1.04 : 1.0,
        duration: const Duration(milliseconds: 120),
        child: boton,
      ),
    );
  }
}

/// Portada de la cabecera del tema Experimental: esquinas de 4 px y la sombra
/// amplia de Spotify (`0 4px 60px` al 50 %). En modo rendimiento no hay sombra.
class _PortadaConSombra extends StatelessWidget {
  const _PortadaConSombra({required this.lado, required this.child});

  final double lado;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final radio = EstiloNeoFy.de(context).radioDeCaratula(lado);
    return ValueListenableBuilder<bool>(
      valueListenable: modoRendimiento,
      builder: (context, rendimiento, hijo) => RepaintBoundary(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radio),
            boxShadow: rendimiento
                ? null
                : const [
                    BoxShadow(
                      color: Color(0x80000000),
                      blurRadius: 60,
                      offset: Offset(0, 4),
                    ),
                  ],
          ),
          child: SizedBox.square(dimension: lado, child: hijo),
        ),
      ),
      child: child,
    );
  }
}

/// Título grande de la cabecera: 96 px en negrita máxima y letras muy juntas,
/// que baja de tamaño hasta que cabe en una línea; en el tamaño mínimo pasa a
/// dos líneas con puntos suspensivos.
class TituloAjustableColeccion extends StatelessWidget {
  const TituloAjustableColeccion({
    super.key,
    required this.texto,
    required this.color,
    this.tamanos = tamanosAnchos,
  });

  static const List<double> tamanosAnchos = [96, 80, 64, 56, 48, 40, 32];
  static const List<double> tamanosCompactos = [48, 40, 32, 28, 24];

  final String texto;
  final Color color;
  final List<double> tamanos;

  TextStyle _estilo(BuildContext context, double tamano) =>
      (Theme.of(context).textTheme.displayLarge ?? const TextStyle()).copyWith(
        fontSize: tamano,
        fontWeight: FontWeight.w900,
        height: 1.05,
        letterSpacing: -tamano * 0.04,
        color: color,
      );

  @override
  Widget build(BuildContext context) {
    final escala = MediaQuery.textScalerOf(context);
    final direccion = Directionality.of(context);
    return LayoutBuilder(
      builder: (context, restricciones) {
        for (final tamano in tamanos) {
          final medidor = TextPainter(
            text: TextSpan(text: texto, style: _estilo(context, tamano)),
            textDirection: direccion,
            textScaler: escala,
            maxLines: 1,
          )..layout();
          final cabe = medidor.width <= restricciones.maxWidth;
          medidor.dispose();
          if (cabe) {
            return Text(
              texto,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: _estilo(context, tamano),
            );
          }
        }
        return Text(
          texto,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: _estilo(context, tamanos.last),
        );
      },
    );
  }
}

/// Línea de datos bajo el título (tema Experimental): avatar de 24 px, el
/// nombre en negrita y el resto separado con viñetas, como en Spotify.
class LineaMetaColeccion extends StatelessWidget {
  const LineaMetaColeccion({
    super.key,
    required this.nombre,
    this.partes = const [],
    this.nombreWidget,
  });

  /// Propietario o artista; las `partes` ya llegan traducidas.
  final String nombre;
  final List<String> partes;

  /// Sustituye al texto del nombre cuando debe ser pulsable (los artistas de
  /// un álbum). La inicial del avatar sigue saliendo de [nombre].
  final Widget? nombreWidget;

  @override
  Widget build(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    final base = DefaultTextStyle.of(context).style;
    final resto = partes.where((p) => p.isNotEmpty).toList();
    final inicial = nombre.trim().isEmpty
        ? ''
        : nombre.trim().characters.first.toUpperCase();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (inicial.isNotEmpty) ...[
          ExcludeSemantics(
            child: Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colores.surfaceContainerHighest,
              ),
              child: Text(
                inicial,
                style: base.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: colores.onSurface,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
        if (nombreWidget != null || nombre.isNotEmpty)
          Flexible(
            child:
                nombreWidget ??
                Text(
                  nombre,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: base.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colores.onSurface,
                  ),
                ),
          ),
        if (resto.isNotEmpty)
          Flexible(
            child: Text(
              nombre.isEmpty && nombreWidget == null
                  ? resto.join(' • ')
                  : ' • ${resto.join(' • ')}',
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    );
  }
}

/// «1 h 12 min» / «42 min»: duración total de una colección, sin palabras
/// que traducir.
String duracionLargaDeColeccion(int milisegundos) {
  final minutos = (milisegundos / 60000).round();
  if (minutos < 60) return '${minutos < 1 ? 1 : minutos} min';
  final horas = minutos ~/ 60;
  final resto = minutos % 60;
  return resto == 0 ? '$horas h' : '$horas h $resto min';
}

/// Botón de icono grande de la barra de acciones (aleatorio, guardar, etc.):
/// 32 px de glifo, gris en reposo y blanco al pasar el ratón; verde si está
/// activo (por ejemplo, playlist guardada).
class BotonAccionColeccion extends StatelessWidget {
  const BotonAccionColeccion({
    super.key,
    required this.icono,
    required this.tooltip,
    required this.onPressed,
    this.activo = false,
    this.tamanoIcono = 32,
  });

  final IconData icono;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool activo;
  final double tamanoIcono;

  @override
  Widget build(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    final base = estiloBotonBarraSpotify(colores);
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      iconSize: tamanoIcono,
      style: base.copyWith(
        minimumSize: const WidgetStatePropertyAll(Size.square(48)),
        foregroundColor: activo
            ? WidgetStatePropertyAll(colores.primary)
            : base.foregroundColor,
      ),
      icon: Icon(icono),
    );
  }
}

/// Delegado reutilizable para encabezados fijos en listas basadas en [CustomScrollView].
class SliverCabeceraFijaDelegate extends SliverPersistentHeaderDelegate {
  const SliverCabeceraFijaDelegate({
    required this.alto,
    required this.builder,
  });

  final double alto;
  final Widget Function(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) builder;

  @override
  double get minExtent => alto;

  @override
  double get maxExtent => alto;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) =>
      SizedBox.expand(child: builder(context, shrinkOffset, overlapsContent));

  @override
  bool shouldRebuild(covariant SliverCabeceraFijaDelegate oldDelegate) => true;
}

double altoEncabezadoPistas(BuildContext context) =>
    EstiloNeoFy.de(context).esExperimental
        ? MedidasTablaPistas.altoCabecera
        : math.max(
            38.0,
            22.0 + MediaQuery.textScalerOf(context).scale(13.0) * 1.4,
          );

/// Barra superior pegajosa de acciones que al hacer scroll muestra el título
/// compacto junto al botón principal de reproducción.
class BarraAccionesColeccionSticky extends StatefulWidget {
  const BarraAccionesColeccionSticky({
    super.key,
    required this.scroll,
    required this.tituloCompacto,
    this.traducirTituloCompacto = false,
    this.umbralColapso = 148,
    this.fijaArriba,
    this.onPlay,
    this.onShuffle,
    this.acciones = const [],
  });

  /// Alto de la barra fija (solo la usan las pantallas del tema Experimental:
  /// play de 56 px más 8 px de aire arriba y abajo).
  static const double altura = 72;

  final ScrollController scroll;
  final String tituloCompacto;
  final bool traducirTituloCompacto;
  final double umbralColapso;

  /// Si la barra ya está fija arriba (el `shrinkOffset` del delegado supera
  /// cero cuando su posición natural salió de la pantalla). Cuando se da,
  /// manda sobre [umbralColapso]: la barra se colapsa justo al quedar fija,
  /// sea cual sea el alto de la cabecera.
  final bool? fijaArriba;
  final VoidCallback? onPlay;
  final VoidCallback? onShuffle;
  final List<Widget> acciones;

  @override
  State<BarraAccionesColeccionSticky> createState() =>
      _BarraAccionesColeccionStickyState();
}

class _BarraAccionesColeccionStickyState
    extends State<BarraAccionesColeccionSticky> {
  bool _colapsadaPorScroll = false;

  bool get _colapsada => widget.fijaArriba ?? _colapsadaPorScroll;

  @override
  void initState() {
    super.initState();
    widget.scroll.addListener(_revisar);
  }

  @override
  void didUpdateWidget(covariant BarraAccionesColeccionSticky oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scroll != widget.scroll) {
      oldWidget.scroll.removeListener(_revisar);
      widget.scroll.addListener(_revisar);
    }
  }

  @override
  void dispose() {
    widget.scroll.removeListener(_revisar);
    super.dispose();
  }

  void _revisar() {
    final ahora = widget.scroll.hasClients &&
        widget.scroll.offset >= widget.umbralColapso;
    if (ahora != _colapsadaPorScroll && mounted) {
      setState(() => _colapsadaPorScroll = ahora);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    final sinAnimar =
        modoRendimiento.value || MediaQuery.disableAnimationsOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: _colapsada ? colores.surfaceContainer : colores.surface,
        border: _colapsada
            ? Border(
                bottom: BorderSide(
                  color: colores.outlineVariant.withValues(alpha: 0.5),
                ),
              )
            : null,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Row(
          children: [
            _BotonPlayCircular(
              onPressed: widget.onPlay,
              tamano: _colapsada ? 40 : 56,
              icono: _colapsada ? 24 : 32,
              estiloSpotify: true,
            ),
            if (!_colapsada && widget.onShuffle != null) ...[
              const SizedBox(width: 12),
              BotonAccionColeccion(
                tooltip: 'Reproducción aleatoria',
                onPressed: widget.onShuffle,
                icono: Icons.shuffle_rounded,
              ),
            ],
            if (!_colapsada && widget.acciones.isNotEmpty) ...[
              const SizedBox(width: 4),
              ...widget.acciones,
            ],
            if (_colapsada) ...[
              const SizedBox(width: 14),
              Expanded(
                child: AnimatedOpacity(
                  opacity: _colapsada ? 1 : 0,
                  duration: sinAnimar
                      ? Duration.zero
                      : const Duration(milliseconds: 140),
                  child: widget.traducirTituloCompacto
                      ? T(
                          widget.tituloCompacto,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tema.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        )
                      : Text(
                          widget.tituloCompacto,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tema.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
            ] else
              const Spacer(),
          ],
        ),
      ),
    );
  }
}
