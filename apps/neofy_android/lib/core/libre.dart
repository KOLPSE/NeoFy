import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:neofy_core/acceso_youtube.dart';
import 'package:neofy_core/audio_stream_resolver.dart';
import 'package:neofy_core/podcast_matcher.dart';
import 'package:neofy_core/podcasts.dart';

import 'canal.dart';
import 'idioma.dart';
import 'web_api.dart';
import 'youtube.dart' show pistaDe;

/// Reproducción en cuentas sin Premium: lleva la cola y busca cada canción en
/// YouTube. El audio sale de ReproductorYouTube.kt; el estado se publica por el
/// mismo camino que el del motor de Spotify, así que la interfaz, la
/// notificación y la pantalla bloqueada no notan la diferencia.
class ReproductorLibre {
  ReproductorLibre({
    required this.nativo,
    required this.buscar,
    required this.ficha,
    required this.lista,
    this.alFallarHttp,
    this.progreso,
    this.programaDe,
    this.estadoDe,
    this.sinAudio,
    this.alTerminar,
    List<int>? esperas,
    Random? azar,
  }) : _esperas = esperas ?? const [0, 2, 5, 10, 20, 30, 60, 90],
       _azar = azar ?? Random();

  final Future<Object?> Function(String metodo, [Map<String, Object?> args]) nativo;
  final Future<ResolvedAudioStream?> Function(Item pista, {Set<String> excluir, bool renovar}) buscar;
  final Future<Item?> Function(String uri) ficha;

  /// Canciones de una lista, disco o artista, por páginas.
  final Stream<List<Item>> Function(String contexto) lista;
  final void Function(String via, String videoId)? alFallarHttp;

  /// Por dónde va cada episodio.
  final ProgresoPodcasts? progreso;

  /// Programa al que pertenece un episodio (`spotify:show:…`).
  final Future<String?> Function(String uri)? programaDe;

  /// Qué se sabe de un episodio que no ha sonado: si hay dudas o no está.
  final EstadoEpisodio? Function(String uri)? estadoDe;

  /// Hay que elegirlo a mano, porque hay dudas o porque no está en YouTube.
  final void Function(Item episodio, {required bool dudoso})? sinAudio;
  final void Function(Item episodio)? alTerminar;

  /// Con Premium, quién pone la siguiente. Si dice que sí, aquí se acaba.
  Future<bool> Function(List<String> cola)? relevo;

  /// Segundos entre intentos cuando se corta un episodio.
  final List<int> _esperas;
  final Random _azar;

  static const _maxFallos = 3;

  List<String> _original = [];
  List<String> _cola = [];
  int _i = -1;
  int _encoladas = 0;
  int _gen = 0; // cada canción que se pide
  int _carga = 0; // cada lista que se pide
  bool _aleatorio = false;
  bool _repetir = false;
  bool _repetirPista = false;
  bool _sonando = false;
  bool _cargada = false;
  int _fallos = 0;
  int _posicion = 0;
  DateTime _desde = DateTime.now();
  final Set<String> _excluidas = {};
  ResolvedAudioStream? _audio;
  ({int indice, String id, Item ficha, ResolvedAudioStream audio})? _siguiente;

  String? get actual => _i >= 0 && _i < _cola.length ? _cola[_i] : null;

  /// Lo que viene después, para la pantalla de la cola.
  List<String> get proximas => _i < 0 ? const [] : _cola.skip(_i + 1).take(30).toList();

  int get posicion =>
      _posicion + (_sonando ? (DateTime.now().difference(_desde).inMilliseconds * _ritmo).round() : 0);

  /// Velocidad elegida para los episodios; las canciones van siempre a la suya.
  double velocidad = 1;
  double get _ritmo => _esEpisodio(actual) ? velocidad : 1;

  /// Suena un programa: no se baraja y los episodios que fallan no se saltan.
  bool _programa = false;
  int _cortes = 0;
  int _ultimoCorte = 0;

