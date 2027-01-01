import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/registro_memoria.dart';
import '../../core/traductor.dart';
import 'logo_vivo.dart';
import 'medidas.dart';

enum PasoActualizacion {
  descargando,
  instalando,
  abriendo,
  sinDescarga,
  sinInstalar;

  bool get esFallo => this == sinDescarga || this == sinInstalar;
}

const _conMusica = 1;
const _conMemoria = 2;
const _mensajes = [
  'Nuevas funciones en camino.',
  'La música sigue sonando. Al terminar, NeoFy se vuelve a abrir solo.',
  '¿Sabías que NeoFy usaba {mb} MB de memoria hace 5 minutos?',
  'Con Ctrl + K abres la búsqueda desde cualquier sitio.',
  'Se conservan tus ajustes, tu sesión y tus descargas.',
  '¿Suena otra canción? Cámbiala con ⋯ y «Elegir en YouTube».',
  'El modo rendimiento cambia las carátulas por colores y gasta menos memoria.',
  'Pulsa F1 para ver todos los atajos.',
  'Pasa tus cuentas al móvil con un código QR desde Ajustes.',
];

/// Cuando no suena nada, y siempre si NeoFy tiene que cerrarse para instalar.
const _sinMusica = 'Al terminar, NeoFy se vuelve a abrir solo.';

/// Cuando la ventana no se cierra en ningún momento.
const _conMusicaAbierto = 'La música sigue sonando mientras se instala.';
const _sinMusicaAbierto = 'NeoFy se actualiza sin cerrar la ventana.';

/// Cuando NeoFy lleva menos de cinco minutos abierto.
const _memoriaReciente = '¿Sabías que NeoFy usa {mb} MB de memoria?';

const _titulos = {
  PasoActualizacion.descargando: 'Descargando NeoFy {v}',
  PasoActualizacion.instalando: 'Instalando NeoFy {v}',
  PasoActualizacion.abriendo: 'Abriendo NeoFy {v}',
  PasoActualizacion.sinDescarga: 'No se ha podido descargar',
  PasoActualizacion.sinInstalar: 'No se ha podido instalar',
};
const _notas = {
  PasoActualizacion.abriendo: 'Tu canción te espera donde la dejaste.',
  PasoActualizacion.sinDescarga:
      'Comprueba tu conexión. Mientras tanto, sigues en NeoFy {v}.',
  PasoActualizacion.sinInstalar: 'NeoFy {v} sigue funcionando como antes.',
};

/// En vez de la nota de siempre, si estaba sonando algo.
const _vuelveLaMusica = 'La música vuelve enseguida.';

/// La descarga llena la barra hasta aquí; la instalación, el resto.
const double kPorcentajeDescarga = 60;

double porcentajeInstalando(int leido) => kPorcentajeDescarga + leido * 0.39;

/// Pide de antemano las traducciones que no están en el diccionario: durante la
/// instalación ya salen de la caché.
Future<void> traducirPantallaDeActualizacion(Traductor traductor) async {
  if (!traductor.traduceUi) return;
  await Future.wait([
    for (final t in [
      ..._mensajes,
      _sinMusica,
      _conMusicaAbierto,
      _sinMusicaAbierto,
      _vuelveLaMusica,
      _memoriaReciente,
      ..._titulos.values,
      ..._notas.values,
      'Abrir NeoFy {v}',
      'Volver a NeoFy',
      'Reintentar',
    ])
      traductor.traducirUi(t),
  ]);
}

String _texto(BuildContext context, String plantilla) {
  final traducido = TraductorScope.of(context).cacheUi(plantilla);
  if (traducido == null) return plantilla;
  for (final hueco in const ['{v}', '{mb}']) {
    // Un traductor automático puede comerse el hueco del número.
    if (plantilla.contains(hueco) && !traducido.contains(hueco)) {
      return plantilla;
    }
  }
  return traducido;
}

/// Los mensajes de debajo de la barra, uno detrás de otro.
class CharlaActualizacion extends ChangeNotifier {
  CharlaActualizacion({
    required this.memoria,
    required this.sinPremium,
    required this.sonando,
    this.sinCerrar = false,
    this.haciaAtras = false,
    this._indice = 0,
  });

  final MemoriaPasada memoria;
  final bool sinPremium;
  final bool sonando;

  /// NeoFy sigue abierto durante la instalación.
  final bool sinCerrar;

  /// Se vuelve a una versión anterior: no trae funciones nuevas.
  final bool haciaAtras;

  String get _sobreLaMusica => switch ((sinCerrar, sonando)) {
    (true, true) => _conMusicaAbierto,
    (true, false) => _sinMusicaAbierto,
    (false, true) => _mensajes[_conMusica],
    (false, false) => _sinMusica,
  };

