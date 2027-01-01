import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/almacen.dart';
import '../core/idioma.dart';
import '../core/memoria.dart';
import '../core/motor.dart';
import '../core/paginador.dart';
import '../core/portadas.dart';
import '../core/web_api.dart';
import 'app.dart';
import 'episodio.dart' show BarraEpisodio;
import 'tema.dart';

IconData iconoDe(String tipo) => switch (tipo) {
  'album' => Icons.album_rounded,
  'artist' => Icons.person_rounded,
  'playlist' => Icons.queue_music_rounded,
  'show' || 'episode' => Icons.podcasts_rounded,
  _ => Icons.music_note_rounded,
};

String nombreTipo(String tipo) => tr(switch (tipo) {
  'album' => 'Álbum',
  'artist' => 'Artista',
  'playlist' => 'Playlist',
  'show' => 'Pódcast',
  'episode' => 'Episodio',
  _ => 'Canción',
});

String formatoTiempo(int ms) {
  final s = ms ~/ 1000;
  if (s >= 3600) {
    return '${s ~/ 3600}:${(s % 3600 ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
  }
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

class SinPortadas extends InheritedWidget {
  const SinPortadas({super.key, required super.child});
  @override
  bool updateShouldNotify(SinPortadas oldWidget) => false;
}

/// Portada decodificada al tamaño en que se pinta. Sin imagen usa el mosaico
/// de color de escritorio, distinto para cada elemento.
class Portada extends StatelessWidget {
  const Portada(
    this.url, {
    super.key,
    this.tam = 48,
    this.icono = Icons.music_note_rounded,
    this.semilla,
    this.radio = kRadioCaratula,
    this.circular = false,
    this.sombra = false,
  });

  final String? url;
  final double tam;
  final IconData icono;
  final String? semilla;
  final double radio;
  final bool circular;
  final bool sombra;

  /// Escucha el modo por su cuenta: lo que ya esta en pantalla cambia al momento.
  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(
        listenable: Listenable.merge([modoRendimiento, portadasLigeras]),
        builder: (context, _) => _pintar(context),
      );

  Widget _pintar(BuildContext context) {
    final px = (tam * MediaQuery.devicePixelRatioOf(context)).round();
    // Las tarjetas no necesitan mas de 320 px; la vista grande, si.
    final tope = tam <= 200 ? 320 : 640;
    final cache = math.min(px, portadasLigeras.value ? tope ~/ 2 : tope);
    final vacio = _mosaico(context);
    final u = url;
    final borde = BorderRadius.circular(circular ? tam / 2 : radio);
    Widget imagen = ClipRRect(
      borderRadius: borde,
      child: SizedBox.square(
        dimension: tam,
        // Modo rendimiento, como en escritorio: color en lugar de la portada.
        child: u == null || modoRendimiento.value ||
            context.dependOnInheritedWidgetOfExactType<SinPortadas>() != null
            ? vacio
            : Image(
                image: ResizeImage(Portadas.de(u), width: cache, height: cache, policy: ResizeImagePolicy.fit),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                excludeFromSemantics: true,
                frameBuilder: (_, hijo, marco, sincrono) =>
                    marco == null && !sincrono ? vacio : hijo,
                errorBuilder: (_, _, _) => vacio,
              ),
      ),
    );
    if (sombra && !modoRendimiento.value) {
      imagen = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: borde,
          boxShadow: const [
            BoxShadow(color: Color(0x80000000), blurRadius: 40, offset: Offset(0, 8)),
          ],
        ),
        child: imagen,
      );
    }
    return imagen;
  }

  Widget _mosaico(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final s = semilla ?? url;
    if (s == null) {
      return ColoredBox(
        color: esquema.surfaceContainerHighest,
        child: Icon(icono, size: tam * 0.5, color: esquema.onSurfaceVariant),
      );
    }
    final tono = (s.hashCode % 360).abs().toDouble();
    final oscuro = esquema.brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            HSLColor.fromAHSL(1, tono, 0.42, oscuro ? 0.30 : 0.68).toColor(),
            HSLColor.fromAHSL(1, (tono + 28) % 360, 0.42, oscuro ? 0.20 : 0.56).toColor(),
          ],
        ),
      ),
      child: Icon(icono, size: tam * 0.45, color: Colors.white.withValues(alpha: 0.55)),
    );
  }
}

