import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'almacen.dart';
import 'motor.dart';

/// NeoFy no debe pasar de aqui. Se empieza a soltar un poco antes para no
/// llegar a verlo superado.
const int kTopeMemoriaMb = 150;
const int _avisoKb = (kTopeMemoriaMb - 10) * 1024;

/// Las portadas se guardan a menor resolucion. Lo activa [GuardaMemoria] cuando
/// lo demas no ha bastado para bajar del tope.
final ValueNotifier<bool> portadasLigeras = ValueNotifier(false);

/// Cuanto se permite guardar, de mas holgado a mas estricto.
const _niveles = [
  (portadasMb: 8, portadas: 60, graficaMb: 24),
  (portadasMb: 3, portadas: 30, graficaMb: 8),
  (portadasMb: 1, portadas: 20, graficaMb: 4),
];

/// Mantiene la memoria de la app bajo [kTopeMemoriaMb]. Al acercarse suelta lo
/// que sobra; si no basta, baja de nivel, y en el ultimo insiste cada minuto
/// mientras siga por encima. Nunca quita las portadas que se estan viendo.
class GuardaMemoria {
  GuardaMemoria(this.motor) {
    modoRendimiento.addListener(_alCambiarModo);
    _alCambiarModo();
    _ciclo = AppLifecycleListener(onShow: _vigilar, onHide: _alOcultar);
    _vigilar();
  }

  static const _cada = Duration(seconds: 10);

  /// Comprobaciones que se saltan tras limpiar: hay que volver a cargar lo que
  /// siga en pantalla, y en el ultimo nivel ya solo se insiste cada minuto.
  static const _descansoTrasLimpiar = 2;
  static const _descansoAlInsistir = 5;

  final Motor motor;
  late final AppLifecycleListener _ciclo;
  Timer? _reloj;
  int _descanso = 0;
  bool _ocupado = false;
  bool _cerrado = false;

  int _nivel = 0;
  bool get _alMinimo => _nivel == _niveles.length - 1;

  /// El modo rendimiento ya parte, como poco, del segundo nivel.
  int get _graficaMb => _niveles[modoRendimiento.value && _nivel == 0 ? 1 : _nivel].graficaMb;

  void _limitarPortadas() {
    final n = modoRendimiento.value ? _niveles.last : _niveles[_nivel];
    PaintingBinding.instance.imageCache
      ..maximumSizeBytes = n.portadasMb << 20
      ..maximumSize = n.portadas;
    portadasLigeras.value = _alMinimo;
  }

  void _alCambiarModo() {
    _limitarPortadas();
    if (modoRendimiento.value) {
      liberar();
    } else {
      _topeGrafico(_graficaMb);
    }
  }

  Future<void> _topeGrafico(int mb) async {
    try {
      await SystemChannels.skia.invokeMethod<void>('Skia.setResourceCacheMaxBytes', mb << 20);
    } on PlatformException {
      // El dispositivo puede no admitir cambios de la caché gráfica.
    } on MissingPluginException {
      // Sin motor grafico (pruebas).
    }
  }

  void _vigilar() {
    _reloj ??= Timer.periodic(_cada, (_) => comprobar());
  }

  void _alOcultar() {
    _reloj?.cancel();
    _reloj = null;
    liberar();
  }

  Future<void> comprobar() async {
    if (_cerrado || _ocupado) return;
    if (_descanso > 0) {
      _descanso--;
      return;
    }
    _ocupado = true;
    try {
      final antes = await motor.memoriaKb();
      if (_cerrado || antes <= _avisoKb) return;
      if (_alMinimo) {
        await _insistir(antes);
        return;
      }
      await liberar();
      var queda = await _medirTrasLimpiar();
      while (!_cerrado && queda > _avisoKb && !_alMinimo) {
        _nivel++;
        _limitarPortadas();
        await liberar();
        queda = await _medirTrasLimpiar();
      }
      _anotar(antes, queda);
    } on PlatformException {
      // Si la actividad se está recreando ya no hay canal de medición.
    } finally {
      _ocupado = false;
    }
  }

  /// Ya se guarda lo minimo: se recoge lo que no se usa, pero sin vaciar las
  /// portadas, que obligaria a cargarlas otra vez cada minuto.
  Future<void> _insistir(int antes) async {
    await _soltarGrafica();
    await motor.liberarMemoria();
    _anotar(antes, await _medirTrasLimpiar());
    _descanso = _descansoAlInsistir;
  }

  /// Las texturas y lo recogido tardan un momento en volver al sistema.
  Future<int> _medirTrasLimpiar() async {
    await Future<void>.delayed(const Duration(seconds: 2));
    return motor.memoriaKb();
  }

  void _anotar(int antes, int queda) => motor.anotar(
    'memoria: ${antes >> 10} → ${queda >> 10} MB${_nivel == 0 ? '' : ' (nivel ${_nivel + 1} de ${_niveles.length})'}',
  );

  /// Bajar el tope a cero obliga a soltar las texturas que no se esten usando.
  Future<void> _soltarGrafica() async {
    if (_cerrado) return;
    await _topeGrafico(0);
    if (_cerrado) return;
    await _topeGrafico(_graficaMb);
  }

  Future<void> liberar() async {
    _descanso = _descansoTrasLimpiar;
    PaintingBinding.instance.imageCache.clear();
    await _soltarGrafica();
    await motor.liberarMemoria();
  }

  void dispose() {
    _cerrado = true;
    _reloj?.cancel();
    _ciclo.dispose();
    modoRendimiento.removeListener(_alCambiarModo);
    portadasLigeras.value = false;
  }
}
