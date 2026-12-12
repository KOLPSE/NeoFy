import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../core/settings.dart';
import '../core/temas.dart';
import 'art_image.dart';
import 'texto_traducido.dart';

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
  final bool mostrarBarraAcciones;
  final List<Widget> acciones;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final experimental = EstiloNeoFy.de(context).esExperimental;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compacta = constraints.maxWidth < 600;
        final size = compacta ? 88.0 : 152.0;
        final fondo = colors.surfaceContainer;
        final fondoSuave = Color.lerp(colors.surfaceContainerHigh, colors.primary, 0.14)!;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              children: [
                Positioned.fill(
                  child: experimental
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
                if (portada != null)
                  Positioned.fill(
                    left: experimental ? 0 : constraints.maxWidth * .42,
                    child: ValueListenableBuilder<bool>(
                      valueListenable: modoRendimiento,
                      builder: (context, rendimiento, _) {
                        if (rendimiento) return const SizedBox.shrink();
                        final imagen = RepaintBoundary(
                          child: ImageFiltered(
                            imageFilter: ImageFilter.blur(
                              sigmaX: 28,
                              sigmaY: 28,
                            ),
                            child: ArtImage(
                              url: portada,
                              size: 192,
                              radius: 0,
                            ),
                          ),
                        );
                        if (!experimental) return imagen;
                        return ShaderMask(
                          blendMode: BlendMode.dstIn,
                          shaderCallback: (bounds) => const LinearGradient(
                            begin: Alignment.topRight,
                            end: Alignment.bottomLeft,
                            stops: [0.0, 0.55, 1.0],
                            colors: [
                              Color(0x66FFFFFF),
                              Color(0x26FFFFFF),
                              Colors.transparent,
                            ],
                          ).createShader(bounds),
                          child: ShaderMask(
                            blendMode: BlendMode.dstIn,
                            shaderCallback: (bounds) => const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: [0.0, 0.7, 1.0],
                              colors: [
                                Colors.white,
                                Color(0xAAFFFFFF),
                                Colors.transparent,
                              ],
                            ).createShader(bounds),
                            child: imagen,
                          ),
                        );
                      },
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
                          SizedBox.square(
                            dimension: size,
                            child: caratula ?? ArtImage(url: portada, size: size),
                          ),
                          const SizedBox(width: 18),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (experimental && etiquetaTipo != null) ...[
                                  T(
                                    etiquetaTipo!,
                                    style: theme.textTheme.labelMedium?.copyWith(
                                      color: colors.onSurfaceVariant,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                ],
                                DefaultTextStyle.merge(
                                  style:
                                      (compacta
                                              ? theme.textTheme.headlineSmall
                                              : theme.textTheme.headlineLarge)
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
                                  style: theme.textTheme.bodyMedium?.copyWith(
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
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Row(
                  children: [
                    if (onPlay != null)
                      experimental
                          ? _BotonPlayCircular(onPressed: onPlay!)
                          : FilledButton.icon(
                              onPressed: onPlay,
                              icon: const Icon(Icons.play_arrow_rounded),
                              label: const T('Reproducir'),
                            ),
                    if (experimental && onShuffle != null) ...[
                      const SizedBox(width: 10),
                      IconButton(
                        tooltip: 'Reproducción aleatoria',
                        onPressed: onShuffle,
                        icon: const Icon(Icons.shuffle_rounded),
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

class _BotonPlayCircular extends StatelessWidget {
  const _BotonPlayCircular({
    required this.onPressed,
    this.tamano = 48,
    this.icono = 28,
  });

  final VoidCallback? onPressed;
  final double tamano;
  final double icono;

  @override
  Widget build(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    final habilitado = onPressed != null;
    return Tooltip(
      message: 'Reproducir',
      child: Material(
        color: habilitado
            ? colores.primary
            : colores.surfaceContainerHighest,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          customBorder: const CircleBorder(),
          child: SizedBox.square(
            dimension: tamano,
            child: Icon(
              Icons.play_arrow_rounded,
              size: icono,
              color: habilitado ? colores.onPrimary : colores.onSurfaceVariant,
            ),
          ),
        ),
      ),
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
    math.max(38.0, 22.0 + MediaQuery.textScalerOf(context).scale(13.0) * 1.4);

/// Barra superior pegajosa de acciones que al hacer scroll muestra el título
/// compacto junto al botón principal de reproducción.
class BarraAccionesColeccionSticky extends StatefulWidget {
  const BarraAccionesColeccionSticky({
    super.key,
    required this.scroll,
    required this.tituloCompacto,
    this.traducirTituloCompacto = false,
    this.umbralColapso = 148,
    this.onPlay,
    this.onShuffle,
    this.acciones = const [],
  });

  static const double altura = 60;

  final ScrollController scroll;
  final String tituloCompacto;
  final bool traducirTituloCompacto;
  final double umbralColapso;
  final VoidCallback? onPlay;
  final VoidCallback? onShuffle;
  final List<Widget> acciones;

  @override
  State<BarraAccionesColeccionSticky> createState() =>
      _BarraAccionesColeccionStickyState();
}

class _BarraAccionesColeccionStickyState
    extends State<BarraAccionesColeccionSticky> {
  bool _colapsada = false;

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
    if (ahora != _colapsada && mounted) {
      setState(() => _colapsada = ahora);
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
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(
          children: [
            _BotonPlayCircular(
              onPressed: widget.onPlay,
              tamano: _colapsada ? 40 : 48,
              icono: _colapsada ? 24 : 28,
            ),
            if (!_colapsada && widget.onShuffle != null) ...[
              const SizedBox(width: 10),
              IconButton(
                tooltip: 'Reproducción aleatoria',
                onPressed: widget.onShuffle,
                icon: const Icon(Icons.shuffle_rounded),
              ),
            ],
            if (!_colapsada && widget.acciones.isNotEmpty) ...[
              const SizedBox(width: 8),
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
