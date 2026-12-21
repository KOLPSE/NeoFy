import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class Pista {
  const Pista({
    required this.uri,
    required this.nombre,
    required this.artistas,
    required this.album,
    required this.duracionMs,
    this.portada,
  });

  final String uri;
  final String nombre;
  final String artistas;
  final String album;
  final int duracionMs;
  final String? portada;
}

enum EstadoReproduccion { parado, cargando, sonando, pausado }

/// Puente con el motor nativo: ordenes por MethodChannel y estado por
/// EventChannel (sin sondeos). No toca audio: solo control y metadatos.
class Motor extends ChangeNotifier {
  Motor({MethodChannel? metodos, EventChannel? eventos})
    : _m = metodos ?? const MethodChannel('neofy/engine'),
      _e = eventos ?? const EventChannel('neofy/eventos');

  final MethodChannel _m;
  final EventChannel _e;
  StreamSubscription<dynamic>? _sub;

  bool conectado = false;
  bool conectando = false;
  String? usuario;
  String? dispositivo;
  String? error;
  Pista? pista;
  EstadoReproduccion estado = EstadoReproduccion.parado;
  bool aleatorio = false;
  bool repetirContexto = false;
  bool repetirPista = false;

  /// Lista, album o artista que suena, si se puso desde este movil.
  String? contextoUri;
  String? contextoNombre;
  int _posicionBase = 0;
  DateTime _posicionDesde = DateTime.now();
  final List<String> registro = [];

  /// Posicion interpolada: el motor solo avisa en cambios de estado.
  int get posicionMs {
    if (estado != EstadoReproduccion.sonando) return _posicionBase;
    final extra = DateTime.now().difference(_posicionDesde).inMilliseconds;
    final total = pista?.duracionMs ?? 0;
    final pos = _posicionBase + extra;
    return total > 0 && pos > total ? total : pos;
  }

  void escuchar() {
    _sub ??= _e.receiveBroadcastStream().listen(
      (j) => procesar(jsonDecode(j as String) as Map<String, dynamic>),
    );
  }

  @visibleForTesting
  void procesar(Map<String, dynamic> e) {
    switch (e['t']) {
      case 'conectado':
        conectado = true;
        conectando = false;
        usuario = e['usuario'] as String?;
        dispositivo = e['dispositivo'] as String?;
        error = null;
      case 'desconectado':
        conectado = false;
        conectando = false;
        estado = EstadoReproduccion.parado;
        pista = null;
        contextoUri = null;
        contextoNombre = null;
      case 'pista':
        pista = Pista(
          uri: e['uri'] as String? ?? '',
          nombre: e['nombre'] as String? ?? '',
          artistas: e['artistas'] as String? ?? '',
          album: e['album'] as String? ?? '',
          duracionMs: (e['dur'] as num?)?.toInt() ?? 0,
          portada: e['portada'] as String?,
        );
        _fijarPosicion(0);
      case 'estado':
        estado = switch (e['s']) {
          'playing' => EstadoReproduccion.sonando,
          'paused' => EstadoReproduccion.pausado,
          'loading' => EstadoReproduccion.cargando,
          _ => EstadoReproduccion.parado,
        };
        _fijarPosicion((e['pos'] as num?)?.toInt() ?? 0);
      case 'aleatorio':
        aleatorio = e['v'] == true;
      case 'repetir':
        repetirContexto = e['contexto'] == true;
        repetirPista = e['pista'] == true;
      case 'posicion':
        _fijarPosicion((e['pos'] as num?)?.toInt() ?? 0);
      case 'error':
        error = '${e['etapa']}: ${e['m']}';
        conectando = false;
        _anotar(error!);
      default:
        return;
    }
    notifyListeners();
  }

  /// La sesion se cerro desde la interfaz (borrado de credenciales).
  void sesionCerrada() => procesar({'t': 'desconectado'});

  void _fijarPosicion(int ms) {
    _posicionBase = ms;
    _posicionDesde = DateTime.now();
  }

  void _anotar(String linea) {
    registro.add('${DateTime.now().toIso8601String().substring(11, 19)} $linea');
    if (registro.length > 50) registro.removeAt(0);
  }

  // ---- ordenes ---------------------------------------------------------

  Future<String> version() async =>
      await _m.invokeMethod<String>('version') ?? '?';
  Future<String> versionApp() async =>
      await _m.invokeMethod<String>('versionApp') ?? '?';
  Future<String> dirDatos() async =>
      await _m.invokeMethod<String>('dirDatos') ?? '';
  Future<String> dirCache() async =>
      await _m.invokeMethod<String>('dirCache') ?? '';
  Future<bool> hayCredenciales() async =>
      await _m.invokeMethod<bool>('hayCredenciales') ?? false;

  /// `token` nulo = usar las credenciales guardadas en el movil.
  Future<void> conectar({String? token}) async {
    conectando = true;
    error = null;
    notifyListeners();
    final nombre = await _m.invokeMethod<String>('nombreDispositivo');
    await _m.invokeMethod<void>('conectar', {'token': token, 'nombre': nombre});
  }

  Future<void> desconectar() => _m.invokeMethod<void>('desconectar');

  Future<void> abrirUrl(String url) =>
      _m.invokeMethod<void>('abrirUrl', {'url': url});

  Future<String?> comando(String cmd, [String arg = '']) async {
    final r = await _m.invokeMethod<String>('comando', {'cmd': cmd, 'arg': arg});
    if (r != null && r.isNotEmpty) {
      error = '$cmd: $r';
      _anotar(error!);
      notifyListeners();
      return r;
    }
    return null;
  }

  Future<String> token() async => await _m.invokeMethod<String>('token') ?? '';

  Future<void> tono(bool activo) =>
      _m.invokeMethod<void>('tono', {'activo': activo});

  Future<bool> puedeInstalar() async =>
      await _m.invokeMethod<bool>('puedeInstalar') ?? false;
  Future<void> permitirInstalar() => _m.invokeMethod<void>('permitirInstalar');
  Future<void> instalarApk(String ruta) =>
      _m.invokeMethod<void>('instalarApk', {'ruta': ruta});

  Future<void> reproducirContexto(String uri, {String? pista, String? nombre, bool aleatorio = false}) {
    contextoUri = uri;
    contextoNombre = nombre;
    return comando(aleatorio ? 'cargarAleatorio' : 'cargar', pista == null ? uri : '$uri#$pista');
  }

  /// Una lista suelta de canciones, empezando por la de la posicion `desde`.
  /// `contexto` identifica de donde salen para marcar la lista activa.
  Future<void> reproducirPistas(
    List<String> uris, {
    int desde = 0,
    String? contexto,
    String? nombre,
    bool aleatorio = false,
  }) {
    contextoUri = contexto;
    contextoNombre = nombre;
    return comando(
      aleatorio ? 'cargarPistasAleatorio' : 'cargarPistas',
      '$desde|${uris.join(',')}',
    );
  }

  Future<void> alternarAleatorio() => comando('aleatorio', aleatorio ? '0' : '1');

  /// Apagado, toda la lista, una cancion.
  Future<void> ciclarRepetir() async {
    if (repetirPista) {
      await comando('repetirPista', '0');
      await comando('repetir', '0');
    } else if (repetirContexto) {
      await comando('repetirPista', '1');
    } else {
      await comando('repetir', '1');
    }
  }
  Future<void> alternar() => comando('alternar');
  Future<void> siguiente() => comando('siguiente');
  Future<void> anterior() => comando('anterior');
  Future<void> buscarPosicion(int ms) => comando('posicion', '$ms');

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
