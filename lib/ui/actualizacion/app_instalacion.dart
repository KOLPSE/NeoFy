import 'dart:async';
import 'dart:ffi' show DynamicLibrary, DynamicLibraryExtension, Int32, Uint32;
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:window_manager/window_manager.dart';

import '../../core/app_config.dart';
import '../../core/relevo_actualizacion.dart';
import '../../core/settings.dart';
import '../../core/tema_store.dart';
import '../../core/traductor.dart';
import 'anfitrion_actualizacion.dart' show fondoDeActualizacion;
import 'pantalla_actualizacion.dart';
import 'ventana.dart';

/// NeoFy reducido a la pantalla de actualización. Corre desde una copia en la
/// carpeta temporal, porque el instalador sustituye el programa de verdad.
Future<void> abrirPantallaDeInstalacion({required int puertoNeoFy}) async {
  await windowManager.ensureInitialized();
  final relevo = Relevo();
  final datos = await relevo.leer();
  if (datos == null) exit(1);
  final config = await AppConfig.load();
  final temas = TemaStore(config);
  final preview = Settings(config).enModoPreview;

  await windowManager.setTitle(nombreVentanaNeoFy(preview: preview));
  await windowManager.setMinimumSize(const Size(820, 560));
  await colocarVentana(datos.ventana);
  await windowManager.setPreventClose(true);

  runApp(
    _AppInstalacion(
      relevo: relevo,
      datos: datos,
      temas: temas,
      puertoNeoFy: puertoNeoFy,
      traductor: Traductor(
        localeEfectivo: () => Settings(config).localeEfectivo,
      ),
    ),
  );
}

class _AppInstalacion extends StatelessWidget {
  const _AppInstalacion({
    required this.relevo,
    required this.datos,
    required this.temas,
    required this.traductor,
    required this.puertoNeoFy,
  });

  final Relevo relevo;
  final DatosDeRelevo datos;
  final TemaStore temas;
  final Traductor traductor;
  final int puertoNeoFy;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: temas.themeDataClaro,
    darkTheme: temas.themeDataOscuro,
    themeMode: temas.modo,
    themeAnimationDuration: Duration.zero,
    home: TraductorScope(
      notifier: traductor,
      child: _Instalacion(
        relevo: relevo,
        datos: datos,
        puertoNeoFy: puertoNeoFy,
        traductor: traductor,
      ),
    ),
  );
}

class _Instalacion extends StatefulWidget {
  const _Instalacion({
    required this.relevo,
    required this.datos,
    required this.puertoNeoFy,
    required this.traductor,
  });

  final Relevo relevo;
  final DatosDeRelevo datos;
  final int puertoNeoFy;
  final Traductor traductor;

  @override
  State<_Instalacion> createState() => _InstalacionState();
}

