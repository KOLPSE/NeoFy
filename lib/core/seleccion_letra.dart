import 'dart:math' as math;

import '../ui/letra_sincronizada.dart';

/// Diferencia máxima entre la duración de la pista que suena y la de la letra
/// de LRCLIB para fiarnos de que son la misma versión (radio edit, remaster o
/// directo suelen distar bastante más). El consenso por primer verso protege
/// frente a versiones desplazadas dentro de este margen.
const int kToleranciaDuracionLetraMs = 3000;

/// Ventana de acuerdo en el primer verso con texto entre candidatas válidas de
/// LRCLIB. Las subidas erróneas suelen tener la misma duración que las buenas
/// pero el primer verso desplazado varios segundos; agruparlas en ±1 s aísla
/// la mayoría coherente.
const int kVentanaConsensoVersoMs = 1000;

final RegExp _reTextoVerso = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// Instante de entrada (en ms) del primer verso con texto de [lineas].
/// Ignora marcas iniciales vacías o puramente simbólicas (p. ej. «♪») y cae en
/// la primera marca disponible si ninguna línea contiene letras o números.
int? primerVersoMs(List<LineaDeLetra> lineas) {
  if (lineas.isEmpty) return null;
  for (final linea in lineas) {
    if (_reTextoVerso.hasMatch(linea.texto)) return linea.inicioMs;
  }
  return lineas.first.inicioMs;
}

double _mediana(List<int> valores) {
  final ordenados = [...valores]..sort();
  final mitad = ordenados.length ~/ 2;
  if (ordenados.length.isOdd) return ordenados[mitad].toDouble();
  return (ordenados[mitad - 1] + ordenados[mitad]) / 2.0;
}

/// Diferencia absoluta en milisegundos entre la duración de una letra de
/// LRCLIB y la de la pista.
///
/// LRCLIB guarda la duración en segundos, casi siempre enteros: un valor
/// entero puede estar redondeado hasta medio segundo, así que ese margen no
/// cuenta como diferencia. Devuelve `null` si alguna de las dos no se conoce.
int? diferenciaDuracionLetraMs(Object? duracionLetraSeg, int duracionPistaMs) {
  if (duracionPistaMs <= 0) return null;
  if (duracionLetraSeg is! num || duracionLetraSeg <= 0) return null;
  final bruta = (duracionLetraSeg * 1000 - duracionPistaMs).abs().round();
  final redondeada = duracionLetraSeg == duracionLetraSeg.roundToDouble();
  return redondeada ? math.max(0, bruta - 500) : bruta;
}

/// Una letra con duración distinta a la pista es de otra versión y, por tanto,
/// con otros tiempos. Sin duración de la pista no hay nada que comparar y se
/// acepta, igual que una letra que no declara la suya.
bool duracionDeLetraEncaja(
  Map<String, dynamic> datos,
  int duracionPistaMs, {
  int toleranciaMs = kToleranciaDuracionLetraMs,
}) {
  if (duracionPistaMs <= 0) return true;
  final diferencia = diferenciaDuracionLetraMs(
    datos['duration'],
    duracionPistaMs,
  );
  return diferencia == null || diferencia <= toleranciaMs;
}

/// Una letra cuya última marca cae después del final de la pista no cabe en
/// ella: sus tiempos corresponden a una versión más larga.
bool marcasDeLetraCaben(
  List<LineaDeLetra> lineas,
  int duracionPistaMs, {
  int toleranciaMs = kToleranciaDuracionLetraMs,
}) {
  if (duracionPistaMs <= 0 || lineas.isEmpty) return true;
  return lineas.last.inicioMs <= duracionPistaMs + toleranciaMs;
}

/// Resultado de elegir una letra entre los candidatos de LRCLIB.
class SeleccionLetra {
  const SeleccionLetra({
    this.elegida,
    this.lineas = const [],
    this.textoAlternativo,
    this.sincronizacionDescartada = false,
  });

  /// Candidato cuya duración encaja con la pista.
  final Map<String, dynamic>? elegida;

  /// Líneas sincronizadas de [elegida] (vacías si solo tiene texto).
  final List<LineaDeLetra> lineas;

  /// Candidato de otra duración con texto plano, para mostrar la letra sin
  /// sincronizar cuando la sincronizada se ha descartado.
  final Map<String, dynamic>? textoAlternativo;

  /// Había letra sincronizada pero era de otra versión y no se ha usado.
  final bool sincronizacionDescartada;
}

typedef _Evaluado = ({
  Map<String, dynamic> datos,
  List<LineaDeLetra> lineas,
  int? diferenciaMs,
  int? primerVersoMs,
});