  int _indice;
  int get indice => _indice;
  Timer? _turno;

  static const _normal = Duration(milliseconds: 3600);

  /// El de la memoria se queda más rato, para que se vea cambiar el número.
  static const _largo = Duration(milliseconds: 8400);

  void empezar({Duration? primero}) {
    _turno?.cancel();
    _turno = Timer(primero ?? _duracion, _otro);
  }

  Duration get _duracion => _indice == _conMemoria ? _largo : _normal;

  void _otro() {
    do {
      _indice = (_indice + 1) % _mensajes.length;
    } while (!_procede(_indice));
    notifyListeners();
    _turno = Timer(_duracion, _otro);
  }

  bool _procede(int i) => switch (i) {
    0 => !haciaAtras,
    _conMemoria => memoria.megas.isNotEmpty,
    5 => sinPremium,
    _ => true,
  };

  void parar() {
    _turno?.cancel();
    _turno = null;
  }

  @override
  void dispose() {
    parar();
    super.dispose();
  }
}

/// Lo que se ve mientras NeoFy se descarga, se instala y se vuelve a abrir.
class PantallaActualizacion extends StatelessWidget {
  const PantallaActualizacion({
    super.key,
    required this.paso,
    required this.version,
    required this.versionActual,
    required this.porcentaje,
    required this.logoDesde,
    this.charla,
    this.entrando = false,
    this.verLogo = true,
    this.verTextos = true,
    this.continua = false,
    this.sonaba = false,
    this.alReintentar,
    this.alVolver,
  });

  final PasoActualizacion paso;
  final String version;
  final String versionActual;

  /// De 0 a 100.
  final double porcentaje;
  final DateTime logoDesde;
  final CharlaActualizacion? charla;

  /// Primera aparición: la barra nace de la gota y los textos entran en orden.
  final bool entrando;
  final bool verLogo;
  final bool verTextos;

