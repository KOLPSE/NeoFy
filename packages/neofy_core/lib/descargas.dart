import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'acceso_youtube.dart';
import 'audio_stream_resolver.dart';
import 'models.dart';
import 'track_matcher.dart';

typedef AudioDePista = ({MatchEntry match, ResolvedAudioStream stream});

/// Busca el audio de una canción. Con [renovar] descarta la dirección guardada.
typedef BuscarAudio =
    Future<AudioDePista?> Function(Track pista, {bool renovar});

/// Una canción en el disco. [listas] son las playlists o álbumes que la
/// quieren: el archivo se borra cuando no queda ninguna.
class _Guardada {
  _Guardada({
    required this.match,
    required this.archivo,
    required this.tipo,
    required this.kbps,
    required this.ms,
    required this.bytes,
    required this.listas,
    this.pista,
  });

  Track? pista;

  /// El archivo es de otra canción: no cuenta como descargada.
  bool get otra => switch (pista) {
    null => false,
    final p => _otra ??= TrackMatcher.esOtraCancion(p, match),
  };
  bool? _otra;
  final MatchEntry match;
  final String archivo;
  final String tipo;
  final int kbps;
  final int? ms;
  final int bytes;
  final Set<String> listas;

  Map<String, dynamic> aJson() => {
    'match': match.toJson(),
    if (pista != null) 'pista': pista!.aLocal(),
    'archivo': archivo,
    'tipo': tipo,
    'kbps': kbps,
    'ms': ms,
    'bytes': bytes,
    'listas': listas.toList(),
  };

  static _Guardada? deJson(String id, Map<String, dynamic> j) {
    final match = MatchEntry.fromJson(
      id,
      (j['match'] as Map).cast<String, dynamic>(),
    );
    if (match == null) return null;
    final nombre = j['archivo'] as String;
    if (nombre != p.basename(nombre) ||
        !RegExp(r'^[A-Za-z0-9_-]+\.(m4a|webm)$').hasMatch(nombre) ||
        p.basenameWithoutExtension(nombre) !=
            id.replaceAll(RegExp('[^A-Za-z0-9_-]'), '_')) {
      return null;
    }
    final pista = Track.desdeLocal(j['pista'] as Map<String, dynamic>?);
    return _Guardada(
      match: match,
      pista:
          pista?.id == id &&
              (pista?.uri == 'spotify:track:$id' ||
                  pista?.uri == 'spotify:episode:$id')
          ? pista
          : null,
      archivo: nombre,
      tipo: j['tipo'] as String,
      kbps: j['kbps'] as int,
      ms: j['ms'] as int?,
      bytes: j['bytes'] as int,
      listas: {...(j['listas'] as List).cast<String>()},
    );
  }
}

/// Lista que se está descargando.
class DescargaEnCurso {
  DescargaEnCurso._();

  int total = 0;
  int hechas = 0;
  int fallidas = 0;
  int _rechazos = 0;
  bool _parar = false;
  String? _motivo;
  int _bajados = 0;
  int _porBajar = 0;

  /// `null` mientras aún no se sabe cuántas canciones son. De un episodio, que
  /// son cientos de megas en un solo archivo, cuenta lo que lleva bajado.
  double? get progreso => total == 1 && hechas + fallidas == 0
      ? (_porBajar == 0 ? null : _bajados / _porBajar)
      : total == 0
      ? null
      : (hechas + fallidas) / total;
}

/// Canciones guardadas en el equipo para el modo sin Premium: empiezan al
/// momento porque no hay que pedir nada a YouTube.
abstract class Descargas {
  Descargas({
    required this._buscar,
    required Directory Function() carpeta,
    http.Client? cliente,
    this._simultaneas = 4,
  }) : _carpeta = carpeta,
       _cliente = cliente ?? http.Client();

  /// Algo ha cambiado: lo que se enseña debe volver a pintarse.
  void alCambiar();

  /// Nombre de la vía en el registro de tiempos y en el motor local.
  static const String via = 'DISCO';
  static const int _trozo = 4 * 1024 * 1024;
  static const int _maxRechazos = 5;
  static const Duration _tope = Duration(seconds: 25);

