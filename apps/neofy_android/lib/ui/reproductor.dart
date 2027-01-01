import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/aleatorio.dart';
import '../core/almacen.dart';
import '../core/idioma.dart';
import '../core/motor.dart';
import '../core/web_api.dart';
import 'app.dart';
import 'cola.dart';
import 'dispositivos.dart';
import 'episodio.dart';
import 'letra.dart';
import 'menu.dart';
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
            label: tr('Abrir reproductor'),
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
                            tooltip: tr(motor.estado == EstadoReproduccion.sonando ? 'Pausar' : 'Reproducir'),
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

/// La cancion que suena, para el menu.
Item itemDe(Pista p) {
  final partes = p.uri.split(':');
  return Item(
    uri: p.uri,
    id: partes.last,
    tipo: partes.length == 3 ? partes[1] : 'track',
    nombre: p.nombre,
    subtitulo: p.artistas,
    imagen: p.portada,
    duracionMs: p.duracionMs,
  );
}

void abrirReproductor(BuildContext context) => _abrir(context, const Reproductor());

void _abrir(BuildContext context, Widget pagina) =>
    Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        transitionDuration: duracionNeoFy(context, const Duration(milliseconds: 280)),
        reverseTransitionDuration: duracionNeoFy(context, kDuracionVista),
        pageBuilder: (_, _, _) => pagina,
        transitionsBuilder: (_, a, _, hijo) => SlideTransition(
          position: Tween(
            begin: const Offset(0, 1),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: a, curve: kCurvaNeoFy, reverseCurve: Curves.easeInCubic)),
          child: hijo,
        ),
      ),
    );

/// Fondo comun del reproductor, la letra y la cola: el color de la portada.
/// Deslizar hacia abajo cierra.
class FondoReproductor extends StatelessWidget {
  const FondoReproductor({super.key, required this.pista, required this.child});
  final Pista? pista;
  final Widget child;

  @override
  Widget build(BuildContext context) => ColorAmbiental(
    url: pista?.portada,
    semilla: pista?.uri,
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
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          // El fondo es oscuro tambien con el tema claro.
          value: SystemUiOverlayStyle.light.copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: Colors.transparent,
          ),
          child: Theme(
            data: construirTema(Brightness.dark),
            child: Scaffold(backgroundColor: Colors.transparent, body: SafeArea(child: child)),
          ),
        ),
      ),
    ),
  );
}

class CabeceraReproductor extends StatelessWidget {
  const CabeceraReproductor({super.key, required this.titulo, required this.cerrar, this.accion});

