import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/home_store.dart';
import '../core/letras_service.dart';
import '../core/liked_store.dart';
import '../core/models.dart';
import '../core/player_state.dart';
import '../core/settings.dart';
import '../core/temas.dart';
import 'art_image.dart';
import 'transicion_portada.dart';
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
  final Map<String, Color> _cacheColores = {};
  Color? _colorAmbiental;
  String? _trackUriColor;

  @override
  void initState() {
    super.initState();
    _escucha = Listenable.merge([widget.player, modoRendimiento]);
    widget.player.addListener(_alCambiarEstadoPista);
    modoRendimiento.addListener(_alCambiarModoRendimiento);
    _actualizarColorPista(widget.player.state.track, notificar: false);
  }

  @override
  void didUpdateWidget(covariant PantallaCompletaNowPlaying oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      oldWidget.player.removeListener(_alCambiarEstadoPista);
      widget.player.addListener(_alCambiarEstadoPista);
      _escucha = Listenable.merge([widget.player, modoRendimiento]);
      _actualizarColorPista(widget.player.state.track, notificar: false);
    }
  }

  @override
  void dispose() {
    widget.player.removeListener(_alCambiarEstadoPista);
    modoRendimiento.removeListener(_alCambiarModoRendimiento);
    super.dispose();
  }

  void _alCambiarEstadoPista() {
    _actualizarColorPista(widget.player.state.track);
  }

  void _alCambiarModoRendimiento() {
    if (!mounted) return;
    if (modoRendimiento.value) {
      if (_colorAmbiental != null) {
        setState(() => _colorAmbiental = null);
      }
      return;
    }
    _trackUriColor = null;
    _actualizarColorPista(widget.player.state.track);
  }

  void _actualizarColorPista(Track? track, {bool notificar = true}) {
    final uri = track?.uri;
    if (uri == _trackUriColor) return;
    _trackUriColor = uri;
    if (track == null || modoRendimiento.value) {
      if (_colorAmbiental != null && notificar && mounted) {
        setState(() => _colorAmbiental = null);
      } else {
        _colorAmbiental = null;
      }
      return;
    }

    final url = track.artMedium ?? track.artSmall;
    final cached = url != null ? _cacheColores[url] : null;
    final siguiente = cached ?? colorFallbackParaSemilla(url ?? track.uri);
    if (notificar && mounted) {
      setState(() => _colorAmbiental = siguiente);
    } else {
      _colorAmbiental = siguiente;
    }
    if (url == null || _cacheColores.containsKey(url)) return;
    unawaited(() async {
      final extraido = await extraerColorCaratula(url);
      if (extraido == null) return;
      if (_cacheColores.length >= 32) {
        _cacheColores.remove(_cacheColores.keys.first);
      }
      _cacheColores[url] = extraido;
      if (mounted && _trackUriColor == uri && !modoRendimiento.value) {
        setState(() => _colorAmbiental = extraido);
      }
    }());
  }

  Widget _fondoAmbiente(BuildContext context, ColorScheme colores) {
    final rendimiento = modoRendimiento.value;
    final sinAnimar = rendimiento || MediaQuery.disableAnimationsOf(context);
    final acento = (!rendimiento && _colorAmbiental != null)
        ? normalizarColorAmbiental(_colorAmbiental!)
        : colores.primary;
    final superior = Color.lerp(
      const Color(0xFF12151C),
      acento,
      rendimiento ? 0.13 : 0.34,
    )!;
    final medio = Color.lerp(
      const Color(0xFF101318),
      acento,
      rendimiento ? 0.08 : 0.16,
    )!;
    const base = Color(0xFF0A0B0D);

    return AnimatedContainer(
      duration: sinAnimar ? Duration.zero : const Duration(milliseconds: 650),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [superior, medio, base],
          stops: const [0.0, 0.48, 1.0],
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
                    acento.withValues(alpha: 0.18),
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
    required bool sinAnimar,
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

    final bloque = KeyedSubtree(
      key: ValueKey('fs-info-${track.uri}'),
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

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxAncho),
      child: sinAnimar
          ? bloque
          : AnimatedSwitcher(
              duration: const Duration(milliseconds: 280),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              layoutBuilder: (actual, anteriores) => Stack(
                alignment: centrado
                    ? Alignment.center
                    : AlignmentDirectional.centerStart,
                children: [...anteriores, ?actual],
              ),
              transitionBuilder: (child, animacion) => FadeTransition(
                opacity: animacion,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.08),
                    end: Offset.zero,
                  ).animate(animacion),
                  child: child,
                ),
              ),
              child: bloque,
            ),
    );
  }

  Widget _caratulaGrande(Track track, double lado, {required bool sinAnimar}) {
    final imagen = PortadaCompartida(child: ArtImage(
      url: track.artMedium ?? track.artSmall,
      urlGrande: track.artMedium,
      size: lado,
      radius: 12,
    ));
    final Widget caratula = modoRendimiento.value
        ? imagen
        : DecoratedBox(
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

    if (sinAnimar) return caratula;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 340),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animacion) => FadeTransition(
        opacity: animacion,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.025),
            end: Offset.zero,
          ).animate(animacion),
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.94, end: 1.0).animate(animacion),
            child: child,
          ),
        ),
      ),
      child: KeyedSubtree(
        key: ValueKey('fs-art-${track.uri}'),
        child: caratula,
      ),
    );
  }

  Widget _entradaSuaveLetra({
    required bool sinAnimar,
    required Widget child,
  }) {
    if (sinAnimar) return child;
    return TweenAnimationBuilder<double>(
      key: const ValueKey('fs-letra-entrada'),
      tween: Tween(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      builder: (context, t, contenido) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset((1 - t) * 18, 0),
          child: contenido,
        ),
      ),
      child: child,
    );
  }

  Widget _escenarioCentral(BuildContext context, Track? track) {
    final sinAnimar =
        modoRendimiento.value || MediaQuery.disableAnimationsOf(context);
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
                .min(constraints.maxHeight * 0.56, constraints.maxWidth * 0.28)
                .clamp(140.0, 320.0);
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1180),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 40,
                    vertical: 12,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        flex: 5,
                        child: Align(
                          alignment: Alignment.center,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _caratulaGrande(
                                track,
                                lado,
                                sinAnimar: sinAnimar,
                              ),
                              const SizedBox(height: 20),
                              _infoPista(
                                context,
                                track,
                                centrado: false,
                                sinAnimar: sinAnimar,
                                maxAncho: math.max(280, lado + 40),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 48),
                      Expanded(
                        flex: 6,
                        child: _entradaSuaveLetra(
                          sinAnimar: sinAnimar,
                          child: LyricsView(
                            key: ValueKey('fs-letra-${track.uri}'),
                            track: track,
                            player: widget.player,
                            letrasService: widget.letrasService,
                            inmersivo: true,
                            onClose: () => setState(() => _verLetra = false),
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
                    AnimatedSwitcher(
                      duration: sinAnimar
                          ? Duration.zero
                          : const Duration(milliseconds: 280),
                      child: KeyedSubtree(
                        key: ValueKey('fs-art-compacta-${track.uri}'),
                        child: PortadaCompartida(child: ArtImage(
                          url: track.artSmall ?? track.artMedium,
                          urlGrande: track.artMedium,
                          size: 56,
                          radius: 8,
                        )),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: _infoPista(
                        context,
                        track,
                        centrado: false,
                        sinAnimar: sinAnimar,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: _entradaSuaveLetra(
                    sinAnimar: sinAnimar,
                    child: LyricsView(
                      key: ValueKey('fs-letra-compacta-${track.uri}'),
                      track: track,
                      player: widget.player,
                      letrasService: widget.letrasService,
                      inmersivo: true,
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

        final centradoWidget = Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _caratulaGrande(track, lado, sinAnimar: sinAnimar),
                const SizedBox(height: 20),
                _infoPista(
                  context,
                  track,
                  centrado: true,
                  sinAnimar: sinAnimar,
                  maxAncho: math.max(360, lado + 160),
                ),
              ],
            ),
          ),
        );

        if (sinAnimar) return centradoWidget;
        return TweenAnimationBuilder<double>(
          key: const ValueKey('fs-modo-centrado'),
          tween: Tween(begin: 0.96, end: 1.0),
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          builder: (context, s, child) => Transform.scale(
            scale: s,
            child: child,
          ),
          child: centradoWidget,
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

    final Widget? progreso = widget.player.puedeReproducir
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

    final experimental = EstiloNeoFy.de(context).esExperimental;
    final Widget? transporte = widget.player.puedeReproducir
        ? ControlesDeTransporte(
            player: widget.player,
            likes: widget.likes,
            home: widget.home,
            mostrarPunto: true,
            sobreOscuro: true,
            estiloSpotify: experimental,
            tamanoIconoSecundario: 22,
            separacion: 4,
          )
        : null;

    final Widget? volumen = widget.player.puedeReproducir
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
