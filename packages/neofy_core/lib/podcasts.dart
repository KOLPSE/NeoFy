import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import 'models.dart';

/// «45 min», «1 h 5 min». En un pódcast los segundos no dicen nada.
String duracionDeEpisodio(int ms) {
  final min = (ms / 60000).round();
  if (min < 1) return ms > 0 ? '1 min' : '';
  final h = min ~/ 60;
  final m = min % 60;
  return h == 0
      ? '$m min'
      : m == 0
      ? '$h h'
      : '$h h $m min';
}

/// Lo que falta de un episodio empezado, o su estado si ya se ha escuchado.
String? estadoDeEpisodio(ProgresoEpisodio? p) => p == null
    ? null
    : p.escuchado
    ? 'Escuchado'
    : p.empezado
    ? 'Quedan ${duracionDeEpisodio(max(60000, p.quedaMs))}'
    : null;

/// Lo que hace falta saber de un episodio para reconocerlo en YouTube.
class FichaEpisodio {
  const FichaEpisodio({required this.track, required this.programa, this.fecha});

  final Track track;
  final Podcast programa;
  final DateTime? fecha;
}

/// Fichas de los episodios que se han visto en esta sesión, para no volver a
/// preguntar a Spotify por el programa y la fecha de cada uno.
class FichasDeEpisodios {
  FichasDeEpisodios({this._buscar});

  /// Pregunta a Spotify por un episodio del que no se sabe nada.
  final Future<FichaEpisodio?> Function(String uri)? _buscar;

  final _fichas = LinkedHashMap<String, FichaEpisodio>();
  final _enCurso = <String, Future<FichaEpisodio?>>{};

  void anotar(FichaEpisodio ficha) {
    if (!ficha.track.isEpisode || ficha.programa.id.isEmpty) return;
    final uri = ficha.track.uri;
    final previa = _fichas.remove(uri);
    _fichas[uri] = previa == null ? ficha : _completar(ficha, previa);
    while (_fichas.length > 1000) {
      _fichas.remove(_fichas.keys.first);
    }
  }

  void anotarPagina(Podcast programa, Iterable<PodcastEpisode> episodios) {
    for (final e in episodios) {
      anotar(FichaEpisodio(
        track: conPrograma(e.track, programa.name),
        programa: programa,
        fecha: DateTime.tryParse(e.releaseDate),
      ));
    }
  }

  FichaEpisodio? conocida(String uri) => _fichas[uri];

  Future<FichaEpisodio?> de(String uri) async {
    final ficha = _fichas[uri];
    if (ficha != null && ficha.programa.name.isNotEmpty) return ficha;
    final buscar = _buscar;
    if (buscar == null) return ficha;
    final futura = _enCurso[uri] ??= buscar(uri);
    try {
      final nueva = await futura;
      if (nueva != null) anotar(nueva);
      return _fichas[uri] ?? nueva;
    } catch (_) {
      return ficha;
    } finally {
      unawaited(_enCurso.remove(uri));
    }
  }

  /// La Web API no repite el programa en cada episodio, y sin él ni la barra
  /// ni Discord sabrían qué nombre poner debajo del título.
  static Track conPrograma(Track t, String programa) =>
      programa.isEmpty || (t.artists.isNotEmpty && t.album.isNotEmpty)
      ? t
      : t.copyWith(
          artists: t.artists.isEmpty ? programa : t.artists,
          album: t.album.isEmpty ? programa : t.album,
        );

  static FichaEpisodio _completar(FichaEpisodio nueva, FichaEpisodio previa) {
    String mejor(String a, String b) => a.isNotEmpty ? a : b;
    return FichaEpisodio(
      track: conPrograma(
        nueva.track.durationMs > 0 ? nueva.track : previa.track,
        mejor(nueva.programa.name, previa.programa.name),
      ),
      programa: Podcast(
        id: nueva.programa.id,
        name: mejor(nueva.programa.name, previa.programa.name),
        publisher: mejor(nueva.programa.publisher, previa.programa.publisher),
        description: mejor(
          nueva.programa.description,
          previa.programa.description,
        ),
        art: nueva.programa.art ?? previa.programa.art,
      ),
      fecha: nueva.fecha ?? previa.fecha,
    );
  }
}