  static bool _esEpisodio(String? uri) => uri?.startsWith('spotify:episode:') ?? false;

  Future<void> fijarVelocidad(double v) async {
    _posicion = posicion;
    _desde = DateTime.now();
    velocidad = v;
    await nativo('yt.velocidad', {'v': _ritmo});
    if (_i >= 0) await _estado(_sonando ? 'playing' : 'paused', _posicion);
  }

  Future<void> _publicar(Map<String, Object?> e) => nativo('publicar', {'json': jsonEncode(e)});

  Future<void> _estado(String s, [int? pos]) {
    if (pos != null) _posicion = pos;
    _desde = DateTime.now();
    _sonando = s == 'playing';
    return _publicar({'t': 'estado', 's': s, 'pos': _posicion, 'vel': _ritmo});
  }

  Future<void> _error(String mensaje) => _publicar({'t': 'error', 'etapa': 'youtube', 'm': mensaje});

  // ----------------------------------------------------------------- órdenes

  /// Mismas órdenes que el motor. Devuelve el motivo si no se puede.
  Future<String?> comando(String cmd, String arg) async {
    switch (cmd) {
      case 'cargar' || 'cargarAleatorio':
        await _cargarContexto(arg, aleatorio: cmd == 'cargarAleatorio');
      case 'cargarPistas' || 'cargarPistasAleatorio':
        final corte = arg.indexOf('|');
        final cabeza = (corte < 0 ? '0' : arg.substring(0, corte)).split('@');
        await _cargarPistas(
          arg.substring(corte + 1).split(',').where((u) => u.isNotEmpty).toList(),
          desde: int.tryParse(cabeza.first) ?? 0,
          ms: cabeza.length > 1 ? int.tryParse(cabeza[1]) ?? 0 : 0,
          aleatorio: cmd == 'cargarPistasAleatorio',
        );
      case 'play':
        await _seguir();
      case 'pausa':
        await _pausar();
      case 'alternar':
        await (_sonando ? _pausar() : _seguir());
      case 'siguiente':
        await _avanzar();
      case 'anterior':
        if (posicion > 3000 || _i <= 0) {
          await _buscarPosicion(0);
        } else {
          await _sonar(_i - 1);
        }
      case 'saltar':
        final n = int.tryParse(arg) ?? 1;
        if (_i + n < _cola.length) {
          _encoladas = max(0, _encoladas - n);
          await _sonar(_i + n);
        }
      case 'posicion':
        await _buscarPosicion(int.tryParse(arg) ?? 0);
      case 'moverse':
        await _buscarPosicion(max(0, posicion + (int.tryParse(arg) ?? 0)));
      case 'aleatorio':
        await _fijarAleatorio(arg == '1');
      case 'repetir':
        _repetir = arg == '1';
        await _publicarRepetir();
      case 'repetirPista':
        _repetirPista = arg == '1';
        await _publicarRepetir();
      case 'encolar':
        if (_i < 0) return comando('cargarPistas', '0|$arg');
        _cola.insert(_i + 1 + _encoladas, arg);
        _original.add(arg);
        _encoladas++;
        await _prepararSiguiente();
      case 'volumen':
        await nativo('yt.volumen', {'v': (int.tryParse(arg) ?? 65535) / 65535});
    }
    return null;
  }

  Future<void> _publicarRepetir() async {
    await _publicar({'t': 'repetir', 'contexto': _repetir, 'pista': _repetirPista});
    await _prepararSiguiente();
  }

