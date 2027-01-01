import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:neofy_core/models.dart' show Track;
import 'package:neofy_core/podcasts.dart';

import 'canal.dart';
import 'idioma.dart';
import 'libre.dart';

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

  /// Se corto la red: el motor reintenta solo y conserva lo que sonaba.
  bool reconectando = false;
  String? usuario;
  String? dispositivo;
  String? error;
  Pista? pista;
  EstadoReproduccion estado = EstadoReproduccion.parado;
  bool aleatorio = false;
  bool repetirContexto = false;
  bool repetirPista = false;

  /// Aleatorio que mezcla lo guardado con musica nueva de tus artistas.
  bool inteligente = false;

  /// La musica suena aqui. En falso, otro dispositivo de la cuenta la tiene.
  bool aqui = true;

  /// `premium`, `free` u `open`; nulo hasta que Spotify lo dice.
  String? cuenta;

  /// Cola de las cuentas sin Premium: suena desde YouTube.
  ReproductorLibre? libre;

  /// La sesion llego del PC sin Premium: el motor de Spotify no interviene.
  bool sesionWeb = false;

  /// Lo que se toque sale de YouTube. La cuenta se recuerda de otras veces, asi
  /// que vale desde el primer toque.
  bool get usaLibre => sinPremium || (_prestado && libre != null);

  /// La cuenta no deja usar el motor de Spotify.
  bool get sinPremium => libre != null && (sesionWeb || (cuenta != null && cuenta != 'premium'));

  /// Con Premium, suena desde YouTube un episodio que Spotify no deja oír aquí.
  bool _prestado = false;

  /// Por dónde va cada episodio, con cualquiera de los dos motores.
  ProgresoPodcasts? progreso;

  /// Fichas para saber a qué programa pertenece lo que se apunta.
  FichasDeEpisodios? fichas;

  /// El episodio está guardado en el móvil.
  bool Function(String uri)? descargado;
  Timer? _reloj;

  bool get esEpisodio => pista?.uri.startsWith('spotify:episode:') ?? false;

  void _seguirProgreso() {
    final activo = progreso != null && esEpisodio && estado == EstadoReproduccion.sonando;
    if (activo) {
      _reloj ??= Timer.periodic(const Duration(seconds: 5), (_) => anotarProgreso());
    } else if (_reloj != null) {
      _reloj!.cancel();
      _reloj = null;
      anotarProgreso();
    }
  }

  void anotarProgreso() {
    final p = pista;
    if (p == null || !esEpisodio || estado == EstadoReproduccion.cargando) return;
    progreso?.anotar(
      Track(
        id: p.uri.split(':').last,
        uri: p.uri,
        name: p.nombre,
        artists: p.artistas,
        album: p.artistas,
        artSmall: null,
        artMedium: p.portada,
        durationMs: p.duracionMs,
        isLocal: false,
      ),
      posicionMs,
      ficha: fichas?.conocida(p.uri),
    );
  }

  /// Pone en YouTube lo que Spotify ha rechazado, con lo que venía detrás.
  Future<void> _pasarAYouTube(String orden, String arg) async {
    if (libre == null || _prestado || sinPremium) return;
    await _ordenarASpotify('pausa', '');
    _prestado = true;
    error = null;
    libre!.relevo = _devolverASpotify;
    _avisarExterno();
    notifyListeners();
    await libre!.comando(orden, arg);
  }

  /// Una versión elegida a mano suena desde YouTube, también con Premium.
  Future<void> ponerDeYouTube(String uri) =>
      usaLibre ? libre!.cambiada(uri) : _pasarAYouTube('cargarPistas', '0|$uri');

  static String? _primeraDe(String cmd, String arg) {
    if (cmd == 'cargar') return arg.split('#').elementAtOrNull(1);
    final corte = arg.indexOf('|');
    final n = int.tryParse(arg.substring(0, max(0, corte)).split('@').first) ?? 0;
    return arg.substring(corte + 1).split(',').elementAtOrNull(n);
  }

  /// Acaba el episodio prestado: lo siguiente se intenta primero en Spotify.
  Future<bool> _devolverASpotify(List<String> cola) async {
    if (!_prestado) return false;
    final (uri, nombre) = (contextoUri, contextoNombre);
    // La petición a Spotify tiene un tope de canciones.
    await reproducirPistas(cola.take(300).toList(), contexto: uri, nombre: nombre);
    return true;
  }

  void _dejarYouTube() {
    if (!_prestado) return;
    _prestado = false;
    libre!.relevo = null;
    _avisarExterno();
  }

  Future<String?> _ordenarASpotify(String cmd, String arg, [Map<String, Object?>? contexto]) =>
      _m.invokeMethod<String>('comando', {
        'cmd': cmd,
        'arg': arg,
        // Lo guarda el lado nativo para una interfaz recreada.
        if (contexto != null) 'contexto': jsonEncode({'t': 'contexto', ...contexto}),
      });

  Future<void> fijarVelocidad(double v) async {
    await libre?.fijarVelocidad(v);
    notifyListeners();
  }

  double _ritmo = 1;
  String? _porReanudar;

  /// Spotify empieza los episodios por el principio: se salta a donde se dejó.
  void _reanudar() {
    final minuto = _porReanudar == null ? 0 : progreso?.minutoDe(_porReanudar!) ?? 0;
    _porReanudar = null;
    if (minuto > 0 && posicionMs < 3000) unawaited(buscarPosicion(minuto));
  }
  bool _externo = false;

  void _avisarExterno() {
    if (usaLibre == _externo) return;
    _externo = usaLibre;
    if (!_externo) libre?.parar();
    unawaited(nativo('externo', {'v': _externo}));
  }

  /// Entra con la sesion web: no hay dispositivo de Spotify en este movil.
  void entrarWeb(String? nombre) {
    sesionWeb = true;
    procesar({'t': 'conectado', 'usuario': nombre});
    procesar({'t': 'cuenta', 'tipo': 'free'});
  }

  Future<Object?> nativo(String metodo, [Map<String, Object?> args = const {}]) async {
    try {
      return await _m.invokeMethod<Object?>(metodo, args);
    } on MissingPluginException {
      return null; // pruebas
    }
  }

  /// Apagado programado: a una hora o al acabar la cancion.
  DateTime? apagadoA;
  bool apagadoAlFinal = false;

  /// Lista, album o artista que suena, si se puso desde este movil.
  String? contextoUri;
  String? contextoNombre;
  int _posicionBase = 0;
  DateTime _posicionDesde = DateTime.now();
  final List<String> registro = [];

  /// Posicion interpolada: el motor solo avisa en cambios de estado.
  int get posicionMs {
    if (estado != EstadoReproduccion.sonando) return _posicionBase;
    final extra = (DateTime.now().difference(_posicionDesde).inMilliseconds * _ritmo).round();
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
      case 'yt':
        unawaited(libre?.evento(e));
        return;
      case 'orden':
        unawaited(comando('${e['cmd']}', '${e['arg']}'));
        return;
      case 'bloqueado':
        final uri = '${e['uri']}';
        final programa = contextoUri;
        if (!conPodcasts || !uri.startsWith('spotify:episode:')) return;
        unawaited(
          programa != null && programa.startsWith('spotify:show:')
              ? _pasarAYouTube('cargar', '$programa#$uri')
              : _pasarAYouTube('cargarPistas', '0|$uri'),
        );
        return;
      case 'conectado':
        conectado = true;
        conectando = false;
        reconectando = false;
        usuario = e['usuario'] as String?;
        dispositivo = e['dispositivo'] as String?;
        error = null;
      case 'reconectando':
        conectado = false;
        conectando = false;
        reconectando = true;
        if (estado == EstadoReproduccion.sonando && !usaLibre) {
          _fijarPosicion(posicionMs);
          estado = EstadoReproduccion.cargando;
        }
      case 'contexto':
        contextoUri = e['uri'] as String?;
        contextoNombre = e['nombre'] as String?;
      case 'aqui':
        aqui = e['v'] == true;
      case 'cuenta':
        cuenta = e['tipo'] as String?;
        alSaberCuenta?.call(cuenta);
      case 'temporizador':
        final hasta = (e['hasta'] as num?)?.toInt();
        apagadoA = hasta == null ? null : DateTime.fromMillisecondsSinceEpoch(hasta);
        apagadoAlFinal = e['fin'] == true;
      case 'desconectado':
        aqui = true;
        cuenta = null;
        sesionWeb = false;
        _dejarYouTube();
        inteligente = false;
        conectado = false;
        conectando = false;
        reconectando = false;
        estado = EstadoReproduccion.parado;
        pista = null;
        contextoUri = null;
        contextoNombre = null;
      case 'pista':
        if (!usaLibre && e['uri'] != pista?.uri) _porReanudar = '${e['uri']}';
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
        if (estado == EstadoReproduccion.sonando) {
          aqui = true;
          if (_espera.isRunning) {
            anotar('canción: suena a los ${_espera.elapsedMilliseconds} ms');
            _espera
              ..stop()
              ..reset();
          }
        }
        _fijarPosicion((e['pos'] as num?)?.toInt() ?? 0);
        if (!usaLibre && estado == EstadoReproduccion.sonando && _porReanudar == pista?.uri) _reanudar();
        _ritmo = (e['vel'] as num?)?.toDouble() ?? 1;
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
        anotar(error!);
      default:
        return;
    }
    _avisarExterno();
    _seguirProgreso();
    notifyListeners();
  }

  /// Hay cuenta en este movil, aunque ahora mismo no haya red.
  bool get conCuenta => conectado || conectando || reconectando || sesionWeb;

  /// Para recordar si es Premium la proxima vez que se abra.
  void Function(String? tipo)? alSaberCuenta;

  /// La sesion se cerro desde la interfaz (borrado de credenciales).
  void sesionCerrada() => procesar({'t': 'desconectado'});

  void _fijarPosicion(int ms) {
    _posicionBase = ms;
    _posicionDesde = DateTime.now();
  }

  void anotar(String linea) {
    registro.add('${DateTime.now().toIso8601String().substring(11, 19)} $linea');
    if (registro.length > 50) registro.removeAt(0);
  }

  // ---- ordenes ---------------------------------------------------------

  /// Desde que se pide una cancion hasta que suena, para Diagnostico.
  final _espera = Stopwatch();

  /// Se ve la cancion tocada al momento; el motor confirma cuando la carga.
  void _adelantar(Pista? p) {
    if (p == null) return;
    pista = p;
    if (!usaLibre) _porReanudar = p.uri;
    estado = EstadoReproduccion.cargando;
    _fijarPosicion(0);
    notifyListeners();
  }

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
    // La interfaz se puede recrear con la musica sonando: nada que hacer.
    if (token == null && (conectado || reconectando)) return;
    conectando = true;
    error = null;
    notifyListeners();
    final nombre = await _m.invokeMethod<String>('nombreDispositivo');
    await _m.invokeMethod<void>('conectar', {'token': token, 'nombre': nombre});
  }

  Future<void> desconectar() => _m.invokeMethod<void>('desconectar');

  Future<void> abrirUrl(String url) =>
      _m.invokeMethod<void>('abrirUrl', {'url': url});

  Future<String?> comando(String cmd, [String arg = '', Map<String, Object?>? contexto]) async {
    if (cmd.startsWith('cargar') || const {'siguiente', 'anterior', 'saltar'}.contains(cmd)) {
      _espera
        ..reset()
        ..start();
    }
    if (_prestado && (cmd.startsWith('cargar') || cmd == 'transferir')) _dejarYouTube();
    // Un episodio guardado suena desde el móvil aunque haya Premium.
    if (!usaLibre && libre != null && const {'cargar', 'cargarPistas'}.contains(cmd)) {
      final uri = _primeraDe(cmd, arg);
      if (uri != null && uri.startsWith('spotify:episode:') && (descargado?.call(uri) ?? false)) {
        await _pasarAYouTube(cmd, arg);
        return null;
      }
    }
    final String? r;
    if (usaLibre && !const {'transferir', 'rehacer'}.contains(cmd)) {
      if (contexto != null) await nativo('publicar', {'json': jsonEncode({'t': 'contexto', ...contexto})});
      r = await libre!.comando(cmd, arg);
    } else {
      r = await _ordenarASpotify(cmd, arg, contexto);
    }
    if (r != null && r.isNotEmpty) {
      _espera.stop();
      // Una cuenta sin Premium no es un fallo de la orden: se dice tal cual.
      error = r == 'Esta cuenta no es Premium: Spotify no permite reproducir aquí.' ? tr(r) : '$cmd: $r';
      anotar(error!);
      notifyListeners();
      return r;
    }
    return null;
  }

  Future<bool> instalacionActualizada() async {
    try {
      return await _m.invokeMethod<bool>('instalacionActualizada') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<String?> ultimoCierre() async {
    try {
      return await _m.invokeMethod<String>('ultimoCierre');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<int> memoriaKb() async => await _m.invokeMethod<int>('memoria') ?? 0;

  /// Recoge lo que ya no se usa en Dart, Java y el motor, y se lo devuelve al sistema.
  Future<void> liberarMemoria() => _m.invokeMethod<void>('liberarMemoria');

  Future<String> token() async => await _m.invokeMethod<String>('token') ?? '';

  /// Acompaña a [token] ante los servidores internos de Spotify. Vacio si no hay.
  Future<String> tokenCliente() async => await _m.invokeMethod<String>('tokenCliente') ?? '';

  /// Dispositivos y cola de la cuenta segun Spotify Connect (JSON). Vacio si no ha llegado.
  Future<String> estadoConnect() async => await _m.invokeMethod<String>('cuenta') ?? '';

  Future<void> tono(bool activo) =>
      _m.invokeMethod<void>('tono', {'activo': activo});

  Future<bool> puedeInstalar() async =>
      await _m.invokeMethod<bool>('puedeInstalar') ?? false;
  Future<void> permitirInstalar() => _m.invokeMethod<void>('permitirInstalar');
  Future<void> instalarApk(String ruta) =>
      _m.invokeMethod<void>('instalarApk', {'ruta': ruta});

  Future<void> reproducirContexto(String uri, {Pista? desde, String? nombre, bool aleatorio = false}) {
    inteligente = false;
    contextoUri = uri;
    contextoNombre = nombre;
    anotarProgreso();
    return _cargar(
      aleatorio ? 'cargarAleatorio' : 'cargar',
      desde == null ? uri : '$uri#${desde.uri}',
      {'uri': uri, 'nombre': nombre},
      desde,
    );
  }

  Future<void> _cargar(String cmd, String arg, Map<String, Object?> contexto, Pista? primera) async {
    final (antes, como, donde) = (pista, estado, posicionMs);
    _adelantar(primera);
    final fallo = await comando(cmd, arg, contexto);
    if (fallo == null || primera == null || !identical(pista, primera)) return;
    // No se pudo: vuelve a verse lo de antes.
    pista = antes;
    estado = como;
    _fijarPosicion(donde);
    notifyListeners();
  }

  /// Una lista suelta de canciones, empezando por la de la posicion `desde`.
  /// `contexto` identifica de donde salen para marcar la lista activa.
  Future<void> reproducirPistas(
    List<String> uris, {
    int desde = 0,
    int posicionMs = 0,
    String? contexto,
    String? nombre,
    bool aleatorio = false,
    Pista? primera,
  }) {
    inteligente = false;
    contextoUri = contexto;
    contextoNombre = nombre;
    anotarProgreso();
    final elegida = uris.elementAtOrNull(desde);
    if (posicionMs == 0 && elegida != null && elegida.startsWith('spotify:episode:')) {
      posicionMs = progreso?.minutoDe(elegida) ?? 0;
    }
    return _cargar(
      aleatorio ? 'cargarPistasAleatorio' : 'cargarPistas',
      '${posicionMs > 0 ? '$desde@$posicionMs' : desde}|${uris.join(',')}',
      {'uri': contexto, 'nombre': nombre},
      primera,
    );
  }

  /// Apagado, aleatorio, inteligente. [mezcla] prepara la lista del ultimo.
  Future<void> ciclarAleatorio(Future<List<String>> Function() mezcla) async {
    if (inteligente) {
      inteligente = false;
      notifyListeners();
    } else if (!aleatorio) {
      await comando('aleatorio', '1');
    } else {
      inteligente = true;
      notifyListeners();
      await comando('aleatorio', '0');
      final uris = await mezcla();
      if (!inteligente) return; // se cambio de idea mientras se preparaba
      if (uris.length < 2) {
        inteligente = false;
        notifyListeners();
        return;
      }
      final sigue = uris.first == pista?.uri;
      await reproducirPistas(uris, posicionMs: sigue ? posicionMs : 0);
      inteligente = true;
      notifyListeners();
    }
  }

  /// Minutos, -1 = al acabar la cancion, 0 = quitarlo.
  Future<void> programarApagado(int minutos) => _m.invokeMethod<void>('temporizador', {'minutos': minutos});

  Future<void> compartir(String texto) => _m.invokeMethod<void>('compartir', {'texto': texto});

  /// Aplica la calidad o la cache nuevas; la musica sigue por donde iba.
  Future<void> rehacer() => comando('rehacer');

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

  /// Avanza `n` canciones en la cola.
  Future<void> saltar(int n) => comando('saltar', '$n');

  /// Memoria, CPU y carga de la bateria de este proceso, para medir consumo.
  Future<Map<String, Object?>> consumo() async =>
      await _m.invokeMapMethod<String, Object?>('consumo') ?? const {};

  /// Sigue aqui aunque la musica este en otro dispositivo.
  Future<void> reproducir() => comando('play');

  /// Creditos en bruto de Spotify; vacio si no los da.
  Future<String> creditos(String id) async =>
      await _m.invokeMethod<String>('creditos', {'id': id}) ?? '';

  Future<void> alternar() => comando('alternar');
  Future<void> siguiente() => comando('siguiente');
  Future<void> anterior() => comando('anterior');
  Future<void> buscarPosicion(int ms) => comando('posicion', '$ms');

  /// Adelanta o atrasa sin salirse del episodio.
  Future<void> moverse(Duration cuanto) {
    final total = pista?.duracionMs ?? 0;
    final pos = max(0, posicionMs + cuanto.inMilliseconds);
    return buscarPosicion(total > 0 ? min(pos, total) : pos);
  }

  @override
  void dispose() {
    _reloj?.cancel();
    _sub?.cancel();
    super.dispose();
  }
}
