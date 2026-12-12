import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../core/home_store.dart';
import '../core/librespot.dart';
import '../core/liked_store.dart';
import '../core/models.dart';
import '../core/player_state.dart';
import '../core/temas.dart';
import 'art_image.dart';
import 'botones_transporte.dart';
import 'icono_de_volumen.dart';
import 'like_button.dart';
import 'linea_de_artistas.dart';
import 'menu_contextual.dart';
import 'onda_de_progreso.dart';
import 'titulo_desplazable.dart';
import 'texto_traducido.dart';
import 'track_tile.dart';

String formatMs(int ms) {
  final total = (ms / 1000).round();
  final m = total ~/ 60;
  final s = total % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

class NowPlayingBar extends StatefulWidget {
  const NowPlayingBar({
    super.key,
    required this.player,
    required this.librespot,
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
  final ValueNotifier<double?> _dragMs = ValueNotifier(null);
  final ValueNotifier<double?> _dragVolume = ValueNotifier(null);
  late Listenable _escucha;

  bool _cuotaIgnorada = false;
  bool _mostrarTiempoRestante = false;
  bool _hoverCaratula = false;
  bool _hoverTitulo = false;
  Timer? _debounceVolumenRueda;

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
  void dispose() {
    _debounceVolumenRueda?.cancel();
    _dragMs.dispose();
    _dragVolume.dispose();
    super.dispose();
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
        final state = widget.player.state;
        final track = state.track;
        final duracion = track?.durationMs ?? 0;
        final cuota = widget.player.api.avisoDeCuota;
        if (cuota == null) _cuotaIgnorada = false;
        final status = _statusMessage(cuota);
        final sePuedeIgnorar = cuota != null && status?.mensaje == cuota;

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
                  onIgnorar: sePuedeIgnorar
                      ? () => setState(() => _cuotaIgnorada = true)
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
                            flex: experimental ? 9 : 3,
                            child: _pistaActual(context, track, 48),
                          ),
                          SizedBox(width: experimental ? 8 : 12),
                          Expanded(
                            flex: experimental ? 16 : 5,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (widget.player.isPremium)
                                  _controles(context, mostrarPunto: experimental),
                                if (widget.player.isPremium)
                                  _progreso(context, duracion),
                              ],
                            ),
                          ),
                          SizedBox(width: experimental ? 8 : 12),
                          Expanded(
                            flex: experimental ? 15 : 3,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                if (experimental && widget.onPanelDerecho != null)
                                  _BotonConPunto(
                                    activo: widget.panelDerechoAbierto,
                                    mostrarPunto: true,
                                    child: IconButton(
                                      tooltip: 'Vista de reproducción actual',
                                      isSelected: widget.panelDerechoAbierto,
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints.tightFor(
                                        width: 28,
                                        height: 28,
                                      ),
                                      iconSize: 18,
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
                                  _BotonConPunto(
                                    activo: widget.letraAbierta,
                                    mostrarPunto: experimental,
                                    child: IconButton(
                                      tooltip: 'Letra',
                                      isSelected: widget.letraAbierta,
                                      padding: experimental
                                          ? EdgeInsets.zero
                                          : null,
                                      constraints: experimental
                                          ? const BoxConstraints.tightFor(
                                              width: 28,
                                              height: 28,
                                            )
                                          : null,
                                      iconSize: experimental ? 18 : null,
                                      onPressed:
                                          widget.letraAbierta ||
                                              (track != null && !track.isEpisode)
                                          ? widget.onLetra
                                          : null,
                                      icon: const Icon(Icons.lyrics_outlined),
                                      selectedIcon: Icon(
                                        Icons.lyrics,
                                        color: theme.colorScheme.primary,
                                      ),
                                    ),
                                  ),
                                if (widget.onCola != null)
                                  _BotonConPunto(
                                    activo: widget.colaAbierta,
                                    mostrarPunto: experimental,
                                    child: IconButton(
                                      tooltip: 'Cola',
                                      isSelected: widget.colaAbierta,
                                      padding: experimental
                                          ? EdgeInsets.zero
                                          : null,
                                      constraints: experimental
                                          ? const BoxConstraints.tightFor(
                                              width: 28,
                                              height: 28,
                                            )
                                          : null,
                                      iconSize: experimental ? 18 : null,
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
                                    player: widget.player,
                                  ),
                                if (widget.player.isPremium)
                                  Flexible(
                                    child: _volume(
                                      widget.player.volumeShown,
                                      compacto: true,
                                      experimental: experimental,
                                    ),
                                  ),
                                if (experimental && widget.onPantallaCompleta != null)
                                  _BotonConPunto(
                                    activo: widget.pantallaCompletaAbierta,
                                    mostrarPunto: true,
                                    child: IconButton(
                                      tooltip: 'Pantalla completa (F11)',
                                      isSelected: widget.pantallaCompletaAbierta,
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints.tightFor(
                                        width: 28,
                                        height: 28,
                                      ),
                                      iconSize: 18,
                                      onPressed: widget.onPantallaCompleta,
                                      icon: const Icon(Icons.open_in_full_rounded),
                                      selectedIcon: Icon(
                                        Icons.close_fullscreen_rounded,
                                        color: theme.colorScheme.primary,
                                      ),
                                    ),
                                  ),
                              ],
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
                                if (widget.player.isPremium) _controles(context),
                                if (widget.player.isPremium) _progreso(context, duracion),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (widget.player.isPremium) _volume(widget.player.volumeShown),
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
                    : (a) => widget.onAbrirArtista!(_artistaConFoto(a)),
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
          onQueue: widget.player.isPremium && track.uri.isNotEmpty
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
                    _artistaConFoto(track.listaDeArtistas.first),
                  )
              : null,
        ),
      ),
      child: fila,
    );
  }

  Widget _controles(BuildContext context, {bool mostrarPunto = false}) {
    final player = widget.player;
    final state = player.state;
    final theme = Theme.of(context);

    final modoAleatorio = player.modoAleatorio;
    String shuffleTooltip;
    IconData shuffleIcon;
    Color? shuffleColor;

    switch (modoAleatorio) {
      case ModoAleatorio.apagado:
        shuffleTooltip = 'Aleatorio: Apagado';
        shuffleIcon = Icons.shuffle;
        shuffleColor = null;
        break;
      case ModoAleatorio.estandar:
        shuffleTooltip = 'Aleatorio';
        shuffleIcon = Icons.shuffle;
        shuffleColor = theme.colorScheme.primary;
        break;
      case ModoAleatorio.inteligente:
        shuffleTooltip = 'Aleatorio inteligente';
        shuffleIcon = Icons.auto_awesome;
        shuffleColor = theme.colorScheme.primary;
        break;
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _BotonConPunto(
          activo: modoAleatorio != ModoAleatorio.apagado,
          mostrarPunto: mostrarPunto,
          child: IconButton(
            tooltip: shuffleTooltip,
            icon: Icon(shuffleIcon, size: 20),
            color: shuffleColor,
            onPressed: () => player.ciclarModoAleatorio(
              likes: widget.likes,
              home: widget.home,
            ),
          ),
        ),
        BotonSaltoExpresivo(
          tooltip: 'Anterior',
          icono: Icons.skip_previous,
          direccion: -1,
          onPressed: player.previous,
        ),
        BotonPlayExpresivo(
          tooltip: state.isPlaying ? 'Pausar' : 'Reproducir',
          sonando: state.isPlaying,
          onPressed: player.togglePlay,
        ),
        BotonSaltoExpresivo(
          tooltip: 'Siguiente',
          icono: Icons.skip_next,
          direccion: 1,
          onPressed: player.next,
        ),
        _BotonConPunto(
          activo: state.repeat != 'off',
          mostrarPunto: mostrarPunto,
          child: IconButton(
            tooltip: 'Repetir',
            icon: Icon(
              state.repeat == 'track' ? Icons.repeat_one : Icons.repeat,
              size: 20,
            ),
            color: state.repeat == 'off' ? null : theme.colorScheme.primary,
            onPressed: player.cycleRepeat,
          ),
        ),
      ],
    );
  }

  Widget _progreso(BuildContext context, int durationMs) {
    final player = widget.player;
    final state = player.state;
    final tema = Theme.of(context);
    final experimental = EstiloNeoFy.de(context).esExperimental;
    final tiempo = tema.textTheme.bodySmall?.copyWith(
      color: tema.colorScheme.onSurfaceVariant,
    );
    return ValueListenableBuilder<int>(
      valueListenable: player.progressMs,
      builder: (context, progress, _) => ValueListenableBuilder<double?>(
        valueListenable: _dragMs,
        builder: (context, dragMs, _) {
          final shown = dragMs ?? progress.toDouble();
          final max = durationMs <= 0 ? 1.0 : durationMs.toDouble();
          final textoDerecho = experimental && _mostrarTiempoRestante && durationMs > 0
              ? '-${formatMs((durationMs - shown.round()).clamp(0, durationMs))}'
              : formatMs(durationMs);
          Widget duracionWidget = SizedBox(
            width: experimental ? 44 : 40,
            child: Text(textoDerecho, style: tiempo),
          );
          if (experimental) {
            duracionWidget = MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Tooltip(
                message: 'Alternar tiempo restante',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(
                    () => _mostrarTiempoRestante = !_mostrarTiempoRestante,
                  ),
                  child: duracionWidget,
                ),
              ),
            );
          }
          return Row(
            children: [
              SizedBox(
                width: 40,
                child: Text(
                  formatMs(shown.round()),
                  style: tiempo,
                  textAlign: TextAlign.right,
                ),
              ),
              Expanded(
                child: BarraDeProgreso(
                  clavePista: state.track?.uri,
                  valor: shown.clamp(0, max),
                  maximo: max,
                  enMarcha: state.isPlaying,
                  onCambio: durationMs <= 0
                      ? null
                      : (v) => _dragMs.value = v,
                  onFinDelCambio: (v) {
                    _dragMs.value = null;
                    player.seek(v.round());
                  },
                ),
              ),
              duracionWidget,
            ],
          );
        },
      ),
    );
  }

  Artist _artistaConFoto(ArtistaDePista a) {
    final conocidos = widget.home?.artistas ?? const <Artist>[];
    for (final c in conocidos) {
      if (c.id == a.id) return c;
    }
    return a.comoArtista;
  }

  Widget _volume(int percent, {bool compacto = false, bool experimental = false}) {
    final player = widget.player;
    final muteado = player.muteado;
    return ValueListenableBuilder<double?>(
      valueListenable: _dragVolume,
      builder: (context, dragVol, _) {
        final shown = dragVol ?? percent.toDouble().clamp(0, 100);
        final slider = Slider(
          value: shown,
          max: 100,
          onChanged: (v) {
            _dragVolume.value = v;
            player.previsualizarVolumen(v.round());
          },
          onChangeEnd: (v) {
            _dragVolume.value = null;
            unawaited(player.setVolume(v.round()));
          },
        );
        Widget controlVolumen = ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: experimental ? 60 : 0,
            maxWidth: experimental ? 120 : 150,
          ),
          child: SizedBox(
            width: experimental ? null : 150,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: muteado ? 'Activar sonido' : 'Silenciar',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                  icon: IconoDeVolumen(
                    volumen: shown,
                    muteado: muteado,
                    tamano: 20,
                  ),
                  onPressed: () => unawaited(player.alternarMute()),
                ),
                Expanded(
                  child: experimental
                      ? SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 3,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 5,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 10,
                            ),
                          ),
                          child: slider,
                        )
                      : slider,
                ),
                if (!compacto)
                  SizedBox(
                    width: 26,
                    child: Text(
                      '${shown.round()}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
        );
        if (experimental) {
          controlVolumen = Listener(
            onPointerSignal: (event) {
              if (event is! PointerScrollEvent) return;
              final delta = event.scrollDelta.dy != 0
                  ? event.scrollDelta.dy
                  : event.scrollDelta.dx;
              if (delta == 0) return;
              final paso = delta < 0 ? 5 : -5;
              GestureBinding.instance.pointerSignalResolver.register(
                event,
                (_) {
                  final nuevo = (player.volumeShown + paso).clamp(0, 100);
                  player.previsualizarVolumen(nuevo);
                  _debounceVolumenRueda?.cancel();
                  _debounceVolumenRueda = Timer(
                    const Duration(milliseconds: 150),
                    () => unawaited(player.setVolume(nuevo)),
                  );
                },
              );
            },
            child: controlVolumen,
          );
        }
        return controlVolumen;
      },
    );
  }

  _MensajeDeEstado? _statusMessage(String? cuota) {
    if (cuota != null && !_cuotaIgnorada) {
      return _MensajeDeEstado(cuota, traducir: true);
    }
    if (!widget.player.isPremium) {
      return const _MensajeDeEstado(
        'La reproducción en NeoFy requiere Spotify Premium.',
      );
    }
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

class _BotonConPunto extends StatelessWidget {
  const _BotonConPunto({
    required this.activo,
    required this.mostrarPunto,
    required this.child,
  });

  final bool activo;
  final bool mostrarPunto;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!mostrarPunto || !activo) return child;
    final primary = Theme.of(context).colorScheme.primary;
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          bottom: 1,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(color: primary, shape: BoxShape.circle),
              child: const SizedBox.square(dimension: 4),
            ),
          ),
        ),
      ],
    );
  }
}