  /// Sigue a la misma pantalla de otra ventana: nada vuelve a aparecer.
  final bool continua;
  final bool sonaba;
  final VoidCallback? alReintentar;
  final VoidCallback? alVolver;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, caja) {
      final m = MedidasActualizacion.de(caja.biggest);
      final quieto = MediaQuery.disableAnimationsOf(context);
      return Stack(
        fit: StackFit.expand,
        children: [
          if (verLogo)
            Positioned(
              key: const ValueKey('logo'),
              top: m.arribaLogo,
              left: 0,
              right: 0,
              child: Center(
                child: LogoVivo(
                  lado: m.lado,
                  desde: logoDesde,
                  modo: paso.esFallo
                      ? ModoLogo.quieto
                      : paso == PasoActualizacion.abriendo
                      ? (continua ? ModoLogo.quieto : ModoLogo.lista)
                      : ModoLogo.cargando,
                ),
              ),
            ),
          // Con clave: el logo llega después y no debe hacer que los textos
          // vuelvan a entrar.
          Positioned.fill(
            key: const ValueKey('textos'),
            child: AnimatedOpacity(
              opacity: verTextos ? 1 : 0,
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeIn,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Positioned(
                    top: m.arribaBloque,
                    left: 24,
                    right: 24,
                    child: _bloque(context, m, entrando && !quieto),
                  ),
                  Positioned(
                    left: 24,
                    right: 24,
                    bottom: m.margenBotones,
                    child: Entrada(
                      activa: entrando && !quieto,
                      retraso: 1800,
                      dura: 800,
                      child: _botones(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget _bloque(BuildContext context, MedidasActualizacion m, bool entra) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    final oscuro = colores.brightness == Brightness.dark;
    final titulo = _texto(
      context,
      _titulos[paso]!,
    ).replaceAll('{v}', version);
    final nota = paso == PasoActualizacion.abriendo && sonaba
        ? _vuelveLaMusica
        : _notas[paso];
    final estiloNota = tema.textTheme.bodyLarge?.copyWith(
      fontSize: 16,
      height: 1.5,
      fontWeight: FontWeight.w400,
      letterSpacing: 0,
      color: colores.onSurfaceVariant,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          liveRegion: true,
          label: titulo,
          excludeSemantics: true,
          child: _Titulo(
            titulo,
            entra: entra,
            continua: continua,
            style: tema.textTheme.headlineMedium?.copyWith(
              fontSize: m.titulo,
              height: 1.2,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.01 * m.titulo,
              color: colores.onSurface,
            ),
          ),
        ),
        const SizedBox(height: 24),
        Semantics(
          value: '${porcentaje.floor()} %',
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: porcentaje),
            duration: const Duration(milliseconds: 260),
            builder: (context, valor, _) => _Barra(
              ancho: m.anchoBarra,
              fraccion: (valor / 100).clamp(0.0, 1.0),
              entra: entra,
              color: paso.esFallo ? colores.error : colores.primary,
              carril: colores.onSurface.withValues(alpha: oscuro ? 0.2 : 0.15),
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (nota == null) ...[
          Entrada(
            activa: entra,
            retraso: 1100,
            dura: 700,
            child: Text(
              '${porcentaje.floor()} %',
              style: tema.textTheme.titleMedium?.copyWith(
                fontSize: 18,
                height: 1.3,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: colores.onSurface,
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: nota != null
              ? Text(
                  _texto(context, nota).replaceAll(
                    '{v}',
                    versionActual,
                  ),
                  textAlign: TextAlign.center,
                  style: estiloNota,
                )
              : _mensaje(context, entra, estiloNota),
        ),
      ],
    );
  }

  Widget _mensaje(BuildContext context, bool entra, TextStyle? estilo) {
    final c = charla;
    if (c == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) => Entrada(
        key: ValueKey(c.indice),
        activa: !MediaQuery.disableAnimationsOf(context),
        retraso: entra && c.indice == 0 ? 1450 : 0,
        dura: entra && c.indice == 0 ? 800 : 550,
        child: c.indice == _conMemoria
            ? _Memoria(memoria: c.memoria, style: estilo)
            : Text(
                _texto(
                  context,
                  c.indice == _conMusica
                      ? c._sobreLaMusica
                      : _mensajes[c.indice],
                ),
                textAlign: TextAlign.center,
                style: estilo,
              ),
      ),
    );
  }

  Widget _botones(BuildContext context) {
    final medida = const ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(0, 44)),
      padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 24)),
    );
    Widget secundario(String texto, VoidCallback? accion) => OutlinedButton(
      onPressed: accion,
      style: medida,
      child: Text(_texto(context, texto).replaceAll('{v}', versionActual)),
    );
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 12,
      runSpacing: 12,
      children: [
        // Mientras todo va bien no hay nada que pulsar: la descarga acaba antes
        // de que dé tiempo a cancelarla.
        if (paso.esFallo) ...[
          if (alVolver != null)
            secundario(
              paso == PasoActualizacion.sinDescarga
                  ? 'Volver a NeoFy'
                  : 'Abrir NeoFy {v}',
              alVolver,
            ),
          FilledButton(
            autofocus: true,
            onPressed: alReintentar,
            style: medida,
            child: Text(_texto(context, 'Reintentar')),
          ),
        ],
      ],
    );
  }
}

/// El número cambia cada dos segundos con lo que gastaba NeoFy cinco minutos
/// antes de ese momento.
class _Memoria extends StatefulWidget {
  const _Memoria({required this.memoria, required this.style});

  final MemoriaPasada memoria;
  final TextStyle? style;

  @override
  State<_Memoria> createState() => _MemoriaState();
}

class _MemoriaState extends State<_Memoria> {
  late final Timer _pulso = Timer.periodic(
    RegistroDeMemoria.cada,
    (_) => setState(() => _vuelta++),
  );
  int _vuelta = 0;

  @override
  void initState() {
    super.initState();
    _pulso;
  }

  @override
  void dispose() {
    _pulso.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final megas = widget.memoria.en(DateTime.now()) ?? 0;
    final partes = _texto(
      context,
      widget.memoria.completa ? _mensajes[_conMemoria] : _memoriaReciente,
    ).split('{mb}');
    final fuerte = widget.style?.copyWith(
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
      color: Theme.of(context).colorScheme.onSurface,
    );
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: partes.first),
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 28),
              child: Entrada(
                key: ValueKey(_vuelta),
                activa: _vuelta > 0 && !MediaQuery.disableAnimationsOf(context),
                dura: 400,
                sube: 9,
                child: Text(
                  '$megas',
                  textAlign: TextAlign.center,
                  style: fuerte,
                ),
              ),
            ),
          ),
          TextSpan(text: partes.last),
        ],
      ),
      textAlign: TextAlign.center,
      style: widget.style,
    );
  }
}

/// El título sube palabra a palabra al aparecer. Al cambiar de paso solo se
/// mueve la que cambia.
class _Titulo extends StatelessWidget {
  const _Titulo(
    this.texto, {
    required this.entra,
    required this.continua,
    required this.style,
  });

