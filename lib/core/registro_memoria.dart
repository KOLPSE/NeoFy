import 'dart:collection';

/// Lo que ha gastado NeoFy en los últimos cinco minutos. Al actualizar se va
/// enseñando al mismo ritmo, también mientras NeoFy está cerrado.
class RegistroDeMemoria {
  static const cada = Duration(seconds: 2);
  static const ventana = Duration(minutes: 5);

  final Queue<({DateTime cuando, int megas})> _muestras = Queue();

  void apuntar(int bytes, {DateTime? ahora}) {
    if (bytes <= 0) return;
    final cuando = ahora ?? DateTime.now();
    _muestras.add((cuando: cuando, megas: (bytes / (1 << 20)).round()));
    // Se guarda una de más para cubrir los cinco minutos enteros.
    final limite = cuando.subtract(ventana + cada);
    while (_muestras.length > 1 && _muestras.first.cuando.isBefore(limite)) {
      _muestras.removeFirst();
    }
  }

  MemoriaPasada instantanea({DateTime? ahora}) {
    final desde = ahora ?? DateTime.now();
    if (_muestras.isEmpty) {
      return MemoriaPasada(desde: desde, megas: const [], completa: false);
    }
    final hace5 = desde.subtract(ventana);
    final completa = !_muestras.first.cuando.isAfter(hace5.add(cada));
    final inicio = completa ? hace5 : _muestras.first.cuando;
    final lista = _muestras.toList(growable: false);
    final megas = <int>[];
    var i = 0;
    for (var t = inicio; !t.isAfter(desde); t = t.add(cada)) {
      while (i + 1 < lista.length && !lista[i + 1].cuando.isAfter(t)) {
        i++;
      }
      megas.add(lista[i].megas);
    }
    return MemoriaPasada(desde: desde, megas: megas, completa: completa);
  }
}

/// Copia del registro en el momento de actualizar.
class MemoriaPasada {
  const MemoriaPasada({
    required this.desde,
    required this.megas,
    required this.completa,
  });

  MemoriaPasada.deJson(Map<String, dynamic> j)
    : desde = DateTime.fromMillisecondsSinceEpoch(j['desde'] as int),
      megas = (j['megas'] as List).cast<int>(),
      completa = j['completa'] as bool;

  final DateTime desde;

  /// Una medición cada [RegistroDeMemoria.cada], de la más antigua a la última.
  final List<int> megas;

  /// Hay cinco minutos enteros: la primera es de hace justo cinco.
  final bool completa;

  /// Lo que gastaba NeoFy cinco minutos antes de [ahora].
  int? en(DateTime ahora) {
    if (megas.isEmpty) return null;
    final pasos =
        ahora.difference(desde).inMilliseconds ~/
        RegistroDeMemoria.cada.inMilliseconds;
    return megas[(pasos < 0 ? 0 : pasos) % megas.length];
  }

  Map<String, dynamic> aJson() => {
    'desde': desde.millisecondsSinceEpoch,
    'megas': megas,
    'completa': completa,
  };
}
