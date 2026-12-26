import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/liked_store.dart';
import '../core/models.dart';
import '../core/precarga_pistas.dart';
import '../core/settings.dart' show modoRendimiento;
import '../core/temas.dart';
import 'art_image.dart';
import 'desplegable_en_sitio.dart';
import 'fila_biblioteca_spotify.dart' show textoFijoVisible;
import 'like_button.dart';
import 'linea_de_artistas.dart';
import 'menu_contextual.dart';
import 'now_playing_bar.dart' show formatMs;
import 'paneles_neofy.dart';
import 'texto_traducido.dart';

class TrackActions {
  const TrackActions({
    this.onPlay,
    this.onPause,
    this.onQueue,
    this.onAddToPlaylist,
    this.onRemove,
    this.onIrAlbum,
    this.onIrArtista,
    this.onArtistaTap,
    this.onToggleLike,
    this.textoQuitar,
    this.textoConfirmarQuitar,
  });

  final VoidCallback? onPlay;
  final VoidCallback? onPause;
  final VoidCallback? onQueue;
  final VoidCallback? onAddToPlaylist;
  final VoidCallback? onRemove;
  final VoidCallback? onIrAlbum;
  final VoidCallback? onIrArtista;
  final void Function(Artist)? onArtistaTap;
  final VoidCallback? onToggleLike;
  final String? textoQuitar;
  final String? textoConfirmarQuitar;
}

/// Medidas de la tabla de canciones del tema Experimental. La cabecera
/// ([EncabezadoPistas]) y las filas ([TrackTile]) las comparten para que las
/// columnas casen exactamente.
abstract final class MedidasTablaPistas {
  static const double altoFila = 56;
  static const double altoCabecera = 36;
  static const double margen = 16;

  /// Aire entre el borde de la página y la tabla en las pantallas de
  /// playlist, álbum y «Me gusta» (la fila resaltada empieza ahí).
  static const double margenExterno = 24;
  static const double hueco = 16;
  static const double anchoNumero = 24;

  /// Ancho mínimo de la columna «#» en filas compactas (panel de Cola).
  static const double anchoNumeroCompacto = 20;

  /// Ancho de la columna «#» para una lista de [totalFilas] canciones. Con
  /// dos cifras basta el ancho de Spotify (24 px); a partir de la canción 100
  /// se ensancha por cifra para que 2100 no se lea como «21». Cabecera y
  /// filas llaman a esta misma función con el mismo total, así las columnas
  /// siguen alineadas.
  static double anchoNumeroPara(int? totalFilas, {bool compacto = false}) {
    final base = compacto ? anchoNumeroCompacto : anchoNumero;
    final cifras = _cifras(totalFilas);
    if (cifras <= 2) return base;
    final porCifra = compacto ? 8.5 : 9.5;
    return math.max(base, (cifras * porCifra + 4).ceilToDouble());
  }

  /// Igual que [anchoNumeroPara] para la fila clásica (texto de 12 px y
  /// 28 px de base).
  static double anchoNumeroClasicoPara(int? totalFilas) {
    final cifras = _cifras(totalFilas);
    if (cifras <= 2) return 28;
    return math.max(28.0, (cifras * 7.5 + 6).ceilToDouble());
  }

  static int _cifras(int? n) => '${math.max(1, n ?? 1)}'.length;
  static const double anchoPortada = 40;
  static const double anchoCelda = 32;

  /// Corazón + duración + «⋯».
  static const double anchoUltima = 120;

  /// Por debajo de este ancho (p. ej. el panel lateral de Cola, ~300 px) la
  /// fila Experimental pasa a modo compacto sin reservar 120 px fijos a la
  /// derecha, para que título y artista sigan leyéndose completos.
  static const double umbralCompacto = 420;

  /// Ancho de la columna Álbum para un ancho total dado; `null` si no cabe.
  static double? anchoAlbum(double anchoTotal) =>
      anchoTotal >= 620
          ? (anchoTotal - 2 * margen) * (anchoTotal >= 900 ? 0.25 : 0.30)
          : null;

  /// Igual, descontando el [margenExterno] cuando la tabla lo lleva.
  static double? anchoAlbumEnTabla(double anchoTotal, double externo) =>
      anchoAlbum(anchoTotal - 2 * externo);

  /// Ancho de la columna «Fecha de adición» en Experimental; `null` por debajo
  /// de 900 px para priorizar título y álbum.
  static double? anchoFecha(double anchoTotal) =>
      anchoTotal >= 900 ? 124.0 : null;

  /// Igual, descontando el [margenExterno] cuando la tabla lo lleva.
  static double? anchoFechaEnTabla(double anchoTotal, double externo) =>
      anchoFecha(anchoTotal - 2 * externo);
}

/// Formatea `Track.addedAt` de forma breve para la columna «Fecha de adición».
String formatearFechaAdicion(
  BuildContext context,
  DateTime? fecha, {
  DateTime? ahora,
}) {
  if (fecha == null) return '';
  if (!esFechaDeAdicionValida(fecha)) return '';
  final local = fecha.toLocal();
  final ref = (ahora ?? DateTime.now()).toLocal();
  final diaRef = DateTime(ref.year, ref.month, ref.day);
  final diaFecha = DateTime(local.year, local.month, local.day);
  final diffDias = diaRef.difference(diaFecha).inDays;
  if (diffDias == 0) return textoFijoVisible(context, 'Hoy');
  if (diffDias == 1) return textoFijoVisible(context, 'Ayer');
  const mesesEs = [
    'ene', 'feb', 'mar', 'abr', 'may', 'jun',
    'jul', 'ago', 'sep', 'oct', 'nov', 'dic',
  ];
  return '${local.day} ${mesesEs[local.month - 1]} ${local.year}';
}

