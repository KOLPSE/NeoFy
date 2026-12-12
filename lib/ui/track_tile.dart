import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/liked_store.dart';
import '../core/models.dart';
import '../core/settings.dart' show modoRendimiento;
import '../core/temas.dart';
import 'art_image.dart';
import 'desplegable_en_sitio.dart';
import 'like_button.dart';
import 'linea_de_artistas.dart';
import 'menu_contextual.dart';
import 'now_playing_bar.dart' show formatMs;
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

class TrackTile extends StatefulWidget {
  const TrackTile({
    super.key,
    required this.track,
    required this.actions,
    this.likes,
    this.isCurrent = false,
    this.isPlaying = false,
    this.leadingNumber,
    this.showArt = true,
    this.contentPadding,
    this.mostrarAlbum = false,
  });

  final Track track;
  final TrackActions actions;
  final bool isCurrent;
  final bool isPlaying;
  final int? leadingNumber;

  final LikedStore? likes;

  final bool showArt;
  final EdgeInsetsGeometry? contentPadding;
  final bool mostrarAlbum;

  @override
  State<TrackTile> createState() => _TrackTileState();
}

class _TrackTileState extends State<TrackTile> {
  bool _hovered = false;
  bool _hoverAlbum = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.mostrarAlbum) return _construir(context, null);
    return LayoutBuilder(
      builder: (context, constraints) => _construir(
        context,
        constraints.maxWidth >= 620 ? constraints.maxWidth * .26 : null,
      ),
    );
  }

  Widget _numeroOIndicador(ThemeData theme, bool experimental) {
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
                size: 18,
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
    return Text(
      '${widget.leadingNumber}',
      style: theme.textTheme.bodySmall?.copyWith(
        color: (experimental && isCurrent)
            ? colores.primary
            : colores.onSurfaceVariant,
        fontWeight: (experimental && isCurrent) ? FontWeight.w700 : null,
      ),
      textAlign: TextAlign.right,
    );
  }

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

    final fila = DesplegableEnSitio(
      icono: widget.mostrarAlbum ? Icons.more_horiz : Icons.more_vert,
      tooltip: 'Más opciones',
      opciones: [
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
      ],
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
                  width: 28,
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

    final conContexto = RegionContextual(
      opciones: () => accionesContextualesDePista(
        context,
        pista: track,
        actions: actions,
        likes: likes,
      ),
      child: fila,
    );

    if (!experimental) return conContexto;
    final conHover = MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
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

enum OrdenPistas { defecto, titulo, album, duracion }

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
  filtradas.sort((a, b) {
    final cmp = switch (columna) {
      OrdenPistas.defecto => 0,
      OrdenPistas.titulo => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      OrdenPistas.album => a.album.toLowerCase().compareTo(b.album.toLowerCase()),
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
  });

  final TextEditingController controlador;
  final int total;
  final int visibles;
  final OrdenPistas orden;
  final ValueChanged<String> onCambiarConsulta;
  final VoidCallback onRestablecerOrden;

  @override
  Widget build(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    final consulta = controlador.text.trim();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
      child: Row(
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 260),
            child: SizedBox(
              height: 36,
              child: TextField(
                controller: controlador,
                onChanged: onCambiarConsulta,
                style: Theme.of(context).textTheme.bodySmall,
                decoration: InputDecoration(
                  hintText: 'Buscar en esta lista',
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 8),
                  prefixIcon: const Icon(Icons.search, size: 17),
                  suffixIcon: controlador.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Borrar filtro',
                          iconSize: 16,
                          padding: EdgeInsets.zero,
                          onPressed: () {
                            controlador.clear();
                            onCambiarConsulta('');
                          },
                          icon: const Icon(Icons.close),
                        ),
                  filled: true,
                  fillColor: colores.surfaceContainerHigh,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          if (consulta.isNotEmpty)
            T(
              '$visibles de $total canciones',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colores.onSurfaceVariant,
              ),
            ),
          const Spacer(),
          if (orden != OrdenPistas.defecto)
            TextButton.icon(
              onPressed: onRestablecerOrden,
              icon: const Icon(Icons.restart_alt, size: 16),
              label: const T('Restablecer orden'),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                foregroundColor: colores.primary,
              ),
            ),
        ],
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
  });

  final OrdenPistas? orden;
  final bool ascendente;
  final void Function(OrdenPistas columna)? onCambiarOrden;

  Widget _celdaOrdenable(
    BuildContext context, {
    required String etiqueta,
    required OrdenPistas columna,
    TextStyle? style,
    bool esTextoFijo = false,
  }) {
    final colores = Theme.of(context).colorScheme;
    final activo = orden == columna && columna != OrdenPistas.defecto;
    final child = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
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
    if (onCambiarOrden == null || !EstiloNeoFy.de(context).esExperimental) {
      return esTextoFijo
          ? Text(etiqueta, style: style)
          : T(etiqueta, style: style, maxLines: 1, overflow: TextOverflow.ellipsis);
    }
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onCambiarOrden!(columna),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
                  width: 34,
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

Future<Playlist?> pickPlaylist(BuildContext context, List<Playlist> playlists) {
  return showDialogTraducido<Playlist>(
    context: context,
    builder: (context) => AlertDialog(
      title: T('Añadir a una playlist'),
      content: SizedBox(
        width: 360,
        height: 400,
        child: playlists.isEmpty
            ? const Center(child: T('No hay playlists cargadas.'))
            : ListView.builder(
                itemCount: playlists.length,
                itemBuilder: (context, i) {
                  final pl = playlists[i];
                  return ListTile(
                    dense: true,
                    leading: ArtImage(url: pl.art, size: 32),
                    title: Text(
                      pl.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => Navigator.of(context).pop(pl),
                  );
                },
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: T('Cancelar'),
        ),
      ],
    ),
  );
}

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