class _BotonDispositivosConnect extends StatefulWidget {
  const _BotonDispositivosConnect({required this.player});

  final PlayerController player;

  @override
  State<_BotonDispositivosConnect> createState() =>
      _BotonDispositivosConnectState();
}

class _BotonDispositivosConnectState extends State<_BotonDispositivosConnect> {
  final MenuController _menu = MenuController();
  List<Device> _dispositivos = const [];
  bool _cargando = false;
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e'), duration: const Duration(seconds: 2)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    final state = widget.player.state;
    final enOtro =
        state.deviceId != null &&
        widget.player.ourDeviceId != null &&
        state.deviceId != widget.player.ourDeviceId;

    return _BotonConPunto(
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
          else if (_dispositivos.isEmpty)
            const Padding(
              padding: EdgeInsets.all(12),
              child: T('Sin dispositivos activos'),
            )
          else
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
                child: Text(
                  d.name.isEmpty ? d.id : d.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: d.isActive
                      ? TextStyle(
                          color: colores.primary,
                          fontWeight: FontWeight.w600,
                        )
                      : null,
                ),
              ),
        ],
        builder: (context, controller, _) => IconButton(
          tooltip: 'Conectar a un dispositivo',
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 28, height: 28),
          iconSize: 18,
          color: enOtro ? colores.primary : null,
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
  const _MensajeDeEstado(this.mensaje, {this.traducir = true});

  final String mensaje;
  final bool traducir;
}

bool _esAvisoDeCuota(String mensaje) => mensaje.contains('agotado la cuota');

class _StatusStrip extends StatelessWidget {
  const _StatusStrip({
    required this.message,
    required this.traducir,
    this.onIgnorar,
  });

  final String message;
  final bool traducir;
  final VoidCallback? onIgnorar;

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
