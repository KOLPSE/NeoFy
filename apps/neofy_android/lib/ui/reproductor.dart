import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/almacen.dart';
import '../core/motor.dart';
import 'app.dart';
import 'tema.dart';
import 'widgets.dart';

/// Barra de reproduccion siempre visible, tintada con la portada.
class MiniReproductor extends StatelessWidget {
  const MiniReproductor({super.key});

  @override
  Widget build(BuildContext context) {
    final motor = ServiciosScope.de(context).motor;
    return ListenableBuilder(
      listenable: motor,
      builder: (context, _) {
        final p = motor.pista;
        if (p == null) return const SizedBox.shrink();
        return ColorAmbiental(
          url: p.portada,
          semilla: p.uri,
          builder: (context, color) => Semantics(
            label: 'Abrir reproductor',
            child: GestureDetector(
              onTap: () => abrirReproductor(context),
              onVerticalDragEnd: (d) {
                if ((d.primaryVelocity ?? 0) < -250) abrirReproductor(context);
              },
              child: AnimatedContainer(
                duration: duracionNeoFy(context, const Duration(milliseconds: 400)),
                margin: const EdgeInsets.fromLTRB(8, 0, 8, 4),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: Color.lerp(const Color(0xFF1F1F1F), color, modoRendimiento.value ? 0 : 0.6),
                  borderRadius: BorderRadius.circular(kRadio),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 8, 0, 6),
                      child: Row(
                        children: [
                          Portada(p.portada, tam: 42, semilla: p.uri),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  p.nombre,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                                Text(
                                  p.artistas,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13, color: Colors.white70),
                                ),
                              ],
                            ),
                          ),
                          BotonMeGusta(uri: p.uri, sobreOscuro: true),
                          IconButton(
                            tooltip: motor.estado == EstadoReproduccion.sonando ? 'Pausar' : 'Reproducir',
                            iconSize: 32,
                            color: Colors.white,
                            icon: Icon(
                              motor.estado == EstadoReproduccion.sonando
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                            ),
                            onPressed: motor.alternar,
                          ),
                        ],
                      ),
                    ),
                    ProgresoBuilder(
                      motor: motor,
                      builder: (_, ms) => Padding(
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 3),
                        child: LinearProgressIndicator(
                          minHeight: 2,
                          borderRadius: BorderRadius.circular(1),
                          value: p.duracionMs == 0 ? 0 : (ms / p.duracionMs).clamp(0, 1),
                          color: Colors.white,
                          backgroundColor: Colors.white24,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

void abrirReproductor(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        transitionDuration: duracionNeoFy(context, const Duration(milliseconds: 280)),
        reverseTransitionDuration: duracionNeoFy(context, kDuracionVista),
        pageBuilder: (_, _, _) => const Reproductor(),
        transitionsBuilder: (_, a, _, hijo) => SlideTransition(
          position: Tween(
            begin: const Offset(0, 1),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: a, curve: kCurvaNeoFy, reverseCurve: Curves.easeInCubic)),
          child: hijo,
        ),
      ),
    );

/// Vista ampliada, con los colores de la pantalla completa de escritorio.
class Reproductor extends StatefulWidget {
  const Reproductor({super.key});

  @override
  State<Reproductor> createState() => _ReproductorState();
}

class _ReproductorState extends State<Reproductor> {
  double? _arrastre;

  @override
  Widget build(BuildContext context) {
    final motor = ServiciosScope.de(context).motor;
    return ListenableBuilder(
      listenable: motor,
      builder: (context, _) {
        final p = motor.pista;
        return ColorAmbiental(
          url: p?.portada,
          semilla: p?.uri,
          builder: (context, color) => GestureDetector(
            onVerticalDragEnd: (d) {
              if ((d.primaryVelocity ?? 0) > 400) Navigator.of(context).maybePop();
            },
            child: AnimatedContainer(
              duration: duracionNeoFy(context, const Duration(milliseconds: 650)),
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, 0.48, 1],
                  colors: [
                    Color.lerp(const Color(0xFF12151C), color, modoRendimiento.value ? 0 : 0.6)!,
                    Color.lerp(const Color(0xFF101318), color, modoRendimiento.value ? 0 : 0.28)!,
                    const Color(0xFF0A0B0D),
                  ],
                ),
              ),
              child: Scaffold(
                backgroundColor: Colors.transparent,
                body: SafeArea(
                  child: p == null
                      ? const Center(child: Text('Nada sonando', style: TextStyle(color: Colors.white70)))
                      : _contenido(context, motor, p),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _contenido(BuildContext context, Motor motor, Pista p) => LayoutBuilder(
    builder: (context, caja) {
      final ancho = caja.maxWidth > caja.maxHeight;
      final lado = ancho
          ? math.min(caja.maxHeight - 88, caja.maxWidth * 0.4)
          : math.min(caja.maxWidth - 48, caja.maxHeight * 0.48);
      final portada = AnimatedSwitcher(
        duration: duracionNeoFy(context, const Duration(milliseconds: 340)),
        child: Portada(
          p.portada,
          key: ValueKey(p.portada ?? p.uri),
          tam: math.max(lado, 120),
          radio: 12,
          sombra: true,
          semilla: p.uri,
        ),
      );
      final mandos = _mandos(context, motor, p);
      return Column(
        children: [
          _superior(context, motor),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: ancho
                  ? Row(
                      children: [
                        portada,
                        const SizedBox(width: 32),
                        Expanded(
                          child: SingleChildScrollView(child: mandos),
                        ),
                      ],
                    )
                  : Column(
                      children: [
                        Expanded(child: Center(child: portada)),
                        mandos,
                        const SizedBox(height: 28),
                      ],
                    ),
            ),
          ),
        ],
      );
    },
  );

  Widget _superior(BuildContext context, Motor motor) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
    child: Row(
      children: [
        IconButton(
          tooltip: 'Cerrar reproductor',
          iconSize: 32,
          color: Colors.white,
          icon: const Icon(Icons.keyboard_arrow_down_rounded),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        Expanded(
          child: Text(
            motor.contextoNombre ?? 'Reproduciendo',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white),
          ),
        ),
        // Mismo ancho que el boton de cerrar: el titulo queda centrado.
        const SizedBox(width: 48),
      ],
    ),
  );

  Widget _mandos(BuildContext context, Motor motor, Pista p) {
    final suena = motor.estado == EstadoReproduccion.sonando;
    final estrecho = MediaQuery.sizeOf(context).width < 350;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.nombre,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: Colors.white, height: 1.15),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    p.artistas,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 16, color: Colors.white70),
                  ),
                ],
              ),
            ),
            BotonMeGusta(uri: p.uri, tam: 28, sobreOscuro: true),
          ],
        ),
        const SizedBox(height: 16),
        ProgresoBuilder(motor: motor, builder: (_, ms) => _progreso(context, motor, p, ms)),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            BotonConmutador(
              icono: Icons.shuffle_rounded,
              etiqueta: 'Aleatorio',
              activo: motor.aleatorio,
              sobreOscuro: true,
              onPressed: motor.alternarAleatorio,
            ),
            IconButton(
              tooltip: 'Anterior',
              iconSize: estrecho ? 36 : 42,
              color: Colors.white,
              icon: const Icon(Icons.skip_previous_rounded),
              onPressed: motor.anterior,
            ),
            BotonPlay(sonando: suena, claro: true, tam: estrecho ? 60 : 68, onPressed: motor.alternar),
            IconButton(
              tooltip: 'Siguiente',
              iconSize: estrecho ? 36 : 42,
              color: Colors.white,
              icon: const Icon(Icons.skip_next_rounded),
              onPressed: motor.siguiente,
            ),
            BotonConmutador(
              icono: motor.repetirPista ? Icons.repeat_one_rounded : Icons.repeat_rounded,
              etiqueta: 'Repetir',
              activo: motor.repetirContexto || motor.repetirPista,
              sobreOscuro: true,
              onPressed: motor.ciclarRepetir,
            ),
          ],
        ),
      ],
    );
  }

  Widget _progreso(BuildContext context, Motor motor, Pista p, int ms) {
    final total = math.max(1.0, p.duracionMs.toDouble());
    final pos = (_arrastre ?? ms.toDouble()).clamp(0.0, total);
    const tiempo = TextStyle(
      fontSize: 12,
      color: Colors.white70,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    return Column(
      children: [
        SliderTheme(
          data: SliderThemeData(
            trackHeight: 4,
            // Linea blanca que se vuelve verde al arrastrar, como en escritorio.
            activeTrackColor: _arrastre != null ? Paleta.oscura.primario : Colors.white,
            inactiveTrackColor: Colors.white24,
            thumbColor: Colors.white,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6, elevation: 0, pressedElevation: 0),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
            overlayColor: Colors.white12,
            trackShape: const _PistaCompleta(),
          ),
          child: Slider(
            value: pos,
            max: total,
            semanticFormatterCallback: (v) => formatoTiempo(v.round()),
            onChanged: p.duracionMs == 0 ? null : (v) => setState(() => _arrastre = v),
            onChangeEnd: (v) {
              motor.buscarPosicion(v.round());
              setState(() => _arrastre = null);
            },
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(formatoTiempo(pos.round()), style: tiempo),
            Text(formatoTiempo(p.duracionMs), style: tiempo),
          ],
        ),
      ],
    );
  }
}

/// Carril de borde a borde, alineado con el titulo y los tiempos.
class _PistaCompleta extends RoundedRectSliderTrackShape {
  const _PistaCompleta();
  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final alto = sliderTheme.trackHeight ?? 4;
    return Rect.fromLTWH(
      offset.dx,
      offset.dy + (parentBox.size.height - alto) / 2,
      parentBox.size.width,
      alto,
    );
  }
}