class TrackTile extends StatefulWidget {
  const TrackTile({
    super.key,
    required this.track,
    required this.actions,
    this.likes,
    this.isCurrent = false,
    this.isPlaying = false,
    this.leadingNumber,
    this.totalFilas,
    this.showArt = true,
    this.contentPadding,
    this.mostrarAlbum = false,
    this.mostrarFecha = false,
    this.mostrarPortada = true,
    this.margenExterno = 0,
  });

  final Track track;
  final TrackActions actions;
  final bool isCurrent;
  final bool isPlaying;
  final int? leadingNumber;

  /// Número de filas de la lista (o el mayor número que puede salir en «#»).
  /// Fija el ancho de la columna para todas las filas y la cabecera; si es
  /// `null` se usa el propio [leadingNumber].
  final int? totalFilas;

  final LikedStore? likes;

  final bool showArt;
  final EdgeInsetsGeometry? contentPadding;
  final bool mostrarAlbum;

  /// Tema Experimental: muestra la columna «Fecha de adición» desde 900 px.
  final bool mostrarFecha;

  /// Tema Experimental: `false` quita la portada de la fila (en un álbum todas
  /// las pistas comparten carátula y Spotify no la repite).
  final bool mostrarPortada;

  /// Tema Experimental: margen entre el borde y la fila resaltada.
  final double margenExterno;

  @override
  State<TrackTile> createState() => _TrackTileState();
}

class _TrackTileState extends State<TrackTile> {
  Timer? _precarga;

  /// Espera un poco para no preparar las filas por las que solo se pasa.
  void _preparar({required bool visible}) {
    if (prepararPista == null) return;
    _precarga?.cancel();
    _precarga = Timer(Duration(milliseconds: visible ? 600 : 80), () {
      prepararPista?.call(widget.track, visible: visible);
    });
  }

  bool _hovered = false;
  bool _hoverAlbum = false;

  @override
  void initState() {
    super.initState();
    _asegurarEstadoFavorito();
    _preparar(visible: true);
  }