/// Cuadro morado con corazon de «Canciones que te gustan».
class PortadaMeGusta extends StatelessWidget {
  const PortadaMeGusta({super.key, this.tam = 48, this.radio = kRadioCaratula});
  final double tam;
  final double radio;

  @override
  Widget build(BuildContext context) => Container(
    width: tam,
    height: tam,
    decoration: BoxDecoration(
      gradient: kDegradadoMeGusta,
      borderRadius: BorderRadius.circular(radio),
    ),
    child: Icon(Icons.favorite_rounded, size: tam * 0.44, color: Colors.white),
  );
}

// ---- color ambiental ------------------------------------------------------

final Map<String, Color> _colores = {};

Color _colorDeSemilla(String s) =>
    HSLColor.fromAHSL(1, (s.hashCode.abs() % 360).toDouble(), 0.44, 0.36).toColor();

Color _normalizar(Color c) {
  final h = HSLColor.fromColor(c);
  return h
      .withLightness(h.lightness.clamp(0.18, 0.44))
      .withSaturation(h.saturation.clamp(0.0, 0.72))
      .toColor();
}

/// Color dominante de una portada: se decodifica a 8x8 y pesan mas los pixeles
/// saturados, igual que en escritorio.
Future<Color?> _extraerColor(String url) async {
  final listo = Completer<ui.Image?>();
  final flujo = ResizeImage(
    Portadas.de(url),
    width: 8,
    height: 8,
  ).resolve(ImageConfiguration.empty);
  final oyente = ImageStreamListener(
    (info, _) => listo.isCompleted ? info.dispose() : listo.complete(info.image),
    onError: (_, _) => listo.isCompleted ? null : listo.complete(null),
  );
  flujo.addListener(oyente);
  try {
    final img = await listo.future.timeout(const Duration(seconds: 10), onTimeout: () => null);
    final datos = await img?.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (datos == null) return null;
    final px = datos.buffer.asUint8List();
    var r = 0.0, g = 0.0, b = 0.0, total = 0.0;
    for (var i = 0; i + 3 < px.length; i += 4) {
      if (px[i + 3] < 128) continue;
      final mayor = math.max(px[i], math.max(px[i + 1], px[i + 2]));
      final menor = math.min(px[i], math.min(px[i + 1], px[i + 2]));
      final sat = mayor == 0 ? 0.0 : (mayor - menor) / mayor;
      final luz = (px[i] + px[i + 1] + px[i + 2]) / 765;
      final peso = (0.25 + sat * 1.5) * (luz > 0.08 && luz < 0.92 ? 1.0 : 0.25);
      r += px[i] * peso;
      g += px[i + 1] * peso;
      b += px[i + 2] * peso;
      total += peso;
    }
    if (total <= 0) return null;
    return Color.fromARGB(255, (r / total).round(), (g / total).round(), (b / total).round());
  } finally {
    flujo.removeListener(oyente);
  }
}

/// Entrega a `builder` el color de la portada (o uno derivado mientras llega).
/// En modo rendimiento no se extrae nada.
class ColorAmbiental extends StatefulWidget {
  const ColorAmbiental({super.key, required this.url, required this.builder, this.semilla, this.fijo});
  final String? url;
  final String? semilla;
  final Color? fijo;
  final Widget Function(BuildContext, Color) builder;

  @override
  State<ColorAmbiental> createState() => _ColorAmbientalState();
}

class _ColorAmbientalState extends State<ColorAmbiental> {
  late Color _color;

  @override
  void initState() {
    super.initState();
    _resolver();
  }

  @override
  void didUpdateWidget(ColorAmbiental viejo) {
    super.didUpdateWidget(viejo);
    if (viejo.url != widget.url || viejo.fijo != widget.fijo) _resolver();
  }

  void _resolver() {
    final url = widget.url;
    final conocido = widget.fijo ?? _colores[url];
    _color = conocido ?? _normalizar(_colorDeSemilla(widget.semilla ?? url ?? ''));
    if (conocido != null || url == null || modoRendimiento.value) return;
    unawaited(() async {
      try {
        final c = await _extraerColor(url);
        if (c == null) return;
        if (_colores.length >= 64) _colores.remove(_colores.keys.first);
        _colores[url] = _normalizar(c);
        if (mounted && widget.url == url) setState(() => _color = _colores[url]!);
      } catch (_) {
        // Sin color extraido se queda el derivado.
      }
    }());
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _color);
}

