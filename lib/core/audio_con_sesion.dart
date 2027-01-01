import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'acceso_youtube.dart';
import 'analisis_reproductor.dart';
import 'app_config.dart';
import 'audio_stream_resolver.dart';
import 'procesos.dart';
import 'sesion_youtube.dart';

typedef EjecutarPrograma = Future<ProcessResult> Function(
  String programa,
  List<String> argumentos,
  Duration limite,
);

/// Audio directo de YouTube con la cuenta del usuario, sin reproductor web y
/// por tanto sin anuncios. Mismo método que NeoTube: primero pregunta a YouTube
/// y resuelve el reto con un análisis ya hecho (décimas de segundo); si no
/// puede, recurre a yt-dlp (varios segundos).
class AudioConSesion {
  AudioConSesion({
    required this.sesion,
    required this._visitorData,
    http.Client? cliente,
    this._ejecutar = ejecutarPrograma,
    this._buscar = buscarPrograma,
    this._carpeta,
    this.esperaMaxima = const Duration(seconds: 15),
    this._anotar,
  }) : _http = cliente ?? http.Client();

  static const String clienteRapido = 'TV';
  static const String clienteYtDlp = 'YTDLP';

  static const _ua =
      'Mozilla/5.0 (SMART-TV; Linux; Tizen 2.4.0) AppleWebKit/538.1 '
      '(KHTML, like Gecko) Version/2.4.0 TV Safari/538.1';
  static const _version = '5.20260707';
  static const _vigencia = Duration(hours: 6);

  final SesionYouTube sesion;
  final Duration esperaMaxima;

  /// Recibe el motivo cuando la vía rápida no sirve, para el diagnóstico.
  final void Function(String linea)? _anotar;
  int _sinActivar = 0;
  final Future<String?> Function() _visitorData;
  final http.Client _http;
  final EjecutarPrograma _ejecutar;
  final File? Function(String nombre) _buscar;
  final Directory? _carpeta;

  AnalisisReproductor? _analisis;
  final Set<String> _descartados = {};
  Future<void>? _preparacion;
  DateTime? _comprobado;
  Future<void> _turnoYtDlp = Future.value();

  Directory get _dirAnalisis =>
      _carpeta ?? Directory(p.join(cacheDir().path, 'youtube_reto'));

  /// Carga la sesión y deja listo el análisis antes de la primera canción.
  Future<void> preparar() async {
    await sesion.cargar();
    if (!sesion.activa) return;
    await visitanteDeSesion();
    await _prepararAnalisis();
  }

  /// Visitante de la cuenta para las vías inmediatas; `null` sin sesión.
  Future<String?> visitanteDeSesion() => sesion.visitante(_http);

  /// Hay cuenta iniciada y YouTube no la ha rechazado.
  Future<bool> sesionValida() async => await sesion.comprobar(_http) != false;

  /// Audio de [videoId], o `null` si no hay sesión o no se encuentra. Lanza
  /// [AccesoYouTube] si YouTube ya no acepta la sesión.
  Future<ResolvedAudioStream?> resolver(
    String videoId, {
    Set<String> excluir = const {},
  }) async {
    await sesion.cargar();
    if (!sesion.activa) return null;
    if (!excluir.contains(clienteRapido)) {
      final rapido = await _porTv(videoId);
      if (rapido != null) {
        final reloj = Stopwatch()..start();
        if (await _esperarActiva(rapido)) {
          _sinActivar = 0;
          _anotar?.call('tv=ok espera=${reloj.elapsedMilliseconds}ms');
          return rapido;
        }
        _anotar?.call('tv=no se activa');
        // Dos seguidas: el análisis ya no vale para el reproductor actual.
        if (++_sinActivar >= 2) _descartarAnalisis();
      }
    }
    if (excluir.contains(clienteYtDlp)) return null;
    // De uno en uno: cada yt-dlp ocupa un núcleo varios segundos.
    final previo = _turnoYtDlp;
    final fin = Completer<void>();
    _turnoYtDlp = fin.future;
    try {
      await previo;
      final lento = await _porYtDlp(videoId);
      // Si no llega a activarse, el motor avisará y se buscará otra fuente.
      if (lento != null) {
        await _esperarActiva(lento);
        return lento;
      }
    } finally {
      fin.complete();
    }
    // Ni el aviso de bot ni una canción sin audio significan que la cuenta haya
    // caducado: solo se pide iniciarla de nuevo si YouTube lo confirma.
    if (await sesion.comprobar(_http) == false) {
      throw AccesoYouTube.sesionCaducada;
    }
    return null;
  }

