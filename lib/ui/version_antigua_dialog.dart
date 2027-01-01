import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:window_manager/window_manager.dart';

import '../core/app_config.dart';
import '../core/traductor.dart' show TraductorScope;
import '../core/updater.dart';
import '../core/version_antigua.dart';
import 'paneles_neofy.dart';
import 'texto_traducido.dart';

typedef PrestamoDeSesion = ({
  Future<void> Function() ceder,
  Future<String> Function() token,
  String clientId,
});

/// Descarga [version], le deja el sitio y se queda esperando para volver. Este
/// NeoFy sigue abierto debajo: la antigua le pide a él la sesión.
Future<void> abrirVersionAntigua(
  BuildContext context, {
  required VersionPublicada version,
  required bool sinLogin,
  required PrestamoDeSesion prestamo,
  required Future<void> Function() salir,
}) {
  final traductor = TraductorScope.of(context);
  return mostrarPanelNeoFy<void>(
  // El de quien llama desaparece al ceder el sitio.
  context: Navigator.of(context, rootNavigator: true).context,
  key: const ValueKey('panel-version-antigua'),
  ancho: 400,
  barrierDismissible: false,
  contenido: (ctx) => TraductorScope(
    notifier: traductor,
    child: _VersionAntigua(
      version: version,
      sinLogin: sinLogin,
      prestamo: prestamo,
      salir: salir,
    ),
  ),
);
}

enum _Paso { descargando, abriendo, abierta, volviendo, fallo }

class _VersionAntigua extends StatefulWidget {
  const _VersionAntigua({
    required this.version,
    required this.sinLogin,
    required this.prestamo,
    required this.salir,
  });

  final VersionPublicada version;
  final bool sinLogin;
  final PrestamoDeSesion prestamo;
  final Future<void> Function() salir;

  @override
  State<_VersionAntigua> createState() => _VersionAntiguaState();
}

class _VersionAntiguaState extends State<_VersionAntigua> {
  late final VersionAntigua _antigua = VersionAntigua(
    version: widget.version.version,
    raiz: Directory(p.join(appDataDir().path, 'versiones')),
  );
  _Paso _paso = _Paso.descargando;
  double _progreso = 0;
  Object? _error;
  VersionAbierta? _abierta;

  /// NeoFy ya ha soltado el audio y la bandeja: para volver hay que reabrirlo.
  bool _cedido = false;

  @override
  void initState() {
    super.initState();
    unawaited(_empezar());
  }

  @override
  void dispose() {
    _antigua.cerrar();
    super.dispose();
  }

  void _pasarA(_Paso paso) {
    if (mounted) setState(() => _paso = paso);
  }

  Future<void> _empezar() async {
    try {
      await _antigua.descargar(widget.version.portable!, (fraccion) {
        if (mounted && (fraccion - _progreso >= 0.01 || fraccion == 1)) {
          setState(() => _progreso = fraccion);
        }
      });
      // Si se ha cancelado la descarga, no se abre nada.
      if (!mounted) return;
      _pasarA(_Paso.abriendo);
      // Sin bandeja, cerrar la ventana dejaría a la antigua sin sesión.
      await windowManager.setClosable(false);
      _cedido = true;
      await widget.prestamo.ceder();
      final abierta = await _antigua.abrir(
        token: widget.sinLogin ? widget.prestamo.token : null,
        clientId: widget.prestamo.clientId,
        credencialesDeAudio: File(
          p.join(appDataDir().path, 'librespot', 'credentials.json'),
        ),
      );
      _abierta = abierta;
      _pasarA(_Paso.abierta);
      await abierta.fin;
      await _volver();
    } catch (e) {
      debugPrint('No se pudo abrir NeoFy ${widget.version.version}: $e');
      _error = e;
      _pasarA(_Paso.fallo);
    }
  }

  Future<void> _volver() async {
    if (_paso == _Paso.volviendo) return;
    _pasarA(_Paso.volviendo);
    await _abierta?.cerrar();
    try {
      await Process.start(
        Platform.resolvedExecutable,
        const [],
        workingDirectory: p.dirname(Platform.resolvedExecutable),
        mode: ProcessStartMode.detached,
      );
    } on ProcessException catch (e) {
      debugPrint('No se pudo volver a abrir NeoFy: $e');
    }
    await widget.salir();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final gris = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final nombre = 'NeoFy ${widget.version.version}';
    final titulo = switch (_paso) {
      _Paso.descargando => 'Descargando $nombre',
      _Paso.abriendo => 'Abriendo $nombre',
      _Paso.abierta => '$nombre está abierto',
      _Paso.volviendo => 'Volviendo a NeoFy $kVersion',
      _Paso.fallo => 'No se ha podido abrir $nombre',
    };
    return PopScope(
      canPop: !_cedido,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          T(
            titulo,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 16),
          switch (_paso) {
            _Paso.abierta => T(
              'Deja esta ventana abierta mientras la usas. Tus ajustes de ahora '
              'no cambian.',
              style: gris,
            ),
            _Paso.fallo => Text('$_error', style: gris),
            _ => LinearProgressIndicator(
              value: _paso == _Paso.descargando && _progreso > 0
                  ? _progreso
                  : null,
            ),
          },
          const SizedBox(height: 20),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: switch (_paso) {
              _Paso.descargando => TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const T('Cancelar'),
              ),
              _Paso.abierta => FilledButton(
                onPressed: () => unawaited(_volver()),
                child: T('Volver a NeoFy $kVersion'),
              ),
              _Paso.fallo => FilledButton(
                onPressed: _cedido
                    ? () => unawaited(_volver())
                    : () => Navigator.of(context).pop(),
                child: T(_cedido ? 'Volver a NeoFy $kVersion' : 'Cerrar'),
              ),
              _ => const SizedBox(height: 40),
            },
          ),
        ],
      ),
    );
  }
}
