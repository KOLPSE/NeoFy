import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/home_store.dart';
import '../core/letras_service.dart';
import '../core/liked_store.dart';
import '../core/models.dart';
import '../core/player_state.dart';
import '../core/settings.dart';
import 'art_image.dart';
import 'controles_reproduccion.dart';
import 'like_button.dart';
import 'linea_de_artistas.dart';
import 'lyrics_view.dart';
import 'texto_traducido.dart';

/// Vista inmersiva a pantalla completa para el tema NeoFy Experimental.
class PantallaCompletaNowPlaying extends StatefulWidget {
  const PantallaCompletaNowPlaying({
    super.key,
    required this.player,
    this.likes,
    this.home,
    this.letrasService,
    this.contextoTitulo,
    this.onAbrirContexto,
    this.onAbrirArtista,
    this.onAbrirAlbumDePista,
    required this.onCerrar,
  });

  final PlayerController player;
  final LikedStore? likes;
  final HomeStore? home;
  final LetrasService? letrasService;
  final String? contextoTitulo;
  final VoidCallback? onAbrirContexto;
  final void Function(Artist artista)? onAbrirArtista;
  final void Function(Track track)? onAbrirAlbumDePista;
  final VoidCallback onCerrar;

  @override
  State<PantallaCompletaNowPlaying> createState() =>
      _PantallaCompletaNowPlayingState();
}