  final BuscarAudio _buscar;
  final Directory Function() _carpeta;
  final http.Client _cliente;
  final int _simultaneas;

  final Map<String, _Guardada> _pistas = {};
  final Map<String, DescargaEnCurso> _enCurso = {};
  Future<void>? _carga;
  Future<void> _turno = Future.value();
  Future<void> _escritura = Future.value();
  bool _cerrado = false;

  Directory get _dir => _carpeta();
  File get _indice => File(p.join(_dir.path, 'descargas.json'));
  File _archivo(_Guardada g) => File(p.join(_dir.path, g.archivo));

  int get bytes => _pistas.values.fold(0, (suma, g) => suma + g.bytes);
  int get canciones => _pistas.length - episodios;
  int get episodios => _pistas.values.where(_esEpisodio).length;
  static bool _esEpisodio(_Guardada g) => g.pista?.isEpisode ?? false;

  /// Lo que ocupará un episodio: el audio de YouTube son unos 58 MB por hora.
  static int bytesEstimados(int duracionMs) =>
      (duracionMs / Duration.millisecondsPerHour * 58 * 1024 * 1024).round();

  /// Las que se guardaron con el audio de otra canción.
  int get ajenas => _ajenas;
  int _ajenas = 0;
  String get carpeta => _dir.absolute.path;
  String? rutaDe(String id) {
    final g = _pistas[id];
    return g == null ? null : _archivo(g).absolute.path;
  }

  /// Los índices antiguos sólo guardan el título y el canal de la fuente.
  List<Track> get pistas => [
    for (final g in _pistas.values)
      g.pista ??
          Track(
            id: g.match.spotifyTrackId,
            uri: 'spotify:track:${g.match.spotifyTrackId}',
            name: g.match.title,
            artists: g.match.channel,
            album: '',
            artSmall: null,
            artMedium: null,
            durationMs: g.ms ?? g.match.durationMs ?? 0,
            isLocal: false,
          ),
  ];

  final _enEscritura = <String>{};
  final _obsoletas = <String>{};

  Future<void> cargar() => _carga ??= _leer();

  Future<void> _leer() async {
    try {
      unawaited(_limpiarAMedias());
      if (!await _indice.exists()) return;
      final json = jsonDecode(await _indice.readAsString()) as Map;
      for (final e in json.entries) {
        try {
          final id = e.key as String;
          final g = _Guardada.deJson(
            id,
            (e.value as Map).cast<String, dynamic>(),
          );
          if (g != null &&
              g.bytes > 0 &&
              await _archivo(g).length() == g.bytes) {
            // Se comprueba aquí, poco a poco, y no al pintar la lista.
            if (g.otra) _ajenas++;
            _pistas[id] = g;
          }
        } catch (_) {
          // Un archivo truncado o una fila dañada no ocultan el resto.
        }
      }
      _avisar();
    } catch (_) {
      // Sin índice las canciones se vuelven a descargar cuando se pidan.
    }
  }

  void _avisar() {
    if (!_cerrado) alCambiar();
  }

  /// Un episodio a medias se guarda para seguir otro día, pero no para siempre.
  Future<void> _limpiarAMedias() async {
    try {
      if (!await _dir.exists()) return;
      final tope = DateTime.now().subtract(const Duration(days: 7));
      await for (final f in _dir.list()) {
        if (f is File &&
            f.path.endsWith('.parte') &&
            (await f.lastModified()).isBefore(tope)) {
          await f.delete();
        }
      }
    } catch (_) {
      // Ocupan sitio, pero no impiden nada.
    }
  }

  Future<void> _guardarIndice() => _escritura = _escritura.then((_) async {
    try {
      await _dir.create(recursive: true);
      final tmp = File('${_indice.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({for (final e in _pistas.entries) e.key: e.value.aJson()}),
      );
      await tmp.rename(_indice.path);
    } catch (_) {}
  });

  bool sePuede(Track t) => t.id.isNotEmpty && t.name.isNotEmpty && !t.isLocal;

  /// Los episodios se piden de uno en uno, avisando de lo que ocupan: los que
  /// vayan dentro de una playlist no se descargan con ella.
  bool _vale(String lista, Track t) =>
      sePuede(t) && (!t.isEpisode || lista == t.uri);