  /// YouTube no activa la dirección hasta pasado el hueco del anuncio inicial,
  /// unos segundos que varían; hasta entonces responde 403. No suena nada y las
  /// canciones siguientes ya llegan preparadas.
  Future<bool> _esperarActiva(ResolvedAudioStream audio) async {
    final reloj = Stopwatch()..start();
    while (true) {
      try {
        final res = await _http.get(
          Uri.parse(audio.url),
          headers: {'User-Agent': audio.userAgent, 'Range': 'bytes=0-1'},
        ).timeout(const Duration(seconds: 5));
        if (res.statusCode != 403) return true;
      } catch (_) {
        return true;
      }
      if (reloj.elapsed >= esperaMaxima) return false;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  // --------------------------------------------------------------- vía rápida

  Future<ResolvedAudioStream?> _porTv(String videoId) async {
    unawaited(_prepararAnalisis());
    final analisis = _analisis ??= _buscarAnalisis();
    ResolvedAudioStream? fallo(String motivo) {
      _anotar?.call('tv=$motivo');
      return null;
    }

    if (analisis == null) return fallo('sin analisis');
    try {
      // Sin identificador de visitante, YouTube da direcciones que no descargan.
      final visitante = await visitanteDeSesion() ?? await _visitorData();
      if (visitante == null || visitante.isEmpty) return fallo('sin visitante');
      final res = await _http
          .post(
            Uri.https('www.youtube.com', '/youtubei/v1/player', const {
              'prettyPrint': 'false',
            }),
            headers: {
              ...sesion.cabeceras(),
              'Content-Type': 'application/json',
              'User-Agent': _ua,
              'Origin': SesionYouTube.origen,
              'X-Youtube-Client-Name': '7',
              'X-Youtube-Client-Version': _version,
              'X-Goog-Visitor-Id': visitante,
            },
            body: jsonEncode({
              'videoId': videoId,
              'context': {
                'client': {
                  'clientName': 'TVHTML5',
                  'clientVersion': _version,
                  'deviceMake': 'Samsung',
                  'deviceModel': 'UKS9800',
                  'osName': 'Tizen',
                  'osVersion': '2.4.0',
                  'userAgent': _ua,
                  'hl': 'es',
                  'visitorData': visitante,
                },
                'user': {'onBehalfOfUser': ?sesion.canalDelegado},
              },
              'playbackContext': {
                'contentPlaybackContext': {
                  'html5Preference': 'HTML5_PREF_WANTS',
                  'signatureTimestamp': analisis.marcaTiempo,
                },
              },
              'contentCheckOk': true,
              'racyCheckOk': true,
            }),
          )
          .timeout(const Duration(seconds: 4));
      unawaited(sesion.renovarCon(res));
      if (res.statusCode != 200) return fallo('http ${res.statusCode}');
      final json = jsonDecode(utf8.decode(res.bodyBytes));
      if (json is! Map<String, dynamic>) return fallo('respuesta');
      final cifradas = _abrirCifrados(json);
      final elegido = AudioStreamResolver.selectBestAudioFormat(
        videoId: videoId,
        json: json,
        userAgent: _ua,
        clientName: clienteRapido,
      );
      if (elegido == null) {
        final estado = json['playabilityStatus'];
        return fallo('sin audio ${estado is Map ? estado['status'] : ''}');
      }
      final url = await _resolverRetos(
        analisis,
        elegido.url,
        cifradas[elegido.url],
      );
      return url == null ? fallo('reto') : elegido.conUrl(url);
    } catch (e) {
      return fallo('${e.runtimeType}');
    }
  }

  /// Pasa cada `signatureCipher` a una `url` normal y devuelve, por dirección,
  /// la firma pendiente y el parámetro donde va.
  static Map<String, ({String firma, String parametro})> _abrirCifrados(
    Map<String, dynamic> json,
  ) {
    final pendientes = <String, ({String firma, String parametro})>{};
    final datos = json['streamingData'];
    final formatos = datos is Map ? datos['adaptiveFormats'] : null;
    if (formatos is! List) return pendientes;
    for (final f in formatos.whereType<Map>()) {
      final cifrado = f['signatureCipher']?.toString();
      if (f['url'] != null || cifrado == null) continue;
      final partes = Uri.splitQueryString(cifrado);
      final url = partes['url'];
      final firma = partes['s'];
      if (url == null || firma == null) continue;
      f['url'] = url;
      pendientes[url] = (firma: firma, parametro: partes['sp'] ?? 'signature');
    }
    return pendientes;
  }

  Future<String?> _resolverRetos(
    AnalisisReproductor analisis,
    String url,
    ({String firma, String parametro})? cifrado,
  ) async {
    final uri = Uri.parse(url);
    final n = uri.queryParameters['n'];
    if (n == null && cifrado == null) return url;
    final qjs = _buscar('qjs$sufijoEjecutable');
    if (qjs == null) return null;
    final res = await _ejecutar(
      qjs.path,
      [
        '--script',
        analisis.archivo.path,
        AnalisisReproductor.peticion(n: n, firma: cifrado?.firma),
      ],
      const Duration(seconds: 6),
    );
    if (res.exitCode != 0) return null;
    final soluciones = AnalisisReproductor.leerSoluciones('${res.stdout}');
    final firma = cifrado == null ? null : soluciones[cifrado.firma];
    if ((n != null && soluciones[n] == null) ||
        (cifrado != null && firma == null)) {
      return null;
    }
    // Se cambia solo lo necesario: YouTube firma el resto tal como lo envía.
    final resuelta = n == null
        ? url
        : url.replaceFirstMapped(
            RegExp('([?&]n=)[^&]*'),
            (m) => '${m[1]}${Uri.encodeQueryComponent(soluciones[n]!)}',
          );
    return cifrado == null
        ? resuelta
        : '$resuelta&${cifrado.parametro}=${Uri.encodeQueryComponent(firma!)}';
  }

  // ----------------------------------------------------------------- análisis

  AnalisisReproductor? _buscarAnalisis() {
    try {
      final incluido = _buscar(AnalisisReproductor.nombreIncluido);
      final candidatos = [
        ...AnalisisReproductor.guardadosEn(_dirAnalisis),
        if (incluido != null) ?AnalisisReproductor.leer(incluido),
      ].where((a) => !_descartados.contains(a.id)).toList()
        ..sort((a, b) => b.marcaTiempo.compareTo(a.marcaTiempo));
      return candidatos.firstOrNull;
    } catch (_) {
      return null;
    }
  }

  void _descartarAnalisis() {
    final actual = _analisis;
    if (actual != null) _descartados.add(actual.id);
    _sinActivar = 0;
    _analisis = null;
    _comprobado = null;
  }

  /// Renueva el análisis si YouTube ha cambiado de reproductor. Mientras tanto
  /// se usa el anterior, que sigue valiendo unos días.
  Future<void> _prepararAnalisis() {
    final ultima = _comprobado;
    if (ultima != null && DateTime.now().difference(ultima) < _vigencia) {
      return Future.value();
    }
    return _preparacion ??= () async {
      try {
        final qjs = _buscar('qjs$sufijoEjecutable');
        final biblioteca = _buscar('yt.solver.lib.min.js');
        final nucleo = _buscar('yt.solver.core.min.js');
        if (qjs == null || biblioteca == null || nucleo == null) return;
        final id = await AnalisisReproductor.idVigente(_http);
        _analisis ??= _buscarAnalisis();
        if (_analisis?.id != id && !_descartados.contains(id)) {
          final nuevo = await AnalisisReproductor.generar(
            cliente: _http,
            id: id,
            biblioteca: biblioteca,
            nucleo: nucleo,
            destino: File(p.join(_dirAnalisis.path, '$id.js')),
            ejecutar: (guion) async {
              final res = await _ejecutar(
                qjs.path,
                ['--script', guion.path],
                const Duration(seconds: 90),
              );
              if (res.exitCode != 0) {
                throw ProcessException('qjs', const [], '${res.stderr}');
              }
              return '${res.stdout}';
            },
          );
          _analisis = nuevo;
          for (final viejo in AnalisisReproductor.guardadosEn(_dirAnalisis)) {
            if (viejo.id != id) viejo.archivo.deleteSync();
          }
        }
        _comprobado = DateTime.now();
      } catch (e) {
        debugPrint('No se pudo analizar el reproductor de YouTube: $e');
      } finally {
        _preparacion = null;
      }
    }();
  }

  // ------------------------------------------------------------------- yt-dlp

  Future<ResolvedAudioStream?> _porYtDlp(String videoId) async {
    final ytDlp = _buscar('yt-dlp$sufijoEjecutable');
    final qjs = _buscar('qjs$sufijoEjecutable');
    if (ytDlp == null || qjs == null) return null;
    Directory? temporal;
    try {
      // yt-dlp solo admite las cookies en un archivo: carpeta privada que se
      // borra en cuanto termina.
      temporal = await Directory.systemTemp.createTemp('neofy_yt_');
      final cookies = File(p.join(temporal.path, 'c.txt'));
      await cookies.writeAsString(sesion.comoNetscape(), flush: true);
      final res = await _ejecutar(
        ytDlp.path,
        [
          ...argumentosYtDlp,
          '--js-runtimes',
          'quickjs:${qjs.path}',
          '--cookies',
          cookies.path,
          'https://www.youtube.com/watch?v=$videoId',
        ],
        const Duration(seconds: 40),
      );
      // yt-dlp deja en el archivo las cookies que YouTube ha renovado.
      await sesion.renovarDesdeNetscape(await cookies.readAsString());
      if (res.exitCode != 0) return null;
      return leerSalidaYtDlp('${res.stdout}', videoId);
    } catch (_) {
      return null;
    } finally {
      try {
        await temporal?.delete(recursive: true);
      } catch (_) {}
    }
  }

  static const List<String> argumentosYtDlp = [
    '--ignore-config',
    '--no-playlist',
    '--no-warnings',
    '--extractor-args',
    'youtube:skip=hls,dash,translated_subs',
    '-f',
    'bestaudio[ext=m4a]/bestaudio[acodec^=mp4a]',
    '--print',
    '%(.{url,http_headers,abr,duration})j',
  ];

  /// yt-dlp sin cuenta. El cliente `visionos` no necesita resolver retos, así
  /// que contesta en un par de segundos.
  static Future<ResolvedAudioStream?> anonimoConYtDlp(String videoId) async {
    final ytDlp = buscarPrograma('yt-dlp$sufijoEjecutable');
    if (ytDlp == null) return null;
    try {
      final res = await ejecutarPrograma(
        ytDlp.path,
        [
          ...argumentosYtDlp,
          '--extractor-args',
          'youtube:player_client=visionos',
          'https://www.youtube.com/watch?v=$videoId',
        ],
        const Duration(seconds: 7),
      );
      return res.exitCode == 0
          ? leerSalidaYtDlp('${res.stdout}', videoId)
          : null;
    } catch (_) {
      return null;
    }
  }

  static ResolvedAudioStream? leerSalidaYtDlp(String salida, String videoId) {
    final json = jsonDecode(salida.trim().split('\n').last);
    final url = json is Map ? json['url']?.toString() : null;
    if (url == null || !url.startsWith('http')) return null;
    final duracion = (json['duration'] as num?)?.toDouble();
    return ResolvedAudioStream(
      videoId: videoId,
      url: url,
      mimeType: 'audio/mp4',
      bitrate: (((json['abr'] as num?) ?? 128) * 1000).round(),
      durationMs: duracion == null ? null : (duracion * 1000).round(),
      expiresAt: AudioStreamResolver.caducidadDe(url),
      userAgent: (json['http_headers'] as Map?)?['User-Agent']?.toString() ?? _ua,
      clientName: clienteYtDlp,
    );
  }
}

/// Busca [nombre] junto al ejecutable, en `tool/ytdlp-build/bin` y en el PATH.
File? buscarPrograma(String nombre) {
  final carpetas = [
    p.dirname(Platform.resolvedExecutable),
    p.join(Directory.current.path, 'tool', 'ytdlp-build', 'bin'),
    ...?Platform.environment['PATH']?.split(Platform.isWindows ? ';' : ':'),
  ];
  for (final c in carpetas) {
    if (c.trim().isEmpty) continue;
    final f = File(p.join(c, nombre));
    if (f.existsSync()) return f;
  }
  return null;
}

/// Ejecuta [programa] y lo mata si pasa de [limite].
Future<ProcessResult> ejecutarPrograma(
  String programa,
  List<String> argumentos,
  Duration limite,
) async {
  final proceso = await Process.start(programa, argumentos);
  final salida = proceso.stdout.transform(const Utf8Decoder(allowMalformed: true)).join();
  final errores = proceso.stderr.transform(const Utf8Decoder(allowMalformed: true)).join();
  try {
    final codigo = await proceso.exitCode.timeout(limite);
    return ProcessResult(proceso.pid, codigo, await salida, await errores);
  } on TimeoutException {
    proceso.kill(ProcessSignal.sigkill);
    rethrow;
  }
}
