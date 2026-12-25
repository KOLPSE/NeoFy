import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'acceso_youtube.dart';
import 'app_config.dart';
import 'audio_stream_resolver.dart';
import 'models.dart';
import 'track_catalog.dart';
import 'track_matcher.dart';

typedef AudioDePista = ({MatchEntry match, ResolvedAudioStream stream});

/// Busca el audio de una canción. Con [renovar] descarta la dirección guardada.
typedef BuscarAudio = Future<AudioDePista?> Function(Track pista, {bool renovar});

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
  });

  final MatchEntry match;
  final String archivo;
  final String tipo;
  final int kbps;
  final int? ms;
  final int bytes;
  final Set<String> listas;

  Map<String, dynamic> aJson() => {
        'match': match.toJson(),
        'archivo': archivo,
        'tipo': tipo,
        'kbps': kbps,
        'ms': ms,
        'bytes': bytes,
        'listas': listas.toList(),
      };

  static _Guardada? deJson(String id, Map<String, dynamic> j) {
    final match =
        MatchEntry.fromJson(id, (j['match'] as Map).cast<String, dynamic>());
    if (match == null) return null;
    return _Guardada(
      match: match,
      archivo: p.basename(j['archivo'] as String),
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

  /// `null` mientras aún no se sabe cuántas canciones son.
  double? get progreso => total == 0 ? null : (hechas + fallidas) / total;
}

/// Canciones guardadas en el equipo para el modo sin Premium: empiezan al
/// momento porque no hay que pedir nada a YouTube.
class DescargasFree extends ChangeNotifier {
  DescargasFree({
    required this._buscar,
    this._carpeta,
    http.Client? cliente,
    this._simultaneas = 4,
  }) : _cliente = cliente ?? http.Client();

  /// Nombre de la vía en el registro de tiempos y en el motor local.
  static const String via = 'DISCO';
  static const int _trozo = 4 * 1024 * 1024;
  static const int _maxRechazos = 5;
  static const Duration _tope = Duration(seconds: 25);

  final BuscarAudio _buscar;
  final Directory Function()? _carpeta;
  final http.Client _cliente;
  final int _simultaneas;

  final Map<String, _Guardada> _pistas = {};
  final Map<String, DescargaEnCurso> _enCurso = {};
  Future<void>? _carga;
  Future<void> _turno = Future.value();
  Future<void> _escritura = Future.value();
  bool _cerrado = false;

  Directory get _dir =>
      _carpeta?.call() ?? Directory(p.join(appDataDir().path, 'canciones'));
  File get _indice => File(p.join(_dir.path, 'descargas.json'));
  File _archivo(_Guardada g) => File(p.join(_dir.path, g.archivo));

  int get bytes => _pistas.values.fold(0, (suma, g) => suma + g.bytes);
  int get canciones => _pistas.length;

  Future<void> cargar() => _carga ??= _leer();

  Future<void> _leer() async {
    try {
      if (!await _indice.exists()) return;
      final json = jsonDecode(await _indice.readAsString()) as Map;
      for (final e in json.entries) {
        final id = e.key as String;
        final g = _Guardada.deJson(id, (e.value as Map).cast<String, dynamic>());
        if (g != null && await _archivo(g).exists()) _pistas[id] = g;
      }
      _avisar();
    } catch (_) {
      // Sin índice las canciones se vuelven a descargar cuando se pidan.
    }
  }

  void _avisar() {
    if (!_cerrado) notifyListeners();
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

  static bool sePuede(Track t) =>
      t.id.isNotEmpty &&
      !t.isLocal &&
      !t.isEpisode &&
      !TrackCatalog.esMarcador(t);

  /// Audio guardado de la canción, listo para el motor local.
  AudioDePista? de(String trackId) {
    final g = _pistas[trackId];
    if (g == null) return null;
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

  int guardadasDe(String lista, Iterable<Track> pistas) =>
      pistas.where((t) => _pistas[t.id]?.listas.contains(lista) ?? false).length;

  bool completa(String lista, Iterable<Track> pistas) {
    final validas = pistas.where(sePuede);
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
      final vistas = <String>{};
      final pistas = [
        for (final t in await pedirPistas())
          if (sePuede(t) && vistas.add(t.id)) t,
      ];
      estado.total = pistas.length;
      _avisar();
      await anterior;
      final cola = pistas.iterator;
      await Future.wait([
        for (var i = 0; i < _simultaneas; i++) _trabajar(lista, estado, cola),
      ]);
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
      try {
        final ya = _pistas[t.id];
        if (ya != null && _archivo(ya).existsSync()) {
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
          .._motivo = 'No se ha podido guardar en el disco. Comprueba que queda espacio.'
          .._parar = true;
      } catch (_) {
        estado.fallidas++;
      }
      _avisar();
    }
  }

  Future<bool> _descargarPista(
    Track t,
    String lista,
    DescargaEnCurso estado,
  ) async {
    for (var intento = 0; intento < 2; intento++) {
      final audio = await _buscar(t, renovar: intento > 0);
      if (audio == null || estado._parar) return false;
      final nombre =
          '${t.id.replaceAll(RegExp('[^A-Za-z0-9_-]'), '_')}'
          '${audio.stream.mimeType.contains('webm') ? '.webm' : '.m4a'}';
      final destino = File(p.join(_dir.path, nombre));
      try {
        final bytes = await _bajar(audio.stream, destino, estado);
        if (bytes == null) return false;
        _pistas[t.id] = _Guardada(
          match: audio.match,
          archivo: nombre,
          tipo: audio.stream.mimeType,
          kbps: audio.stream.bitrate,
          ms: audio.stream.durationMs,
          bytes: bytes,
          listas: {lista},
        );
        return true;
      } on FileSystemException {
        rethrow;
      } catch (_) {
        // Dirección caducada o corte de red: una segunda oportunidad.
      }
    }
    return false;
  }

  /// Por trozos: YouTube frena las descargas de una sola petición. `null` si se
  /// ha parado a medias.
  Future<int?> _bajar(
    ResolvedAudioStream audio,
    File destino,
    DescargaEnCurso estado,
  ) async {
    await destino.parent.create(recursive: true);
    final parcial = File('${destino.path}.parte');
    final salida = await parcial.open(mode: FileMode.write);
    var pos = 0;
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
        total = r.statusCode == 200
            ? r.contentLength
            : int.tryParse(r.headers['content-range']?.split('/').last ?? '');
        final antes = pos;
        await for (final datos in r.stream.timeout(_tope)) {
          if (estado._parar || _cerrado) return null;
          await salida.writeFrom(datos);
          pos += datos.length;
        }
        if (pos == antes) throw const HttpException('Respuesta vacía');
        if (r.statusCode == 200) break;
      } while (total == null || pos < total);
      if (total != null && pos < total) {
        throw const HttpException('Descarga incompleta');
      }
      await salida.close();
      await parcial.rename(destino.path);
      return pos;
    } finally {
      await salida.close().catchError((_) {});
      if (await parcial.exists()) {
        await parcial.delete().then((_) {}, onError: (_) {});
      }
    }
  }

  void parar(String lista) => _enCurso[lista]?._parar = true;

  /// Borra las canciones de la lista que no use otra lista descargada.
  Future<void> quitar(String lista) async {
    for (final id in _pistas.keys.toList()) {
      final g = _pistas[id]!;
      if (g.listas.remove(lista) && g.listas.isEmpty) await descartar(id);
    }
    await _guardarIndice();
    _avisar();
  }

  Future<void> quitarTodo() async {
    for (final e in _enCurso.values) {
      e._parar = true;
    }
    for (final id in _pistas.keys.toList()) {
      await descartar(id);
    }
    await _guardarIndice();
    _avisar();
  }

  /// Olvida una canción, por ejemplo porque su archivo está dañado.
  Future<void> descartar(String trackId) async {
    final g = _pistas.remove(trackId);
    if (g == null) return;
    try {
      await _archivo(g).delete();
    } catch (_) {
      // En Windows no se puede borrar la que está sonando: se sobrescribirá.
    }
    _avisar();
  }

  @override
  void dispose() {
    _cerrado = true;
    _cliente.close();
    super.dispose();
  }
}

String tamanoLegible(int bytes) {
  final mb = bytes / (1024 * 1024);
  if (mb >= 1024) return '${(mb / 1024).toStringAsFixed(1).replaceAll('.', ',')} GB';
  return '${mb < 1 && bytes > 0 ? 1 : mb.round()} MB';
}
