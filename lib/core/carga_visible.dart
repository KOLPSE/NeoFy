import 'dart:async';

/// Lo que aún está llegando a la pantalla: listas y carátulas. Al abrirse tras
/// actualizar, NeoFy no se enseña hasta que no falta nada.
///
/// El resto del tiempo está apagado y no apunta nada.
abstract final class CargaVisible {
  static bool _activa = false;
  static bool get activa => _activa;

  static final Set<Object> _pendientes = {};
  static bool _haCambiado = false;

  static void encender() => _activa = true;

  static void empieza(Object quien) {
    if (_activa && _pendientes.add(quien)) _haCambiado = true;
  }

  static void termina(Object quien) {
    if (_pendientes.remove(quien)) _haCambiado = true;
  }

  /// Espera a que todo haya llegado y se apaga. Con una lista nueva aparecen
  /// carátulas nuevas: por eso hace falta un rato de [calma]. Si la red va
  /// lenta, no pasa de [limite].
  static Future<void> esperar({
    Duration calma = const Duration(milliseconds: 300),
    Duration limite = const Duration(seconds: 7),
  }) async {
    const paso = Duration(milliseconds: 50);
    var total = Duration.zero;
    var calmado = Duration.zero;
    while (total < limite && calmado < calma) {
      _haCambiado = false;
      await Future<void>.delayed(paso);
      total += paso;
      calmado = _pendientes.isEmpty && !_haCambiado
          ? calmado + paso
          : Duration.zero;
    }
    _activa = false;
    _pendientes.clear();
  }
}