  @override
  void dispose() {
    _precarga?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant TrackTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.likes != widget.likes ||
        oldWidget.track.uri != widget.track.uri) {
      _asegurarEstadoFavorito();
    }
    if (oldWidget.track.uri != widget.track.uri) _preparar(visible: true);
  }

  void _asegurarEstadoFavorito() {
    final likes = widget.likes;
    final uri = widget.track.uri;
    if (likes != null && uri.isNotEmpty) {
      likes.ensureKnown(uri);
    }
  }

  @override
  Widget build(BuildContext context) {
    final experimental = EstiloNeoFy.de(context).esExperimental;
    if (!widget.mostrarAlbum && !experimental) return _construir(context, null);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (experimental) {
          final anchoInterno = constraints.maxWidth - 2 * widget.margenExterno;
          final anchoAlbum = widget.mostrarAlbum
              ? MedidasTablaPistas.anchoAlbum(anchoInterno)
              : null;
          final anchoFecha = widget.mostrarFecha
              ? MedidasTablaPistas.anchoFecha(anchoInterno)
              : null;
          return _construirSpotify(
            context,
            anchoAlbum,
            anchoFecha: anchoFecha,
            compacto: anchoInterno < MedidasTablaPistas.umbralCompacto,
          );
        }
        return _construir(
          context,
          constraints.maxWidth >= 620 ? constraints.maxWidth * .26 : null,
        );
      },
    );
  }

  List<OpcionEnSitio> _opciones() {
    final track = widget.track;
    final actions = widget.actions;
    return [
      ...opcionesAudio(context, track),
      if (actions.onQueue != null)
        OpcionEnSitio(
          icono: Icons.queue_music,
          texto: 'Añadir a la cola',
          onTap: actions.onQueue!,
        ),
      if (actions.onAddToPlaylist != null)
        OpcionEnSitio(
          icono: Icons.playlist_add,
          texto: 'Añadir a una playlist',
          onTap: actions.onAddToPlaylist!,
        ),
      if (actions.onIrAlbum != null && track.album.isNotEmpty)
        OpcionEnSitio(
          icono: Icons.album_outlined,
          texto: 'Ir al álbum',
          onTap: actions.onIrAlbum!,
        ),
      if (actions.onIrArtista != null && track.listaDeArtistas.isNotEmpty)
        OpcionEnSitio(
          icono: Icons.person_outline,
          texto: 'Ir al artista',
          onTap: actions.onIrArtista!,
        ),
      if (actions.onRemove != null)
        OpcionEnSitio(
          icono: Icons.remove_circle_outline,
          texto: actions.textoQuitar ?? 'Quitar de esta playlist',
          onTap: actions.onRemove!,
          destructiva: true,
          confirmacion: actions.textoConfirmarQuitar ??
              '¿Quitar «${track.name}» de esta playlist?',
          textoConfirmar: 'Quitar',
        ),
      ];
  }

  Widget _numeroOIndicador(
    ThemeData theme,
    bool experimental, {
    bool compacto = false,
  }) {
    final actions = widget.actions;
    final isCurrent = widget.isCurrent;
    final isPlaying = widget.isPlaying;
    final colores = theme.colorScheme;
    if (experimental) {
      final accionBoton = isCurrent && isPlaying
          ? (actions.onPause ?? actions.onPlay)
          : actions.onPlay;
      if (_hovered && accionBoton != null) {
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: accionBoton,
          child: Tooltip(
            message: isCurrent && isPlaying ? 'Pausar' : 'Reproducir',
            child: Center(
              child: Icon(
                isCurrent && isPlaying
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                size: compacto ? 16 : 18,
                color: colores.onSurface,
              ),
            ),
          ),
        );
      }
      if (isCurrent && isPlaying) {
        return Center(child: _MiniEcualizador(color: colores.primary));
      }
    }
    if (experimental) {
      // FittedBox es la red de seguridad: si una fuente de sistema tiene
      // cifras más anchas que el cálculo, el número encoge en vez de perder
      // cifras por la derecha.
      return Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            '${widget.leadingNumber}',
            maxLines: 1,
            softWrap: false,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: compacto ? 14 : 16,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: isCurrent ? colores.primary : colores.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    return Align(
      alignment: Alignment.centerRight,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          '${widget.leadingNumber}',
          maxLines: 1,
          softWrap: false,
          style: theme.textTheme.bodySmall?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
            color: colores.onSurfaceVariant,
          ),
          textAlign: TextAlign.right,
        ),
      ),
    );
  }

  int? get _totalParaAncho => widget.totalFilas ?? widget.leadingNumber;

  Widget _construir(BuildContext context, double? anchoAlbum) {
    final theme = Theme.of(context);
    final colores = theme.colorScheme;
    final experimental = EstiloNeoFy.de(context).esExperimental;
    final track = widget.track;
    final actions = widget.actions;
    final isCurrent = widget.isCurrent;
    final likes = widget.likes;
    final albumClickable =
        experimental && actions.onIrAlbum != null && track.album.isNotEmpty;
    if (experimental) return _construirSpotify(context, anchoAlbum);

    final fila = DesplegableEnSitio(
      icono: widget.mostrarAlbum ? Icons.more_horiz : Icons.more_vert,
      tooltip: 'Más opciones',
      opciones: _opciones(),
      constructor: (context, disparador) {
        Widget albumWidget = Text(
          track.album,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: albumClickable && _hoverAlbum
                ? colores.onSurface
                : colores.onSurfaceVariant,
            decoration: albumClickable && _hoverAlbum
                ? TextDecoration.underline
                : null,
          ),
        );
        if (albumClickable) {
          albumWidget = MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hoverAlbum = true),
            onExit: (_) => setState(() => _hoverAlbum = false),
            child: GestureDetector(
              onTap: actions.onIrAlbum,
              child: albumWidget,
            ),
          );
        }

        final fondo = isCurrent
            ? colores.primary.withValues(alpha: _hovered ? 0.16 : 0.11)
            : _hovered
                ? colores.surfaceContainerHigh.withValues(alpha: 0.65)
                : null;
        return ListTile(
          dense: true,
          visualDensity: EstiloNeoFy.de(context).densidadCompacta ? VisualDensity.compact : null,
          tileColor: experimental ? fondo : null,
          hoverColor: experimental ? Colors.transparent : null,
          shape: experimental
              ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))
              : null,
          onTap: actions.onPlay,
          contentPadding: widget.contentPadding,
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.leadingNumber != null)
                SizedBox(
                  width: MedidasTablaPistas.anchoNumeroClasicoPara(
                    _totalParaAncho,
                  ),
                  child: _numeroOIndicador(theme, experimental),
                ),
              const SizedBox(width: 8),
              ArtImage(url: widget.showArt ? track.artSmall : null, size: 40),
            ],
          ),
          title: Text(
            track.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: isCurrent
                ? theme.textTheme.bodyMedium?.copyWith(
                    color: colores.primary,
                    fontWeight: FontWeight.w600,
                  )
                : null,
          ),
          subtitle: experimental && actions.onArtistaTap != null
              ? LineaDeArtistas(
                  artistas: track.listaDeArtistas,
                  texto: track.artists,
                  estilo: theme.textTheme.bodySmall?.copyWith(
                    color: colores.onSurfaceVariant,
                  ),
                  onAbrir: (a) => actions.onArtistaTap!(a.comoArtista),
                )
              : Text(
                  track.artists,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (anchoAlbum != null)
                SizedBox(
                  width: anchoAlbum,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 14),
                    child: albumWidget,
                  ),
                ),
              if (likes != null && track.uri.isNotEmpty)
                LikeButton(likes: likes, uri: track.uri, pista: track),
              Text(
                formatMs(track.durationMs),
                style: theme.textTheme.bodySmall,
              ),
              disparador,
            ],
          ),
        );
      },
    );

    return _envolver(context, fila);
  }

  /// Menú contextual, hover y arrastre: lo comparten la fila clásica y la
  /// del tema Experimental.
  Widget _envolver(BuildContext context, Widget fila) {
    final experimental = EstiloNeoFy.de(context).esExperimental;
    final track = widget.track;
    final conContexto = RegionContextual(
      opciones: () => accionesContextualesDePista(
        context,
        pista: track,
        actions: widget.actions,
        likes: widget.likes,
      ),
      child: fila,
    );

    if (!experimental) {
      return MouseRegion(
        onEnter: (_) => _preparar(visible: false),
        child: conContexto,
      );
    }
    final conHover = MouseRegion(
      onEnter: (_) {
        _preparar(visible: false);
        setState(() => _hovered = true);
      },
      onExit: (_) => setState(() => _hovered = false),
      child: conContexto,
    );
    if (track.uri.isEmpty) return conHover;
    return Draggable<Track>(
      data: track,
      maxSimultaneousDrags: 1,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: PillDeArrastre(
        icono: Icons.music_note_rounded,
        titulo: track.name,
      ),
      childWhenDragging: modoRendimiento.value
          ? conHover
          : Opacity(opacity: 0.45, child: conHover),
      child: conHover,
    );
  }

  /// Fila del tema Experimental al estilo del cliente de escritorio de Spotify:
  /// 56 px, portada de 40, título de 16 px y resto en gris de 14 px. El botón
  /// de guardar y el «⋯» solo aparecen al pasar el puntero (o si la canción ya
  /// está guardada). En contenedores estrechos ([compacto], como el panel
  /// derecho de Cola) se prescinde de los 120 px fijos de la columna derecha
  /// para dar todo el ancho útil al título y al artista.
  Widget _construirSpotify(
    BuildContext context,
    double? anchoAlbum, {
    double? anchoFecha,
    bool compacto = false,
  }) {
    final theme = Theme.of(context);
    final colores = theme.colorScheme;
    final track = widget.track;
    final actions = widget.actions;
    final isCurrent = widget.isCurrent;
    final likes = widget.likes;
    final albumClickable =
        actions.onIrAlbum != null && track.album.isNotEmpty;
    final relleno = widget.contentPadding ??
        EdgeInsets.symmetric(
          horizontal: compacto ? 10 : MedidasTablaPistas.margen,
        );
    final densa = compacto || EstiloNeoFy.de(context).densidadCompacta;
    final hueco = compacto ? 10.0 : MedidasTablaPistas.hueco;
    final estiloTitulo = (theme.textTheme.bodyLarge ?? const TextStyle())
        .copyWith(
          fontSize: densa ? 14 : 16,
          height: 1.3,
          fontWeight: FontWeight.w400,
          color: isCurrent ? colores.primary : colores.onSurface,
        );
    final estiloGris = (theme.textTheme.bodyMedium ?? const TextStyle())
        .copyWith(
          fontSize: densa ? 12 : 14,
          height: 1.3,
          fontWeight: FontWeight.w400,
          color: colores.onSurfaceVariant,
        );

    final fila = DesplegableEnSitio(
      icono: Icons.more_horiz,
      tooltip: 'Más opciones',
      colorIcono: colores.onSurfaceVariant,
      opciones: _opciones(),
      constructor: (context, disparador) {
        Widget album = Text(
          track.album,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: estiloGris.copyWith(
            color: albumClickable && _hoverAlbum
                ? colores.onSurface
                : colores.onSurfaceVariant,
            decoration: albumClickable && _hoverAlbum
                ? TextDecoration.underline
                : null,
            decorationColor: colores.onSurface,
          ),
        );
        if (albumClickable) {
          album = MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hoverAlbum = true),
            onExit: (_) => setState(() => _hoverAlbum = false),
            child: GestureDetector(onTap: actions.onIrAlbum, child: album),
          );
        }

        Widget? corazon;
        if (likes != null && track.uri.isNotEmpty && !compacto) {
          corazon = ListenableBuilder(
            listenable: likes,
            builder: (context, _) => Visibility(
              visible: _hovered || (likes.isSaved(track.uri) ?? false),
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: LikeButton(
                likes: likes,
                uri: track.uri,
                pista: track,
                size: 18,
                caja: MedidasTablaPistas.anchoCelda,
              ),
            ),
          );
        }

        Widget trailingCompacto() {
          final tieneLikes = likes != null && track.uri.isNotEmpty;
          Widget construir(bool mostrarLike) {
            if (!mostrarLike && !_hovered) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (mostrarLike)
                    LikeButton(
                      likes: likes!,
                      uri: track.uri,
                      pista: track,
                      size: 16,
                      caja: 28,
                    ),
                  if (_hovered) SizedBox(width: 28, child: disparador),
                ],
              ),
            );
          }

          if (!tieneLikes) return construir(false);
          return ListenableBuilder(
            listenable: likes,
            builder: (context, _) =>
                construir(_hovered || (likes.isSaved(track.uri) ?? false)),
          );
        }

        return Material(
          color: _hovered
              ? colores.onSurface.withValues(alpha: 0.10)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(4),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            mouseCursor: WidgetStateMouseCursor.clickable,
            onTap: actions.onPlay,
            hoverColor: Colors.transparent,
            highlightColor: Colors.transparent,
            splashColor: Colors.transparent,
            focusColor: colores.onSurface.withValues(alpha: 0.10),
            child: SizedBox(
              height: EstiloNeoFy.de(context).altoPista,
              child: Padding(
                padding: relleno,
                child: Row(
                  children: [
                    if (widget.leadingNumber != null) ...[
                      SizedBox(
                        width: MedidasTablaPistas.anchoNumeroPara(
                          _totalParaAncho,
                          compacto: compacto,
                        ),
                        child: _numeroOIndicador(
                          theme,
                          true,
                          compacto: compacto,
                        ),
                      ),
                      SizedBox(width: compacto ? 8 : MedidasTablaPistas.hueco),
                    ],
                    if (widget.mostrarPortada && !EstiloNeoFy.de(context).esReducido) ...[
                      ArtImage(
                        url: widget.showArt ? track.artSmall : null,
                        size: MedidasTablaPistas.anchoPortada,
                      ),
                      SizedBox(width: hueco),
                    ],
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: estiloTitulo,
                          ),
                          Row(
                            children: [
                              if (track.explicit) ...[
                                Container(
                                  key: const ValueKey('insignia-explicito'),
                                  width: 16,
                                  height: 16,
                                  alignment: Alignment.center,
                                  margin: const EdgeInsets.only(right: 6),
                                  decoration: BoxDecoration(
                                    color: colores.onSurfaceVariant
                                        .withValues(alpha: 0.72),
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                  child: Text(
                                    'E',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      height: 1,
                                      color: colores.surface,
                                    ),
                                  ),
                                ),
                              ],
                              Expanded(
                                child: actions.onArtistaTap != null
                                    ? LineaDeArtistas(
                                        artistas: track.listaDeArtistas,
                                        texto: track.artists,
                                        estilo: estiloGris,
                                        onAbrir: (a) => actions.onArtistaTap!(
                                          a.comoArtista,
                                        ),
                                      )
                                    : Text(
                                        track.artists,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: estiloGris,
                                      ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (anchoAlbum != null)
                      SizedBox(
                        width: anchoAlbum + MedidasTablaPistas.hueco,
                        child: Padding(
                          padding: const EdgeInsets.only(
                            left: MedidasTablaPistas.hueco,
                          ),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: album,
                          ),
                        ),
                      ),
                    if (anchoFecha != null)
                      SizedBox(
                        width: anchoFecha + MedidasTablaPistas.hueco,
                        child: Padding(
                          padding: const EdgeInsets.only(
                            left: MedidasTablaPistas.hueco,
                          ),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: track.addedAt == null
                                ? Tooltip(
                                    message: textoFijoVisible(
                                      context,
                                      'Spotify no indica cuándo se añadió',
                                    ),
                                    child: Text(
                                      '—',
                                      key: const ValueKey('fecha-desconocida'),
                                      style: estiloGris,
                                    ),
                                  )
                                : Text(
                                    formatearFechaAdicion(
                                      context,
                                      track.addedAt,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: estiloGris,
                                  ),
                          ),
                        ),
                      ),
                    if (compacto)
                      trailingCompacto()
                    else ...[
                      const SizedBox(width: MedidasTablaPistas.hueco),
                      SizedBox(
                        width: MedidasTablaPistas.anchoUltima,
                        child: Row(
                          children: [
                            SizedBox(
                              width: MedidasTablaPistas.anchoCelda,
                              child: corazon,
                            ),
                            Expanded(
                              child: Text(
                                formatMs(track.durationMs),
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                style: estiloGris,
                              ),
                            ),
                            SizedBox(
                              width: MedidasTablaPistas.anchoCelda,
                              child: Visibility(
                                visible: _hovered,
                                maintainSize: true,
                                maintainAnimation: true,
                                maintainState: true,
                                child: disparador,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
    return _envolver(
      context,
      widget.margenExterno > 0
          ? Padding(
              padding: EdgeInsets.symmetric(horizontal: widget.margenExterno),
              child: fila,
            )
          : fila,
    );
  }
}

class PillDeArrastre extends StatelessWidget {
  const PillDeArrastre({
    super.key,
    required this.icono,
    required this.titulo,
    this.maxWidth = 220,
  });

  final IconData icono;
  final String titulo;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    return Material(
      color: Colors.transparent,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colores.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: colores.outlineVariant.withValues(alpha: 0.7),
          ),
          boxShadow: modoRendimiento.value
              ? null
              : const [
                  BoxShadow(
                    color: Color(0x55000000),
                    blurRadius: 12,
                    offset: Offset(0, 4),
                  ),
                ],
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icono, size: 16, color: colores.primary),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: Text(
                  titulo,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tema.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colores.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

({OrdenPistas orden, bool ascendente}) alternarOrdenPistas(
  OrdenPistas actual,
  bool ascendenteActual,
  OrdenPistas columna,
) {
  if (columna == OrdenPistas.inverso) {
    return actual == columna
        ? (orden: OrdenPistas.defecto, ascendente: true)
        : (orden: columna, ascendente: false);
  }
  if (columna == OrdenPistas.defecto) {
    return (orden: OrdenPistas.defecto, ascendente: true);
  }
  if (actual == columna) {
    if (ascendenteActual) {
      return (orden: columna, ascendente: false);
    }
    return (orden: OrdenPistas.defecto, ascendente: true);
  }
  return (orden: columna, ascendente: true);
}

class _MiniEcualizador extends StatefulWidget {
  const _MiniEcualizador({required this.color});

  final Color color;

  @override
  State<_MiniEcualizador> createState() => _MiniEcualizadorState();
}

class _MiniEcualizadorState extends State<_MiniEcualizador>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctrl;
  bool _animar = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final debeAnimar =
        !modoRendimiento.value && !MediaQuery.disableAnimationsOf(context);
    if (debeAnimar == _animar) return;
    _animar = debeAnimar;
    if (_animar) {
      (_ctrl ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 900),
      ))
          .repeat();
    } else {
      _ctrl?.stop();
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  Widget _barras(double fase) {
    final alturas = _animar
        ? [
            0.35 + 0.65 * (0.5 + 0.5 * math.sin(fase * 2 * math.pi)),
            0.35 + 0.65 * (0.5 + 0.5 * math.sin((fase + 0.33) * 2 * math.pi)),
            0.35 + 0.65 * (0.5 + 0.5 * math.sin((fase + 0.66) * 2 * math.pi)),
          ]
        : const [0.55, 1.0, 0.7];
    return SizedBox(
      width: 14,
      height: 14,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final h in alturas)
            Container(
              width: 3,
              height: 14 * h,
              decoration: BoxDecoration(
                color: widget.color,
                borderRadius: BorderRadius.circular(1.5),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_animar || _ctrl == null) return _barras(0);
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl!,
        builder: (context, _) => _barras(_ctrl!.value),
      ),
    );
  }
}

enum OrdenPistas { defecto, inverso, titulo, album, fecha, duracion }

/// Filtra y ordena canciones localmente sin alterar la colección original.
List<Track> filtrarYOrdenarPistas(
  List<Track> pistas, {
  required String consulta,
  required OrdenPistas columna,
  required bool ascendente,
}) {
  final q = consulta.trim().toLowerCase();
  if (q.isEmpty && columna == OrdenPistas.defecto) return pistas;
  final filtradas = q.isEmpty
      ? List<Track>.of(pistas)
      : [
          for (final t in pistas)
            if (t.name.toLowerCase().contains(q) ||
                t.artists.toLowerCase().contains(q) ||
                t.album.toLowerCase().contains(q))
              t,
        ];
  if (columna == OrdenPistas.defecto) return filtradas;
  if (columna == OrdenPistas.inverso) return filtradas.reversed.toList();
  filtradas.sort((a, b) {
    final cmp = switch (columna) {
      OrdenPistas.defecto || OrdenPistas.inverso => 0,
      OrdenPistas.titulo => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      OrdenPistas.album => a.album.toLowerCase().compareTo(b.album.toLowerCase()),
      OrdenPistas.fecha => (a.addedAt?.millisecondsSinceEpoch ?? 0).compareTo(
        b.addedAt?.millisecondsSinceEpoch ?? 0,
      ),
      OrdenPistas.duracion => a.durationMs.compareTo(b.durationMs),
    };
    return ascendente ? cmp : -cmp;
  });
  return filtradas;
}

class BarraFiltroYOrdenPistas extends StatelessWidget {
  const BarraFiltroYOrdenPistas({
    super.key,
    required this.controlador,
    required this.total,
    required this.visibles,
    required this.orden,
    required this.onCambiarConsulta,
    required this.onRestablecerOrden,
    this.onInvertir,
  });

  final TextEditingController controlador;
  final int total;
  final int visibles;
  final OrdenPistas orden;
  final ValueChanged<String> onCambiarConsulta;
  final VoidCallback onRestablecerOrden;
  final VoidCallback? onInvertir;

  @override
  Widget build(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    final consulta = controlador.text.trim();
    final estiloCampo = Theme.of(context).textTheme.bodyMedium?.copyWith(
      fontSize: 14,
    );
    // En Experimental el panel es #121212 pero la barra de acciones y la
    // cabecera de columnas pintan `surface` (#000000): sin fondo propio esta
    // franja quedaba gris entre dos bandas negras.
    final fondo = EstiloNeoFy.de(context).esExperimental
        ? colores.surface
        : Colors.transparent;
    return ColoredBox(
      key: const ValueKey('fondo-barra-filtro-pistas'),
      color: fondo,
        child: Padding(
        padding: const EdgeInsets.fromLTRB(
          MedidasTablaPistas.margenExterno,
          4,
          MedidasTablaPistas.margenExterno,
          8,
        ),
        child: LayoutBuilder(builder: (context, constraints) {
          final compacto = constraints.maxWidth < 590;
          final inverso = orden == OrdenPistas.inverso;
          return Row(
          children: [
            Expanded(child: Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 260),
              child: SizedBox(
                height: 32,
                child: TextField(
                  controller: controlador,
                  onChanged: onCambiarConsulta,
                  style: estiloCampo,
                  decoration: InputDecoration(
                    hintText: textoFijoVisible(context, 'Buscar en esta lista'),
                    hintStyle: estiloCampo?.copyWith(
                      color: colores.onSurfaceVariant,
                    ),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 6),
                    prefixIcon: const Icon(Icons.search, size: 18),
                    suffixIcon: controlador.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: textoFijoVisible(context, 'Borrar filtro'),
                            iconSize: 16,
                            padding: EdgeInsets.zero,
                            onPressed: () {
                              controlador.clear();
                              onCambiarConsulta('');
                            },
                            icon: const Icon(Icons.close),
                          ),
                    filled: true,
                    fillColor: colores.onSurface.withValues(alpha: 0.10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(4),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
            ),
            )),
            const SizedBox(width: 6),
            if (consulta.isNotEmpty && !compacto)
              Flexible(child:
              T(
                '$visibles de $total canciones',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colores.onSurfaceVariant,
                ),
              ),
              ),
            if (onInvertir != null)
              if (compacto)
                IconButton(
                  tooltip: textoFijoVisible(context, inverso ? 'Restablecer orden' : 'Últimas primero'),
                  isSelected: inverso,
                  visualDensity: VisualDensity.compact,
                  onPressed: onInvertir,
                  icon: Icon(Icons.swap_vert_rounded,
                      color: inverso ? colores.primary : colores.onSurfaceVariant),
                )
              else
                TextButton.icon(
                  onPressed: onInvertir,
                  icon: Icon(inverso ? Icons.check_rounded : Icons.swap_vert_rounded, size: 18),
                  label: const T('Últimas primero'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: inverso ? colores.primary : colores.onSurfaceVariant,
                  ),
                ),
            if (orden != OrdenPistas.defecto && !inverso)
              if (compacto)
                IconButton(
                  tooltip: textoFijoVisible(context, 'Restablecer orden'),
                  onPressed: onRestablecerOrden,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.restart_alt, size: 18),
                )
              else TextButton.icon(
                onPressed: onRestablecerOrden,
                icon: const Icon(Icons.restart_alt, size: 16),
                label: const T('Restablecer orden'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: colores.primary,
                ),
              ),
          ],
        );
        }),
      ),
    );
  }
}

class EncabezadoPistas extends StatelessWidget {
  const EncabezadoPistas({
    super.key,
    this.orden,
    this.ascendente = true,
    this.onCambiarOrden,
    this.margenExterno = 0,
    this.mostrarAlbum = true,
    this.mostrarFecha = false,
    this.totalFilas,
  });

  /// Mismo total que reciben las filas ([TrackTile.totalFilas]) para que la
  /// columna «#» mida lo mismo en cabecera y filas.
  final int? totalFilas;

  /// Tema Experimental: mismo margen exterior que las filas ([TrackTile]).
  final double margenExterno;

  /// `false` en pantallas de álbum, donde las filas no muestran columna de
  /// álbum y dejar el título en la cabecera crearía un hueco vacío.
  final bool mostrarAlbum;

  /// Tema Experimental: `true` en playlists y «Me gusta» para mostrar la
  /// columna «Fecha de adición» cuando la tabla mide al menos 900 px.
  final bool mostrarFecha;
  final OrdenPistas? orden;
  final bool ascendente;
  final void Function(OrdenPistas columna)? onCambiarOrden;

  Widget _celdaOrdenable(
    BuildContext context, {
    required String etiqueta,
    required OrdenPistas columna,
    TextStyle? style,
    bool esTextoFijo = false,
    Widget? icono,
  }) {
    final colores = Theme.of(context).colorScheme;
    final activo = orden == columna && columna != OrdenPistas.defecto;
    final child = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icono != null)
          Tooltip(
            message: esTextoFijo ? etiqueta : textoFijoVisible(context, etiqueta),
            child: IconTheme.merge(
              data: IconThemeData(
                color: activo ? colores.primary : style?.color,
              ),
              child: icono,
            ),
          )
        else
          Flexible(
          child: esTextoFijo
              ? Text(
                  etiqueta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: activo ? style?.copyWith(color: colores.primary) : style,
                )
              : T(
                  etiqueta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: activo ? style?.copyWith(color: colores.primary) : style,
                ),
        ),
        if (activo)
          Icon(
            ascendente ? Icons.arrow_drop_up : Icons.arrow_drop_down,
            size: 16,
            color: colores.primary,
          ),
      ],
    );
    if (!EstiloNeoFy.de(context).esExperimental) {
      return esTextoFijo
          ? Text(etiqueta, style: style)
          : T(etiqueta, style: style, maxLines: 1, overflow: TextOverflow.ellipsis);
    }
    // Sin manejador de orden (cola, búsqueda) la columna se ve igual, solo
    // que no responde al clic; así el reloj de «Duración» no se pierde.
    if (onCambiarOrden == null) return child;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onCambiarOrden!(columna),
        child: child,
      ),
    );
  }

  /// Cabecera de la tabla al estilo de Spotify: 36 px, letras grises de 14 px,
  /// línea fina debajo y un reloj en la columna de duración.
  Widget _construirSpotify(BuildContext context) {
    final theme = Theme.of(context);
    final colores = theme.colorScheme;
    final style = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 14,
      fontWeight: FontWeight.w400,
      color: colores.onSurfaceVariant,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final anchoInterno = constraints.maxWidth - 2 * margenExterno;
        final compacto = anchoInterno < MedidasTablaPistas.umbralCompacto;
        final anchoAlbum = mostrarAlbum
            ? MedidasTablaPistas.anchoAlbumEnTabla(
                constraints.maxWidth,
                margenExterno,
              )
            : null;
        final anchoFecha = mostrarFecha
            ? MedidasTablaPistas.anchoFechaEnTabla(
                constraints.maxWidth,
                margenExterno,
              )
            : null;
        return ColoredBox(
          color: colores.surface,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: margenExterno),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: colores.onSurface.withValues(alpha: 0.10),
                  ),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: MedidasTablaPistas.margen,
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: MedidasTablaPistas.anchoNumeroPara(
                        totalFilas,
                        compacto: compacto,
                      ),
                      child: Center(
                        child: _celdaOrdenable(
                          context,
                          etiqueta: '#',
                          columna: OrdenPistas.defecto,
                          style: style,
                          esTextoFijo: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: MedidasTablaPistas.hueco),
                    Expanded(
                      child: _celdaOrdenable(
                        context,
                        etiqueta: 'Título',
                        columna: OrdenPistas.titulo,
                        style: style,
                      ),
                    ),
                    if (anchoAlbum != null)
                      SizedBox(
                        width: anchoAlbum + MedidasTablaPistas.hueco,
                        child: Padding(
                          padding: const EdgeInsets.only(
                            left: MedidasTablaPistas.hueco,
                          ),
                          child: _celdaOrdenable(
                            context,
                            etiqueta: 'Álbum',
                            columna: OrdenPistas.album,
                            style: style,
                          ),
                        ),
                      ),
                    if (anchoFecha != null)
                      SizedBox(
                        width: anchoFecha + MedidasTablaPistas.hueco,
                        child: Padding(
                          padding: const EdgeInsets.only(
                            left: MedidasTablaPistas.hueco,
                          ),
                          child: _celdaOrdenable(
                            context,
                            etiqueta: 'Fecha de adición',
                            columna: OrdenPistas.fecha,
                            style: style,
                          ),
                        ),
                      ),
                    if (!compacto) ...[
                      const SizedBox(width: MedidasTablaPistas.hueco),
                      SizedBox(
                        width: MedidasTablaPistas.anchoUltima,
                        child: Row(
                          children: [
                            const SizedBox(width: MedidasTablaPistas.anchoCelda),
                            Expanded(
                              child: Center(
                                child: _celdaOrdenable(
                                  context,
                                  etiqueta: 'Duración',
                                  columna: OrdenPistas.duracion,
                                  style: style,
                                  icono: const Icon(Icons.schedule, size: 16),
                                ),
                              ),
                            ),
                            const SizedBox(width: MedidasTablaPistas.anchoCelda),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (EstiloNeoFy.de(context).esExperimental) {
      return _construirSpotify(context);
    }
    final theme = Theme.of(context);
    final style = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        return DecoratedBox(
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainer,
            border: Border(
              bottom: BorderSide(color: theme.colorScheme.outlineVariant),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            child: Row(
              children: [
                SizedBox(
                  width: MedidasTablaPistas.anchoNumeroClasicoPara(totalFilas) +
                      6,
                  child: _celdaOrdenable(
                    context,
                    etiqueta: '#',
                    columna: OrdenPistas.defecto,
                    style: style,
                    esTextoFijo: true,
                  ),
                ),
                Expanded(
                  child: _celdaOrdenable(
                    context,
                    etiqueta: 'Canción',
                    columna: OrdenPistas.titulo,
                    style: style,
                  ),
                ),
                if (constraints.maxWidth >= 620)
                  SizedBox(
                    width: constraints.maxWidth * .26 + 26,
                    child: _celdaOrdenable(
                      context,
                      etiqueta: 'Álbum',
                      columna: OrdenPistas.album,
                      style: style,
                    ),
                  ),
                SizedBox(
                  width: 64,
                  child: _celdaOrdenable(
                    context,
                    etiqueta: 'Duración',
                    columna: OrdenPistas.duracion,
                    style: style,
                  ),
                ),
                const SizedBox(width: 4),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Selector de playlist: el panel propio con filtro, portadas y teclado
/// ([elegirPlaylistNeoFy]). Con [ancla] se abre pegado al control que lo
/// pidió.
Future<Playlist?> pickPlaylist(
  BuildContext context,
  List<Playlist> playlists, {
  Rect? ancla,
}) => elegirPlaylistNeoFy(context, playlists, ancla: ancla);

class PlaylistSearchTile extends StatelessWidget {
  const PlaylistSearchTile({
    super.key,
    required this.playlist,
    required this.onTap,
    this.trailing,
  });

  final Playlist playlist;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtitulo = playlist.owner.isNotEmpty
        ? 'Playlist • ${playlist.owner}'
        : (playlist.trackCount > 0
              ? '${playlist.trackCount} canciones'
              : 'Playlist');

    return ListTile(
      dense: true,
      onTap: onTap,
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(width: 8),
          ArtImage(url: playlist.art, size: 40),
        ],
      ),
      title: Text(
        playlist.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w500,
        ),
      ),
      subtitle: T(
        subtitulo,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      trailing:
          trailing ??
          Icon(
            Icons.chevron_right,
            size: 18,
            color: theme.colorScheme.onSurfaceVariant,
          ),
    );
  }
}

class ArtistSearchTile extends StatelessWidget {
  const ArtistSearchTile({
    super.key,
    required this.artista,
    required this.onTap,
    this.trailing,
  });

  final Artist artista;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtitulo = artista.followers > 0
        ? 'Artista · ${formatearCuenta(artista.followers)} seguidores'
        : 'Artista';

    return ListTile(
      dense: true,
      onTap: onTap,
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(width: 8),
          ArtImage(url: artista.art, size: 40),
        ],
      ),
      title: Text(
        artista.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w500,
        ),
      ),
      subtitle: T(
        subtitulo,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      trailing:
          trailing ??
          Icon(
            Icons.chevron_right,
            size: 18,
            color: theme.colorScheme.onSurfaceVariant,
          ),
    );
  }
}