  /// Hay alguna canción guardada por [lista].
  bool tiene(String lista) =>
      _pistas.values.any((g) => g.listas.contains(lista));

  /// Audio guardado de la canción, listo para el motor local.
  AudioDePista? de(String trackId) {
    final g = _pistas[trackId];
    if (g == null || g.otra) return null;
    final f = _archivo(g);
    if (!f.existsSync()) return null;
    return (
      match: g.match,
      stream: ResolvedAudioStream(
        videoId: g.match.videoId,
        url: 'file:${f.path}',
        mimeType: g.tipo,
        bitrate: g.kbps,
        durationMs: g.ms,
        contentLength: g.bytes,
        expiresAt: DateTime(9999),
        userAgent: '',
        clientName: via,
      ),
    );
  }

  DescargaEnCurso? enCurso(String lista) => _enCurso[lista];

  int guardadasDe(String lista, Iterable<Track> pistas) => pistas.where((t) {
    final g = _pistas[t.id];
    return g != null && !g.otra && g.listas.contains(lista);
  }).length;

  bool completa(String lista, Iterable<Track> pistas) {
    final validas = pistas.where((t) => _vale(lista, t));
    return validas.isNotEmpty && guardadasDe(lista, validas) == validas.length;
  }

  int bytesDe(String lista) => _pistas.values
      .where((g) => g.listas.length == 1 && g.listas.contains(lista))
      .fold(0, (suma, g) => suma + g.bytes);

  /// Descarga lo que falte de la lista. Devuelve un aviso si algo no ha ido
  /// bien. Las listas van de una en una para no saturar a YouTube.
  Future<String?> descargar(
    String lista,
    Future<List<Track>> Function() pedirPistas,
  ) async {
    if (_enCurso.containsKey(lista)) return null;
    final estado = _enCurso[lista] = DescargaEnCurso._();
    _avisar();
    final anterior = _turno;
    final fin = Completer<void>();
    _turno = fin.future;
    try {
      await cargar();
      await anterior;
      if (estado._parar || _cerrado) return null;
      final vistas = <String>{};
      final pistas = [
        for (final t in await pedirPistas())
          if (_vale(lista, t) && vistas.add(t.id)) t,
      ];
      estado.total = pistas.length;
      _avisar();
      final nuevas = [
        for (final t in pistas)
          if (!_pistas.containsKey(t.id)) t.id,
      ];
      final cola = pistas.iterator;
      await Future.wait([
        for (var i = 0; i < _simultaneas; i++) _trabajar(lista, estado, cola),
      ]);
      // Las transferencias pueden terminar en cualquier orden. Las copias
      // nuevas se añaden en el orden de la lista, sin mover las ya guardadas.
      for (final id in nuevas) {
        final copia = _pistas.remove(id);
        if (copia != null) _pistas[id] = copia;
      }
      await _guardarIndice();
    } catch (_) {
      estado._motivo ??= 'No se ha podido leer la lista de canciones.';
    } finally {
      fin.complete();
      _enCurso.remove(lista);
      _avisar();
    }
    if (estado._motivo != null) return estado._motivo;
    if (estado._parar || estado.fallidas == 0) return null;
    if (lista.startsWith('spotify:episode:')) {
      return 'No se ha podido descargar el episodio. Pulsa otra vez para seguir donde se quedó.';
    }
    return estado.fallidas == 1
        ? 'No se ha podido descargar 1 canción. Pulsa otra vez para reintentarlo.'
        : 'No se han podido descargar ${estado.fallidas} canciones. Pulsa otra vez para reintentarlo.';
  }