class _PantallaCompletaNowPlayingState
    extends State<PantallaCompletaNowPlaying> {
  late Listenable _escucha;

  bool _verLetra = false;
  bool _hoverTitulo = false;

  @override
  void initState() {
    super.initState();
    _escucha = Listenable.merge([widget.player, modoRendimiento]);
  }

  @override
  void didUpdateWidget(covariant PantallaCompletaNowPlaying oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      _escucha = Listenable.merge([widget.player, modoRendimiento]);
    }
  }

  Widget _fondoAmbiente(BuildContext context, ColorScheme colores) {
    final rendimiento = modoRendimiento.value;
    final primario = colores.primary;
    final medio = Color.lerp(const Color(0xFF101318), primario, rendimiento ? 0.08 : 0.14)!;
    final superior = Color.lerp(const Color(0xFF12151C), primario, rendimiento ? 0.13 : 0.24)!;
    const base = Color(0xFF0A0B0D);

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [superior, medio, base],
          stops: const [0.0, 0.45, 1.0],
        ),
      ),
      child: rendimiento
          ? const SizedBox.expand()
          : DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, -0.35),
                  radius: 0.95,
                  colors: [
                    primario.withValues(alpha: 0.16),
                    Colors.transparent,
                  ],
                ),
              ),
              child: const SizedBox.expand(),
            ),
    );
  }

  Widget _barraSuperior(BuildContext context, Track? track, ColorScheme colores) {
    final puedeLetra = track != null && !track.isEpisode;
    final contexto = widget.contextoTitulo?.trim();
    final textoContexto =
        contexto != null && contexto.isNotEmpty ? contexto : 'Reproduciendo';

    Widget origen = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.graphic_eq_rounded,
          size: 18,
          color: colores.primary,
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            textoContexto,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: Colors.white.withValues(alpha: 0.86),
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );

    if (widget.onAbrirContexto != null) {
      origen = InkWell(
        onTap: widget.onAbrirContexto,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: origen,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 20, 8),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: origen,
            ),
          ),
          const SizedBox(width: 12),
          IconButton(
            tooltip: _verLetra ? 'Ocultar letra' : 'Mostrar letra',
            isSelected: _verLetra && puedeLetra,
            onPressed: puedeLetra
                ? () => setState(() => _verLetra = !_verLetra)
                : null,
            icon: Icon(
              _verLetra && puedeLetra ? Icons.lyrics : Icons.lyrics_outlined,
            ),
            color: _verLetra && puedeLetra ? colores.primary : Colors.white70,
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'Salir de pantalla completa',
            onPressed: widget.onCerrar,
            icon: const Icon(Icons.fullscreen_exit_rounded),
            color: Colors.white,
          ),
        ],
      ),
    );
  }

  Widget _infoPista(
    BuildContext context,
    Track track, {
    required bool centrado,
    double maxAncho = 480,
  }) {
    final tema = Theme.of(context);
    final puedeAlbum = !track.isEpisode &&
        track.uri.isNotEmpty &&
        widget.onAbrirAlbumDePista != null;

    Widget titulo = Text(
      track.name,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: centrado ? TextAlign.center : TextAlign.left,
      style: tema.textTheme.headlineSmall?.copyWith(
        color: Colors.white,
        fontWeight: FontWeight.w700,
        decoration: puedeAlbum && _hoverTitulo ? TextDecoration.underline : null,
      ),
    );
    if (puedeAlbum) {
      titulo = MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hoverTitulo = true),
        onExit: (_) => setState(() => _hoverTitulo = false),
        child: GestureDetector(
          onTap: () => widget.onAbrirAlbumDePista!(track),
          child: titulo,
        ),
      );
    }

    final mostrarLike =
        widget.likes != null && !track.isEpisode && track.uri.isNotEmpty;

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxAncho),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment:
            centrado ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment:
                centrado ? MainAxisAlignment.center : MainAxisAlignment.start,
            children: [
              Flexible(child: titulo),
              if (mostrarLike) ...[
                const SizedBox(width: 8),
                LikeButton(
                  likes: widget.likes!,
                  uri: track.uri,
                  pista: track,
                  size: 24,
                  caja: 32,
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          LineaDeArtistas(
            artistas: track.listaDeArtistas,
            texto: track.artists,
            estilo: tema.textTheme.titleMedium?.copyWith(
              color: Colors.white.withValues(alpha: 0.72),
            ),
            onAbrir: widget.onAbrirArtista == null
                ? null
                : (a) => widget.onAbrirArtista!(
                      artistaConFotoDeLista(a, widget.home),
                    ),
          ),
        ],
      ),
    );
  }

  Widget _caratulaGrande(Track track, double lado) {
    final imagen = ArtImage(
      url: track.artMedium ?? track.artSmall,
      urlGrande: track.artMedium,
      size: lado,
      radius: 12,
    );
    if (modoRendimiento.value) return imagen;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.52),
            blurRadius: 32,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: imagen,
    );
  }

  Widget _escenarioCentral(BuildContext context, Track? track) {
    if (track == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.music_note_rounded,
              size: 64,
              color: Colors.white.withValues(alpha: 0.35),
            ),
            const SizedBox(height: 12),
            T(
              'Nada sonando',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                color: Colors.white70,
              ),
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final mostrarLetra = _verLetra && !track.isEpisode;
        if (mostrarLetra) {
          if (constraints.maxWidth >= 780 && constraints.maxHeight >= 300) {
            final lado = math
                .min(constraints.maxHeight * 0.58, constraints.maxWidth * 0.32)
                .clamp(120.0, 320.0);
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1180),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 8),
                  child: Row(
                    children: [
                      Flexible(
                        flex: 5,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _caratulaGrande(track, lado),
                            const SizedBox(height: 20),
                            _infoPista(
                              context,
                              track,
                              centrado: false,
                              maxAncho: math.max(260, lado + 40),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 32),
                      Expanded(
                        flex: 6,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.28),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.08),
                              ),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: LyricsView(
                              key: ValueKey('fs-letra-${track.uri}'),
                              track: track,
                              player: widget.player,
                              letrasService: widget.letrasService,
                              onClose: () => setState(() => _verLetra = false),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Column(
              children: [
                Row(
                  children: [
                    ArtImage(
                      url: track.artSmall ?? track.artMedium,
                      urlGrande: track.artMedium,
                      size: 56,
                      radius: 8,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: _infoPista(context, track, centrado: false),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: LyricsView(
                      key: ValueKey('fs-letra-compacta-${track.uri}'),
                      track: track,
                      player: widget.player,
                      letrasService: widget.letrasService,
                      onClose: () => setState(() => _verLetra = false),
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        final disponibleAlto = math.max(96.0, constraints.maxHeight - 108.0);
        final lado = math
            .min(disponibleAlto, constraints.maxWidth * 0.44)
            .clamp(96.0, 400.0);

        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _caratulaGrande(track, lado),
                const SizedBox(height: 20),
                _infoPista(
                  context,
                  track,
                  centrado: true,
                  maxAncho: math.max(360, lado + 160),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _panelControlesInferior(BuildContext context, ColorScheme colores) {
    final track = widget.player.state.track;
    final duracion = track?.durationMs ?? 0;
    final estiloTiempo = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: Colors.white70);

    final Widget? progreso = widget.player.isPremium
        ? Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 920),
              child: BarraProgresoPista(
                player: widget.player,
                durationMs: duracion,
                estiloTiempo: estiloTiempo,
                permitirTiempoRestante: true,
                anchoIzquierdo: 44,
                anchoDerecho: 48,
              ),
            ),
          )
        : null;

    final Widget? transporte = widget.player.isPremium
        ? ControlesDeTransporte(
            player: widget.player,
            likes: widget.likes,
            home: widget.home,
            mostrarPunto: true,
            sobreOscuro: true,
            tamanoIconoSecundario: 22,
            separacion: 4,
          )
        : null;

    final Widget? volumen = widget.player.isPremium
        ? ControlDeVolumen(
            player: widget.player,
            compacto: true,
            estiloCompacto: true,
            anchoMinimo: 120,
            anchoMaximo: 152,
            colorIcono: Colors.white,
            soportaRueda: true,
          )
        : null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ?progreso,
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 660) {
                return Row(
                  children: [
                    const Expanded(child: SizedBox.shrink()),
                    ?transporte,
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: volumen ?? const SizedBox.shrink(),
                      ),
                    ),
                  ],
                );
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ?transporte,
                  const SizedBox(height: 4),
                  ?volumen,
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _escucha,
      builder: (context, _) {
        final tema = Theme.of(context);
        final colores = tema.colorScheme;
        final track = widget.player.state.track;

        return Material(
          color: const Color(0xFF0A0B0D),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _fondoAmbiente(context, colores),
              SafeArea(
                child: Column(
                  children: [
                    _barraSuperior(context, track, colores),
                    Expanded(child: _escenarioCentral(context, track)),
                    _panelControlesInferior(context, colores),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
