import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/liked_store.dart';
import '../core/models.dart';
import '../core/settings.dart' show modoRendimiento;
import '../core/temas.dart';
import 'art_image.dart';
import 'desplegable_en_sitio.dart';
import 'now_playing_bar.dart' show formatMs;
import 'texto_traducido.dart';
import 'track_tile.dart';

/// Devuelve el enlace web público equivalente a un URI de Spotify (`spotify:tipo:id`).
String? urlWebSpotifyDeUri(String uri) {
  final partes = uri.split(':');
  if (partes.length != 3 || partes[0] != 'spotify') return null;
  final tipo = partes[1];
  final id = partes[2];
  if (id.isEmpty) return null;
  const permitidos = {'track', 'playlist', 'album', 'artist', 'episode', 'show'};
  if (!permitidos.contains(tipo)) return null;
  return 'https://open.spotify.com/$tipo/$id';
}

/// Copia el enlace de un elemento al portapapeles y avisa de forma discreta.
Future<void> copiarEnlaceSpotify(BuildContext context, String uri) async {
  final enlace = urlWebSpotifyDeUri(uri);
  if (enlace == null) return;
  await Clipboard.setData(ClipboardData(text: enlace));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(
      const SnackBar(
        content: T('Enlace copiado al portapapeles'),
        duration: Duration(seconds: 2),
      ),
    );
}