  Future<void> _trabajar(
    String lista,
    DescargaEnCurso estado,
    Iterator<Track> cola,
  ) async {
    while (!estado._parar && !_cerrado && cola.moveNext()) {
      final t = cola.current;
      _enEscritura.add(t.id);
      try {
        final ya = _pistas[t.id];
        if (ya != null && !ya.otra && _archivo(ya).existsSync()) {
          ya.pista ??= t;
          ya.listas.add(lista);
          estado.hechas++;
        } else if (await _descargarPista(t, lista, estado)) {
          estado
            ..hechas += 1
            .._rechazos = 0
            .._motivo = null;
          if (estado.hechas % 10 == 0) unawaited(_guardarIndice());
        } else if (!estado._parar) {
          estado.fallidas++;
        }
      } on AccesoYouTube catch (e) {
        // Una canción suelta puede estar restringida; varias seguidas indican
        // que YouTube no va a dar ninguna.
        estado.fallidas++;
        if (++estado._rechazos >= _maxRechazos || estado.hechas == 0) {
          estado._motivo = e.mensaje;
        }
        if (estado._rechazos >= _maxRechazos) estado._parar = true;
      } on FileSystemException {
        estado
          .._motivo =
              'No se ha podido guardar en el disco. Comprueba que queda espacio.'
          .._parar = true;
      } catch (_) {
        estado.fallidas++;
      } finally {
        _enEscritura.remove(t.id);
        _obsoletas.remove(t.id);
      }
      _avisar();
    }
  }

  Future<bool> _descargarPista(
    Track t,
    String lista,
    DescargaEnCurso estado,
  ) async {
    // En un episodio de horas el enlace puede caducar más de una vez: mientras
    // avance se sigue por donde iba.
    var intentos = 2;
    for (var intento = 0; intento < intentos; intento++) {
      final llevaba = estado._bajados;
      final audio = await _buscar(t, renovar: intento > 0);
      if (audio == null ||
          estado._parar ||
          _obsoletas.contains(t.id) ||
          audio.match.spotifyTrackId != t.id ||
          audio.match.videoId != audio.stream.videoId) {
        return false;
      }
      final nombre =
          '${t.id.replaceAll(RegExp('[^A-Za-z0-9_-]'), '_')}'
          '${audio.stream.mimeType.contains('webm') ? '.webm' : '.m4a'}';
      final destino = File(p.join(_dir.path, nombre));
      try {
        final bytes = await _bajar(
          audio.stream,
          destino,
          estado,
          seguir: t.isEpisode,
        );
        if (bytes == null) return false;
        if (estado._parar || _cerrado || _obsoletas.contains(t.id)) {
          await destino.delete();
          return false;
        }
        final previa = _pistas[t.id];
        _pistas[t.id] = _Guardada(
          pista: t,
          match: audio.match,
          archivo: nombre,
          tipo: audio.stream.mimeType,
          kbps: audio.stream.bitrate,
          ms: audio.stream.durationMs,
          bytes: bytes,
          listas: {...?previa?.listas, lista},
        );
        if (previa != null && previa.archivo != nombre) {
          await _archivo(previa).delete().then((_) {}, onError: (_) {});
        }
        return true;
      } on FileSystemException {
        rethrow;
      } catch (_) {
        // Dirección caducada o corte de red: una segunda oportunidad.
        if (t.isEpisode && estado._bajados > llevaba && intentos < 30) {
          intentos = intento + 3;
          await Future<void>.delayed(const Duration(seconds: 1));
        }
      }
    }
    return false;
  }