  Future<void> _cargarPistas(
    List<String> uris, {
    required int desde,
    int ms = 0,
    bool aleatorio = false,
    bool sonar = true,
    bool programa = false,
  }) async {
    final carga = ++_carga;
    if (uris.isEmpty) return;
    _programa = programa || uris.every(_esEpisodio);
    _fallos = 0;
    _encoladas = 0;
    _original = List.of(uris);
    _cola = List.of(uris);
    var i = desde.clamp(0, uris.length - 1);
    if (aleatorio && !_aleatorio) {
      _aleatorio = true;
      i = _azar.nextInt(uris.length);
      await _publicar({'t': 'aleatorio', 'v': true});
    }
    if (_aleatorio && !_programa) i = _barajar(i);
    await _sonar(i, ms: ms, sonar: sonar);
    if (_programa && !programa && uris.length == 1) unawaited(_completarPrograma(carga));
  }

  /// Un episodio abierto suelto, desde Inicio o el buscador, sigue con los que
  /// van detrás en su programa.
  Future<void> _completarPrograma(int carga) async {
    final ultimo = _cola.last;
    try {
      final programa = await programaDe?.call(ultimo);
      if (programa == null || carga != _carga) return;
      final uris = <String>[];
      await for (final pagina in lista(programa)) {
        if (carga != _carga) return;
        uris.addAll([for (final i in pagina) i.uri]);
        final i = uris.indexOf(ultimo);
        if (i < 0) continue;
        final resto = [for (final u in uris.skip(i + 1)) if (!_cola.contains(u)) u];
        if (resto.isEmpty) continue;
        _original.addAll(resto);
        _cola.addAll(resto);
        return;
      }
    } catch (_) {
      // Al acabar se para, como si fuera el último.
    }
  }

  /// `contexto` o `contexto#pista`. Suena en cuanto llega la página que la trae
  /// y el resto de la lista se añade mientras tanto.
  Future<void> _cargarContexto(String arg, {required bool aleatorio}) async {
    final [contexto, ...resto] = arg.split('#');
    final desde = resto.firstOrNull;
    final carga = ++_carga;
    _gen++;
    await nativo('yt.parar');
    await _estado('loading', 0);
    final uris = <String>[];
    var empezo = false;
    try {
      await for (final pagina in lista(contexto)) {
        if (carga != _carga) return;
        final nuevas = [for (final i in pagina) if (i.tipo == 'track' || (conPodcasts && i.tipo == 'episode')) i.uri];
        uris.addAll(nuevas);
        if (empezo) {
          _original.addAll(nuevas);
          _cola.addAll(_aleatorio && !_programa ? (nuevas..shuffle(_azar)) : nuevas);
          continue;
        }
        if (uris.isEmpty || (desde != null && !uris.contains(desde))) continue;
        empezo = true;
        unawaited(_empezar(uris, desde, aleatorio, contexto));
        // `_cargarPistas` cuenta como otra carga: esta sigue siendo la vigente.
        _carga = carga;
      }
      if (carga != _carga || empezo) {
        if (carga == _carga) await _prepararSiguiente();
        return;
      }
      if (uris.isEmpty) {
        await _estado('paused', 0);
        await _error(tr('Esta lista no tiene canciones que se puedan reproducir aquí.'));
        return;
      }
      await _empezar(uris, null, aleatorio, contexto);
    } catch (e) {
      if (carga != _carga || empezo) return;
      await _estado('paused', 0);
      await _error('$e');
    }
  }

  Future<void> _empezar(List<String> uris, String? desde, bool aleatorio, String contexto) => _cargarPistas(
    List.of(uris),
    desde: desde == null ? 0 : uris.indexOf(desde),
    aleatorio: aleatorio,
    programa: contexto.startsWith('spotify:show:'),
  );

  /// Baraja dejando delante la elegida. Devuelve su nueva posición.
  int _barajar(int i) {
    final primera = _cola.removeAt(i);
    _cola
      ..shuffle(_azar)
      ..insert(0, primera);
    return 0;
  }

  Future<void> _fijarAleatorio(bool si) async {
    final uri = actual;
    if (si != _aleatorio && uri != null && !_programa) {
      _aleatorio = si;
      _encoladas = 0;
      if (si) {
        _i = _barajar(_i);
      } else {
        _cola = List.of(_original);
        _i = max(0, _cola.indexOf(uri));
      }
    }
    _aleatorio = si;
    await _publicar({'t': 'aleatorio', 'v': si});
    await _prepararSiguiente();
  }