/// Hasta dónde se ha escuchado un episodio.
class ProgresoEpisodio {
  const ProgresoEpisodio({
    required this.track,
    required this.programaId,
    required this.posicionMs,
    required this.escuchado,
    required this.cuandoMs,
    this.programa = '',
    this.fecha = '',
  });

  final Track track;
  final String programaId;
  final String programa;
  final String fecha;
  final int posicionMs;
  final bool escuchado;
  final int cuandoMs;

  bool get empezado => !escuchado && posicionMs > 0;

  int get quedaMs => max(0, track.durationMs - posicionMs);

  double get fraccion => escuchado
      ? 1
      : track.durationMs <= 0
      ? 0
      : (posicionMs / track.durationMs).clamp(0.0, 1.0);

  Map<String, dynamic> aJson() => {
    'track': track.aLocal(),
    'programaId': programaId,
    if (programa.isNotEmpty) 'programa': programa,
    if (fecha.isNotEmpty) 'fecha': fecha,
    'posicionMs': posicionMs,
    if (escuchado) 'escuchado': true,
    'cuando': cuandoMs,
  };

  static ProgresoEpisodio? deJson(Object? j) {
    if (j is! Map) return null;
    final track = Track.desdeLocal((j['track'] as Map?)?.cast());
    if (track == null || !track.isEpisode) return null;
    return ProgresoEpisodio(
      track: track,
      programaId: j['programaId'] as String? ?? '',
      programa: j['programa'] as String? ?? '',
      fecha: j['fecha'] as String? ?? '',
      posicionMs: (j['posicionMs'] as num?)?.toInt() ?? 0,
      escuchado: j['escuchado'] == true,
      cuandoMs: (j['cuando'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Recuerda en `progreso_podcasts.json` el minuto de cada episodio.
///
/// Avisa con [alCambiar] para que la lista pinte la barra sin volver a cargar.
class ProgresoPodcasts {
  ProgresoPodcasts({this._carpeta, DateTime Function()? ahora})
    : _ahora = ahora ?? DateTime.now;

  /// Con menos de un minuto por delante solo queda la despedida. En los muy
  /// cortos cuenta su última décima parte.
  static int finalDe(int duracionMs) => min(60000, duracionMs ~/ 10);

  /// Abrir un episodio y cambiar de idea no cuenta como empezarlo.
  static const int kPrincipioMs = 5000;

  static const int _tope = 2000;
  static const Duration _espera = Duration(seconds: 10);

  final Directory Function()? _carpeta;
  final DateTime Function() _ahora;
  final _episodios = <String, ProgresoEpisodio>{};
  final _oyentes = <void Function()>{};
  Future<void>? _carga;
  Future<void> _escritura = Future.value();
  Timer? _pendiente;

  void escuchar(void Function() f) => _oyentes.add(f);
  void dejarDeEscuchar(void Function() f) => _oyentes.remove(f);

  void _avisar() {
    for (final f in _oyentes.toList()) {
      f();
    }
  }

  Future<void> cargar() => _carga ??= () async {
    final carpeta = _carpeta;
    if (carpeta == null) return;
    try {
      final f = File(p.join(carpeta().path, 'progreso_podcasts.json'));
      if (!await f.exists()) return;
      final j = jsonDecode(await f.readAsString());
      if (j is! List) return;
      for (final crudo in j) {
        try {
          final e = ProgresoEpisodio.deJson(crudo);
          // Lo que ya haya sonado mientras se leía el archivo es más nuevo.
          if (e != null) _episodios.putIfAbsent(e.track.uri, () => e);
        } catch (_) {
          // Un episodio ilegible no borra el resto.
        }
      }
      _avisar();
    } catch (_) {
      // Sin archivo legible se empieza de cero.
    }
  }();

  ProgresoEpisodio? de(String uri) => _episodios[uri];

  bool escuchado(String uri) => _episodios[uri]?.escuchado ?? false;

  /// Minuto por el que seguir. Un episodio terminado empieza otra vez.
  int reanudarEn(Track t) {
    final e = _episodios[t.uri];
    if (e == null || e.escuchado) return 0;
    final dura = t.durationMs > 0 ? t.durationMs : e.track.durationMs;
    return dura > 0 && e.posicionMs > dura - finalDe(dura) ? 0 : e.posicionMs;
  }

  /// Como [reanudarEn], para cuando solo se tiene el enlace.
  int minutoDe(String uri) => switch (_episodios[uri]) {
    null => 0,
    final e => reanudarEn(e.track),
  };

  /// Los que están a medias, el último primero.
  List<ProgresoEpisodio> get aMedias =>
      _episodios.values.where((e) => e.empezado).toList()
        ..sort((a, b) => b.cuandoMs.compareTo(a.cuandoMs));

  /// Apunta el minuto actual. [terminado] lo marca como escuchado.
  void anotar(
    Track track,
    int posicionMs, {
    FichaEpisodio? ficha,
    bool terminado = false,
  }) {
    if (!track.isEpisode) return;
    final previo = _episodios[track.uri];
    final dura = track.durationMs;
    final fin = terminado || (dura > 0 && posicionMs >= dura - finalDe(dura));
    // Al abrirlo pasa un momento por el segundo cero antes de saltar a su sitio.
    if (!fin && posicionMs < kPrincipioMs) return;
    final nombre = ficha?.programa.name ?? '';
    final nuevo = ProgresoEpisodio(
      track: FichasDeEpisodios.conPrograma(track, nombre),
      programaId: ficha?.programa.id ?? previo?.programaId ?? '',
      programa: nombre.isNotEmpty ? nombre : previo?.programa ?? track.album,
      fecha: ficha?.fecha?.toIso8601String() ?? previo?.fecha ?? '',
      posicionMs: fin ? 0 : posicionMs,
      escuchado: fin,
      cuandoMs: _ahora().millisecondsSinceEpoch,
    );
    _episodios
      ..remove(track.uri)
      ..[track.uri] = nuevo;
    while (_episodios.length > _tope) {
      _episodios.remove(_episodios.keys.first);
    }
    if (previo?.escuchado != fin ||
        previo == null ||
        (previo.posicionMs - nuevo.posicionMs).abs() >= 1000) {
      _avisar();
    }
    if (fin) {
      unawaited(guardar());
    } else {
      _pendiente ??= Timer(_espera, () => unawaited(guardar()));
    }
  }

  Future<void> marcar(
    Track track, {
    required bool escuchado,
    FichaEpisodio? ficha,
  }) async {
    if (escuchado) {
      anotar(track, 0, ficha: ficha, terminado: true);
    } else {
      _episodios.remove(track.uri);
      _avisar();
    }
    await guardar();
  }

  Future<void> guardar() {
    _pendiente?.cancel();
    _pendiente = null;
    final carpeta = _carpeta;
    if (carpeta == null) return Future.value();
    return _escritura = _escritura.then((_) async {
      try {
        // Antes de escribir hay que tener lo guardado, o se perdería.
        await cargar();
        final destino = File(p.join(carpeta().path, 'progreso_podcasts.json'));
        await destino.parent.create(recursive: true);
        final tmp = File('${destino.path}.tmp');
        await tmp.writeAsString(
          jsonEncode([for (final e in _episodios.values) e.aJson()]),
          flush: true,
        );
        await tmp.rename(destino.path);
      } catch (_) {
        // Se volverá a intentar con el siguiente minuto.
      }
    });
  }

  void dispose() {
    _pendiente?.cancel();
    _pendiente = null;
    _oyentes.clear();
  }
}
