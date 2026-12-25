import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/acceso_youtube.dart';
import '../core/app_config.dart' show kDeviceName;
import '../core/home_store.dart';
import '../core/librespot.dart';
import '../core/liked_store.dart';
import '../core/models.dart';
import '../core/player_state.dart';
import '../core/temas.dart';
import 'art_image.dart';
import 'botones_transporte.dart' show estiloBotonBarraSpotify;
import 'controles_reproduccion.dart';
import 'fila_biblioteca_spotify.dart' show textoFijoVisible;
import 'like_button.dart';
import 'linea_de_artistas.dart';
import 'menu_contextual.dart';
import 'titulo_desplazable.dart';
import 'texto_traducido.dart';
import 'track_tile.dart' show TrackActions;

export 'controles_reproduccion.dart' show formatMs;

class NowPlayingBar extends StatefulWidget {
  const NowPlayingBar({
    super.key,
    required this.player,
    required this.librespot,
    this.onRecuperarEquipo,
    this.likes,
    this.home,
    this.onAbrirArtista,
    this.onAbrirAlbumDePista,
    this.onCola,
    this.onLetra,
    this.onPanelDerecho,
    this.onPantallaCompleta,
    this.colaAbierta = false,
    this.letraAbierta = false,
    this.panelDerechoAbierto = false,
    this.pantallaCompletaAbierta = false,
  });

  final PlayerController player;
  final LibrespotManager librespot;

  /// Vuelve a poner en marcha el audio de este equipo y sigue sonando en él.
  final Future<void> Function()? onRecuperarEquipo;
  final LikedStore? likes;
  final HomeStore? home;
  final void Function(Artist artista)? onAbrirArtista;
  final void Function(Track track)? onAbrirAlbumDePista;
  final VoidCallback? onCola;
  final VoidCallback? onLetra;
  final VoidCallback? onPanelDerecho;
  final VoidCallback? onPantallaCompleta;
  final bool colaAbierta;
  final bool letraAbierta;
  final bool panelDerechoAbierto;
  final bool pantallaCompletaAbierta;

  @override
  State<NowPlayingBar> createState() => _NowPlayingBarState();
}

class _NowPlayingBarState extends State<NowPlayingBar> {
  late Listenable _escucha;

  bool _cuotaIgnorada = false;
  bool _hoverCaratula = false;
  bool _hoverTitulo = false;

  @override
  void initState() {
    super.initState();
    _escucha = Listenable.merge([widget.player, widget.librespot]);
  }