// ---- controles ------------------------------------------------------------

/// Leve hundimiento al pulsar, como `Pulsable` de escritorio.
class Pulsable extends StatefulWidget {
  const Pulsable({super.key, required this.child, required this.onTap, this.onLongPress, this.escala = 0.97});
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double escala;

  @override
  State<Pulsable> createState() => _PulsableState();
}

class _PulsableState extends State<Pulsable> {
  bool _abajo = false;
  void _fijar(bool v) {
    if (_abajo != v && mounted) setState(() => _abajo = v);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: widget.onTap,
    onLongPress: widget.onLongPress,
    onTapDown: (_) => _fijar(true),
    onTapUp: (_) => _fijar(false),
    onTapCancel: () => _fijar(false),
    child: AnimatedScale(
      scale: _abajo && permitirMovimiento(context) ? widget.escala : 1,
      duration: kDuracionFeedback,
      curve: kCurvaNeoFy,
      child: widget.child,
    ),
  );
}

/// Boton redondo de reproducir: verde en listas, blanco en el reproductor.
class BotonPlay extends StatelessWidget {
  const BotonPlay({
    super.key,
    required this.sonando,
    required this.onPressed,
    this.tam = 56,
    this.claro = false,
  });

  final bool sonando;
  final VoidCallback? onPressed;
  final double tam;
  final bool claro;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: tr(sonando ? 'Pausar' : 'Reproducir'),
      excludeSemantics: true,
      onTap: onPressed,
      child: Pulsable(
        escala: 0.93,
        onTap: onPressed,
        child: Container(
          width: tam,
          height: tam,
          decoration: BoxDecoration(shape: BoxShape.circle, color: claro ? Colors.white : c.primary),
          child: Icon(
            sonando ? Icons.pause_rounded : Icons.play_arrow_rounded,
            size: tam * 0.58,
            color: claro ? Colors.black : c.onPrimary,
          ),
        ),
      ),
    );
  }
}

/// Icono con punto debajo cuando esta activo (aleatorio, repetir).
class BotonConmutador extends StatelessWidget {
  const BotonConmutador({
    super.key,
    required this.icono,
    required this.etiqueta,
    required this.activo,
    required this.onPressed,
    this.tam = 24,
    this.sobreOscuro = false,
  });