  /// Boton de la derecha, del mismo ancho que el de cerrar.
  final Widget? accion;
  final String titulo;
  final String cerrar;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
    child: Row(
      children: [
        IconButton(
          tooltip: cerrar,
          iconSize: 32,
          color: Colors.white,
          icon: const Icon(Icons.keyboard_arrow_down_rounded),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        Expanded(
          child: Text(
            titulo,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white),
          ),
        ),
        // Mismo ancho que el boton de cerrar: el titulo queda centrado.
        accion ?? const SizedBox(width: 48),
      ],
    ),
  );
}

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
        return FondoReproductor(
          pista: p,
          child: p == null
              ? Center(child: Text(tr('Nada sonando'), style: const TextStyle(color: Colors.white70)))
              : _contenido(context, motor, p),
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
          _superior(context, motor, p),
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
                        const SizedBox(height: 12),
                      ],
                    ),
            ),
          ),
        ],
      );
    },
  );

  Widget _superior(BuildContext context, Motor motor, Pista p) => CabeceraReproductor(
    titulo: motor.contextoNombre ?? tr('Reproduciendo'),
    cerrar: tr('Cerrar reproductor'),
    accion: IconButton(
      tooltip: tr('Más opciones'),
      color: Colors.white,
      icon: const Icon(Icons.more_vert_rounded),
      onPressed: () => mostrarMenu(context, itemDe(p)),
    ),
  );

  Future<void> _aleatorio(BuildContext context, Motor motor) async {
    final api = ServiciosScope.de(context).api;
    final mensajero = ScaffoldMessenger.of(context);
    // Hasta tener la mezcla pasan unos segundos: se dice que se esta haciendo.
    if (motor.aleatorio && !motor.inteligente) {
      mensajero.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 3),
          content: Text(tr('Preparando una mezcla de lo tuyo y música nueva…')),
        ),
      );
    }
    await motor.ciclarAleatorio(() => mezclaInteligente(api, actual: motor.pista?.uri));
  }

  Widget _mandos(BuildContext context, Motor motor, Pista p) {
    final vivo = Paleta.actual(Brightness.dark).primario;
    final suena = motor.estado == EstadoReproduccion.sonando;
    final episodio = p.uri.contains(':episode:');
    final ajustes = ServiciosScope.de(context).ajustes;
    final fuera = ServiciosScope.de(context).otroDispositivo.value != null;
    final apagado = motor.apagadoA != null || motor.apagadoAlFinal;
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
          mainAxisAlignment: episodio ? MainAxisAlignment.spaceEvenly : MainAxisAlignment.spaceBetween,
          children: [
            if (episodio)
              IconButton(
                tooltip: tr('Atrasar 15 segundos'),
                color: Colors.white,
                icon: IconoSalto(kSaltoAtras, tam: estrecho ? 36 : 42),
                onPressed: () => motor.moverse(kSaltoAtras),
              )
            else ...[
              BotonConmutador(
                icono: motor.inteligente ? Icons.auto_awesome_rounded : Icons.shuffle_rounded,
                etiqueta: tr(motor.inteligente ? 'Aleatorio inteligente' : 'Aleatorio'),
                activo: motor.aleatorio || motor.inteligente,
                sobreOscuro: true,
                onPressed: () => _aleatorio(context, motor),
              ),
              IconButton(
                tooltip: tr('Anterior'),
                iconSize: estrecho ? 36 : 42,
                color: Colors.white,
                icon: const Icon(Icons.skip_previous_rounded),
                onPressed: motor.anterior,
              ),
            ],
            BotonPlay(sonando: suena, claro: true, tam: estrecho ? 60 : 68, onPressed: motor.alternar),
            if (episodio)
              IconButton(
                tooltip: tr('Adelantar 30 segundos'),
                color: Colors.white,
                icon: IconoSalto(kSaltoAdelante, tam: estrecho ? 36 : 42),
                onPressed: () => motor.moverse(kSaltoAdelante),
              )
            else ...[
              IconButton(
                tooltip: tr('Siguiente'),
                iconSize: estrecho ? 36 : 42,
                color: Colors.white,
                icon: const Icon(Icons.skip_next_rounded),
                onPressed: motor.siguiente,
              ),
              BotonConmutador(
                icono: motor.repetirPista ? Icons.repeat_one_rounded : Icons.repeat_rounded,
                etiqueta: tr(motor.repetirPista ? 'Repetir una canción' : 'Repetir'),
                activo: motor.repetirContexto || motor.repetirPista,
                sobreOscuro: true,
                onPressed: motor.ciclarRepetir,
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            IconButton(
              tooltip: tr('Dispositivos'),
              color: fuera ? vivo : Colors.white70,
              icon: const Icon(Icons.devices_rounded),
              onPressed: () => mostrarDispositivos(context),
            ),
            IconButton(
              tooltip: tr('Temporizador de apagado'),
              color: apagado ? vivo : Colors.white70,
              icon: Icon(apagado ? Icons.timer_rounded : Icons.timer_outlined),
              onPressed: () => mostrarTemporizador(context),
            ),
            // Spotify no deja cambiar la suya: solo cuando suena desde YouTube.
            if (episodio && motor.usaLibre)
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: ajustes.velocidad == 1 ? Colors.white70 : vivo,
                  minimumSize: const Size(48, 48),
                  padding: EdgeInsets.zero,
                ),
                onPressed: () => elegirVelocidad(context),
                child: Semantics(
                  label: tr('Velocidad'),
                  child: Text(
                    etiquetaVelocidad(ajustes.velocidad),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            if (!episodio)
              IconButton(
                tooltip: tr('Letra'),
                color: Colors.white70,
                icon: const Icon(Icons.lyrics_outlined),
                onPressed: () => _abrir(context, const PaginaLetra()),
              ),
            IconButton(
              tooltip: tr('Cola'),
              color: Colors.white70,
              icon: const Icon(Icons.queue_music_rounded),
              onPressed: () => _abrir(context, const PaginaCola()),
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
            activeTrackColor: _arrastre != null ? Paleta.actual(Brightness.dark).primario : Colors.white,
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