class _InstalacionState extends State<_Instalacion> with WindowListener {
  late DatosDeRelevo _datos = widget.datos;
  late final CharlaActualizacion _charla = CharlaActualizacion(
    memoria: widget.datos.memoria,
    sinPremium: widget.datos.sinPremium,
    sonando: false,
    indice: widget.datos.mensaje,
  );
  PasoActualizacion _paso = PasoActualizacion.instalando;
  double _porcentaje = 60;
  Timer? _mirando;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    _charla.empezar();
    unawaited(traducirPantallaDeActualizacion(widget.traductor));
    unawaited(_empezar());
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    _mirando?.cancel();
    _charla.dispose();
    super.dispose();
  }

  Future<void> _empezar() async {
    await WidgetsBinding.instance.endOfFrame;
    // Windows puede saltarse la primera orden de mostrar la ventana, la que da
    // el programa con el primer fotograma.
    await windowManager.show();
    if (_datos.maximizada) await windowManager.maximize();
    await windowManager.setClosable(false);
    await windowManager.focus();
    await widget.relevo.avisar(widget.relevo.pantallaLista);
    await _esperarAQueCierreNeoFy();
    await _instalar();
  }

  /// NeoFy tiene este puerto ocupado mientras está abierto.
  Future<void> _esperarAQueCierreNeoFy() async {
    for (var i = 0; i < 150; i++) {
      try {
        final puerto = await ServerSocket.bind(
          InternetAddress.loopbackIPv4,
          widget.puertoNeoFy,
        );
        await puerto.close();
        return;
      } on SocketException {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  }

  Future<void> _instalar() async {
    final relevo = widget.relevo;
    setState(() {
      _paso = PasoActualizacion.instalando;
      _porcentaje = 60;
    });
    _charla.empezar();
    _mirando?.cancel();
    _mirando = Timer.periodic(const Duration(milliseconds: 120), (_) async {
      final leido = await relevo.leerProgreso();
      if (!mounted || _paso != PasoActualizacion.instalando) return;
      final nuevo = 60 + (leido ?? 0) * 0.39;
      if (nuevo > _porcentaje) setState(() => _porcentaje = nuevo);
    });
    var codigo = -1;
    try {
      final instalador = await Process.start(_datos.instalador, [
        '/VERYSILENT',
        '/SUPPRESSMSGBOXES',
        '/NOCANCEL',
        '/NORESTART',
        '/PROGRESO=${relevo.progreso.path}',
      ]);
      unawaited(instalador.stdout.drain<void>());
      unawaited(instalador.stderr.drain<void>());
      // El instalador abre NeoFy justo antes de terminar.
      codigo = await Future.any([
        instalador.exitCode,
        Relevo.esperarA(
          relevo.neofyAbierto,
          const Duration(minutes: 10),
        ).then((visto) => visto ? 0 : -1),
      ]);
    } on ProcessException catch (e) {
      debugPrint('No se pudo abrir el instalador: $e');
    }
    _mirando?.cancel();
    if (!mounted) return;
    if (codigo != 0) {
      await windowManager.setClosable(true);
      setState(() => _paso = PasoActualizacion.sinInstalar);
      _charla.parar();
      return;
    }
    setState(() {
      _paso = PasoActualizacion.abriendo;
      _porcentaje = 100;
    });
    _charla.parar();
    _dejarPasoANeoFy();
    // Un instalador antiguo, al volver de Preview a Estable, no avisa.
    final avisa = await relevo.progreso.exists();
    await Relevo.esperarA(
      relevo.neofyAbierto,
      Duration(seconds: avisa ? 30 : 4),
    );
    exit(0);
  }

  /// Permite que la ventana nueva se ponga delante de esta.
  void _dejarPasoANeoFy() {
    if (!Platform.isWindows) return;
    const cualquiera = 0xFFFFFFFF;
    DynamicLibrary.open('user32.dll')
        .lookupFunction<Int32 Function(Uint32), int Function(int)>(
          'AllowSetForegroundWindow',
        )
        .call(cualquiera);
  }

  Future<void> _abrirAnterior() async {
    try {
      await Process.start(
        _datos.programa,
        const [],
        workingDirectory: p.dirname(_datos.programa),
        mode: ProcessStartMode.detached,
      );
    } on ProcessException catch (e) {
      debugPrint('No se pudo abrir NeoFy: $e');
      return;
    }
    exit(0);
  }

  Future<void> _reintentar() async {
    await windowManager.setClosable(false);
    await _instalar();
  }

  @override
  void onWindowClose() {
    if (_paso == PasoActualizacion.sinInstalar) exit(0);
  }

  @override
  void onWindowMoved() => unawaited(_recordarVentana());

  @override
  void onWindowResized() => unawaited(_recordarVentana());

  @override
  void onWindowMaximize() => unawaited(_recordarVentana());

  @override
  void onWindowUnmaximize() => unawaited(_recordarVentana());

  /// La versión nueva se abre donde se haya dejado esta ventana.
  Future<void> _recordarVentana() async {
    final maximizada = await windowManager.isMaximized();
    _datos = _datos.conVentana(
      maximizada ? _datos.ventana : await leerVentana(),
      maximizada: maximizada,
    );
    await widget.relevo.guardar(_datos);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: fondoDeActualizacion(Theme.of(context).colorScheme),
    body: PantallaActualizacion(
      paso: _paso,
      version: _datos.version,
      versionActual: _datos.versionActual,
      porcentaje: _porcentaje,
      logoDesde: _datos.logoDesde,
      charla: _charla,
      alReintentar: () => unawaited(_reintentar()),
      alVolver: File(_datos.programa).existsSync()
          ? () => unawaited(_abrirAnterior())
          : null,
    ),
  );
}