  /// Por trozos: YouTube frena las descargas de una sola petición. `null` si se
  /// ha parado a medias. Con [seguir] un corte no tira lo que ya se ha bajado.
  Future<int?> _bajar(
    ResolvedAudioStream audio,
    File destino,
    DescargaEnCurso estado, {
    bool seguir = false,
  }) async {
    await destino.parent.create(recursive: true);
    // Solo se puede seguir el mismo archivo: otro vídeo u otro formato no
    // encajan con lo que ya hay.
    final parcial = File(
      seguir
          ? '${destino.path}.${audio.videoId}-${audio.contentLength ?? 0}.parte'
          : '${destino.path}.parte',
    );
    final tamano = audio.contentLength ?? 0;
    var pos = seguir && tamano > 0 && await parcial.exists()
        ? await parcial.length()
        : 0;
    if (pos >= tamano) pos = 0;
    final salida = await parcial.open(
      mode: pos > 0 ? FileMode.append : FileMode.write,
    );
    var conservar = false;
    estado
      .._bajados = pos
      .._porBajar = tamano;
    var aviso = DateTime.now();
    try {
      int? total;
      do {
        final peticion = http.Request('GET', Uri.parse(audio.url))
          ..headers['User-Agent'] = audio.userAgent
          ..headers['Accept-Encoding'] = 'identity'
          ..headers['Range'] = 'bytes=$pos-${pos + _trozo - 1}';
        final r = await _cliente.send(peticion).timeout(_tope);
        if (r.statusCode != 206 && !(r.statusCode == 200 && pos == 0)) {
          unawaited(r.stream.listen(null).cancel());
          throw HttpException('HTTP ${r.statusCode}');
        }
        int? fin;
        if (r.statusCode == 206) {
          final rango = RegExp(
            r'^bytes (\d+)-(\d+)/(\d+)$',
          ).firstMatch(r.headers['content-range'] ?? '');
          final inicio = int.tryParse(rango?[1] ?? '');
          fin = int.tryParse(rango?[2] ?? '');
          final longitud = int.tryParse(rango?[3] ?? '');
          if (inicio != pos ||
              fin == null ||
              fin < pos ||
              longitud == null ||
              fin >= longitud ||
              (total != null && longitud != total)) {
            await r.stream.listen(null).cancel();
            throw const HttpException('Rango de audio inválido');
          }
          total = longitud;
        } else {
          total = r.contentLength;
        }
        final antes = pos;
        await for (final datos in r.stream.timeout(_tope)) {
          if (estado._parar || _cerrado) return null;
          await salida.writeFrom(datos);
          pos += datos.length;
          estado._bajados = pos;
          if (seguir &&
              DateTime.now().difference(aviso) >
                  const Duration(milliseconds: 500)) {
            aviso = DateTime.now();
            _avisar();
          }
        }
        if (pos == antes || (fin != null && pos != fin + 1)) {
          throw const HttpException('Fragmento de audio incompleto');
        }
        if (r.statusCode == 200) break;
      } while (total == null || pos < total);
      if ((total != null && pos != total) ||
          ((audio.contentLength ?? 0) > 0 && audio.contentLength != pos)) {
        throw const HttpException('Descarga incompleta');
      }
      await salida.close();
      await parcial.rename(destino.path);
      return pos;
    } on FileSystemException {
      rethrow;
    } catch (_) {
      conservar = seguir && pos > 0 && (tamano == 0 || pos < tamano);
      rethrow;
    } finally {
      await salida.close().catchError((_) {});
      if (!conservar && !(seguir && _cerrado) && await parcial.exists()) {
        await parcial.delete().then((_) {}, onError: (_) {});
      }
    }
  }

  void parar(String lista) => _enCurso[lista]?._parar = true;

  /// Borra las canciones de la lista que no use otra lista descargada.
  Future<void> quitar(String lista) async {
    await cargar();
    for (final id in _pistas.keys.toList()) {
      final g = _pistas[id]!;
      if (g.listas.remove(lista) && g.listas.isEmpty) await _eliminar(id);
    }
    await _guardarIndice();
    _avisar();
  }

  Future<void> quitarTodo() async {
    await cargar();
    for (final e in _enCurso.values) {
      e._parar = true;
    }
    for (final id in _pistas.keys.toList()) {
      await _eliminar(id);
    }
    await _guardarIndice();
    _avisar();
  }

  /// Olvida una canción, por ejemplo porque su archivo está dañado.
  Future<void> descartar(String trackId) async {
    await cargar();
    await _eliminar(trackId);
    await _guardarIndice();
  }

  Future<void> _eliminar(String trackId) async {
    if (_enEscritura.contains(trackId)) _obsoletas.add(trackId);
    final g = _pistas.remove(trackId);
    if (g == null) return;
    try {
      await _archivo(g).delete();
    } catch (_) {
      // En Windows no se puede borrar la que está sonando: se sobrescribirá.
    }
    _avisar();
  }

  void cerrar() {
    _cerrado = true;
    _cliente.close();
  }
}

String tamanoLegible(int bytes) {
  final mb = bytes / (1024 * 1024);
  if (mb >= 1024) {
    return '${(mb / 1024).toStringAsFixed(1).replaceAll('.', ',')} GB';
  }
  return '${mb < 1 && bytes > 0 ? 1 : mb.round()} MB';
}
