import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../core/home_store.dart';
import '../core/liked_store.dart';
import '../core/models.dart';
import '../core/player_state.dart';
import 'botones_transporte.dart';
import 'icono_de_volumen.dart';
import 'onda_de_progreso.dart';
import 'paneles_neofy.dart';

String formatMs(int ms) {
  final total = (ms / 1000).round();
  final h = total ~/ 3600;
  final m = total ~/ 60 % 60;
  final s = (total % 60).toString().padLeft(2, '0');
  return h == 0 ? '$m:$s' : '$h:${m.toString().padLeft(2, '0')}:$s';
}

/// Flecha circular con los segundos que salta. Material no trae la de 15.
class IconoDeSalto extends StatelessWidget {
  const IconoDeSalto({super.key, required this.segundos, this.tamano = 24});

  /// Negativo hacia atrás.
  final int segundos;
  final double tamano;

  @override
  Widget build(BuildContext context) {
    final color = IconTheme.of(context).color;
    return SizedBox.square(
      dimension: tamano,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Transform.flip(
            flipX: segundos > 0,
            child: Icon(Icons.replay, size: tamano, color: color),
          ),
          Padding(
            padding: EdgeInsets.only(top: tamano * 0.16),
            child: Text(
              '${segundos.abs()}',
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontSize: tamano * 0.34,
                height: 1,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

const int kSaltoAtras = 15;
const int kSaltoAdelante = 30;
const List<double> kVelocidadesDePodcast = [0.8, 1, 1.2, 1.5, 1.7, 2];

String etiquetaDeVelocidad(double v) =>
    '${v == v.roundToDouble() ? v.round() : '$v'.replaceAll('.', ',')}×';

/// Velocidad de los episodios. Ocupa el sitio del aleatorio, que en un
/// pódcast no pinta nada.
class BotonDeVelocidad extends StatelessWidget {
  const BotonDeVelocidad({
    super.key,
    required this.player,
    this.ancho = 40,
    this.color,
  });

  final PlayerController player;
  final double ancho;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final actual = player.velocidad;
    final cambiada = actual != 1;
    return Builder(
      builder: (boton) => Tooltip(
        message: 'Velocidad',
        child: SizedBox(
          width: ancho,
          height: ancho,
          child: TextButton(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
              foregroundColor: cambiada
                  ? esquema.primary
                  : color ?? esquema.onSurfaceVariant,
              textStyle: TextStyle(
                fontSize: ancho < 40 ? 12 : 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            onPressed: () async {
              final v = await mostrarMenuNeoFy<double>(
                context,
                ancla: rectGlobalDe(boton),
                ancho: 130,
                entradas: [
                  for (final v in kVelocidadesDePodcast)
                    EntradaMenuNeoFy(
                      valor: v,
                      texto: etiquetaDeVelocidad(v),
                      marcada: v == actual,
                      traducir: false,
                    ),
                ],
              );
              if (v != null) await player.cambiarVelocidad(v);
            },
            child: Text(etiquetaDeVelocidad(actual), maxLines: 1),
          ),
        ),
      ),
    );
  }
}

Artist artistaConFotoDeLista(ArtistaDePista a, HomeStore? home) {
  final conocidos = home?.artistas ?? const <Artist>[];
  for (final c in conocidos) {
    if (c.id == a.id) return c;
  }
  return a.comoArtista;
}

class IndicadorDePuntoActivo extends StatelessWidget {
  const IndicadorDePuntoActivo({
    super.key,
    required this.activo,
    required this.mostrarPunto,
    required this.child,
    this.bottom = 1,
  });

  final bool activo;
  final bool mostrarPunto;
  final Widget child;
  final double bottom;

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
          bottom: bottom,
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

class ControlesDeTransporte extends StatelessWidget {
  const ControlesDeTransporte({
    super.key,
    required this.player,
    this.likes,
    this.home,
    this.mostrarPunto = false,
    this.sobreOscuro = false,
    this.tamanoIconoSecundario = 20,
    this.separacion = 0,
    this.estiloSpotify = false,
  });

  final PlayerController player;
  final LikedStore? likes;
  final HomeStore? home;
  final bool mostrarPunto;
  final bool sobreOscuro;
  final double tamanoIconoSecundario;
  final double separacion;

  /// Botones de 32 px con iconos de 16 px y play blanco, como el cliente de
  /// escritorio de Spotify. Solo lo pide el tema Experimental.
  final bool estiloSpotify;

  @override
  Widget build(BuildContext context) {
    final state = player.state;
    final theme = Theme.of(context);
    final colorInactivo = sobreOscuro ? Colors.white70 : null;
    if (estiloSpotify) return _construirSpotify(context);

    final modoAleatorio = player.modoAleatorio;
    final String shuffleTooltip;
    final IconData shuffleIcon;
    final Color? shuffleColor;
    switch (modoAleatorio) {
      case ModoAleatorio.apagado:
        shuffleTooltip = 'Aleatorio: Apagado';
        shuffleIcon = Icons.shuffle;
        shuffleColor = colorInactivo;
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
        if (player.puedeCambiarVelocidad)
          BotonDeVelocidad(player: player, color: colorInactivo)
        else
        IndicadorDePuntoActivo(
          activo: modoAleatorio != ModoAleatorio.apagado,
          mostrarPunto: mostrarPunto,
          child: IconButton(
            tooltip: shuffleTooltip,
            icon: Icon(shuffleIcon, size: tamanoIconoSecundario),
            color: shuffleColor,
            onPressed: () => unawaited(
              player.ciclarModoAleatorio(likes: likes, home: home),
            ),
          ),
        ),
        if (separacion > 0) SizedBox(width: separacion),
        _salto(-1),
        if (separacion > 0) SizedBox(width: separacion * 2),
        BotonPlayExpresivo(
          tooltip: state.isPlaying ? 'Pausar' : 'Reproducir',
          sonando: state.isPlaying,
          onPressed: () => unawaited(player.togglePlay()),
        ),
        if (separacion > 0) SizedBox(width: separacion * 2),
        _salto(1),
        if (separacion > 0) SizedBox(width: separacion),
        IndicadorDePuntoActivo(
          activo: state.repeat != 'off',
          mostrarPunto: mostrarPunto,
          child: IconButton(
            tooltip: 'Repetir',
            icon: Icon(
              state.repeat == 'track' ? Icons.repeat_one : Icons.repeat,
              size: tamanoIconoSecundario,
            ),
            color: state.repeat == 'off'
                ? colorInactivo
                : theme.colorScheme.primary,
            onPressed: () => unawaited(player.cycleRepeat()),
          ),
        ),
      ],
    );
  }
}

extension on ControlesDeTransporte {
  /// Anterior y siguiente; en un episodio, 15 segundos atrás y 30 adelante.
  Widget _salto(int direccion) {
    final atras = direccion < 0;
    if (!(player.state.track?.isEpisode ?? false)) {
      return BotonSaltoExpresivo(
        tooltip: atras ? 'Anterior' : 'Siguiente',
        icono: atras ? Icons.skip_previous : Icons.skip_next,
        direccion: direccion.toDouble(),
        estiloSpotify: estiloSpotify,
        onPressed: () =>
            unawaited(atras ? player.previous() : player.next()),
      );
    }
    final segundos = atras ? -kSaltoAtras : kSaltoAdelante;
    return BotonSaltoExpresivo(
      tooltip: atras ? 'Atrasar 15 segundos' : 'Adelantar 30 segundos',
      icono: atras ? Icons.replay : Icons.forward,
      dibujo: IconoDeSalto(
        segundos: segundos,
        tamano: estiloSpotify ? 22 : 26,
      ),
      direccion: direccion.toDouble(),
      estiloSpotify: estiloSpotify,
      onPressed: () => unawaited(player.saltar(Duration(seconds: segundos))),
    );
  }

  Widget _construirSpotify(BuildContext context) {
    final state = player.state;
    final esquema = Theme.of(context).colorScheme;
    final modoAleatorio = player.modoAleatorio;
    final aleatorioActivo = modoAleatorio != ModoAleatorio.apagado;
    final repetirActivo = state.repeat != 'off';
    final estiloBase = estiloBotonBarraSpotify(esquema);

    ButtonStyle estiloToggle(bool activo) => activo
        ? estiloBase.copyWith(
            foregroundColor: WidgetStatePropertyAll(esquema.primary),
          )
        : estiloBase;

    const hueco = SizedBox(width: 8);
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (player.puedeCambiarVelocidad)
          BotonDeVelocidad(player: player, ancho: 32)
        else
        IndicadorDePuntoActivo(
          activo: aleatorioActivo,
          mostrarPunto: true,
          bottom: 0,
          child: IconButton(
            tooltip: switch (modoAleatorio) {
              ModoAleatorio.apagado => 'Aleatorio: Apagado',
              ModoAleatorio.estandar => 'Aleatorio',
              ModoAleatorio.inteligente => 'Aleatorio inteligente',
            },
            style: estiloToggle(aleatorioActivo),
            constraints: const BoxConstraints.tightFor(width: 32, height: 32),
            padding: EdgeInsets.zero,
            iconSize: 16,
            icon: Icon(
              modoAleatorio == ModoAleatorio.inteligente
                  ? Icons.auto_awesome
                  : Icons.shuffle,
            ),
            onPressed: () => unawaited(
              player.ciclarModoAleatorio(likes: likes, home: home),
            ),
          ),
        ),
        hueco,
        _salto(-1),
        hueco,
        BotonPlayExpresivo(
          tooltip: state.isPlaying ? 'Pausar' : 'Reproducir',
          sonando: state.isPlaying,
          estiloSpotify: true,
          onPressed: () => unawaited(player.togglePlay()),
        ),
        hueco,
        _salto(1),
        hueco,
        IndicadorDePuntoActivo(
          activo: repetirActivo,
          mostrarPunto: true,
          bottom: 0,
          child: IconButton(
            tooltip: 'Repetir',
            style: estiloToggle(repetirActivo),
            constraints: const BoxConstraints.tightFor(width: 32, height: 32),
            padding: EdgeInsets.zero,
            iconSize: 16,
            icon: Icon(
              state.repeat == 'track' ? Icons.repeat_one : Icons.repeat,
            ),
            onPressed: () => unawaited(player.cycleRepeat()),
          ),
        ),
      ],
    );
  }
}

class BarraProgresoPista extends StatefulWidget {
  const BarraProgresoPista({
    super.key,
    required this.player,
    required this.durationMs,
    this.estiloTiempo,
    this.permitirTiempoRestante = false,
    this.anchoIzquierdo = 40,
    this.anchoDerecho = 40,
  });

  final PlayerController player;
  final int durationMs;
  final TextStyle? estiloTiempo;
  final bool permitirTiempoRestante;
  final double anchoIzquierdo;
  final double anchoDerecho;

  @override
  State<BarraProgresoPista> createState() => _BarraProgresoPistaState();
}

class _BarraProgresoPistaState extends State<BarraProgresoPista> {
  final ValueNotifier<double?> _dragMs = ValueNotifier(null);
  bool _mostrarTiempoRestante = false;

  @override
  void dispose() {
    _dragMs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final tiempo =
        widget.estiloTiempo ??
        tema.textTheme.bodySmall?.copyWith(
          color: tema.colorScheme.onSurfaceVariant,
        );
    final durationMs = widget.durationMs;
    // «1:23:45» no cabe donde cabe «3:45».
    final conHoras = durationMs >= 3600000 ? 18.0 : 0.0;

    return ValueListenableBuilder<int>(
      valueListenable: widget.player.progressMs,
      builder: (context, progress, _) => ValueListenableBuilder<double?>(
        valueListenable: _dragMs,
        builder: (context, dragMs, _) {
          final shown = dragMs ?? progress.toDouble();
          final max = durationMs <= 0 ? 1.0 : durationMs.toDouble();
          final textoDerecho =
              widget.permitirTiempoRestante &&
                  _mostrarTiempoRestante &&
                  durationMs > 0
              ? '-${formatMs((durationMs - shown.round()).clamp(0, durationMs))}'
              : formatMs(durationMs);

          Widget duracionWidget = SizedBox(
            width: widget.anchoDerecho + conHoras,
            child: Text(textoDerecho, style: tiempo),
          );
          if (widget.permitirTiempoRestante) {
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
                width: widget.anchoIzquierdo + conHoras,
                child: Text(
                  formatMs(shown.round()),
                  style: tiempo,
                  textAlign: TextAlign.right,
                ),
              ),
              Expanded(
                child: BarraDeProgreso(
                  clavePista: widget.player.state.track?.uri,
                  valor: shown.clamp(0, max),
                  maximo: max,
                  enMarcha: widget.player.state.isPlaying,
                  onCambio: durationMs <= 0 ? null : (v) => _dragMs.value = v,
                  onFinDelCambio: (v) {
                    _dragMs.value = null;
                    unawaited(widget.player.seek(v.round()));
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
}

class ControlDeVolumen extends StatefulWidget {
  const ControlDeVolumen({
    super.key,
    required this.player,
    this.compacto = false,
    this.estiloCompacto = false,
    this.anchoMinimo = 0,
    this.anchoMaximo = 150,
    this.colorIcono,
    this.soportaRueda = false,
  });

  final PlayerController player;
  final bool compacto;
  final bool estiloCompacto;
  final double anchoMinimo;
  final double anchoMaximo;
  final Color? colorIcono;
  final bool soportaRueda;

  @override
  State<ControlDeVolumen> createState() => _ControlDeVolumenState();
}

class _ControlDeVolumenState extends State<ControlDeVolumen> {
  final ValueNotifier<double?> _dragVolume = ValueNotifier(null);
  Timer? _debounceVolumenRueda;
  bool _encima = false;

  @override
  void dispose() {
    _debounceVolumenRueda?.cancel();
    _dragVolume.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    final muteado = player.muteado;
    final minAncho = widget.anchoMinimo.clamp(0.0, widget.anchoMaximo);

    return ValueListenableBuilder<double?>(
      valueListenable: _dragVolume,
      builder: (context, dragVol, _) {
        final shown = dragVol ?? player.volumeShown.toDouble().clamp(0, 100);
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

        Widget control = ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: minAncho,
            maxWidth: widget.anchoMaximo,
          ),
          child: SizedBox(
            width: widget.estiloCompacto ? null : widget.anchoMaximo,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: muteado ? 'Activar sonido' : 'Silenciar',
                  style: widget.estiloCompacto
                      ? estiloBotonBarraSpotify(
                          Theme.of(context).colorScheme,
                        )
                      : const ButtonStyle(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                  padding: EdgeInsets.zero,
                  constraints: widget.estiloCompacto
                      ? const BoxConstraints.tightFor(width: 32, height: 32)
                      : const BoxConstraints.tightFor(width: 28, height: 28),
                  icon: IconoDeVolumen(
                    volumen: shown,
                    muteado: muteado,
                    tamano: widget.estiloCompacto ? 18 : 20,
                    color: widget.colorIcono,
                  ),
                  color: widget.colorIcono,
                  onPressed: () => unawaited(player.alternarMute()),
                ),
                Expanded(
                  child: widget.estiloCompacto
                      ? SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            // Como el cliente de Spotify: línea blanca de 4 px
                            // que se vuelve verde con el pulgar al pasar el
                            // ratón.
                            trackHeight: 4,
                            trackShape: const RoundedRectSliderTrackShape(),
                            activeTrackColor: _encima || dragVol != null
                                ? Theme.of(context).colorScheme.primary
                                : Theme.of(context).colorScheme.onSurface,
                            inactiveTrackColor: Theme.of(context)
                                .colorScheme
                                .onSurface
                                .withValues(alpha: 0.3),
                            thumbColor:
                                Theme.of(context).colorScheme.onSurface,
                            thumbShape: PulgarDeSpotify(
                              visible: _encima || dragVol != null,
                            ),
                            overlayShape: SliderComponentShape.noOverlay,
                          ),
                          child: slider,
                        )
                      : slider,
                ),
                if (!widget.compacto)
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

        if (widget.estiloCompacto) {
          control = MouseRegion(
            onEnter: (_) => setState(() => _encima = true),
            onExit: (_) => setState(() => _encima = false),
            child: control,
          );
        }

        if (!widget.soportaRueda) return control;

        return Listener(
          onPointerSignal: (event) {
            if (event is! PointerScrollEvent) return;
            final delta = event.scrollDelta.dy != 0
                ? event.scrollDelta.dy
                : event.scrollDelta.dx;
            if (delta == 0) return;
            final paso = delta < 0 ? 5 : -5;
            GestureBinding.instance.pointerSignalResolver.register(event, (_) {
              final objetivo = (player.volumeShown + paso).clamp(0, 100);
              player.previsualizarVolumen(objetivo);
              _debounceVolumenRueda?.cancel();
              _debounceVolumenRueda = Timer(
                const Duration(milliseconds: 120),
                () => unawaited(player.setVolume(objetivo)),
              );
            });
          },
          child: control,
        );
      },
    );
  }
}