  Future<void> _seguir() async {
    if (_i < 0) return;
    if (_cargada && await nativo('yt.seguir') == true) return;
    await _sonar(_i, ms: posicion);
  }

  /// Apunta el minuto del episodio. [fin] lo marca como escuchado.
  void anotar({bool fin = false}) {
    final f = _ficha;
    if (f == null || f.tipo != 'episode' || f.uri != actual) return;
    progreso?.anotar(pistaDe(f), fin ? f.duracionMs : posicion, terminado: fin);
  }

  Item? _ficha;

  Future<void> _pausar() async {
    anotar();
    // Aún buscando el audio: al llegar no debe empezar a sonar.
    if (!_cargada) _gen++;
    await nativo('yt.pausar');
    if (_i >= 0) await _estado('paused', posicion);
  }

  Future<void> _buscarPosicion(int ms) async {
    _posicion = ms;
    _desde = DateTime.now();
    anotar();
    if (_cargada) await nativo('yt.posicion', {'ms': ms});
    await _publicar({'t': 'posicion', 'pos': ms});
  }

  /// Otra versión elegida a mano: si es la que suena, vuelve a empezar con ella.
  Future<void> cambiada(String uri) async {
    _siguiente = null;
    final i = _cola.indexOf(uri);
    _fallos = 0;
    if (i < 0) return _cargarPistas([uri], desde: 0);
    await _sonar(i);
  }

  Future<void> parar() async {
    anotar();
    _ficha = null;
    _gen++;
    _carga++;
    _cola = [];
    _original = [];
    _i = -1;
    _cargada = false;
    _siguiente = null;
    _sonando = false;
    await nativo('yt.parar');
  }

  // ------------------------------------------------------------- reproducción

  int? _indiceSiguiente({required bool automatico}) {
    if (automatico && _repetirPista) return _i;
    if (_i + 1 < _cola.length) return _i + 1;
    return _repetir && _cola.isNotEmpty ? 0 : null;
  }

  Future<void> _avanzar({bool automatico = false}) async {
    final i = _indiceSiguiente(automatico: automatico);
    if (i == null) {
      _cargada = false;
      _gen++;
      await nativo('yt.parar');
      await _estado('paused', 0);
      return;
    }
    if (relevo case final r?) {
      if (!automatico) anotar();
      if (await r(_cola.skip(i).toList())) return;
    }
    if (i == _i + 1 && _encoladas > 0) _encoladas--;
    await _sonar(i);
  }

  Future<void> _publicarPista(Item f) => _publicar({
    't': 'pista',
    'uri': f.uri,
    'nombre': f.nombre,
    'artistas': f.subtitulo,
    'album': '',
    'dur': f.duracionMs,
    'portada': f.imagen,
  });