/// Muestra un diálogo limpio con los créditos básicos de la pista.
Future<void> mostrarCreditosDePista(BuildContext context, Track pista) {
  final tema = Theme.of(context);
  final colores = tema.colorScheme;
  return showDialogTraducido<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const ValueKey('dialogo-creditos-pista'),
      title: const T('Créditos'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ArtImage(url: pista.artSmall, size: 48, radius: 6),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        pista.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: tema.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (pista.artists.isNotEmpty)
                        Text(
                          pista.artists,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tema.textTheme.bodySmall?.copyWith(
                            color: colores.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            T(
              'Intérprete',
              style: tema.textTheme.labelMedium?.copyWith(
                color: colores.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              pista.artists.isNotEmpty ? pista.artists : '—',
              style: tema.textTheme.bodyMedium,
            ),
            if (pista.album.isNotEmpty) ...[
              const SizedBox(height: 12),
              T(
                'Álbum',
                style: tema.textTheme.labelMedium?.copyWith(
                  color: colores.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(pista.album, style: tema.textTheme.bodyMedium),
            ],
            if (pista.durationMs > 0) ...[
              const SizedBox(height: 12),
              T(
                'Duración',
                style: tema.textTheme.labelMedium?.copyWith(
                  color: colores.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(formatMs(pista.durationMs), style: tema.textTheme.bodyMedium),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const T('Cerrar'),
        ),
      ],
    ),
  );
}

/// Abre un menú contextual flotante junto a [posicionGlobal] con las [opciones].
Future<void> mostrarMenuContextual(
  BuildContext context,
  Offset posicionGlobal,
  List<OpcionEnSitio> opciones,
) async {
  if (opciones.isEmpty) return;
  final overlayObj = Overlay.of(context).context.findRenderObject();
  if (overlayObj is! RenderBox) return;

  final tema = Theme.of(context);
  final colores = tema.colorScheme;
  final experimental = EstiloNeoFy.de(context).esExperimental;
  final local = overlayObj.globalToLocal(posicionGlobal);
  final rect = RelativeRect.fromRect(
    Rect.fromLTWH(local.dx, local.dy, 1, 1),
    Offset.zero & overlayObj.size,
  );

  final entries = <PopupMenuEntry<int>>[];
  for (var i = 0; i < opciones.length; i++) {
    final op = opciones[i];
    if (experimental && op.separadorAntes && i > 0) {
      entries.add(const PopupMenuDivider(height: 8));
    }
    entries.add(
      PopupMenuItem<int>(
        value: i,
        height: experimental ? 40 : 38,
        padding: experimental
            ? const EdgeInsets.symmetric(horizontal: 14)
            : null,
        child: experimental
            ? Row(
                children: [
                  Expanded(
                    child: T(
                      op.texto,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tema.textTheme.bodyMedium?.copyWith(
                        fontSize: 14,
                        color: op.destructiva
                            ? colores.error
                            : colores.onSurface,
                      ),
                    ),
                  ),
                  if (op.subopciones != null && op.subopciones!.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Icon(
                      Icons.chevron_right,
                      size: 16,
                      color: colores.onSurfaceVariant,
                    ),
                  ],
                ],
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    op.icono,
                    size: 18,
                    color: op.destructiva
                        ? colores.error
                        : colores.onSurfaceVariant,
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: T(
                      op.texto,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tema.textTheme.bodyMedium?.copyWith(
                        color: op.destructiva ? colores.error : null,
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  final indice = await showMenu<int>(
    context: context,
    position: rect,
    color: experimental ? const Color(0xFF282828) : null,
    surfaceTintColor: experimental ? Colors.transparent : null,
    shape: experimental
        ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(6))
        : null,
    elevation: modoRendimiento.value ? 2 : 8,
    items: entries,
  );
  if (indice == null || indice < 0 || indice >= opciones.length) return;
  final elegida = opciones[indice];
  if (elegida.subopciones != null && elegida.subopciones!.isNotEmpty) {
    if (!context.mounted) return;
    await mostrarMenuContextual(
      context,
      posicionGlobal + const Offset(12, 12),
      elegida.subopciones!,
    );
    return;
  }
  if (elegida.confirmacion == null) {
    elegida.onTap();
    return;
  }
  if (!context.mounted) return;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: T(elegida.texto),
      content: T(elegida.confirmacion!),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const T('Cancelar'),
        ),
        FilledButton(
          style: elegida.destructiva
              ? FilledButton.styleFrom(
                  backgroundColor: Theme.of(ctx).colorScheme.error,
                  foregroundColor: Theme.of(ctx).colorScheme.onError,
                )
              : null,
          onPressed: () => Navigator.of(ctx).pop(true),
          child: T(elegida.textoConfirmar ?? 'Confirmar'),
        ),
      ],
    ),
  );
  if (ok == true) elegida.onTap();
}

/// Envuelve [child] para abrir un menú contextual al hacer clic derecho.
class RegionContextual extends StatelessWidget {
  const RegionContextual({
    super.key,
    required this.opciones,
    required this.child,
    this.soloExperimental = true,
  });

  final List<OpcionEnSitio> Function() opciones;
  final Widget child;
  final bool soloExperimental;

  @override
  Widget build(BuildContext context) {
    if (soloExperimental && !EstiloNeoFy.de(context).esExperimental) {
      return child;
    }
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTapUp: (details) {
        final lista = opciones();
        if (lista.isEmpty) return;
        unawaited(mostrarMenuContextual(context, details.globalPosition, lista));
      },
      child: child,
    );
  }
}

/// Opciones contextuales estándar para una canción o episodio.
List<OpcionEnSitio> accionesContextualesDePista(
  BuildContext context, {
  required Track pista,
  required TrackActions actions,
  LikedStore? likes,
  bool incluirReproducir = true,
}) {
  final opciones = <OpcionEnSitio>[
    if (incluirReproducir && actions.onPlay != null)
      OpcionEnSitio(
        icono: Icons.play_arrow_rounded,
        texto: 'Reproducir',
        onTap: actions.onPlay!,
      ),
    if (actions.onQueue != null)
      OpcionEnSitio(
        icono: Icons.queue_music,
        texto: 'Añadir a la cola',
        onTap: actions.onQueue!,
      ),
    if (actions.onToggleLike != null ||
        (likes != null && !pista.isEpisode && pista.uri.isNotEmpty))
      () {
        final guardada = likes?.isSaved(pista.uri) == true;
        return OpcionEnSitio(
          icono: guardada ? Icons.favorite : Icons.favorite_border,
          texto: guardada
              ? 'Quitar de Canciones que te gustan'
              : 'Guardar en Canciones que te gustan',
          onTap: actions.onToggleLike ??
              () => unawaited(
                    likes!.toggle(pista.uri, pista: pista).catchError((_) {}),
                  ),
        );
      }(),
    if (actions.onAddToPlaylist != null)
      OpcionEnSitio(
        icono: Icons.playlist_add,
        texto: 'Añadir a una playlist',
        onTap: actions.onAddToPlaylist!,
      ),
    if (actions.onIrAlbum != null && pista.album.isNotEmpty)
      OpcionEnSitio(
        icono: Icons.album_outlined,
        texto: 'Ir al álbum',
        onTap: actions.onIrAlbum!,
        separadorAntes: true,
      ),
    if (actions.onIrArtista != null && pista.listaDeArtistas.isNotEmpty)
      OpcionEnSitio(
        icono: Icons.person_outline,
        texto: 'Ir al artista',
        onTap: actions.onIrArtista!,
        separadorAntes: actions.onIrAlbum == null || pista.album.isEmpty,
      ),
    if (EstiloNeoFy.de(context).esExperimental && !pista.isEpisode)
      OpcionEnSitio(
        icono: Icons.info_outline_rounded,
        texto: 'Mostrar créditos',
        onTap: () => unawaited(mostrarCreditosDePista(context, pista)),
      ),
    if (urlWebSpotifyDeUri(pista.uri) != null)
      EstiloNeoFy.de(context).esExperimental
          ? OpcionEnSitio(
              icono: Icons.share_outlined,
              texto: 'Compartir',
              onTap: () => unawaited(copiarEnlaceSpotify(context, pista.uri)),
              separadorAntes: true,
              subopciones: [
                OpcionEnSitio(
                  icono: Icons.link_rounded,
                  texto: 'Copiar enlace de la canción',
                  onTap: () =>
                      unawaited(copiarEnlaceSpotify(context, pista.uri)),
                ),
              ],
            )
          : OpcionEnSitio(
              icono: Icons.link_rounded,
              texto: 'Copiar enlace',
              onTap: () => unawaited(copiarEnlaceSpotify(context, pista.uri)),
              separadorAntes: true,
            ),
    if (actions.onRemove != null)
      OpcionEnSitio(
        icono: Icons.remove_circle_outline,
        texto: actions.textoQuitar ?? 'Quitar de esta playlist',
        onTap: actions.onRemove!,
        destructiva: true,
        separadorAntes: true,
        confirmacion: actions.textoConfirmarQuitar ??
            '¿Quitar «${pista.name}» de esta playlist?',
        textoConfirmar: 'Quitar',
      ),
  ];
  return opciones;
}

/// Opciones contextuales estándar para una playlist.
List<OpcionEnSitio> accionesContextualesDePlaylist(
  BuildContext context, {
  required Playlist playlist,
  VoidCallback? onPlay,
  VoidCallback? onAbrir,
  bool? fijada,
  VoidCallback? onToggleFijar,
  VoidCallback? onMover,
  VoidCallback? onQuitar,
}) {
  return [
    if (onPlay != null)
      OpcionEnSitio(
        icono: Icons.play_arrow_rounded,
        texto: 'Reproducir',
        onTap: onPlay,
      ),
    if (onAbrir != null)
      OpcionEnSitio(
        icono: Icons.open_in_new_rounded,
        texto: 'Abrir playlist',
        onTap: onAbrir,
      ),
    if (onToggleFijar != null)
      OpcionEnSitio(
        icono: fijada == true ? Icons.push_pin : Icons.push_pin_outlined,
        texto: fijada == true ? 'Desfijar de Biblioteca' : 'Fijar en Biblioteca',
        onTap: onToggleFijar,
      ),
    if (onMover != null)
      OpcionEnSitio(
        icono: Icons.drive_file_move_outlined,
        texto: 'Mover a carpeta...',
        onTap: onMover,
      ),
    if (urlWebSpotifyDeUri(playlist.uri) != null)
      OpcionEnSitio(
        icono: Icons.link_rounded,
        texto: 'Copiar enlace',
        onTap: () => unawaited(copiarEnlaceSpotify(context, playlist.uri)),
        separadorAntes: true,
      ),
    if (onQuitar != null)
      OpcionEnSitio(
        icono: Icons.remove_circle_outline,
        texto: 'Quitar de tu biblioteca',
        onTap: onQuitar,
        destructiva: true,
        separadorAntes: true,
        confirmacion: '¿Quitar «${playlist.name}» de tu biblioteca?',
        textoConfirmar: 'Quitar',
      ),
  ];
}

/// Opciones contextuales estándar para un álbum.
List<OpcionEnSitio> accionesContextualesDeAlbum(
  BuildContext context, {
  required Album album,
  VoidCallback? onPlay,
  VoidCallback? onAbrir,
  VoidCallback? onAbrirArtista,
  bool? fijado,
  VoidCallback? onToggleFijar,
}) {
  return [
    if (onPlay != null)
      OpcionEnSitio(
        icono: Icons.play_arrow_rounded,
        texto: 'Reproducir',
        onTap: onPlay,
      ),
    if (onAbrir != null)
      OpcionEnSitio(
        icono: Icons.album_outlined,
        texto: 'Ir al álbum',
        onTap: onAbrir,
      ),
    if (onAbrirArtista != null && album.listaDeArtistas.isNotEmpty)
      OpcionEnSitio(
        icono: Icons.person_outline,
        texto: 'Ir al artista',
        onTap: onAbrirArtista,
      ),
    if (onToggleFijar != null)
      OpcionEnSitio(
        icono: fijado == true ? Icons.push_pin : Icons.push_pin_outlined,
        texto: fijado == true ? 'Desfijar de Biblioteca' : 'Fijar en Biblioteca',
        onTap: onToggleFijar,
      ),
    if (urlWebSpotifyDeUri(album.uri) != null)
      OpcionEnSitio(
        icono: Icons.link_rounded,
        texto: 'Copiar enlace',
        onTap: () => unawaited(copiarEnlaceSpotify(context, album.uri)),
        separadorAntes: true,
      ),
  ];
}

/// Opciones contextuales estándar para un artista.
List<OpcionEnSitio> accionesContextualesDeArtista(
  BuildContext context, {
  required Artist artist,
  VoidCallback? onPlay,
  VoidCallback? onAbrir,
  bool? seguido,
  VoidCallback? onToggleSeguir,
  bool? fijado,
  VoidCallback? onToggleFijar,
}) {
  return [
    if (onPlay != null)
      OpcionEnSitio(
        icono: Icons.play_arrow_rounded,
        texto: 'Reproducir',
        onTap: onPlay,
      ),
    if (onAbrir != null)
      OpcionEnSitio(
        icono: Icons.person_outline,
        texto: 'Ir al artista',
        onTap: onAbrir,
      ),
    if (onToggleSeguir != null)
      OpcionEnSitio(
        icono: seguido == true ? Icons.favorite : Icons.favorite_border,
        texto: seguido == true ? 'Dejar de seguir' : 'Seguir',
        onTap: onToggleSeguir,
      ),
    if (onToggleFijar != null)
      OpcionEnSitio(
        icono: fijado == true ? Icons.push_pin : Icons.push_pin_outlined,
        texto: fijado == true ? 'Desfijar de Biblioteca' : 'Fijar en Biblioteca',
        onTap: onToggleFijar,
      ),
    if (urlWebSpotifyDeUri(artist.uri) != null)
      OpcionEnSitio(
        icono: Icons.link_rounded,
        texto: 'Copiar enlace',
        onTap: () => unawaited(copiarEnlaceSpotify(context, artist.uri)),
        separadorAntes: true,
      ),
  ];
}