  final String texto;
  final bool entra;
  final bool continua;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final palabras = texto.split(' ');
    final quieto = MediaQuery.disableAnimationsOf(context);
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: (style?.fontSize ?? 30) * 0.25,
      children: [
        for (final (i, palabra) in palabras.indexed)
          ClipRect(
            child: Entrada(
              key: ValueKey('$i $palabra'),
              activa: !quieto && !continua && (entra || i == 0),
              retraso: entra ? 380 + 90 * i.clamp(0, 2) : 0,
              dura: entra ? 750 : 600,
              curva: const Cubic(0.16, 1, 0.3, 1),
              sube: (style?.fontSize ?? 30) * 1.26,
              funde: false,
              child: Text(palabra, style: style),
            ),
          ),
      ],
    );
  }
}

class _Barra extends StatefulWidget {
  const _Barra({
    required this.ancho,
    required this.fraccion,
    required this.entra,
    required this.color,
    required this.carril,
  });

  final double ancho;
  final double fraccion;
  final bool entra;
  final Color color;
  final Color carril;

  @override
  State<_Barra> createState() => _BarraState();
}

class _BarraState extends State<_Barra> with SingleTickerProviderStateMixin {
  late final AnimationController _nace = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1350),
    value: widget.entra ? 0 : 1,
  );

  @override
  void initState() {
    super.initState();
    if (widget.entra) _nace.forward();
  }

  @override
  void dispose() {
    _nace.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(widget.ancho, MedidasActualizacion.altoBarra),
    painter: _PintorBarra(widget, _nace),
  );
}

class _PintorBarra extends CustomPainter {
  _PintorBarra(this.barra, this.nace) : super(repaint: nace);

  final _Barra barra;
  final Animation<double> nace;

  static const _abre = Cubic(0.3, 0, 0.1, 1);
  static const _luz = Cubic(0.5, 0, 0.2, 1);

  @override
  void paint(Canvas canvas, Size size) {
    const radio = Radius.circular(MedidasActualizacion.altoBarra / 2);
    void tramo(double desde, double hasta, Color color) {
      if (hasta <= desde) return;
      canvas.drawRRect(
        RRect.fromLTRBR(
          size.width * desde,
          0,
          size.width * hasta,
          size.height,
          radio,
        ),
        Paint()..color = color,
      );
    }

    canvas.clipRRect(RRect.fromRectAndRadius(Offset.zero & size, radio));
    final ms = nace.value * 1350;
    if (ms >= 1350) {
      tramo(0, 1, barra.carril);
      tramo(0, barra.fraccion, barra.color);
      return;
    }
    // La gota se estira hasta ser la barra entera y luego se recoge hasta el
    // progreso real.
    double t(double a, double b) => ((ms - a) / (b - a)).clamp(0.0, 1.0);
    final abierta = _abre.transform(t(100, 600));
    tramo(0.5 - abierta / 2, 0.5 + abierta / 2, barra.carril);
    final crece = _luz.transform(t(100, 600));
    final recoge = _luz.transform(t(775, 1338));
    tramo(
      0.5 - crece / 2,
      recoge > 0
          ? 1 + (barra.fraccion - 1) * recoge
          : 0.5 + crece / 2,
      barra.color,
    );
  }

  @override
  bool shouldRepaint(_PintorBarra viejo) =>
      viejo.barra.fraccion != barra.fraccion ||
      viejo.barra.color != barra.color ||
      viejo.barra.carril != barra.carril ||
      viejo.barra.ancho != barra.ancho;
}

/// Aparición con retraso: sube [sube] píxeles y, si [funde], va ganando
/// opacidad. Para repetirla, cámbiale la clave.
class Entrada extends StatefulWidget {
  const Entrada({
    super.key,
    required this.activa,
    required this.child,
    this.retraso = 0,
    this.dura = 500,
    this.sube = 8,
    this.funde = true,
    this.curva = Curves.easeOutCubic,
  });

  final bool activa;
  final int retraso;
  final int dura;
  final double sube;
  final bool funde;
  final Curve curva;
  final Widget child;

  @override
  State<Entrada> createState() => _EntradaState();
}

class _EntradaState extends State<Entrada>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.retraso + widget.dura),
    value: widget.activa ? 0 : 1,
  );
  late final Animation<double> _v = CurvedAnimation(
    parent: _c,
    curve: Interval(
      widget.retraso / (widget.retraso + widget.dura),
      1,
      curve: widget.curva,
    ),
  );

  @override
  void initState() {
    super.initState();
    if (widget.activa) _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _v,
    builder: (context, hijo) {
      final v = _v.value;
      return Opacity(
        opacity: widget.funde ? v.clamp(0.0, 1.0) : 1,
        child: Transform.translate(
          offset: Offset(0, (1 - v) * widget.sube),
          child: hijo,
        ),
      );
    },
    child: widget.child,
  );
}