  Future<void> _sonar(int i, {int ms = 0, bool sonar = true, bool repetida = false, bool renovar = false}) async {
    if (!repetida) anotar();
    final gen = ++_gen;
    _i = i;
    _enlazada = null;
    if (!repetida) {
      _excluidas.clear();
      _cortes = 0;
    }
    final uri = _cola[i];
    final lista = _siguiente;
    _siguiente = null;
    _cargada = false;
    // Lo anterior calla ya: el audio nuevo puede tardar un segundo.
    await nativo('yt.parar');
    final Item? f;
    ResolvedAudioStream? audio;
    try {
      f = lista?.ficha.uri == uri ? lista!.ficha : await ficha(uri);
      if (gen != _gen) return;
      _ficha = f;
      if (f != null) {
        if (ms == 0 && !repetida && f.tipo == 'episode') ms = progreso?.reanudarEn(pistaDe(f)) ?? 0;
        await _publicarPista(f);
      }
      await _estado(sonar ? 'loading' : 'paused', ms);
      if (f == null || (f.tipo != 'track' && !(conPodcasts && f.tipo == 'episode'))) {
        await _error(tr('No se pudo cargar la canción.'));
        return await _trasFallo(gen);
      }
      audio = lista?.ficha.uri == uri && !renovar && !lista!.audio.isExpired
          ? lista.audio
          : await buscar(f, excluir: Set.of(_excluidas), renovar: renovar);
    } on AccesoYouTube {
      if (gen != _gen) return;
      await _estado('paused', ms);
      await _error(tr('YouTube pide una cuenta. Conéctala con el código QR de NeoFy en el PC.'));
      return;
    } on YouTubeNoResponde {
      if (gen != _gen) return;
      if (repetida && _esEpisodio(uri)) return _esperarYSeguir(ms);
      await _estado('paused', ms);
      await _error(tr('YouTube no responde. Comprueba tu conexión y vuelve a intentarlo.'));
      return;
    } catch (e) {
      if (gen != _gen) return;
      await _estado('paused', ms);
      await _error('$e');
      return;
    }
    if (gen != _gen) return;
    if (audio == null && f.tipo == 'episode') {
      if (repetida) return _esperarYSeguir(ms);
      final dudoso = estadoDe?.call(uri) == EstadoEpisodio.dudoso;
      if (!_programa && _cola.length > 1) {
        await _error(tr('Este episodio no está en YouTube'));
        return _trasFallo(gen);
      }
      // En un programa no se pasa a otro: se queda para elegirlo a mano.
      await _estado('paused', ms);
      if (sinAudio case final avisar?) {
        avisar(f, dudoso: dudoso);
      } else {
        await _error(tr('Este episodio no está en YouTube'));
      }
      return;
    }
    if (audio == null) {
      await _error(tr('«{nombre}» no se ha encontrado en YouTube.', {'nombre': f.nombre}));
      return _trasFallo(gen);
    }
    _audio = audio;
    _cargada = true;
    await nativo('yt.cargar', {
      'id': '$gen',
      'url': audio.url,
      'agente': audio.userAgent,
      'ms': ms,
      'sonar': sonar,
      'vel': _ritmo,
    });
  }

  Future<void> _trasFallo(int gen) async {
    if (gen != _gen) return;
    if (++_fallos >= _maxFallos || _indiceSiguiente(automatico: false) == null) return _estado('paused', 0);
    await _avanzar();
  }

  /// Deja buscada la siguiente y se la da al reproductor para enlazar sin corte.
  Future<void> _prepararSiguiente() async {
    if (!_cargada) return;
    final gen = _gen;
    var i = _indiceSiguiente(automatico: true);
    // La dirección de un audio caduca a las horas: detrás de un episodio, o
    // para él, se pide cuando haga falta. Y el minuto guardado, también.
    if (i != null && (relevo != null || _esEpisodio(_cola[i]) || _esEpisodio(actual))) i = null;
    final uri = i == null ? null : _cola[i];
    if (_siguiente?.ficha.uri == uri && _siguiente?.indice == i) return;
    _siguiente = null;
    await nativo('yt.siguiente');
    if (i == null || uri == null) return;
    try {
      final f = await ficha(uri);
      if (f == null || f.tipo != 'track' || gen != _gen) return;
      final audio = await buscar(f);
      if (audio == null || gen != _gen || _indiceSiguiente(automatico: true) != i || _cola[i] != uri) return;
      final id = '$gen.$i';
      _siguiente = (indice: i, id: id, ficha: f, audio: audio);
      await nativo('yt.siguiente', {'id': id, 'url': audio.url, 'agente': audio.userAgent});
    } catch (_) {
      // Se volverá a buscar cuando le toque.
    }
  }

