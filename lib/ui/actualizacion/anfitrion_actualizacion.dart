import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:path/path.dart' as p;
import 'package:window_manager/window_manager.dart';

import '../../core/carga_visible.dart';
import '../../core/media_keys.dart';
import '../../core/registro_memoria.dart';
import '../../core/relevo_actualizacion.dart';
import '../../core/traductor.dart';
import '../../core/updater.dart';
import 'logo_vivo.dart';
import 'pantalla_actualizacion.dart';
import 'ventana.dart';
import 'vinilo.dart';

/// Lo que necesita la pantalla para actualizar NeoFy.
class PeticionActualizacion {
  const PeticionActualizacion({
    required this.updater,
    required this.memoria,
    required this.traductor,
    required this.salir,
    this.hoja,
    this.alTapar,
  });

  final Updater updater;
  final MemoriaPasada memoria;
  final Traductor traductor;

  /// Cierra NeoFy del todo.
  final Future<void> Function() salir;

  /// Caja del panel de Ajustes en la pantalla.
  final RenderBox? hoja;

  /// Ya no se ve la interfaz: es el momento de cerrar lo que estuviera abierto.
  final VoidCallback? alTapar;
}

enum _Fase { nada, preparando, tragando, pantalla, volviendo }

/// Envuelve NeoFy entero. Al actualizar se traga la interfaz y enseña el
/// progreso; al abrirse la versión nueva la devuelve.
class AnfitrionActualizacion extends StatefulWidget {
  const AnfitrionActualizacion({
    super.key,
    required this.child,
    this.relevo,
    this.localeEfectivo,
    this.alVerse,
  });

  final Widget child;

  /// Solo al abrirse justo después de actualizar.
  final DatosDeRelevo? relevo;
  final String Function()? localeEfectivo;
  final VoidCallback? alVerse;

  static AnfitrionActualizacionState? de(BuildContext context) =>
      context.findAncestorStateOfType<AnfitrionActualizacionState>();

  @override
  State<AnfitrionActualizacion> createState() => AnfitrionActualizacionState();
}