  @override
  void didUpdateWidget(covariant NowPlayingBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player ||
        oldWidget.librespot != widget.librespot) {
      _escucha = Listenable.merge([widget.player, widget.librespot]);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _escucha,
      builder: (context, _) {
        final theme = Theme.of(context);
        final estilo = EstiloNeoFy.de(context);
        final nocturno = estilo.usaInterfazNocturna;
        final experimental = estilo.esExperimental;
        final estiloBtn = estiloBotonBarraSpotify(theme.colorScheme);
        final state = widget.player.state;
        final track = state.track;
        final duracion = track?.durationMs ?? 0;
        final cuota = widget.player.api.avisoDeCuota;
        if (cuota == null) _cuotaIgnorada = false;
        final avisoFallback = widget.player.avisoModoFallback;
        final status = _statusMessage(cuota);
        final sePuedeIgnorar = (cuota != null && status?.mensaje == cuota) ||
            (avisoFallback != null && status?.mensaje == avisoFallback);

        return Material(
          color: estilo.hayCristal
              ? Colors.transparent
              : nocturno
              ? theme.colorScheme.surface
              : theme.colorScheme.surfaceContainer,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (status != null)
                _StatusStrip(
                  message: status.mensaje,
                  traducir: status.traducir,
                  enlaceYouTube: status.enlaceYouTube,
                  accesoYouTube: status.accesoYouTube,
                  onAbrirYouTube: widget.player.abrirYouTube,
                  onModoFree: status.ofrecerModoFree
                      ? widget.player.elegirModoFree
                      : null,
                  onIgnorar: sePuedeIgnorar
                      ? () {
                          if (avisoFallback != null &&
                              status.mensaje == avisoFallback) {
                            widget.player.limpiarAvisoModoFallback();
                          } else {
                            setState(() => _cuotaIgnorada = true);
                          }
                        }
                      : null,
                ),
              Padding(
                padding: nocturno
                    ? EdgeInsets.symmetric(
                        horizontal: experimental ? 14 : 20,
                        vertical: 8,
                      )
                    : const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: nocturno
                    ? Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: _pistaActual(context, track, experimental ? 56 : 48),
                          ),
                          SizedBox(width: experimental ? 8 : 12),
                          Expanded(
                            flex: experimental ? 4 : 5,
                            child: Center(
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: experimental ? 722 : 1e6,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (widget.player.puedeReproducir)
                                      ControlesDeTransporte(
                                        player: widget.player,
                                        likes: widget.likes,
                                        home: widget.home,
                                        mostrarPunto: experimental,
                                        estiloSpotify: experimental,
                                      ),
                                    if (widget.player.puedeReproducir)
                                      BarraProgresoPista(
                                        player: widget.player,
                                        durationMs: duracion,
                                        permitirTiempoRestante: experimental,
                                        anchoDerecho: experimental ? 44 : 40,
                                        estiloTiempo: experimental
                                            ? theme.textTheme.bodySmall
                                                  ?.copyWith(
                                                    fontSize: 12,
                                                    color: theme
                                                        .colorScheme
                                                        .onSurfaceVariant,
                                                  )
                                            : null,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          SizedBox(width: experimental ? 8 : 12),
                          Expanded(
                            flex: 3,
                            child: LayoutBuilder(
                              builder: (context, cons) {
                                final numIconos =
                                    (experimental &&
                                                widget.onPanelDerecho != null
                                            ? 1
                                            : 0) +
                                    (widget.onLetra != null ? 1 : 0) +
                                    (widget.onCola != null ? 1 : 0) +
                                    (experimental && widget.player.isPremium
                                        ? 1
                                        : 0) +
                                    (experimental &&
                                            widget.onPantallaCompleta != null
                                        ? 1
                                        : 0);
                                final anchoBotones =
                                    numIconos * (experimental ? 32.0 : 48.0);
                                final maxVol = experimental
                                    ? (cons.maxWidth - anchoBotones - 2.0)
                                          .clamp(52.0, 125.0)
                                    : math.min(
                                        150.0,
                                        math.max(
                                          60.0,
                                          cons.maxWidth - anchoBotones - 2.0,
                                        ),
                                      );
                                return Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    if (experimental &&
                                        widget.onPanelDerecho != null)
                                      IndicadorDePuntoActivo(
                                        activo: widget.panelDerechoAbierto,
                                        mostrarPunto: true,
                                        child: IconButton(
                                          tooltip:
                                              'Vista de reproducción actual',
                                          isSelected:
                                              widget.panelDerechoAbierto,
                                          style: estiloBtn,
                                          padding: EdgeInsets.zero,
                                          constraints:
                                              const BoxConstraints.tightFor(
                                                width: 32,
                                                height: 32,
                                              ),
                                          iconSize: 16,
                                          onPressed: widget.onPanelDerecho,
                                          icon: const Icon(
                                            Icons.featured_play_list_outlined,
                                          ),
                                          selectedIcon: Icon(
                                            Icons.featured_play_list,
                                            color: theme.colorScheme.primary,
                                          ),
                                        ),
                                      ),
                                    if (widget.onLetra != null)
                                      IndicadorDePuntoActivo(
                                        activo: widget.letraAbierta,
                                        mostrarPunto: experimental,
                                        child: IconButton(
                                          tooltip: 'Letra',
                                          isSelected: widget.letraAbierta,
                                          style: experimental ? estiloBtn : null,
                                          padding: experimental
                                              ? EdgeInsets.zero
                                              : null,
                                          constraints: experimental
                                              ? const BoxConstraints.tightFor(
                                                  width: 32,
                                                  height: 32,
                                                )
                                              : null,
                                          iconSize: experimental ? 16 : null,
                                          onPressed:
                                              widget.letraAbierta ||
                                                  (track != null &&
                                                      !track.isEpisode)
                                              ? widget.onLetra
                                              : null,
                                          icon: const Icon(
                                            Icons.lyrics_outlined,
                                          ),
                                          selectedIcon: Icon(
                                            Icons.lyrics,
                                            color: theme.colorScheme.primary,
                                          ),
                                        ),
                                      ),
                                    if (widget.onCola != null)
                                      IndicadorDePuntoActivo(
                                        activo: widget.colaAbierta,
                                        mostrarPunto: experimental,
                                        child: IconButton(
                                          tooltip: 'Cola',
                                          isSelected: widget.colaAbierta,
                                          style: experimental ? estiloBtn : null,
                                          padding: experimental
                                              ? EdgeInsets.zero
                                              : null,
                                          constraints: experimental
                                              ? const BoxConstraints.tightFor(
                                                  width: 32,
                                                  height: 32,
                                                )
                                              : null,
                                          iconSize: experimental ? 16 : null,
                                          onPressed: widget.onCola,
                                          icon: const Icon(
                                            Icons.queue_music_outlined,
                                          ),
                                          selectedIcon: Icon(
                                            Icons.queue_music,
                                            color: theme.colorScheme.primary,
                                          ),
                                        ),
                                      ),
                                    if (experimental && widget.player.isPremium)
                                      _BotonDispositivosConnect(
                                        onRecuperarEquipo:
                                            widget.onRecuperarEquipo,
                                        player: widget.player,
                                      ),
                                    if (widget.player.puedeReproducir)
                                      Flexible(
                                        child: ControlDeVolumen(
                                          player: widget.player,
                                          compacto: true,
                                          estiloCompacto: experimental,
                                          anchoMinimo: experimental
                                              ? math.min(52.0, maxVol)
                                              : 0,
                                          anchoMaximo: maxVol,
                                          soportaRueda: experimental,
                                        ),
                                      ),
                                    if (experimental &&
                                        widget.onPantallaCompleta != null)
                                      IndicadorDePuntoActivo(
                                        activo: widget.pantallaCompletaAbierta,
                                        mostrarPunto: true,
                                        child: IconButton(
                                          tooltip: 'Pantalla completa (F11)',
                                          isSelected:
                                              widget.pantallaCompletaAbierta,
                                          style: estiloBtn,
                                          padding: EdgeInsets.zero,
                                          constraints:
                                              const BoxConstraints.tightFor(
                                                width: 32,
                                                height: 32,
                                              ),
                                          iconSize: 16,
                                          onPressed: widget.onPantallaCompleta,
                                          icon: const Icon(
                                            Icons.fullscreen_rounded,
                                          ),
                                          selectedIcon: Icon(
                                            Icons.fullscreen_exit_rounded,
                                            color: theme.colorScheme.primary,
                                          ),
                                        ),
                                      ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          SizedBox(
                            width: 268,
                            child: _pistaActual(context, track, 56),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (widget.player.puedeReproducir)
                                  ControlesDeTransporte(
                                    player: widget.player,
                                    likes: widget.likes,
                                    home: widget.home,
                                  ),
                                if (widget.player.puedeReproducir)
                                  BarraProgresoPista(
                                    player: widget.player,
                                    durationMs: duracion,
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (widget.player.puedeReproducir)
                            ControlDeVolumen(player: widget.player),
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _pistaActual(BuildContext context, Track? track, double lado) {
    final theme = Theme.of(context);
    final experimental = EstiloNeoFy.de(context).esExperimental;
    final puedeAbrirAlbum =
        experimental &&
        track != null &&
        !track.isEpisode &&
        track.uri.isNotEmpty &&
        widget.onAbrirAlbumDePista != null;
    final puedeTogglePanel =
        experimental && track != null && widget.onPanelDerecho != null;

    Widget caratula = ArtImage(
      key: const ValueKey('portada-reproductor'),
      url: track?.artSmall,
      urlGrande: track?.artMedium,
      size: lado,
    );
    if (puedeTogglePanel) {
      caratula = MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hoverCaratula = true),
        onExit: (_) => setState(() => _hoverCaratula = false),
        child: Tooltip(
          message: widget.panelDerechoAbierto
              ? 'Ocultar Reproducción Actual'
              : 'Mostrar Reproducción Actual',
          child: GestureDetector(
            onTap: widget.onPanelDerecho,
            child: Stack(
              children: [
                caratula,
                if (_hoverCaratula)
                  Positioned(
                    top: 3,
                    right: 3,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.72),
                        shape: BoxShape.circle,
                      ),
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: Icon(
                          widget.panelDerechoAbierto
                              ? Icons.keyboard_arrow_down_rounded
                              : Icons.keyboard_arrow_up_rounded,
                          size: 16,
                          color: Colors.white,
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

    Widget tituloWidget = track == null
        ? T(
            'Nada sonando',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          )
        : TituloDesplazable(
            texto: track.name,
            estilo: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              decoration:
                  puedeAbrirAlbum && _hoverTitulo ? TextDecoration.underline : null,
            ),
          );
    if (puedeAbrirAlbum) {
      tituloWidget = MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hoverTitulo = true),
        onExit: (_) => setState(() => _hoverTitulo = false),
        child: GestureDetector(
          onTap: () => widget.onAbrirAlbumDePista!(track),
          child: tituloWidget,
        ),
      );
    }

    final fila = Row(
      children: [
        caratula,
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: tituloWidget),
                  if (widget.likes != null &&
                      track != null &&
                      !track.isEpisode &&
                      track.uri.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    LikeButton(
                      likes: widget.likes!,
                      uri: track.uri,
                      pista: track,
                      size: 20,
                      caja: 24,
                    ),
                  ],
                ],
              ),
              LineaDeArtistas(
                artistas: track?.listaDeArtistas ?? const [],
                texto: track?.artists ?? '',
                estilo: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                onAbrir: widget.onAbrirArtista == null
                    ? null
                    : (a) => widget.onAbrirArtista!(
                          artistaConFotoDeLista(a, widget.home),
                        ),
              ),
            ],
          ),
        ),
      ],
    );
    if (track == null) return fila;
    return RegionContextual(
      opciones: () => accionesContextualesDePista(
        context,
        pista: track,
        likes: widget.likes,
        incluirReproducir: false,
        actions: TrackActions(
          onQueue: widget.player.puedeReproducir && track.uri.isNotEmpty
              ? () {
                  unawaited(widget.player.addToQueue(track.uri));
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context)
                    ..clearSnackBars()
                    ..showSnackBar(
                      const SnackBar(
                        content: T('Añadida a la cola'),
                        duration: Duration(seconds: 2),
                      ),
                    );
                }
              : null,
          onIrAlbum: puedeAbrirAlbum
              ? () => widget.onAbrirAlbumDePista!(track)
              : null,
          onIrArtista: widget.onAbrirArtista != null &&
                  track.listaDeArtistas.isNotEmpty
              ? () => widget.onAbrirArtista!(
                    artistaConFotoDeLista(
                      track.listaDeArtistas.first,
                      widget.home,
                    ),
                  )
              : null,
        ),
      ),
      child: fila,
    );
  }

  _MensajeDeEstado? _statusMessage(String? cuota) {
    final acceso = widget.player.accesoYouTube;
    final pista = widget.player.state.track;
    if (acceso != null && pista != null) {
      if (widget.player.youtubeEnLaApp) {
        return _MensajeDeEstado(acceso.mensaje, accesoYouTube: acceso);
      }
      return _MensajeDeEstado(
        '${acceso.mensaje} La sesión solo se usa en el navegador.',
        enlaceYouTube: AccesoYouTube.enlace(pista),
      );
    }
    if (widget.player.puedeElegirModoFree && widget.librespot.falloAlConectar) {
      return const _MensajeDeEstado(
        'No se pudo iniciar Spotify Connect. Este servicio requiere Premium.',
        ofrecerModoFree: true,
      );
    }
    if (cuota != null && !_cuotaIgnorada) {
      return _MensajeDeEstado(cuota, traducir: true);
    }
    final avisoFallback = widget.player.avisoModoFallback;
    if (avisoFallback != null) {
      return _MensajeDeEstado(avisoFallback, traducir: true);
    }
    if (!widget.player.puedeReproducir) {
      return const _MensajeDeEstado(
        'La reproducción en NeoFy requiere Spotify Premium.',
      );
    }
    if (widget.player.enModoFallback) {
      final err = widget.player.lastError;
      if (err != null && !_esAvisoDeCuota(err)) {
        return _MensajeDeEstado(err, traducir: false);
      }
      return null;
    }
    if (!widget.player.isPremium) return null;
    if (widget.librespot.status == LibrespotStatus.failed) {
      final err = widget.librespot.lastError;
      if (err != null) return _MensajeDeEstado(err, traducir: false);
      return const _MensajeDeEstado('El reproductor no arrancó.');
    }
    if (widget.player.ourDeviceId == null) {
      return const _MensajeDeEstado('Buscando el reproductor local…');
    }
    final err = widget.player.lastError;
    if (err != null && !_esAvisoDeCuota(err)) {
      return _MensajeDeEstado(err, traducir: false);
    }
    return null;
  }
}

class _BotonDispositivosConnect extends StatefulWidget {
  const _BotonDispositivosConnect({required this.player, this.onRecuperarEquipo});

  final PlayerController player;
  final Future<void> Function()? onRecuperarEquipo;

  @override
  State<_BotonDispositivosConnect> createState() =>
      _BotonDispositivosConnectState();
}

class _BotonDispositivosConnectState extends State<_BotonDispositivosConnect> {
  final MenuController _menu = MenuController();
  List<Device> _dispositivos = const [];
  bool _cargando = false;
  bool _recuperando = false;
  String? _error;

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final lista = await widget.player.api.devices();
      if (!mounted) return;
      setState(() {
        _dispositivos = lista;
        _cargando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _cargando = false;
      });
    }
  }

  /// El equipo no está en la lista de Spotify (se cortó la red, se cerró el
  /// proceso): se arranca de nuevo y la música sigue aquí.
  Future<void> _usarEsteEquipo() async {
    setState(() => _recuperando = true);
    try {
      await widget.onRecuperarEquipo?.call();
      if (!mounted) return;
      await _cargar();
      if (!mounted || _hayEsteEquipo) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: T('No se pudo conectar este equipo. Comprueba la conexión.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _recuperando = false);
    }
  }

  bool get _hayEsteEquipo => _dispositivos.any((d) => d.name == kDeviceName);

  Future<void> _transferir(Device d) async {
    _menu.close();
    try {
      await widget.player.api.transfer(
        d.id,
        play: widget.player.state.isPlaying,
      );
      if (!mounted) return;
      await _cargar();
    } catch (e) {
      if (!mounted) return;
      // Spotify lo lista todavía, pero ya no responde.
      if (d.name == kDeviceName && widget.onRecuperarEquipo != null) {
        return _usarEsteEquipo();
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e'), duration: const Duration(seconds: 2)),
      );
    }
  }

  Widget _nombre(Device d, ColorScheme colores) {
    final estilo = d.isActive
        ? TextStyle(color: colores.primary, fontWeight: FontWeight.w600)
        : null;
    if (d.name == kDeviceName) return T('Este equipo', style: estilo);
    return Text(
      d.name.isEmpty ? d.id : d.name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: estilo,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    final state = widget.player.state;
    final enOtro =
        state.deviceId != null &&
        widget.player.ourDeviceId != null &&
        state.deviceId != widget.player.ourDeviceId;

    return IndicadorDePuntoActivo(
      activo: enOtro,
      mostrarPunto: true,
      child: MenuAnchor(
        controller: _menu,
        style: MenuStyle(
          minimumSize: const WidgetStatePropertyAll(Size(240, 0)),
          maximumSize: const WidgetStatePropertyAll(Size(280, 320)),
          padding: const WidgetStatePropertyAll(EdgeInsets.all(8)),
          backgroundColor: WidgetStatePropertyAll(colores.surfaceContainerHigh),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: colores.outlineVariant),
            ),
          ),
        ),
        menuChildren: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 4, 6),
            child: Row(
              children: [
                Icon(Icons.devices_rounded, size: 16, color: colores.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: T(
                    'Dispositivos disponibles',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Actualizar',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 26,
                    height: 26,
                  ),
                  icon: const Icon(Icons.refresh, size: 16),
                  onPressed: _cargando ? null : () => unawaited(_cargar()),
                ),
              ],
            ),
          ),
          const Divider(height: 6),
          if (_cargando)
            const Padding(
              padding: EdgeInsets.all(14),
              child: Row(
                children: [
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 10),
                  Expanded(child: T('Buscando dispositivos…')),
                ],
              ),
            )
          else if (_error != null)
            Padding(
              padding: const EdgeInsets.all(10),
              child: Text(
                _error!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colores.error,
                ),
              ),
            )
          else ...[
            // Este equipo se puede elegir siempre, aunque Spotify no lo vea.
            if (!_hayEsteEquipo && widget.onRecuperarEquipo != null)
              MenuItemButton(
                closeOnActivate: false,
                leadingIcon: _recuperando
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.computer_rounded, size: 18),
                onPressed: _recuperando
                    ? null
                    : () => unawaited(_usarEsteEquipo()),
                child: T(_recuperando ? 'Conectando este equipo…' : 'Este equipo'),
              ),
            for (final d in _dispositivos)
              MenuItemButton(
                leadingIcon: Icon(
                  d.isActive
                      ? Icons.volume_up_rounded
                      : Icons.computer_rounded,
                  size: 18,
                  color: d.isActive ? colores.primary : null,
                ),
                trailingIcon: d.isActive
                    ? T(
                        'Activo',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: colores.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      )
                    : null,
                onPressed: d.isActive ? null : () => unawaited(_transferir(d)),
                child: _nombre(d, colores),
              ),
          ],
        ],
        builder: (context, controller, _) => IconButton(
          tooltip: 'Conectar a un dispositivo',
          style: estiloBotonBarraSpotify(colores).copyWith(
            foregroundColor: enOtro
                ? WidgetStatePropertyAll(colores.primary)
                : null,
          ),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 32, height: 32),
          iconSize: 16,
          icon: const Icon(Icons.speaker_group_outlined),
          onPressed: () {
            if (controller.isOpen) {
              controller.close();
            } else {
              controller.open();
              unawaited(_cargar());
            }
          },
        ),
      ),
    );
  }
}