  /// Avisos de ReproductorYouTube.kt.
  Future<void> evento(Map<String, dynamic> e) async {
    final id = '${e['id']}';
    final pos = (e['pos'] as num?)?.toInt() ?? 0;
    if (e['e'] == 'cambio') {
      final s = _siguiente;
      if (s == null || s.id != id) return;
      if (s.indice == _i + 1 && _encoladas > 0) _encoladas--;
      _i = s.indice;
      _ficha = s.ficha;
      _audio = s.audio;
      _siguiente = null;
      _excluidas.clear();
      _enlazada = id;
      await _publicarPista(s.ficha);
      await _estado('playing', pos);
      await _prepararSiguiente();
      return;
    }
    if (!_cargada || (id != '$_gen' && id != _enlazada)) return;
    switch (e['e']) {
      case 'sonando':
        _fallos = 0;
        // Si desde el último corte ha sonado bien un rato, es un corte nuevo.
        if ((pos - _ultimoCorte).abs() > 30000) _cortes = 0;
        await _estado('playing', pos);
        await _prepararSiguiente();
      case 'pausa':
        await _estado('paused', pos);
      case 'carga':
        // Solo si se corta a media canción; al empezar ya se está mostrando.
        if (_sonando) await _estado('loading', pos);
      case 'fin':
        if (_esEpisodio(actual)) {
          final dura = (e['dur'] as num?)?.toInt() ?? 0;
          // Acabar mucho antes del final es un corte, no el final.
          if (dura - pos > 30000) return _alFallar(0, pos);
          anotar(fin: true);
          if (_ficha case final f?) alTerminar?.call(f);
          // Ya está apuntado: al pasar al siguiente no se vuelve a tocar.
          _ficha = null;
          _posicion = 0;
          _desde = DateTime.now();
        }
        await _avanzar(automatico: true);
      case 'error':
        await _alFallar((e['codigo'] as num?)?.toInt() ?? 0, pos);
    }
  }

  String? _enlazada;

  /// La dirección caducó o YouTube la rechaza: se busca por otra vía y sigue por
  /// donde iba. Tras dos intentos se pasa a la siguiente.
  Future<void> _alFallar(int codigo, int pos) async {
    final audio = _audio;
    if (audio != null && codigo == 403) alFallarHttp?.call(audio.clientName, audio.videoId);
    if (_esEpisodio(actual)) {
      if ((pos - _ultimoCorte).abs() > 30000) {
        _cortes = 0;
        _excluidas.clear();
      }
      _ultimoCorte = pos;
      // Caducada no es culpa de la vía: solo se descarta si seguía en plazo.
      if (audio != null && codigo == 403 && !audio.isExpired) _excluidas.add(audio.clientName);
      if (_cortes > 3) _excluidas.clear();
      return _esperarYSeguir(pos);
    }
    if (audio != null && _excluidas.length < 2) {
      if (codigo == 403) {
        _excluidas.add(audio.clientName);
      } else {
        _excluidas.add('red${_excluidas.length}');
      }
      return _sonar(_i, ms: pos, repetida: true, renovar: true);
    }
    await _error(tr('No se pudo reproducir. Comprueba la conexión.'));
    await _trasFallo(_gen);
  }

  /// Un episodio dura horas y su dirección caduca a mitad: se pide otra y sigue
  /// en el mismo segundo. Nunca pasa al siguiente por un corte.
  Future<void> _esperarYSeguir(int pos) async {
    if (_cortes >= _esperas.length) {
      _cortes = 0;
      _cargada = false;
      await _estado('paused', pos);
      await _error(tr('Se ha cortado la conexión con YouTube. Pulsa reproducir para seguir donde estaba.'));
      return;
    }
    final espera = _esperas[_cortes++];
    final gen = _gen;
    if (espera > 0) {
      await _estado('loading', pos);
      await Future<void>.delayed(Duration(seconds: espera));
      if (gen != _gen) return;
    }
    await _sonar(_i, ms: pos, repetida: true, renovar: true);
  }
}