class AnfitrionActualizacionState extends State<AnfitrionActualizacion>
    with SingleTickerProviderStateMixin {
  final GlobalKey _interfaz = GlobalKey();
  final ValueNotifier<double> _reloj = ValueNotifier(0);
  late final Ticker _ticker;

  /// Lo pone quien tiene el reproductor: cambia los mensajes. [suenaAqui] es
  /// `false` si la música sale por otro dispositivo.
  ({bool sonando, bool suenaAqui, bool sinPremium}) Function()? reproduccion;

  /// Lo pone también él: baja la música, lo guarda todo y suelta lo que usará la
  /// versión nueva. La ventana sigue abierta.
  Future<void> Function()? ceder;

  /// Lo que necesita una versión antigua para abrirse sin login. Aquí `ceder`
  /// deja a este NeoFy con la sesión, para poder prestarla.
  ({
    Future<void> Function() ceder,
    Future<String> Function() token,
    String clientId,
  }) Function()? prestar;

  /// La pantalla tapa NeoFy.
  final ValueNotifier<bool> ocupado = ValueNotifier(false);

  _Fase _fase = _Fase.nada;
  bool _textos = false;
  bool _entrando = false;
  bool _tapado = false;
  bool _relevando = false;
  bool _sinInstalar = false;
  bool _yendo = false;

  /// NeoFy sigue abierto mientras se instala.
  bool _sinCerrar = false;

  /// Lo instalado hasta ahora, de 0 a 100, con NeoFy abierto.
  int? _instalado;
  bool _cediendo = false;
  bool _sonaba = false;
  List<double>? _ventana;

  PeticionActualizacion? _peticion;
  CharlaActualizacion? _charla;
  Traductor? _traductor;
  FotoDeNeoFy? _foto;
  Rect? _sitioLogo;
  DateTime _logoDesde = DateTime.now();

  final Relevo _relevo = Relevo();
  Future<bool> _copia = Future.value(false);
  Completer<void> _entrada = Completer();
  Timer? _limite;
  Timer? _finEntrando;
  final Completer<void> _lista = Completer();

  bool get _abriendo =>
      _cediendo || (widget.relevo != null && _peticion == null);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_alPasarElTiempo);
    unawaited(cargarVinilo());
    final relevo = widget.relevo;
    if (relevo == null) return;
    final locale = widget.localeEfectivo;
    if (locale != null) _traductor = Traductor(localeEfectivo: locale);
    _logoDesde = relevo.logoDesde;
    _fase = _Fase.pantalla;
    _textos = true;
    ocupado.value = true;
    LogoNeoFy.aparte.value = true;
    unawaited(_devolver());
  }

  @override
  void dispose() {
    _limite?.cancel();
    _finEntrando?.cancel();
    _peticion?.updater.removeListener(_alCambiarUpdater);
    _charla?.dispose();
    if (_peticion == null) _traductor?.dispose();
    _ticker.dispose();
    _reloj.dispose();
    ocupado.dispose();
    _foto?.soltar();
    super.dispose();
  }

  bool get _seMueve => !MediaQuery.disableAnimationsOf(context);

  Future<FotoDeNeoFy?> _fotografiar({RenderBox? hoja}) async {
    final escala = MediaQuery.devicePixelRatioOf(context);
    final programa = await cargarVinilo();
    final caja = _interfaz.currentContext?.findRenderObject();
    if (programa == null || caja is! RenderRepaintBoundary) return null;
    Rect? sitio;
    if (hoja != null && hoja.attached) {
      sitio = hoja.localToGlobal(Offset.zero, ancestor: caja) & hoja.size;
    }
    final ui.Image imagen;
    try {
      imagen = await caja.toImage(pixelRatio: escala);
    } catch (_) {
      return null;
    }
    return FotoDeNeoFy(imagen: imagen, programa: programa, hoja: sitio);
  }

  // ---- Actualizar

  Future<void> empezar(PeticionActualizacion peticion) async {
    if (_fase != _Fase.nada) return;
    _peticion = peticion;
    _traductor = peticion.traductor;
    _charla?.dispose();
    final suena = reproduccion?.call();
    // Cualquier versión posterior a esta trae un instalador que sabe trabajar
    // con NeoFy abierto. Al volver a una anterior puede que no.
    _sinCerrar =
        Platform.isWindows &&
        ceder != null &&
        Updater.esMasNueva(
          peticion.updater.versionDisponible ?? '',
          peticion.updater.versionActual,
        );
    final haciaAtras = Updater.esMasNueva(
      peticion.updater.versionActual,
      peticion.updater.versionDisponible ?? '',
    );
    _charla = CharlaActualizacion(
      memoria: peticion.memoria,
      haciaAtras: haciaAtras,
      indice: haciaAtras ? 1 : 0,
      sinPremium: suena?.sinPremium ?? false,
      sonando: suena?.sonando ?? false,
      sinCerrar: _sinCerrar,
    );
    _instalado = null;
    _cediendo = false;
    _entrada = Completer();
    _relevando = false;
    _sinInstalar = false;
    _textos = false;
    _yendo = false;
    unawaited(
      traducirPantallaDeActualizacion(peticion.traductor).then((_) {
        if (mounted) setState(() {});
      }),
    );
    // La descarga no espera a la animación.
    peticion.updater.addListener(_alCambiarUpdater);
    unawaited(peticion.updater.descargar());
    if (!_sinCerrar) _prepararCopia();

    if (!_seMueve) return _sinAnimacion();
    final caja = _interfaz.currentContext?.findRenderObject();
    _sitioLogo = caja is RenderBox ? LogoNeoFy.sitioEn(caja) : null;
    setState(() => _fase = _Fase.preparando);
    ocupado.value = true;
    LogoNeoFy.aparte.value = true;
    await SchedulerBinding.instance.endOfFrame;
    if (!mounted) return;
    final foto = await _fotografiar(hoja: peticion.hoja);
    if (!mounted) return foto?.soltar();
    if (foto == null) return _sinAnimacion();
    _foto = foto;
    _reloj.value = 0;
    setState(() => _fase = _Fase.tragando);
    unawaited(_ticker.start());
    // Con la ventana minimizada no hay fotogramas que avancen la animación.
    _limite = Timer(
      Duration(milliseconds: (PintorVinilo.finEntrada * 1000).round() + 400),
      _acabarEntrada,
    );
    await SchedulerBinding.instance.endOfFrame;
    _taparInterfaz();
  }

  void _prepararCopia() {
    _copia = _copia.then((_) async {
      try {
        await _relevo.preparar(
          Directory(p.dirname(Platform.resolvedExecutable)),
        );
        return true;
      } catch (_) {
        return false;
      }
    });
  }

  void _sinAnimacion() {
    ocupado.value = true;
    setState(() => _fase = _Fase.tragando);
    _taparInterfaz();
    _acabarEntrada();
  }

  void _taparInterfaz() {
    if (!mounted) return;
    setState(() => _tapado = true);
    _peticion?.alTapar?.call();
  }

  void _alPasarElTiempo(Duration t) {
    final s = t.inMicroseconds / 1e6;
    if (_fase == _Fase.volviendo) {
      if (s >= PintorVinilo.finSalida) return _terminar();
      _reloj.value = s;
      return;
    }
    _reloj.value = s;
    if (s >= PintorVinilo.entranTextos && !_textos) {
      setState(() => _ponerTextos());
    }
    if (s >= PintorVinilo.finEntrada) _acabarEntrada();
  }

  void _ponerTextos() {
    _textos = true;
    _entrando = true;
    _charla?.empezar(primero: const Duration(milliseconds: 5200));
    // Lo que cambie después ya no espera su turno para entrar.
    _finEntrando?.cancel();
    _finEntrando = Timer(const Duration(milliseconds: 2800), () {
      if (mounted) setState(() => _entrando = false);
    });
  }

  void _acabarEntrada() {
    _limite?.cancel();
    if (!mounted || _fase != _Fase.tragando) return;
    _ticker.stop();
    setState(() {
      _fase = _Fase.pantalla;
      _logoDesde = DateTime.now();
      if (!_textos) _ponerTextos();
    });
    _soltarFoto();
    if (!_entrada.isCompleted) _entrada.complete();
  }

  void _soltarFoto() {
    final foto = _foto;
    _foto = null;
    if (foto == null) return;
    // El último fotograma aún puede estar pintándose.
    SchedulerBinding.instance.addPostFrameCallback((_) => foto.soltar());
  }

  void _alCambiarUpdater() {
    if (!mounted) return;
    setState(() {});
    if (_peticion?.updater.estado == EstadoActualizacion.listaParaInstalar) {
      unawaited(_relevar());
    }
  }

  /// Instala la versión nueva y le deja el sitio. Si el instalador no puede
  /// trabajar con NeoFy abierto, la pantalla pasa a una copia mientras tanto.
  Future<void> _relevar() async {
    if (_relevando) return;
    _relevando = true;
    final peticion = _peticion!;
    await _entrada.future;
    // Que dé tiempo a que terminen de entrar los textos.
    await Future<void>.delayed(const Duration(milliseconds: 1800));
    if (!mounted || _peticion != peticion) return;
    final instalador = peticion.updater.instalador;
    if (_sinCerrar && instalador != null) {
      if (await _instalarAbierto(instalador)) return _cederSitio(peticion);
      if (!mounted) return;
      // El instalador ha dejado todo como estaba: se hace cerrando NeoFy.
      _sinCerrar = false;
      _prepararCopia();
    }
    var abierta = false;
    if (instalador != null && await _copia) {
      try {
        abierta = await _relevo.abrirPantalla(
          await _datosDeRelevo(peticion, instalador),
        );
      } catch (e) {
        debugPrint('No se pudo abrir la pantalla de instalación: $e');
      }
    }
    if (!abierta && !await peticion.updater.instalar()) {
      if (mounted) {
        setState(() {
          _instalado = null;
          _sinInstalar = true;
        });
      }
      return;
    }
    await ceder?.call();
    await peticion.salir();
  }

  Future<DatosDeRelevo> _datosDeRelevo(
    PeticionActualizacion peticion,
    File instalador,
  ) async {
    final minimizada = await windowManager.isMinimized();
    // Minimizada, Windows la sitúa fuera de la pantalla.
    if (!minimizada) _ventana = await leerVentana();
    return DatosDeRelevo(
      version: peticion.updater.versionDisponible ?? '',
      versionActual: peticion.updater.versionActual,
      instalador: instalador.path,
      programa: Platform.resolvedExecutable,
      ventana: _ventana ?? await leerVentana(),
      maximizada: await windowManager.isMaximized(),
      minimizada: minimizada,
      enfocada: await windowManager.isFocused(),
      memoria: peticion.memoria,
      mensaje: _charla?.indice ?? 0,
      sinPremium: _charla?.sinPremium ?? false,
      logoDesde: _logoDesde,
      sonaba: reproduccion?.call().suenaAqui ?? false,
      sigueAbierto: _sinCerrar,
    );
  }

  Future<bool> _instalarAbierto(File instalador) async {
    setState(() => _instalado = 0);
    // Cerrar la ventana a medias dejaría la instalación sin nadie que abra la
    // versión nueva.
    await windowManager.setClosable(false);
    if (!await windowManager.isMinimized()) _ventana = await leerVentana();
    final bien = await _relevo.instalar(
      instalador.path,
      sinCerrar: true,
      alAvanzar: (leido) {
        if (mounted && leido > (_instalado ?? 0)) {
          setState(() => _instalado = leido);
        }
      },
    );
    if (!bien) await windowManager.setClosable(true);
    return bien;
  }

  /// La versión nueva arranca sin verse, esta le cede la música y la sesión, y
  /// no se cierra hasta que la otra ventana está pintada justo encima.
  Future<void> _cederSitio(PeticionActualizacion peticion) async {
    final instalador = peticion.updater.instalador!;
    final datos = await _datosDeRelevo(peticion, instalador);
    _charla?.parar();
    if (mounted) {
      setState(() {
        _sonaba = datos.sonaba;
        _cediendo = true;
      });
    }
    await _soltarTeclas();
    final nuevo = await _relevo.abrirNuevo(datos);
    await ceder?.call();
    var visto = false;
    if (nuevo != null) {
      // La ventana puede haberse movido mientras tanto.
      await _relevo.guardar(
        (await _datosDeRelevo(peticion, instalador)).conVentana(
          _ventana ?? datos.ventana,
          maximizada: await windowManager.isMaximized(),
          sonaba: datos.sonaba,
        ),
      );
      dejarPasoAOtraVentana();
      await _relevo.avisar(_relevo.cedido);
      visto = await Relevo.esperarA(
        _relevo.neofyAbierto,
        const Duration(seconds: 25),
      );
      if (!visto) nuevo.kill();
    }
    if (!visto) await _abrirSinRelevo();
    // Ya está tapada: si se cerrase con su efecto, se notaría la sombra.
    quitarAnimacionesDeVentana(true);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    await peticion.salir();
  }

  /// Dos NeoFy no pueden tener a la vez las teclas multimedia.
  Future<void> _soltarTeclas() async {
    try {
      await MediaKeys.soltar();
    } catch (e) {
      debugPrint('No se pudieron soltar las teclas multimedia: $e');
    }
  }

  /// Algo ha fallado al pasar el sitio, pero la versión nueva está instalada.
  Future<void> _abrirSinRelevo() async {
    try {
      await Process.start(
        Platform.resolvedExecutable,
        const [],
        workingDirectory: p.dirname(Platform.resolvedExecutable),
        mode: ProcessStartMode.detached,
      );
    } on ProcessException catch (e) {
      debugPrint('No se pudo abrir NeoFy: $e');
    }
  }

  void _reintentar() {
    _relevando = false;
    final updater = _peticion?.updater;
    if (updater == null) return;
    setState(() {
      _entrando = false;
      _sinInstalar = false;
      _instalado = null;
    });
    unawaited(updater.descargar());
  }

  /// Tras un fallo se sigue en la versión de antes.
  void _volverANeoFy() {
    final updater = _peticion?.updater;
    updater?.removeListener(_alCambiarUpdater);
    updater?.volverAOfrecer();
    _charla?.parar();
    _limite?.cancel();
    _terminar();
  }

  // ---- Abrir la versión nueva

  /// NeoFy ya ha cargado: se puede enseñar.
  void interfazLista() {
    if (!_lista.isCompleted) _lista.complete();
  }

  Future<void> _devolver() async {
    await SchedulerBinding.instance.endOfFrame;
    widget.alVerse?.call();
    final traductor = _traductor;
    if (traductor != null) {
      unawaited(
        traducirPantallaDeActualizacion(traductor).then((_) {
          if (mounted) setState(() {});
        }),
      );
    }
    final minimo = Future<void>.delayed(const Duration(milliseconds: 1200));
    await Future.any([
      _lista.future,
      Future<void>.delayed(const Duration(seconds: 8)),
    ]);
    // NeoFy carga debajo: se enseña con sus listas y carátulas ya puestas.
    await CargaVisible.esperar();
    await minimo;
    if (!mounted) return;
    setState(() => _yendo = true);
    await Future<void>.delayed(const Duration(milliseconds: 340));
    if (!mounted) return;
    final foto = _seMueve ? await _fotografiar() : null;
    if (!mounted) return foto?.soltar();
    if (foto == null) return _terminar();
    final caja = _interfaz.currentContext?.findRenderObject();
    _sitioLogo = caja is RenderBox ? LogoNeoFy.sitioEn(caja) : null;
    _foto = foto;
    _reloj.value = 0;
    setState(() {
      _fase = _Fase.volviendo;
      _tapado = true;
    });
    unawaited(_ticker.start());
    _limite = Timer(const Duration(seconds: 4), _terminar);
  }

  void _terminar() {
    _limite?.cancel();
    if (!mounted || _fase == _Fase.nada) return;
    _ticker.stop();
    LogoNeoFy.aparte.value = false;
    setState(() {
      _fase = _Fase.nada;
      _tapado = false;
      _textos = false;
      _entrando = false;
      _peticion = null;
    });
    ocupado.value = false;
    _soltarFoto();
  }

  // ---- Pintar

  PasoActualizacion get _paso {
    if (_abriendo) return PasoActualizacion.abriendo;
    if (_sinInstalar) return PasoActualizacion.sinInstalar;
    if (_instalado != null) return PasoActualizacion.instalando;
    return _peticion?.updater.estado == EstadoActualizacion.fallo
        ? PasoActualizacion.sinDescarga
        : PasoActualizacion.descargando;
  }

  double get _porcentaje {
    if (_abriendo) return 100;
    final instalado = _instalado;
    if (instalado != null) return porcentajeInstalando(instalado);
    return (_peticion?.updater.progreso ?? 0) * kPorcentajeDescarga;
  }

  @override
  Widget build(BuildContext context) {
    final activo = _fase != _Fase.nada;
    return Stack(
      fit: StackFit.expand,
      children: [
        TickerMode(
          // Al abrir, NeoFy sigue cargando debajo y sus apariciones cuentan.
          enabled: !_tapado,
          child: ExcludeFocus(
            excluding: activo,
            child: Offstage(
              offstage: _tapado,
              child: RepaintBoundary(key: _interfaz, child: widget.child),
            ),
          ),
        ),
        if (activo) Positioned.fill(child: _capa(context)),
      ],
    );
  }

  Widget _capa(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    final fondo = fondoDeActualizacion(colores);
    if (_fase == _Fase.preparando) {
      // Mientras se hace la foto, el logo no desaparece de su sitio.
      return AbsorbPointer(
        child: CustomPaint(
          painter: _LogoEnSuSitio(_sitioLogo, _peticion?.hoja != null),
        ),
      );
    }
    final updater = _peticion?.updater;
    final relevo = widget.relevo;
    Widget capa = Material(
      color: fondo,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_fase == _Fase.tragando || _fase == _Fase.volviendo)
            RepaintBoundary(
              child: CustomPaint(
                painter: PintorVinilo(
                  reloj: _reloj,
                  foto: _foto,
                  logo: _sitioLogo,
                  fondo: fondo,
                  barra: colores.primary,
                  alReves: _fase == _Fase.volviendo,
                ),
              ),
            ),
          if (_textos && _fase != _Fase.volviendo)
            PantallaActualizacion(
              paso: _paso,
              version: updater?.versionDisponible ?? relevo?.version ?? '',
              versionActual:
                  updater?.versionActual ?? relevo?.versionActual ?? '',
              porcentaje: _porcentaje,
              logoDesde: _logoDesde,
              charla: _charla,
              entrando: _entrando,
              verLogo: _fase == _Fase.pantalla,
              verTextos: !_yendo,
              continua: relevo != null && _peticion == null,
              sonaba: _peticion == null ? relevo?.sonaba ?? false : _sonaba,
              alReintentar: _reintentar,
              alVolver: _volverANeoFy,
            ),
        ],
      ),
    );
    final traductor = _traductor;
    if (traductor != null) {
      capa = TraductorScope(notifier: traductor, child: capa);
    }
    return capa;
  }
}

/// Negro en los temas oscuros, blanco en los claros.
Color fondoDeActualizacion(ColorScheme colores) =>
    colores.brightness == Brightness.dark ? colores.surface : Colors.white;

class _LogoEnSuSitio extends CustomPainter {
  const _LogoEnSuSitio(this.sitio, this.bajoVelo);

  final Rect? sitio;
  final bool bajoVelo;

  @override
  void paint(Canvas canvas, Size size) {
    final s = sitio;
    if (s == null) return;
    canvas.translate(s.center.dx, s.center.dy);
    pintarLogo(canvas, s.width);
    if (bajoVelo) {
      canvas.drawCircle(Offset.zero, s.width / 2, Paint()..color = Colors.black54);
    }
  }

  @override
  bool shouldRepaint(_LogoEnSuSitio viejo) => viejo.sitio != sitio;
}