/// Elige la letra que encaja con la pista que suena.
///
/// Descarta los candidatos cuya duración (o cuya última marca de tiempo) no
/// encaja dentro de [toleranciaMs]. Entre los candidatos sincronizados que
/// pasan el filtro, agrupa por primer verso en ±[ventanaConsensoMs] y se queda
/// con el grupo más votado (evitando subidas mal temporizadas con la misma
/// duración). Después desempata por cercanía al centro del grupo, duración más
/// cercana, palabras sincronizadas y mismo álbum.
SeleccionLetra seleccionarLetra(
  Iterable<Map<String, dynamic>> candidatos, {
  required int duracionMs,
  required bool Function(Map<String, dynamic> datos) mismoAlbum,
  int toleranciaMs = kToleranciaDuracionLetraMs,
  int ventanaConsensoMs = kVentanaConsensoVersoMs,
}) {
  final evaluados = <_Evaluado>[
    for (final datos in candidatos)
      () {
        final lineas = LineaDeLetra.leer(datos, duracionMs);
        return (
          datos: datos,
          lineas: lineas,
          diferenciaMs: diferenciaDuracionLetraMs(
            datos['duration'],
            duracionMs,
          ),
          primerVersoMs: primerVersoMs(lineas),
        );
      }(),
  ];

  bool tieneTexto(_Evaluado e) =>
      e.lineas.isNotEmpty ||
      ((e.datos['plainLyrics'] as String?)?.trim().isNotEmpty ?? false) ||
      e.datos['instrumental'] == true;

  final encajan = [
    for (final e in evaluados)
      if (tieneTexto(e) &&
          duracionDeLetraEncaja(
            e.datos,
            duracionMs,
            toleranciaMs: toleranciaMs,
          ) &&
          marcasDeLetraCaben(e.lineas, duracionMs, toleranciaMs: toleranciaMs))
        e,
  ];

  final sincronizados = [
    for (final e in encajan)
      if (e.primerVersoMs != null) e,
  ];
  final votosPorIndice = <int, int>{};
  final distanciaCentroPorIndice = <int, int>{};
  for (var i = 0; i < encajan.length; i++) {
    final inicio = encajan[i].primerVersoMs;
    if (inicio == null) {
      votosPorIndice[i] = 0;
      distanciaCentroPorIndice[i] = 0;
      continue;
    }
    final vecinos = <int>[
      for (final otro in sincronizados)
        if ((inicio - otro.primerVersoMs!).abs() <= ventanaConsensoMs)
          otro.primerVersoMs!,
    ];
    votosPorIndice[i] = vecinos.length;
    distanciaCentroPorIndice[i] = vecinos.isEmpty
        ? 0
        : (inicio - _mediana(vecinos)).abs().round();
  }

  // Cuanto más pequeño, mejor.
  List<int> puntuar(
    _Evaluado e, {
    int votos = 0,
    int distanciaCentroMs = 0,
  }) {
    final porMilisegundos = e.diferenciaMs ?? 0;
    return [
      e.lineas.isNotEmpty ? 0 : 1,
      -votos,
      distanciaCentroMs ~/ 250,
      if (duracionMs > 0) porMilisegundos ~/ 1000,
      e.datos['hasWordSync'] == true ? 0 : 1,
      mismoAlbum(e.datos) ? 0 : 1,
      if (duracionMs > 0) porMilisegundos,
      distanciaCentroMs,
    ];
  }

  int compararListas(List<int> pa, List<int> pb) {
    for (var i = 0; i < pa.length; i++) {
      final c = pa[i].compareTo(pb[i]);
      if (c != 0) return c;
    }
    return 0;
  }

  if (encajan.isNotEmpty) {
    final indices = [for (var i = 0; i < encajan.length; i++) i]
      ..sort(
        (ia, ib) => compararListas(
          puntuar(
            encajan[ia],
            votos: votosPorIndice[ia] ?? 0,
            distanciaCentroMs: distanciaCentroPorIndice[ia] ?? 0,
          ),
          puntuar(
            encajan[ib],
            votos: votosPorIndice[ib] ?? 0,
            distanciaCentroMs: distanciaCentroPorIndice[ib] ?? 0,
          ),
        ),
      );
    final mejor = encajan[indices.first];
    return SeleccionLetra(elegida: mejor.datos, lineas: mejor.lineas);
  }

  // Ninguna encaja: la sincronizada se descarta, pero el texto de la versión
  // más cercana sigue siendo la letra de la canción.
  final conTiempos = evaluados.any((e) => e.lineas.isNotEmpty);
  final conTexto = [
    for (final e in evaluados)
      if ((e.datos['plainLyrics'] as String?)?.trim().isNotEmpty ?? false) e,
  ]..sort((a, b) {
      final c = (a.diferenciaMs ?? 1 << 30).compareTo(b.diferenciaMs ?? 1 << 30);
      return c != 0 ? c : compararListas(puntuar(a), puntuar(b));
    });
  return SeleccionLetra(
    textoAlternativo: conTexto.firstOrNull?.datos,
    sincronizacionDescartada: conTiempos,
  );
}
