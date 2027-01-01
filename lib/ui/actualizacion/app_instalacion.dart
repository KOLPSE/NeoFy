import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:window_manager/window_manager.dart';

import '../../core/app_config.dart';
import '../../core/relevo_actualizacion.dart';
import '../../core/settings.dart';
import '../../core/tema_store.dart';
import '../../core/traductor.dart';
import '../../core/updater.dart';
import 'anfitrion_actualizacion.dart' show fondoDeActualizacion;
import 'pantalla_actualizacion.dart';
import 'ventana.dart';

/// NeoFy reducido a la pantalla de actualización. Corre desde una copia en la
/// carpeta temporal y solo cuando el instalador no sabe trabajar con NeoFy
/// abierto: los anteriores a la 1.8.3.102 o si algo ha impedido hacerlo.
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
    haciaAtras: Updater.esMasNueva(
      widget.datos.versionActual,
      widget.datos.version,
    ),
    indice: widget.datos.mensaje,
  );
  PasoActualizacion _paso = PasoActualizacion.instalando;
  double _porcentaje = 60;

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
    for (var i = 0; i < 150 && !await _neofyCerrado(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  Future<bool> _neofyCerrado() async {
    try {
      final puerto = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        widget.puertoNeoFy,
      );
      await puerto.close();
      return true;
    } on SocketException {
      return false;
    }
  }

  Future<void> _instalar() async {
    final relevo = widget.relevo;
    setState(() {
      _paso = PasoActualizacion.instalando;
      _porcentaje = 60;
    });
    _charla.empezar();
    final instalado = await relevo.instalar(
      _datos.instalador,
      sinCerrar: false,
      alAvanzar: (leido) {
        if (!mounted || _paso != PasoActualizacion.instalando) return;
        final nuevo = porcentajeInstalando(leido);
        if (nuevo > _porcentaje) setState(() => _porcentaje = nuevo);
      },
    );
    if (!mounted) return;
    if (!instalado) {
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
    dejarPasoAOtraVentana();
    // Un instalador antiguo, al volver a una versión anterior, no avisa.
    final avisa = await relevo.progreso.exists();
    await Relevo.esperarA(
      relevo.neofyAbierto,
      Duration(seconds: avisa ? 30 : 4),
    );
    // Los instaladores anteriores a la 0.1.8 no abren NeoFy al terminar.
    if (!avisa && await _neofyCerrado()) return _abrirAnterior();
    exit(0);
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
      sonaba: _datos.sonaba,
      charla: _charla,
      alReintentar: () => unawaited(_reintentar()),
      alVolver: File(_datos.programa).existsSync()
          ? () => unawaited(_abrirAnterior())
          : null,
    ),
  );
}
