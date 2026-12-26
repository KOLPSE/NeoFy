import 'package:flutter/material.dart';

import '../core/traductor.dart';
import '../core/temas.dart';

/// Texto fijo de la interfaz en el idioma de Ajustes, al momento (las frases
/// del diccionario no esperan a la red).
String textoFijoVisible(BuildContext context, String espanol) =>
    TraductorScope.of(context).cacheUi(espanol) ?? espanol;

/// Une el tipo («Playlist», «Álbum», «Artista») con un dato («Neo FM»,
/// «312 canciones») con el separador de viñeta que usa Spotify: `Playlist • Neo FM`.
///
/// El tipo y los recuentos se traducen al idioma de Ajustes; los nombres
/// propios (propietario, artistas) se dejan como llegan.
String unirTipoYDato(
  BuildContext context,
  String tipo, {
  String dato = '',
  bool traducirDato = false,
}) {
  final traductor = TraductorScope.of(context);
  final tipoVisible = traductor.cacheUi(tipo) ?? tipo;
  if (dato.isEmpty) return tipoVisible;
  final datoVisible = traducirDato ? (traductor.cacheUi(dato) ?? dato) : dato;
  return '$tipoVisible • $datoVisible';
}

/// Fila de la biblioteca lateral del tema Experimental: 64 px de alto,
/// portada de 48, título de 16 px y subtítulo de 14 px en gris, sin botones
/// siempre visibles (las acciones salen con clic derecho).
class FilaBibliotecaSpotify extends StatefulWidget {
  const FilaBibliotecaSpotify({
    super.key,
    required this.portada,
    required this.titulo,
    required this.subtitulo,
    required this.onTap,
    this.sonando = false,
    this.seleccionada = false,
    this.fijada = false,
    this.mostrarAltavoz = false,
    this.derecha,
  });

  /// Construye la portada de 48 px; recibe si el puntero está encima para que
  /// pueda enseñar el botón de reproducir.
  final Widget Function(bool encima) portada;
  final String titulo;

  /// Texto ya compuesto y traducido (ver [unirTipoYDato]).
  final String subtitulo;
  final VoidCallback onTap;

  /// El contexto de esta fila es el que suena: título verde.
  final bool sonando;
  final bool seleccionada;
  final bool fijada;

  /// Altavoz verde a la derecha mientras el contexto suena.
  final bool mostrarAltavoz;

  /// Indicador opcional a la derecha (p. ej. flecha de plegado en carpetas).
  final Widget? derecha;

  @override
  State<FilaBibliotecaSpotify> createState() => _FilaBibliotecaSpotifyState();
}

class _FilaBibliotecaSpotifyState extends State<FilaBibliotecaSpotify> {
  bool _encima = false;

  @override
  Widget build(BuildContext context) {
    final densa = EstiloNeoFy.de(context).densidadCompacta;
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    final fondo = widget.seleccionada
        ? colores.onSurface.withValues(alpha: 0.10)
        : _encima
        ? colores.onSurface.withValues(alpha: 0.07)
        : Colors.transparent;
    final estiloTitulo = (tema.textTheme.bodyLarge ?? const TextStyle())
        .copyWith(
          fontSize: densa ? 14 : 16,
          height: 1.25,
          fontWeight: FontWeight.w400,
          color: widget.sonando ? colores.primary : colores.onSurface,
        );
    final estiloSubtitulo = (tema.textTheme.bodyMedium ?? const TextStyle())
        .copyWith(
          fontSize: densa ? 12 : 14,
          height: 1.3,
          fontWeight: FontWeight.w400,
          color: colores.onSurfaceVariant,
        );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: MouseRegion(
        onEnter: (_) => setState(() => _encima = true),
        onExit: (_) => setState(() => _encima = false),
        child: Semantics(
          button: true,
          selected: widget.seleccionada,
          child: Material(
            color: fondo,
            borderRadius: BorderRadius.circular(4),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              mouseCursor: WidgetStateMouseCursor.clickable,
              onTap: widget.onTap,
              hoverColor: Colors.transparent,
              highlightColor: Colors.transparent,
              splashColor: Colors.transparent,
              focusColor: colores.onSurface.withValues(alpha: 0.10),
              child: SizedBox(
                height: densa ? 52 : 64,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8, vertical: densa ? 4 : 8),
                  child: Row(
                    children: [
                      widget.portada(_encima),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.titulo,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: estiloTitulo,
                            ),
                            Row(
                              children: [
                                if (widget.fijada) ...[
                                  Icon(
                                    Icons.push_pin,
                                    size: 13,
                                    color: colores.primary,
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Expanded(
                                  child: Text(
                                    widget.subtitulo,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: estiloSubtitulo,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (widget.derecha != null) widget.derecha!,
                      if (widget.mostrarAltavoz)
                        Padding(
                          padding: const EdgeInsets.only(left: 8, right: 4),
                          child: Icon(
                            Icons.volume_up,
                            size: 16,
                            color: colores.primary,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