class _MensajeDeEstado {
  const _MensajeDeEstado(
    this.mensaje, {
    this.traducir = true,
    this.enlaceYouTube,
    this.accesoYouTube,
    this.ofrecerModoFree = false,
  });

  final bool ofrecerModoFree;

  /// Lo que falta por hacer en la ventana de YouTube de NeoFy.
  final AccesoYouTube? accesoYouTube;
  final Uri? enlaceYouTube;

  final String mensaje;
  final bool traducir;
}

bool _esAvisoDeCuota(String mensaje) => mensaje.contains('agotado la cuota');

class _StatusStrip extends StatelessWidget {
  const _StatusStrip({
    required this.message,
    required this.traducir,
    this.onIgnorar,
    this.onModoFree,
    this.enlaceYouTube,
    this.accesoYouTube,
    this.onAbrirYouTube,
  });

  final String message;
  final bool traducir;
  final VoidCallback? onIgnorar;
  final VoidCallback? onModoFree;
  final Uri? enlaceYouTube;
  final AccesoYouTube? accesoYouTube;
  final Future<bool> Function()? onAbrirYouTube;

  Future<void> _abrirVentanaYouTube(BuildContext context) async {
    if (await onAbrirYouTube?.call() ?? false) return;
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: T('No se pudo abrir la ventana de YouTube.')),
    );
  }

  Future<void> _abrirYouTube(BuildContext context, Uri enlace) async {
    try {
      if (await launchUrl(enlace, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // El sistema puede no tener un navegador predeterminado.
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: T(
          'No se pudo abrir el navegador. Entra en youtube.com para iniciar sesión.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final estilo = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onErrorContainer);
    final texto = traducir
        ? T(message,
            style: estilo, maxLines: 2, overflow: TextOverflow.ellipsis)
        : Text(message,
            style: estilo, maxLines: 2, overflow: TextOverflow.ellipsis);
    return Container(
      width: double.infinity,
      color: theme.colorScheme.errorContainer,
      padding: EdgeInsets.fromLTRB(16, 2, onIgnorar == null ? 16 : 4, 2),
      child: Row(
        children: [
          Expanded(child: texto),
          if (onModoFree != null)
            TextButton(
              onPressed: onModoFree,
              style: TextButton.styleFrom(
                foregroundColor: theme.colorScheme.onErrorContainer,
                visualDensity: VisualDensity.compact,
              ),
              child: const T('Usar modo Free'),
            ),
          if (accesoYouTube case final acceso?)
            TextButton(
              onPressed: () => _abrirVentanaYouTube(context),
              style: TextButton.styleFrom(
                foregroundColor: theme.colorScheme.onErrorContainer,
                visualDensity: VisualDensity.compact,
              ),
              child: T(switch (acceso) {
                AccesoYouTube.verificacion ||
                AccesoYouTube.inicioSesion =>
                  'Iniciar sesión en YouTube',
                _ => 'Abrir YouTube',
              }),
            ),
          if (enlaceYouTube case final enlace?)
            Tooltip(
              message: textoFijoVisible(
                context,
                'Iniciar sesión y buscar esta canción en el navegador',
              ),
              child: TextButton.icon(
                onPressed: () => _abrirYouTube(context, enlace),
                style: TextButton.styleFrom(
                  foregroundColor: theme.colorScheme.onErrorContainer,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const T('Iniciar sesión en YouTube'),
              ),
            ),
          if (onIgnorar != null)
            IconButton(
              tooltip: 'Ignorar',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 28, height: 28),
              icon: Icon(
                Icons.close,
                size: 16,
                color: theme.colorScheme.onErrorContainer,
              ),
              onPressed: onIgnorar,
            ),
        ],
      ),
    );
  }
}