  final IconData icono;
  final String etiqueta;
  final bool activo;
  final VoidCallback onPressed;
  final double tam;
  final bool sobreOscuro;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    // Sobre los fondos oscuros del reproductor, el verde es siempre el vivo.
    final verde = sobreOscuro ? Paleta.actual(Brightness.dark).primario : c.primary;
    return Semantics(
      toggled: activo,
      child: IconButton(
        tooltip: etiqueta,
        onPressed: onPressed,
        icon: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Icon(
              icono,
              size: tam,
              color: activo ? verde : (sobreOscuro ? Colors.white70 : c.onSurfaceVariant),
            ),
            if (activo)
              Positioned(
                bottom: -7,
                child: Container(
                  width: 4,
                  height: 4,
                  decoration: BoxDecoration(color: verde, shape: BoxShape.circle),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Chip de filtro: invertido cuando esta elegido, como en Inicio de escritorio.
class ChipNeoFy extends StatelessWidget {
  const ChipNeoFy({super.key, required this.etiqueta, required this.elegido, required this.onTap});
  final String etiqueta;
  final bool elegido;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: elegido,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: AnimatedContainer(
            duration: duracionNeoFy(context, kDuracionFeedback),
            constraints: const BoxConstraints(minHeight: 34),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: ShapeDecoration(
              shape: const StadiumBorder(),
              color: elegido ? c.onSurface : c.onSurface.withValues(alpha: 0.10),
            ),
            child: Center(
              widthFactor: 1,
              child: Text(
                etiqueta,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.2,
                  fontWeight: elegido ? FontWeight.w600 : FontWeight.w400,
                  color: elegido ? c.surfaceContainer : c.onSurface,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class FilaDeChips extends StatelessWidget {
  const FilaDeChips({super.key, required this.etiquetas, required this.elegido, required this.onCambio});
  final List<String> etiquetas;
  final int elegido;
  final ValueChanged<int> onCambio;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: kMargen),
    child: Row(
      children: [
        for (final (i, e) in etiquetas.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          ChipNeoFy(etiqueta: e, elegido: i == elegido, onTap: () => onCambio(i)),
        ],
      ],
    ),
  );
}

/// Tres barras que marcan la cancion que suena. Quietas en pausa y en modo
/// rendimiento.
class Ecualizador extends StatefulWidget {
  const Ecualizador({super.key, required this.sonando, this.color});
  final bool sonando;
  final Color? color;

  @override
  State<Ecualizador> createState() => _EcualizadorState();
}

class _EcualizadorState extends State<Ecualizador> {
  /// Siete cambios por segundo bastan para tres barras. Con un controlador de
  /// animacion se redibujaria la pantalla entera a 60 o 120 mientras hay musica.
  static const _paso = Duration(milliseconds: 140);
  static const _alturas = [
    [0.55, 0.75, 0.95, 0.75, 0.50, 0.30],
    [1.00, 0.65, 0.35, 0.55, 0.85, 0.95],
    [0.70, 0.90, 0.60, 0.35, 0.65, 0.80],
  ];
  late final AppLifecycleListener _ciclo;
  Timer? _reloj;
  bool _visible = true;
  int _n = 0;

  @override
  void initState() {
    super.initState();
    _ciclo = AppLifecycleListener(
      onShow: () => _ver(true),
      onHide: () => _ver(false),
    );
  }

  void _ver(bool v) {
    _visible = v;
    if (mounted) _ajustar();
  }

  void _ajustar() {
    final hace =
        _visible && widget.sonando && permitirMovimiento(context) && TickerMode.valuesOf(context).enabled;
    if (hace) {
      _reloj ??= Timer.periodic(_paso, (_) => setState(() => _n++));
    } else {
      _reloj?.cancel();
      _reloj = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ajustar();
  }

  @override
  void didUpdateWidget(Ecualizador viejo) {
    super.didUpdateWidget(viejo);
    _ajustar();
  }

  @override
  void dispose() {
    _reloj?.cancel();
    _ciclo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? Theme.of(context).colorScheme.primary;
    return RepaintBoundary(
      child: SizedBox.square(
        dimension: 14,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final h in _alturas)
              Container(
                width: 3,
                height: 14 * (_reloj == null ? h.first : h[_n % h.length]),
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(1.5)),
              ),
          ],
        ),
      ),
    );
  }
}

/// Corazon de «Me gusta» con el rebote de escritorio.
class BotonMeGusta extends StatefulWidget {
  const BotonMeGusta({super.key, required this.uri, this.tam = 24, this.sobreOscuro = false});
  final String uri;
  final double tam;
  final bool sobreOscuro;

  @override
  State<BotonMeGusta> createState() => _BotonMeGustaState();
}

class _BotonMeGustaState extends State<BotonMeGusta> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 420), value: 1);
  late final _escala = TweenSequence([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.78), weight: 20),
    TweenSequenceItem(
      tween: Tween(begin: 0.78, end: 1.0).chain(CurveTween(curve: Curves.elasticOut)),
      weight: 80,
    ),
  ]).animate(_c);
  late final _giro = TweenSequence([
    TweenSequenceItem(tween: Tween(begin: 0.0, end: -0.035), weight: 25),
    TweenSequenceItem(tween: Tween(begin: -0.035, end: 0.0), weight: 75),
  ]).animate(_c);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ServiciosScope.de(context).gustos.consultar(widget.uri);
  }

  @override
  void didUpdateWidget(BotonMeGusta viejo) {
    super.didUpdateWidget(viejo);
    if (viejo.uri != widget.uri) ServiciosScope.de(context).gustos.consultar(widget.uri);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _pulsar() async {
    final mensajero = ScaffoldMessenger.of(context);
    if (permitirMovimiento(context)) unawaited(_c.forward(from: 0));
    try {
      await ServiciosScope.de(context).gustos.alternar(widget.uri);
    } catch (e) {
      mensajero.showSnackBar(SnackBar(content: Text('${tr('No se pudo guardar')}: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final gustos = ServiciosScope.de(context).gustos;
    return ListenableBuilder(
      listenable: gustos,
      builder: (context, _) {
        final si = gustos.guardado(widget.uri) ?? false;
        return IconButton(
          tooltip: tr(
            widget.uri.contains(':track:')
                ? (si ? 'Quitar de Me gusta' : 'Me gusta')
                : (si ? 'Quitar de tu biblioteca' : 'Guardar en tu biblioteca'),
          ),
          onPressed: _pulsar,
          icon: RotationTransition(
            turns: _giro,
            child: ScaleTransition(
              scale: _escala,
              child: Icon(
                si ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                size: widget.tam,
                color: si
                    ? kColorCorazon
                    : widget.sobreOscuro
                    ? Colors.white70
                    : Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Redibuja el progreso una vez por segundo, solo con musica sonando y la app
/// a la vista.
class ProgresoBuilder extends StatefulWidget {
  const ProgresoBuilder({super.key, required this.motor, required this.builder});
  final Motor motor;
  final Widget Function(BuildContext, int posicionMs) builder;

  @override
  State<ProgresoBuilder> createState() => _ProgresoBuilderState();
}

class _ProgresoBuilderState extends State<ProgresoBuilder> {
  Timer? _reloj;
  late final AppLifecycleListener _ciclo;
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    _ciclo = AppLifecycleListener(
      onShow: () => _ver(true),
      onHide: () => _ver(false),
    );
    widget.motor.addListener(_alCambiar);
    _ajustar();
  }

  void _alCambiar() {
    _ajustar();
    if (_visible) setState(() {});
  }

  void _ver(bool v) {
    _visible = v;
    _alCambiar();
  }

  void _ajustar() {
    final hace = _visible && widget.motor.estado == EstadoReproduccion.sonando;
    if (hace) {
      _reloj ??= Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    } else {
      _reloj?.cancel();
      _reloj = null;
    }
  }

  @override
  void dispose() {
    widget.motor.removeListener(_alCambiar);
    _reloj?.cancel();
    _ciclo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, widget.motor.posicionMs);
}

// ---- filas y listas -------------------------------------------------------

/// Fila de biblioteca y resultados: 64 px, portada de 48, titulo de 16 y
/// segunda linea en gris, como la biblioteca de escritorio.
class FilaItem extends StatelessWidget {
  const FilaItem({
    super.key,
    required this.titulo,
    required this.subtitulo,
    required this.portada,
    required this.onTap,
    this.onLongPress,
    this.derecha,
    this.activa = false,
    this.sonando = false,
    this.sangria = 0,
    this.progreso,
  });

  FilaItem.deItem(
    Item item, {
    super.key,
    required this.onTap,
    this.onLongPress,
    this.derecha,
    this.activa = false,
    this.sonando = false,
    this.sangria = 0,
    this.progreso,
    bool conTipo = true,
    String? numero,
    String? detalle,
  }) : titulo = item.uri == 'spotify:collection:tracks' ? tr(item.nombre) : item.nombre,
       subtitulo = detalle ?? [
         if (conTipo) nombreTipo(item.tipo),
         if (item.subtitulo.isNotEmpty) item.subtitulo,
       ].join(' • '),
       portada = numero != null
           ? _Numero(numero)
           : Portada(
               item.imagen,
               icono: iconoDe(item.tipo),
               semilla: item.uri,
               circular: item.tipo == 'artist',
             );

  final String titulo;
  final String subtitulo;
  final Widget portada;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget? derecha;
  final bool activa;
  final bool sonando;
  final double sangria;

  /// Lo que se lleva escuchado de un episodio, de 0 a 1.
  final double? progreso;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Semantics(
      selected: activa,
      child: Material(
        color: activa ? c.primary.withValues(alpha: 0.10) : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: EdgeInsets.fromLTRB(kMargen + sangria, 8, derecha == null ? kMargen : 4, 8),
            child: Row(
              children: [
                portada,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (activa) ...[
                            Ecualizador(sonando: sonando),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: Text(
                              titulo,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                height: 1.25,
                                color: activa ? c.primary : c.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (subtitulo.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitulo,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, height: 1.3, color: c.onSurfaceVariant),
                        ),
                      ],
                      if (progreso case final p?) ...[
                        const SizedBox(height: 6),
                        BarraEpisodio(p),
                      ],
                    ],
                  ),
                ),
                ?derecha,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Numero extends StatelessWidget {
  const _Numero(this.texto);
  final String texto;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 28,
    height: 40,
    child: Center(
      child: Text(
        texto,
        style: TextStyle(
          fontSize: 15,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontFeatures: const [ui.FontFeature.tabularFigures()],
        ),
      ),
    ),
  );
}

String sinAcentos(String s) {
  const de = 'áàäâãéèëêíìïîóòöôõúùüûñç', a = 'aaaaaeeeeiiiiooooouuuunc';
  return s.toLowerCase().split('').map((c) {
    final i = de.indexOf(c);
    return i < 0 ? c : a[i];
  }).join();
}

/// Campo de una linea para filtrar lo que hay debajo.
class CampoFiltro extends StatelessWidget {
  const CampoFiltro({super.key, required this.controlador, required this.pista, required this.alCambiar});
  final TextEditingController controlador;
  final String pista;
  final ValueChanged<String> alCambiar;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return TextField(
      controller: controlador,
      autofocus: true,
      onChanged: alCambiar,
      style: const TextStyle(fontSize: 15),
      decoration: InputDecoration(
        hintText: pista,
        hintStyle: TextStyle(color: c.onSurfaceVariant),
        filled: true,
        fillColor: c.surfaceContainerHigh,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(kRadio),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}

/// Aviso centrado para listas vacias o con error.
class Aviso extends StatelessWidget {
  const Aviso(this.texto, {super.key, this.accion, this.alPulsar});
  final String texto;
  final String? accion;
  final VoidCallback? alPulsar;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
    child: Column(
      children: [
        Text(
          texto,
          textAlign: TextAlign.center,
          style: TextStyle(height: 1.4, color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        if (accion != null) ...[
          const SizedBox(height: 16),
          FilledButton(onPressed: alPulsar, child: Text(accion!)),
        ],
      ],
    ),
  );
}

/// Filas de un [Paginador] dentro de un CustomScrollView: se construyen bajo
/// demanda y piden la pagina siguiente al acercarse al final.
class SliverPaginado extends StatefulWidget {
  const SliverPaginado({super.key, required this.lista, required this.fila, required this.vacio, this.vista});
  final Paginador lista;
  final Widget Function(BuildContext, Item, int) fila;
  final String vacio;

  /// Filtro u orden sobre lo ya cargado.
  final List<Item> Function(List<Item>)? vista;

  @override
  State<SliverPaginado> createState() => _SliverPaginadoState();
}

class _SliverPaginadoState extends State<SliverPaginado> {
  @override
  void initState() {
    super.initState();
    _pedirSiHaceFalta();
  }

  @override
  void didUpdateWidget(SliverPaginado viejo) {
    super.didUpdateWidget(viejo);
    if (viejo.lista != widget.lista) _pedirSiHaceFalta();
  }

  void _pedirSiHaceFalta() {
    if (widget.lista.items.isEmpty) _mas();
  }

  // Fuera del build: avisar mientras se construye la lista no esta permitido.
  void _mas() => scheduleMicrotask(widget.lista.mas);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.lista,
    builder: (context, _) {
      final l = widget.lista;
      final items = widget.vista?.call(l.items) ?? l.items;
      if (items.isEmpty && !l.cargando && !l.hayMas && l.error == null) {
        return SliverToBoxAdapter(child: Aviso(widget.vacio));
      }
      final pie = l.hayMas || l.error != null;
      return SliverList.builder(
        itemCount: items.length + (pie ? 1 : 0),
        itemBuilder: (context, i) {
          if (i >= items.length) {
            if (l.error != null) {
              return Aviso('${l.error}', accion: tr('Reintentar'), alPulsar: l.reintentar);
            }
            _mas();
            return const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2.5))),
            );
          }
          if (i >= items.length - 10 && l.hayMas && !l.cargando) _mas();
          return widget.fila(context, items[i], i);
        },
      );
    },
  );
}

/// Barra superior que aparece al desplazar la cabecera.
class CabeceraPlegable extends StatelessWidget {
  const CabeceraPlegable({super.key, required this.desplazamiento, required this.titulo, this.umbral = 260});
  final ValueNotifier<double> desplazamiento;
  final String titulo;
  final double umbral;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
    valueListenable: desplazamiento,
    builder: (context, y, _) {
      final t = ((y - umbral) / 40).clamp(0.0, 1.0);
      final c = Theme.of(context).colorScheme;
      return SliverAppBar(
        pinned: true,
        toolbarHeight: 52,
        backgroundColor: c.surfaceContainerHigh.withValues(alpha: t),
        title: ExcludeSemantics(
          excluding: t < 1,
          child: Opacity(
            opacity: t,
            child: Text(titulo, style: Theme.of(context).textTheme.titleMedium),
          ),
        ),
      );
    },
  );
}
