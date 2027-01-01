import 'dart:async';
import 'dart:math';

import 'acceso_youtube.dart';
import 'app_config.dart';
import 'audio_fallback_sidecar.dart';
import 'audio_stream_resolver.dart';
import 'descargas_free.dart';
import 'models.dart';
import 'playback_backend.dart';
import 'podcast_matcher.dart';
import 'podcasts.dart';
import 'precarga_pistas.dart';
import 'sesion_youtube.dart';
import 'seleccion_letra.dart' show kToleranciaDuracionLetraMs;
import 'spotify_api.dart';
import 'track_catalog.dart';
import 'track_matcher.dart';

/// Motor de reproduccion local para cuentas Spotify Free y caducidad de Premium
/// en caliente: empareja cada pista con YouTube Music y reproduce su audio
/// mediante `audio-fallback-sidecar` manteniendo cola, shuffle, repeat, volumen
/// y crossfade sin depender de `librespot`.
class LocalFallbackBackend
    implements PlaybackBackend, MotorDePodcasts, MotorConFundido {
  LocalFallbackBackend({
    required this._api,
    required this._config,
    required this._catalog,
    required this._matcher,
    required this._streamResolver,
    required this._sidecar,
    required this._onEstado,
    required void Function(String message) onError,
    this._onSinAudio,
    this._onElegirEpisodio,
    this._progreso,
    this.onTrackStarted,
    this._sesion,
    this._registro,
    this._descargas,
  }) : _avisarError = onError {
    _sub = _sidecar.events.listen(_onSidecarEvent);
  }

  final SpotifyApi _api;
  final AppConfig _config;
  final TrackCatalog _catalog;
  final TrackMatcher _matcher;
  final AudioStreamResolver _streamResolver;
  final AudioSidecarClient _sidecar;
  final FallbackStateSink _onEstado;
  /// Aviso para la barra de reproducción; vacío lo quita.
  final void Function(String message) _avisarError;

  /// Canción que no tiene audio en YouTube; `null` cuando ya no importa.
  final void Function(Track? pista)? _onSinAudio;

  /// Hay episodios parecidos pero ninguno seguro: lo decide quien escucha.
  final void Function(Track episodio)? _onElegirEpisodio;
  final ProgresoPodcasts? _progreso;

  @override
  Future<bool> Function(Track siguiente, String? contexto)? relevo;
  final void Function(Track track)? onTrackStarted;
  final SesionYouTube? _sesion;
  final RegistroDeArranque? _registro;
  final DescargasFree? _descargas;

  /// Casi todo el tiempo es espera, no trabajo: caben varias a la vez.
  final ColaDePrecarga _precargas = ColaDePrecarga(simultaneas: 6, maximo: 24);
  Stopwatch? _arranque;

  /// Deja lista una canción que el usuario puede pulsar en cualquier momento.
  /// Para las filas solo [visible]s basta con emparejarla, salvo que YouTube
  /// esté obligando a usar la vía lenta.
  void prepararPista(Track pista, {bool visible = false}) {
    // Pasar el ratón por una lista de episodios no debe lanzar búsquedas.
    if (pista.isEpisode) return;
    if (pista.id.isEmpty || pista.isLocal || TrackCatalog.esMarcador(pista)) {
      return;
    }
    if (pista.id == _currentTrack?.id && _activeVideoId != null) return;
    final guardada = _descargas?.de(pista.id)?.match;
    if (guardada != null && (visible || !_matcher.esDudosa(guardada))) return;
    _precargas.pedir(pista.id, () async {
      if (guardada != null) {
        await _matcher.resolveTrack(pista, verificar: true, anterior: guardada);
        return;
      }
      final match = await _matcher.resolveTrack(pista, verificar: !visible);
      if (match == null || (visible && !_streamResolver.viaLenta)) return;
      await _streamResolver.preparar(match.videoId, ligera: visible);
    });
  }

  /// Solo localiza el vídeo: pedir ya su dirección no sirve de nada si el
  /// episodio que suena dura horas, porque caduca antes.
  void _prepararEpisodio(Track episodio) {
    if (episodio.id.isEmpty || TrackCatalog.esMarcador(episodio)) return;
    if (_descargas?.de(episodio.id) != null) return;
    _precargas.pedir(episodio.id, () async {
      try {
        await _matcher.resolveTrack(episodio);
      } on YouTubeNoResponde {
        // Se vuelve a preguntar cuando le toque sonar.
      }
    });
  }

  @override
  Future<void> fijarVelocidad(double velocidad) async {
    if (_currentTrack?.isEpisode ?? false) await _sidecar.setSpeed(velocidad);
  }

  /// Una elección invalida la copia anterior y cualquier mezcla preparada
  /// con ella. Si se estaba escuchando la pista, arranca la nueva desde cero.
  /// Un episodio que no esté en la cola lo abre quien llama, con su programa.
  Future<void> cambiarVersion(Track pista, InnertubeTrackCandidate? opcion) async {
    await _matcher.elegir(pista, opcion);
    final d = _descargas;
    if (d != null &&
        (opcion == null || d.de(pista.id)?.match.videoId != opcion.videoId)) {
      await d.descartar(pista.id);
    }
    _prefetchedTrackIds.remove(pista.id);
    if (_preparandoId == pista.id) {
      _preparandoId = null;
      _preparada = null;
      _revisionPreparacion++;
    }
    // Elegir una versión es querer oírla: suena ya, esté o no en marcha.
    final escuchar = opcion != null;
    if (escuchar) {
      _marcarSinAudio(null);
      if (_currentTrack?.uri != pista.uri) {
        final i = _contextTracks.indexWhere((t) => t.uri == pista.uri);
        if (i < 0) {
          return pista.isEpisode
              ? null
              : playTrack(pista.uri, pista: pista);
        }
        _contextIndex = i;
        _deLaCola = false;
        _currentTrack = _contextTracks[i];
      }
    }
    if (_currentTrack?.uri != pista.uri) return;
    final gen = ++_playGeneration;
    final reanudar = escuchar || _isPlaying;
    _isPlaying = false;
    _positionMs = 0;
    _activeVideoId = null;
    _activeClientName = null;
    _reintentoSalida?.cancel();
    _emitirEstado();
    if (_sidecar.isRunning) await _sidecar.stopPlayback();
    if (reanudar && gen == _playGeneration) {
      await _reproducirPistaActual(startMs: 0, gen: gen);
    }
  }

  final Random _random = Random();
  late final StreamSubscription<AudioSidecarEvent> _sub;

  List<Track> _originalContext = <Track>[];
  List<Track> _contextTracks = <Track>[];
  final List<Track> _userUpNext = <Track>[];
  int _contextIndex = -1;
  Track? _currentTrack;
  String? _contextUri;

  /// La que suena salió de la cola del usuario: el puntero de la lista sigue en
  /// la canción anterior, que es a la que hay que volver.
  bool _deLaCola = false;

  @override
  bool pararAlAcabar = false;

  AccesoYouTube? _accesoYouTube;

  @override
  AccesoYouTube? get accesoYouTube => _accesoYouTube;

  @override
  bool get sesionYouTubeActiva => _sesion?.activa ?? false;

  @override
  Future<void> iniciarSesionYouTube() async {
    final sesion = _sesion;
    if (sesion == null) return;
    try {
      await sesion.iniciar();
    } finally {
      // Aunque no se haya podido guardar, vale mientras la app siga abierta.
      if (sesion.activa && _accesoYouTube != null && _currentTrack != null) {
        unawaited(
          _reproducirPistaActual(startMs: _positionMs, gen: ++_playGeneration),
        );
      }
    }
  }

  @override
  Future<void> cerrarSesionYouTube() async => _sesion?.cerrar();

  bool _isPlaying = false;
  int _positionMs = 0;

  /// Latencia de la salida de audio según el motor: la posición que se oye es
  /// `_positionMs - _latenciaSalidaMs`. Vale 0 hasta el primer estado tras un
  /// seek o un cambio de pista.
  int _latenciaSalidaMs = 0;
  int _durationMs = 0;

  @override
  int get diferenciaDuracionMs => _diferenciaDuracionMs;

  /// Duración declarada por Spotify para la pista actual y diferencia en ms
  /// respecto al audio real resuelto por el motor Free (`real - spotify`).
  int _duracionSpotifyMs = 0;
  int _diferenciaDuracionMs = 0;
  bool _shuffle = false;
  bool _smartShuffle = false;

  bool get _esPrograma => _contextUri?.startsWith('spotify:show:') ?? false;

  /// Un programa se escucha en orden aunque la música vaya en aleatorio.
  bool get _barajar => _shuffle && !_esPrograma;
  String _repeat = 'off';
  int? _volumenAntesDeMutear;

  int _playGeneration = 0;
  String? _activeVideoId;
  String? _activeClientName;
  final Set<String> _clientesExcluidosPista = <String>{};
  static const int kMaxSaltosResolucionSeguidos = 3;

  int _reintentosCuracion = 0;
  int _fallosResolucionConsecutivos = 0;

  /// Esperas entre intentos de recuperar la salida de audio: un minuto en
  /// total, suficiente para que vuelva el servidor de sonido.
  static const kEsperasSalida = [1, 2, 3, 5, 5, 10, 10, 10, 15];
  int _intentosSalida = 0;
  int? _posicionAlPerderSalida;
  Timer? _reintentoSalida;

  // La preparación pertenece a una única pista de la cola y generación.
  int _revisionPreparacion = 0;
  String? _preparandoId;
  ({MatchEntry match, ResolvedAudioStream stream})? _preparada;

  int get _crossfadeMs => _config.modoTransicion == ModoTransicion.desactivado
      ? 0
      : min(_config.crossfadeSegundos * 1000, _durationMs ~/ 2);

  final Set<String> _prefetchedTrackIds = <String>{};

  @override
  PlaybackMode get modo => PlaybackMode.fallback;

  /// Precalienta en segundo plano el subproceso de audio y `visitorData` para
  /// que la primera canción suene sin esperas de arranque en frío.
  void precalentar() {
    _streamResolver.precalentarSesion();
    unawaited(_sidecar.ensureStarted().catchError((_) => false));
  }

  @override
  List<Track> get upNextTracks {
    final rest = _contextIndex >= 0 && _contextIndex + 1 < _contextTracks.length
        ? _contextTracks.skip(_contextIndex + 1)
        : const Iterable<Track>.empty();
    return List<Track>.unmodifiable(<Track>[..._userUpNext, ...rest]);
  }

  @override
  Future<void> playContext(
    String contextUri, {
    int? offset,
    String? offsetUri,
  }) async {
    // La fila pulsada ya tiene metadatos. No bloquear su reproducción
    // mientras se descargan las páginas anteriores de la lista.
    final elegida = offsetUri == null ? null : _catalog.buscarPorUri(offsetUri);
    if (elegida != null && !TrackCatalog.esMarcador(elegida)) {
      return seedAndResume(
        track: elegida,
        contextUri: contextUri,
        autoPlay: true,
        shuffle: _shuffle,
        repeat: _repeat,
      );
    }

    final gen = ++_playGeneration;
    _contextUri = contextUri;
    _userUpNext.clear();
    final carga = await _cargarContextoInicial(
      contextUri,
      offset: offset,
      offsetUri: offsetUri,
      minimoPistas: _barajar && offset == null && (offsetUri == null || offsetUri.isEmpty)
          ? 200
          : 1,
    );
    if (gen != _playGeneration) return;

    final pistas = carga.pistas;
    if (pistas.isEmpty) {
      _onError('No se encontraron pistas reproducibles en este contexto.');
      return;
    }
    _catalog.registrarTodas(pistas);

    var startIdx = 0;
    if (offsetUri != null && offsetUri.isNotEmpty) {
      final found = pistas.indexWhere((t) => t.uri == offsetUri);
      if (found < 0) {
        _onError('No se pudo cargar la canción seleccionada.');
        return;
      }
      startIdx = found;
    } else if (offset != null && offset >= 0 && offset < pistas.length) {
      startIdx = offset;
    } else if (_barajar) {
      startIdx = _random.nextInt(pistas.length);
    }

    _originalContext = List<Track>.of(pistas);
    if (_barajar) {
      _contextTracks = _barajarManteniendoPrimero(pistas, startIdx);
      _contextIndex = 0;
    } else {
      _contextTracks = List<Track>.of(pistas);
      _contextIndex = startIdx;
    }
    _currentTrack = _contextTracks[_contextIndex];
    _deLaCola = false;

    final continuarPaginando = carga.continuar;
    if (continuarPaginando != null) {
      unawaited(_ampliarContextoEnSegundoPlano(gen, continuarPaginando));
    }

    await _reproducirPistaActual(startMs: 0, gen: gen);
  }

  @override
  Future<void> playLista(
    List<String> uris, {
    int desde = 0,
    bool esInteligente = false,
    int? posicionMs,
    List<Track>? pistas,
  }) async {
    if (uris.isEmpty) return;
    final gen = ++_playGeneration;
    _contextUri = null;
    _userUpNext.clear();
    _smartShuffle = esInteligente;

    final todas = await _catalog.resolverPorUris(
      uris,
      pistasDirectas: pistas,
      fetchTracksByIds: _api.tracks,
    );
    if (gen != _playGeneration) return;
    // Sin metadatos no se puede emparejar audio: se descartan los rellenos
    // y el índice de inicio se recoloca sobre las pistas válidas.
    final inicio = desde.clamp(0, todas.length - 1);
    final resueltas = [
      for (final t in todas)
        if (!TrackCatalog.esMarcador(t)) t,
    ];
    if (resueltas.isEmpty) return;
    final idx = todas
        .take(inicio)
        .where((t) => !TrackCatalog.esMarcador(t))
        .length
        .clamp(0, resueltas.length - 1);
    _originalContext = List<Track>.of(resueltas);
    if (_shuffle) {
      _contextTracks = _barajarManteniendoPrimero(resueltas, idx);
      _contextIndex = 0;
    } else {
      _contextTracks = List<Track>.of(resueltas);
      _contextIndex = idx;
    }
    _currentTrack = _contextTracks[_contextIndex];
    _deLaCola = false;

    await _reproducirPistaActual(startMs: posicionMs ?? 0, gen: gen);
  }

  @override
  Future<void> playTrack(String uri, {Track? pista}) async {
    if (pista != null) _catalog.registrar(pista);
    await playLista(
      <String>[uri],
      desde: 0,
      pistas: pista == null ? null : <Track>[pista],
    );
  }

  @override
  Future<void> playPrograma({
    required String programaUri,
    required List<Track> episodios,
    required int desde,
  }) async {
    if (episodios.isEmpty) return;
    final gen = ++_playGeneration;
    _catalog.registrarTodas(episodios);
    _contextUri = programaUri;
    _userUpNext.clear();
    _originalContext = List<Track>.of(episodios);
    _contextTracks = List<Track>.of(episodios);
    _contextIndex = desde.clamp(0, episodios.length - 1);
    _currentTrack = _contextTracks[_contextIndex];
    _deLaCola = false;
    await _reproducirPistaActual(startMs: 0, gen: gen);
  }

  /// Minuto en el que se dejó un episodio; las canciones empiezan siempre.
  int _inicioDe(Track t) => t.isEpisode ? _progreso?.reanudarEn(t) ?? 0 : 0;

  @override
  Future<void> seedAndResume({
    Track? track,
    int positionMs = 0,
    String? contextUri,
    List<Track> queue = const <Track>[],
    bool autoPlay = false,
    bool shuffle = false,
    String repeat = 'off',
    int? volume,
  }) async {
    final gen = ++_playGeneration;
    _contextUri = contextUri;
    _shuffle = shuffle;
    _repeat = repeat;
    _userUpNext.clear();
    if (volume != null) {
      _config.initialVolume = volume.clamp(0, 100);
    }

    final lista = <Track>[];
    if (track != null) {
      _catalog.registrar(track);
      lista.add(track);
    }
    for (final q in queue) {
      _catalog.registrar(q);
      if (track == null || q.uri != track.uri) {
        lista.add(q);
      }
    }

    if (lista.isNotEmpty) {
      _limpiarAccesoYouTube();
      _activeVideoId = null;
      _originalContext = List<Track>.of(lista);
      _contextTracks = List<Track>.of(lista);
      _contextIndex = 0;
      _currentTrack = lista.first;
      _deLaCola = false;
      _positionMs = positionMs > 0 ? positionMs : _inicioDe(lista.first);
      _durationMs = lista.first.durationMs;
      _emitirEstado();

      if (queue.isEmpty && contextUri != null && contextUri.isNotEmpty) {
        unawaited(
          _hidratarContextoTrasSeed(
            contextUri,
            ancla: lista.first,
            gen: gen,
          ),
        );
      }

      if (autoPlay) {
        await _reproducirPistaActual(startMs: positionMs, gen: gen);
      } else {
        // Al abrir NeoFy, la última canción queda lista para el primer clic.
        lista.first.isEpisode
            ? _prepararEpisodio(lista.first)
            : prepararPista(lista.first);
      }
    } else if (autoPlay && contextUri != null && contextUri.isNotEmpty) {
      await playContext(contextUri);
    }
  }

  @override
  Future<void> togglePlay() async {
    if (_isPlaying) {
      await _sidecar.pause();
      _isPlaying = false;
      _emitirEstado();
      return;
    }

    // El proceso también se arranca al precalentar. Sin pista cargada,
    // resume dejaría la barra avanzando en silencio tras un bloqueo.
    // Tras una noche en pausa la dirección del episodio ya no vale: se pide
    // otra antes de seguir, en el mismo segundo.
    final caducado =
        (_currentTrack?.isEpisode ?? false) &&
        (_caducaStream?.isBefore(DateTime.now()) ?? false);
    if (_currentTrack != null &&
        _activeVideoId != null &&
        !caducado &&
        _sidecar.isRunning &&
        _posicionAlPerderSalida == null) {
      await _sidecar.resume();
      _isPlaying = true;
      _emitirEstado();
      return;
    }

    if (_currentTrack != null) {
      await _reproducirPistaActual(
        startMs: _positionMs,
        gen: ++_playGeneration,
      );
    }
  }

  @override
  Future<void> pause() async {
    _reintentoSalida?.cancel();
    if (!_isPlaying) return;
    await _sidecar.pause();
    _isPlaying = false;
    _emitirEstado();
  }

  @override
  Future<void> next() async {
    final gen = ++_playGeneration;
    if (!_avanzarPunteroSiguiente()) return _pararAlPrincipio();
    final siguiente = _currentTrack;
    final relevo = this.relevo;
    if (relevo != null && siguiente != null) {
      if (await relevo(siguiente, _contextUri)) return;
      if (gen != _playGeneration) return;
    }
    await _reproducirPistaActual(startMs: 0, gen: gen);
  }

  /// Deja la canción actual en pausa y al principio. El motor ya no la tiene
  /// cargada: reproducir la prepara otra vez en lugar de reanudar en silencio.
  Future<void> _pararAlPrincipio() async {
    final gen = _playGeneration;
    _activeVideoId = null;
    _activeClientName = null;
    await _sidecar.stopPlayback();
    if (gen != _playGeneration) return;
    _isPlaying = false;
    _positionMs = 0;
    _latenciaSalidaMs = 0;
    _durationMs = _currentTrack?.durationMs ?? 0;
    _emitirEstado();
  }

  Future<void> _pararPorTemporizador() async {
    pararAlAcabar = false;
    ++_playGeneration;
    if (_repeat != 'track') _avanzarPunteroSiguiente();
    await _pararAlPrincipio();
  }

  @override
  Future<void> previous() async {
    if (_currentTrack != null && _positionMs > 3000) {
      await seek(0);
      return;
    }
    final gen = ++_playGeneration;
    if (_deLaCola &&
        _contextIndex >= 0 &&
        _contextIndex < _contextTracks.length) {
      _currentTrack = _contextTracks[_contextIndex];
    } else if (_contextIndex > 0) {
      _contextIndex--;
      _currentTrack = _contextTracks[_contextIndex];
    } else if (_repeat == 'context' && _contextTracks.isNotEmpty) {
      _contextIndex = _contextTracks.length - 1;
      _currentTrack = _contextTracks[_contextIndex];
    } else if (_currentTrack != null) {
      await seek(0);
      return;
    } else {
      return;
    }
    _deLaCola = false;
    await _reproducirPistaActual(startMs: 0, gen: gen);
  }

  @override
  Future<void> seek(int positionMs) async {
    if (_currentTrack == null) return;
    final clamped = _durationMs > 0
        ? positionMs.clamp(0, _durationMs)
        : (positionMs < 0 ? 0 : positionMs);
    _positionMs = clamped;
    _latenciaSalidaMs = 0;
    _emitirEstado();
    if (_sidecar.isRunning) {
      await _sidecar.seek(clamped);
    }
  }

  @override
  Future<void> setVolume(int percent) async {
    final clamped = percent.clamp(0, 100);
    _config.initialVolume = clamped;
    if (clamped > 0) _volumenAntesDeMutear = null;
    await _sincronizarVolumenSidecar();
    _emitirEstado();
    unawaited(_config.save());
  }

  @override
  void previsualizarVolumen(int percent) {
    final clamped = percent.clamp(0, 100);
    _config.initialVolume = clamped;
    if (clamped > 0) _volumenAntesDeMutear = null;
    unawaited(_sincronizarVolumenSidecar());
    _emitirEstado();
  }

  @override
  Future<void> alternarMute() async {
    if (_volumenAntesDeMutear != null) {
      final anterior = _volumenAntesDeMutear!;
      _volumenAntesDeMutear = null;
      await setVolume(anterior);
      return;
    }
    if (_config.initialVolume <= 0) return;
    _volumenAntesDeMutear = _config.initialVolume;
    _config.initialVolume = 0;
    await _sincronizarVolumenSidecar();
    _emitirEstado();
    unawaited(_config.save());
  }

  @override
  Future<void> cycleRepeat() async {
    _repeat = switch (_repeat) {
      'off' => 'context',
      'context' => 'track',
      _ => 'off',
    };
    _emitirEstado();
  }

  @override
  Future<void> setShuffle(bool on, {bool smart = false}) async {
    _shuffle = on;
    _smartShuffle = on && smart;
    if (_originalContext.isNotEmpty) {
      final actual = _deLaCola &&
              _contextIndex >= 0 &&
              _contextIndex < _contextTracks.length
          ? _contextTracks[_contextIndex]
          : _currentTrack;
      if (on && !_esPrograma) {
        final anchorIdx = actual == null
            ? 0
            : _originalContext.indexWhere((t) => t.uri == actual.uri);
        _contextTracks = _barajarManteniendoPrimero(
          _originalContext,
          anchorIdx >= 0 ? anchorIdx : 0,
        );
        _contextIndex = 0;
      } else {
        _contextTracks = List<Track>.of(_originalContext);
        final found = actual == null
            ? 0
            : _contextTracks.indexWhere((t) => t.uri == actual.uri);
        _contextIndex = found >= 0 ? found : 0;
      }
    }
    _emitirEstado();
  }

  @override
  Future<void> addToQueue(String uri, {Track? pista}) async {
    if (pista != null) {
      _catalog.registrar(pista);
      _userUpNext.add(pista);
    } else {
      final resueltas = await _catalog.resolverPorUris(
        <String>[uri],
        fetchTracksByIds: _api.tracks,
      );
      if (resueltas.isNotEmpty && !TrackCatalog.esMarcador(resueltas.first)) {
        _userUpNext.add(resueltas.first);
      }
    }
    _precargarSiguienteSiExiste();
    _emitirEstado();
  }

  @override
  void limpiarColaManual() {
    if (_userUpNext.isEmpty) return;
    _userUpNext.clear();
    _emitirEstado();
  }

  @override
  Future<void> updateTransitionConfig({
    required ModoTransicion modo,
    required int crossfadeSegundos,
  }) async {
    final enabled = modo == ModoTransicion.crossfade;
    final durMs = enabled ? crossfadeSegundos * 1000 : 0;
    if (!enabled) {
      _preparandoId = null;
      _preparada = null;
    }
    await _sidecar.setCrossfade(enabled, durMs);
  }

  @override
  Future<void> detener() async {
    _playGeneration++;
    _reintentoSalida?.cancel();
    _isPlaying = false;
    _activeVideoId = null;
    _limpiarAccesoYouTube();
    await _sidecar.stopPlayback();
    await _sidecar.stop();
  }

  @override
  void dispose() {
    _playGeneration++;
    _reintentoSalida?.cancel();
    _finAvisoSinAudio?.cancel();
    unawaited(_sub.cancel());
    unawaited(_sidecar.stop());
  }

  double _ganancia = 1;

  @override
  set ganancia(double valor) {
    if (valor == _ganancia) return;
    _ganancia = valor;
    unawaited(_sincronizarVolumenSidecar());
  }

  Future<void> _sincronizarVolumenSidecar() async {
    final muteado = _volumenAntesDeMutear != null || _config.initialVolume <= 0;
    await _sidecar.setVolume(
      volume: muteado ? 0 : (_config.initialVolume * _ganancia).round(),
      muted: muteado,
    );
  }

  Future<({List<Track> pistas, Future<List<Track>> Function()? continuar})>
      _cargarContextoInicial(
    String contextUri, {
    int? offset,
    String? offsetUri,
    int minimoPistas = 1,
  }) async {
    try {
      if (contextUri.startsWith('spotify:playlist:')) {
        final id = contextUri.substring('spotify:playlist:'.length);
        try {
          final res = await _paginarPistas(
            limitePorPagina: _api.auth.isWebSession ? 100 : 50,
            offsetObjetivo: offset,
            uriObjetivo: offsetUri,
            minimoPistas: minimoPistas,
            pedirPagina: (off, lim) =>
                _api.playlistItems(id, limit: lim, offset: off),
          );
          if (res.pistas.isNotEmpty) return res;
        } on ApiException catch (e) {
          if (!e.isForbidden) rethrow;
        }
        final embed = await _api.playlistItemsEmbed(id);
        return (pistas: embed?.items ?? const <Track>[], continuar: null);
      }
      if (contextUri.startsWith('spotify:album:')) {
        final id = contextUri.substring('spotify:album:'.length);
        return (pistas: await _api.albumTracks(id), continuar: null);
      }
      if (contextUri.startsWith('spotify:artist:')) {
        final id = contextUri.substring('spotify:artist:'.length);
        return (pistas: await _api.artistTopTracks(id), continuar: null);
      }
      if (contextUri.startsWith('spotify:show:')) {
        final id = contextUri.substring('spotify:show:'.length);
        return await _paginarPistas(
          limitePorPagina: 20,
          offsetObjetivo: offset,
          uriObjetivo: offsetUri,
          minimoPistas: minimoPistas,
          pedirPagina: (off, _) async {
            final page = await _api.podcastEpisodes(id, offset: off);
            return ApiPage<Track>(
              items: page.items.map((e) => e.track).toList(),
              hasMore: page.hasMore,
              rawCount: page.rawCount,
              total: page.total,
            );
          },
        );
      }
      if (contextUri.contains(':collection')) {
        return await _paginarPistas(
          limitePorPagina: 50,
          offsetObjetivo: offset,
          uriObjetivo: offsetUri,
          minimoPistas: minimoPistas,
          pedirPagina: (off, lim) =>
              _api.savedTracks(limit: lim, offset: off),
        );
      }
    } catch (_) {}
    return (pistas: const <Track>[], continuar: null);
  }

  Future<({List<Track> pistas, Future<List<Track>> Function()? continuar})>
      _paginarPistas({
    required int limitePorPagina,
    required Future<ApiPage<Track>> Function(int offset, int limit) pedirPagina,
    int? offsetObjetivo,
    String? uriObjetivo,
    int minimoPistas = 500,
  }) async {
    const maxPistasBase = 500;
    const maxPistasDuro = 2000;
    final topeInicial = minimoPistas.clamp(1, maxPistasBase);
    final acumulado = <Track>[];
    var offsetActual = 0;
    var encontradaUriObjetivo = uriObjetivo == null || uriObjetivo.isEmpty;
    var hayMas = false;

    while (acumulado.length < maxPistasDuro) {
      final page = await pedirPagina(offsetActual, limitePorPagina);
      if (page.items.isNotEmpty) {
        acumulado.addAll(page.items);
        if (!encontradaUriObjetivo &&
            page.items.any((t) => t.uri == uriObjetivo)) {
          encontradaUriObjetivo = true;
        }
      }
      final paso = page.rawCount > 0 ? page.rawCount : page.items.length;
      hayMas = page.hasMore && paso > 0;
      if (!hayMas) break;
      offsetActual += paso;

      final cubiertoOffset =
          offsetObjetivo == null || acumulado.length > offsetObjetivo;
      if (acumulado.length >= topeInicial &&
          cubiertoOffset &&
          encontradaUriObjetivo) {
        break;
      }
    }

    Future<List<Track>> Function()? continuar;
    if (hayMas && acumulado.length < maxPistasBase) {
      final inicioResto = offsetActual;
      final faltan = maxPistasBase - acumulado.length;
      continuar = () async {
        final extra = <Track>[];
        var off = inicioResto;
        while (extra.length < faltan) {
          final page = await pedirPagina(off, limitePorPagina);
          if (page.items.isNotEmpty) extra.addAll(page.items);
          final paso = page.rawCount > 0 ? page.rawCount : page.items.length;
          if (!page.hasMore || paso <= 0) break;
          off += paso;
        }
        return extra;
      };
    }
    return (pistas: acumulado, continuar: continuar);
  }

  Future<void> _ampliarContextoEnSegundoPlano(
    int gen,
    Future<List<Track>> Function() cargarResto,
  ) async {
    try {
      final extra = await cargarResto();
      if (gen != _playGeneration || extra.isEmpty) return;
      _catalog.registrarTodas(extra);
      final existentes = <String>{for (final t in _originalContext) t.uri};
      final nuevas = <Track>[
        for (final t in extra)
          if (t.uri.isNotEmpty && existentes.add(t.uri)) t,
      ];
      if (nuevas.isEmpty) return;
      _originalContext = <Track>[..._originalContext, ...nuevas];
      if (_barajar) {
        final barajadas = List<Track>.of(nuevas)..shuffle(_random);
        _contextTracks = <Track>[..._contextTracks, ...barajadas];
      } else {
        _contextTracks = <Track>[..._contextTracks, ...nuevas];
      }
      _precargarSiguienteSiExiste();
      _emitirEstado();
    } catch (_) {}
  }

  Future<void> _hidratarContextoTrasSeed(
    String contextUri, {
    required Track ancla,
    required int gen,
  }) async {
    try {
      final carga = await _cargarContextoInicial(
        contextUri,
        offsetUri: ancla.uri,
        minimoPistas: 50,
      );
      if (gen != _playGeneration || carga.pistas.isEmpty) return;
      _catalog.registrarTodas(carga.pistas);
      final pistas = List<Track>.of(carga.pistas);
      var idx = pistas.indexWhere((t) => t.uri == ancla.uri);
      if (idx < 0) {
        pistas.insert(0, ancla);
        idx = 0;
      } else if (_currentTrack != null && _currentTrack!.uri == ancla.uri) {
        pistas[idx] = _currentTrack!;
      }
      _originalContext = List<Track>.of(pistas);
      if (_barajar) {
        _contextTracks = _barajarManteniendoPrimero(pistas, idx);
        _contextIndex = 0;
      } else {
        _contextTracks = pistas;
        _contextIndex = idx;
      }
      _precargarSiguienteSiExiste();
      _emitirEstado();
      final continuar = carga.continuar;
      if (continuar != null) {
        await _ampliarContextoEnSegundoPlano(gen, continuar);
      }
    } catch (_) {}
  }

  List<Track> _barajarManteniendoPrimero(List<Track> source, int anchorIdx) {
    if (source.length <= 1) return List<Track>.of(source);
    final idx = anchorIdx.clamp(0, source.length - 1);
    final primero = source[idx];
    final resto = <Track>[
      for (var i = 0; i < source.length; i++)
        if (i != idx) source[i],
    ]..shuffle(_random);
    return <Track>[primero, ...resto];
  }

  bool _avanzarPunteroSiguiente() {
    if (_userUpNext.isNotEmpty) {
      _currentTrack = _userUpNext.removeAt(0);
      _deLaCola = true;
      return true;
    }
    if (_contextIndex + 1 < _contextTracks.length) {
      _contextIndex++;
      _currentTrack = _contextTracks[_contextIndex];
      _deLaCola = false;
      return true;
    }
    if (_repeat == 'context' && _contextTracks.isNotEmpty) {
      _contextIndex = 0;
      _currentTrack = _contextTracks[0];
      _deLaCola = false;
      return true;
    }
    return false;
  }

  Track? _peekSiguiente({bool incluirRepeatTrack = false}) {
    if (incluirRepeatTrack && _repeat == 'track') return _currentTrack;
    if (_userUpNext.isNotEmpty) return _userUpNext.first;
    if (_contextIndex + 1 < _contextTracks.length) {
      return _contextTracks[_contextIndex + 1];
    }
    if (_repeat == 'context' && _contextTracks.isNotEmpty) {
      return _contextTracks.first;
    }
    return null;
  }

  List<Track> _peekProximas(int cantidad) {
    final salida = <Track>[];
    final vistas = <String>{};
    void agregar(Track t) {
      if (salida.length >= cantidad || t.id.isEmpty) return;
      if (vistas.add(t.id)) salida.add(t);
    }

    for (final t in _userUpNext) {
      agregar(t);
      if (salida.length >= cantidad) return salida;
    }
    if (_contextTracks.isNotEmpty) {
      var idx = _contextIndex + 1;
      while (idx < _contextTracks.length && salida.length < cantidad) {
        agregar(_contextTracks[idx++]);
      }
      if (_repeat == 'context') {
        var envuelta = 0;
        while (envuelta < _contextTracks.length && salida.length < cantidad) {
          agregar(_contextTracks[envuelta++]);
        }
      }
    }
    return salida;
  }

  /// Cuánto se ofrece elegir otra versión cuando la lista ya ha seguido.
  static const Duration kAvisoSinAudio = Duration(seconds: 20);
  Track? _sinAudio;
  Timer? _finAvisoSinAudio;

  void _marcarSinAudio(Track? pista) {
    _finAvisoSinAudio?.cancel();
    if (pista == null && _sinAudio == null) return;
    _sinAudio = pista;
    _onSinAudio?.call(pista);
  }

  bool _hayError = false;

  void _onError(String mensaje) {
    _hayError = mensaje.isNotEmpty;
    _avisarError(mensaje);
  }

  void _limpiarAccesoYouTube() {
    if (_accesoYouTube == null) return;
    _accesoYouTube = null;
    _onError('');
  }

  void _pausarPorAccesoYouTube(AccesoYouTube acceso, int gen) {
    if (gen != _playGeneration) return;
    _accesoYouTube = acceso;
    _activeVideoId = null;
    _activeClientName = null;
    _isPlaying = false;
    _reintentoSalida?.cancel();
    if (_sidecar.isRunning) unawaited(_sidecar.stopPlayback());
    _emitirEstado();
    _onError(acceso.mensaje);
  }

  /// Cuándo deja de valer la dirección que está sonando.
  DateTime? _caducaStream;
  bool _velocidadCambiada = false;

  /// Los episodios van a la velocidad elegida y las canciones a la suya.
  Future<void> _ajustarVelocidad(Track track) async {
    final velocidad = track.isEpisode ? _config.velocidadPodcasts : 1.0;
    if (velocidad == 1 && !_velocidadCambiada) return;
    _velocidadCambiada = velocidad != 1;
    await _sidecar.setSpeed(velocidad);
  }

  /// El episodio no se puede oír todavía: se dice por qué y se queda en su
  /// sitio. Dentro de una lista con música, sigue la lista.
  Future<void> _episodioSinAudio(Track track, int gen) async {
    final elegido = await _matcher.cache.elegida(track.uri);
    final busqueda = _matcher.podcasts?.conocido(track.uri);
    if (gen != _playGeneration) return;
    final estado = elegido != null
        ? EstadoEpisodio.encontrado
        : busqueda?.estado ?? EstadoEpisodio.noEsta;
    if (estado != EstadoEpisodio.encontrado) _marcarSinAudio(track);
    if (!_esPrograma && _contextTracks.length > 1) {
      return _saltarTrasFalloPista(gen);
    }
    _isPlaying = false;
    if (_sidecar.isRunning) await _sidecar.stopPlayback();
    if (gen != _playGeneration) return;
    _emitirEstado();
    switch (estado) {
      case EstadoEpisodio.encontrado:
        _onError('YouTube no ha dado el audio. Vuelve a intentarlo.');
      case EstadoEpisodio.dudoso:
        _onElegirEpisodio?.call(track);
      case EstadoEpisodio.noEsta:
        break;
    }
  }

  void _pausarSinRespuesta(int gen) {
    if (gen != _playGeneration) return;
    _isPlaying = false;
    _activeVideoId = null;
    if (_sidecar.isRunning) unawaited(_sidecar.stopPlayback());
    _emitirEstado();
    _onError('YouTube no responde. Comprueba tu conexión y vuelve a intentarlo.');
  }

  Future<void> _reproducirPistaActual({
    required int startMs,
    required int gen,
    int crossfadeMs = 0,
    bool esSaltoAutomatico = false,
    Future<({MatchEntry match, ResolvedAudioStream stream})?>? preResuelta,
    String? preResueltaTrackId,
  }) async {
    if (!esSaltoAutomatico) {
      _fallosResolucionConsecutivos = 0;
      _marcarSinAudio(null);
    }
    if (_currentTrack == null &&
        _contextIndex >= 0 &&
        _contextIndex < _contextTracks.length) {
      _currentTrack = _contextTracks[_contextIndex];
    }
    final track = _currentTrack;
    if (track == null) return;
    if (startMs == 0) startMs = _inicioDe(track);

    final yaPreparada = (startMs == 0 &&
            _preparandoId == track.id &&
            _preparada != null &&
            !_preparada!.stream.isExpired)
        ? _preparada
        : null;

    _limpiarAccesoYouTube();
    _reintentoSalida?.cancel();
    _reintentosCuracion = 0;
    _cortesEpisodio = 0;
    _caducaStream = null;
    _preparandoId = null;
    _preparada = null;
    _prefetchedTrackIds.clear();
    _activeVideoId = null;
    _activeClientName = null;
    _clientesExcluidosPista.clear();
    _positionMs = startMs;
    _latenciaSalidaMs = 0;
    _duracionSpotifyMs = track.durationMs;
    _diferenciaDuracionMs = 0;
    _durationMs = track.durationMs;
    if (crossfadeMs == 0) {
      _isPlaying = false;
    }
    _emitirEstado();

    final reloj = _arranque = Stopwatch()..start();
    // Arranca el motor de audio en paralelo mientras buscamos el stream.
    final arranqueSidecar = _sidecar.ensureStarted().catchError((_) => false);
    final ({MatchEntry match, ResolvedAudioStream stream})? preparada;
    try {
      preparada = (preResuelta != null && preResueltaTrackId == track.id)
          ? await preResuelta
          : (yaPreparada ?? await _resolverPistaYStream(track));
    } on AccesoYouTube catch (acceso) {
      _pausarPorAccesoYouTube(acceso, gen);
      return;
    } on YouTubeNoResponde {
      _pausarSinRespuesta(gen);
      return;
    }
    if (gen != _playGeneration) return;
    if (preparada == null) {
      if (track.isEpisode) return _episodioSinAudio(track, gen);
      _marcarSinAudio(track);
      _fallosResolucionConsecutivos++;
      if (_fallosResolucionConsecutivos >= kMaxSaltosResolucionSeguidos) {
        _isPlaying = false;
        _emitirEstado();
        _onError('No se pudo reproducir ninguna canción en este momento.');
        return;
      }
      _onError('No se encontró una fuente de audio para «${track.name}».');
      await _saltarTrasFalloPista(gen);
      return;
    }

    _fallosResolucionConsecutivos = 0;
    _activeVideoId = preparada.match.videoId;
    _activeClientName = preparada.stream.clientName;
    _caducaStream = preparada.stream.expiresAt;
    _registro?.anotar(
      'via=${preparada.stream.clientName} direccion=${reloj.elapsedMilliseconds}ms',
    );
    final duracionStream = preparada.stream.durationMs ?? 0;
    if (duracionStream > 0) {
      if (_duracionSpotifyMs > 0) {
        _diferenciaDuracionMs = duracionStream - _duracionSpotifyMs;
      }
      if (track.durationMs <= 0) {
        _durationMs = duracionStream;
        _currentTrack = track.copyWith(durationMs: _durationMs);
        _catalog.registrar(_currentTrack!);
        _emitirEstado();
      }
    }

    final ok = await arranqueSidecar;
    if (gen != _playGeneration) return;
    if (!ok) {
      _onError('El motor de audio alternativo no pudo iniciarse.');
      return;
    }

    await _sincronizarVolumenSidecar();
    await updateTransitionConfig(
      modo: _config.modoTransicion,
      crossfadeSegundos: _config.crossfadeSegundos,
    );

    await _ajustarVelocidad(track);

    if (gen != _playGeneration) return;
    final iniciado = crossfadeMs > 0
        ? await _sidecar.crossfade(
            url: preparada.stream.url,
            trackId: track.id,
            startMs: startMs,
            durationMs: crossfadeMs,
            userAgent: preparada.stream.userAgent,
            mimeType: preparada.stream.mimeType,
          )
        : await _sidecar.play(
            url: preparada.stream.url,
            trackId: track.id,
            startMs: startMs,
            userAgent: preparada.stream.userAgent,
            mimeType: preparada.stream.mimeType,
          );

    if (gen != _playGeneration) return;
    if (!iniciado) {
      _isPlaying = false;
      _emitirEstado();
      _onError('El motor de audio no pudo iniciar «${track.name}».');
      return;
    }
    _isPlaying = true;
    // Ya suena: lo que fallase antes deja de ser un problema.
    if (_hayError) _onError('');
    if (_sinAudio != null) {
      _finAvisoSinAudio?.cancel();
      _finAvisoSinAudio = Timer(kAvisoSinAudio, () => _marcarSinAudio(null));
    }
    onTrackStarted?.call(track);
    _emitirEstado();
    _precargarSiguienteSiExiste();
  }

  Future<({MatchEntry match, ResolvedAudioStream stream})?>
      _resolverPistaYStream(
    Track track, {
    bool bypassMatchCache = false,
    bool forceStreamRefresh = false,
    Set<String> excluirClientes = const <String>{},
  }) async {
    AudioDePista? respaldo;
    if (!bypassMatchCache && !forceStreamRefresh) {
      await _descargas?.cargar();
      final guardada = _descargas?.de(track.id);
      if (guardada != null) {
        final elegida = await _matcher.cache.elegida(track.uri);
        if (elegida != null) {
          if (elegida.videoId == guardada.match.videoId) return guardada;
        } else if (track.isEpisode) {
          return guardada;
        } else if (TrackMatcher.compatible(track, guardada.match)) {
          if (!_matcher.esDudosa(guardada.match)) return guardada;
          // Se descargó con dudas: si no era la canción, suena la buena.
          final revisada = await _matcher
              .resolveTrack(track, verificar: true, anterior: guardada.match)
              .catchError((_) => null);
          if (revisada == null ||
              revisada.videoId == guardada.match.videoId) {
            return guardada;
          }
        }
        // Una copia antigua puede no superar las comprobaciones actuales.
        // Se busca una mejor, pero sin conexión se escucha la que hay. Las de
        // otra canción ya no llegan hasta aquí.
        if (elegida == null) respaldo = guardada;
      }
    }
    try {
      final match = await _matcher.resolveTrack(
        track,
        bypassCache: bypassMatchCache,
        verificar: true,
      );
      if (match == null) return respaldo;
      final stream = await _streamResolver.resolve(
        match.videoId,
        forceRefresh: forceStreamRefresh,
        excluirClientes: excluirClientes,
      );
      return stream == null ? respaldo : (match: match, stream: stream);
    } catch (_) {
      if (respaldo != null) return respaldo;
      rethrow;
    }
  }

  void _precargarSiguienteSiExiste() {
    if (_accesoYouTube != null) return;
    for (final (i, sig) in _peekProximas(3).indexed) {
      // De un programa solo se busca el siguiente, no los tres que vienen.
      if (sig.isEpisode && i > 0) continue;
      if (!_prefetchedTrackIds.add(sig.id)) continue;
      if (_prefetchedTrackIds.length > 6) {
        _prefetchedTrackIds.remove(_prefetchedTrackIds.first);
      }
      sig.isEpisode ? _prepararEpisodio(sig) : prepararPista(sig);
    }
  }

  Future<void> _prepararSiguiente(
    Track siguiente,
    int gen, {
    required bool paraMezcla,
  }) async {
    final revision = ++_revisionPreparacion;
    _preparandoId = siguiente.id;
    _preparada = null;
    bool vigente() =>
        gen == _playGeneration &&
        revision == _revisionPreparacion &&
        _preparandoId == siguiente.id &&
        _peekSiguiente()?.uri == siguiente.uri &&
        (!paraMezcla || _crossfadeMs > 0);
    try {
      final audio = await _resolverPistaYStream(siguiente);
      if (audio == null || !vigente()) return;
      final lista = await _sidecar.prepareCrossfade(
        trackId: siguiente.id,
        url: audio.stream.url,
        userAgent: audio.stream.userAgent,
        mimeType: audio.stream.mimeType,
      );
      if (!lista || !vigente()) return;
      _preparada = audio;
      if (paraMezcla) _intentarMezcla();
    } catch (_) {
      // Si falla la precarga, la pista sigue hasta el final y next reintenta.
    }
  }

  void _intentarMezcla() {
    final restante = _durationMs - _positionMs;
    final siguiente = _peekSiguiente();
    final conEpisodio =
        (_currentTrack?.isEpisode ?? false) || (siguiente?.isEpisode ?? false);
    // Dos voces a la vez no se entienden: los episodios no se mezclan.
    final fade = conEpisodio ? 0 : _crossfadeMs;
    if (!_isPlaying ||
        pararAlAcabar ||
        _repeat == 'track' ||
        siguiente == null ||
        restante < 200) {
      return;
    }
    if (fade < 200) {
      // Sin crossfade, preabrir el siguiente tramo 15 s antes del final hace
      // que el salto al acabar sea instantáneo sin esperar a red ni probe.
      if (restante <= 15000 &&
          _preparandoId != siguiente.id &&
          relevo == null &&
          _inicioDe(siguiente) == 0) {
        unawaited(
          _prepararSiguiente(siguiente, _playGeneration, paraMezcla: false),
        );
      }
      return;
    }
    if (restante > 25000) return;
    if (_preparandoId != siguiente.id) {
      unawaited(
        _prepararSiguiente(siguiente, _playGeneration, paraMezcla: true),
      );
      return;
    }
    final audio = _preparada;
    if (restante > fade || audio == null || audio.stream.isExpired) return;
    if (!_avanzarPunteroSiguiente()) return;
    unawaited(
      _reproducirPistaActual(
        startMs: 0,
        gen: ++_playGeneration,
        crossfadeMs: restante,
        preResuelta: Future.value(audio),
        preResueltaTrackId: siguiente.id,
      ),
    );
  }

  void _onSidecarEvent(AudioSidecarEvent ev) {
    if (_accesoYouTube != null) return;
    final track = _currentTrack;
    switch (ev) {
      case AudioReadyEvent():
        break;
      case AudioStateEvent():
        if (track == null || ev.trackId != track.id) return;
        _isPlaying = ev.status == 'playing';
        _positionMs = ev.positionMs;
        if (_isPlaying && track.isEpisode && _hayError) _onError('');
        final perdida = _posicionAlPerderSalida;
        if (_isPlaying &&
            perdida != null &&
            (_positionMs - perdida).abs() > 1000) {
          _posicionAlPerderSalida = null;
          _intentosSalida = 0;
          _onError('');
        }
        if (_isPlaying && _arranque != null) {
          _registro?.anotar('suena=${_arranque!.elapsedMilliseconds}ms');
          _arranque = null;
        }
        if (_isPlaying && _positionMs > 0 && _activeClientName != null) {
          _streamResolver.reportarReproduccionExitosa(_activeClientName!);
        }
        _latenciaSalidaMs = ev.status == 'playing' ? ev.outputLatencyMs : 0;
        if (ev.durationMs > 0) {
          _durationMs = ev.durationMs;
          if (_duracionSpotifyMs > 0) {
            _diferenciaDuracionMs = ev.durationMs - _duracionSpotifyMs;
          }
          if (track.durationMs <= 0) {
            _currentTrack = track.copyWith(durationMs: ev.durationMs);
            _catalog.registrar(_currentTrack!);
          } else if (_duracionSpotifyMs > 0 &&
              _diferenciaDuracionMs.abs() > kToleranciaDuracionLetraMs) {
            // El audio de respaldo no es la edición que lista Spotify (intro
            // u outro distintos): la duración que importa, para la barra de
            // progreso y para elegir una letra que encaje, es la del audio
            // que de verdad suena. Solo se cambia la pista en curso.
            _currentTrack = track.copyWith(durationMs: ev.durationMs);
          }
        }
        _emitirEstado();

        if (!ev.crossfadeActive) _intentarMezcla();
      case AudioEndedEvent():
        if (track != null && ev.trackId.isNotEmpty && ev.trackId != track.id) {
          return;
        }
        if (track != null && track.isEpisode) {
          if (_durationMs - _positionMs > kFinalCreibleMs) {
            // Acabar a media hora del final es un corte, no el final.
            unawaited(
              _manejarErrorDeAudio(
                AudioErrorEvent(
                  trackId: track.id,
                  code: 'io_error',
                  message: 'El audio se ha cortado',
                ),
                track,
                _playGeneration,
              ),
            );
            return;
          }
          _progreso?.anotar(
            track,
            _durationMs,
            ficha: _api.fichas.conocida(track.uri),
            terminado: true,
          );
          unawaited(_borrarSiYaSeEscucho(track));
        }
        if (pararAlAcabar) {
          unawaited(_pararPorTemporizador());
          return;
        }
        if (_repeat == 'track' && _currentTrack != null) {
          unawaited(
            _reproducirPistaActual(startMs: 0, gen: ++_playGeneration),
          );
          return;
        }
        unawaited(next());
      case AudioErrorEvent():
        if (track == null) return;
        if (ev.trackId.isNotEmpty && ev.trackId != track.id) return;
        if (ev.code == 'audio_device_error') {
          _alPerderSalida();
          return;
        }
        unawaited(_manejarErrorDeAudio(ev, track, _playGeneration));
    }
  }

  /// Sin salida de audio no falla la pista, falla el equipo: saltar a la
  /// siguiente recorría la lista entera en silencio. Se queda en su sitio y
  /// sigue desde ahí cuando el servidor de sonido vuelve.
  void _alPerderSalida() {
    _posicionAlPerderSalida = _positionMs;
    _isPlaying = false;
    _reintentoSalida?.cancel();
    _emitirEstado();
    if (_intentosSalida >= kEsperasSalida.length) {
      _intentosSalida = 0;
      _onError(
        'No hay salida de audio. Revisa el sonido del sistema y pulsa reproducir.',
      );
      return;
    }
    _onError('Se perdió la salida de audio. Reintentando…');
    final gen = _playGeneration;
    _reintentoSalida = Timer(
      Duration(seconds: kEsperasSalida[_intentosSalida++]),
      () {
        if (gen != _playGeneration || _isPlaying) return;
        unawaited(
          _reproducirPistaActual(startMs: _positionMs, gen: ++_playGeneration),
        );
      },
    );
  }

  Future<void> _manejarErrorDeAudio(
    AudioErrorEvent ev,
    Track track,
    int gen,
  ) async {
    try {
      await _recuperarAudio(ev, track, gen);
    } on AccesoYouTube catch (acceso) {
      _pausarPorAccesoYouTube(acceso, gen);
    }
  }

  static const int kFinalCreibleMs = 30000;

  /// Casi cuatro minutos en total: da tiempo a que vuelva la conexión.
  static const List<int> kEsperasEpisodio = [0, 2, 5, 10, 20, 30, 60, 90];
  int _cortesEpisodio = 0;
  int _posicionDelCorte = 0;

  /// Un episodio dura horas y su dirección caduca a mitad. Se pide otra y se
  /// sigue en el mismo segundo; nunca se pasa al siguiente por un corte.
  Future<void> _recuperarEpisodio(
    AudioErrorEvent ev,
    Track track,
    int gen,
  ) async {
    final posicion = _positionMs;
    // Si desde el último corte ha sonado bien un rato, es un corte nuevo.
    if ((posicion - _posicionDelCorte).abs() > 30000) {
      _cortesEpisodio = 0;
      _clientesExcluidosPista.clear();
    }
    _posicionDelCorte = posicion;
    final caducada = _caducaStream?.isBefore(DateTime.now()) ?? false;
    final via = _activeClientName;
    if (via == Descargas.via) {
      await _descargas?.descartar(track.id);
    } else if (ev.isHttpForbidden && !caducada && via != null) {
      _clientesExcluidosPista.add(via);
      _streamResolver.reportarErrorHttp403(via, videoId: _activeVideoId);
    }

    while (_cortesEpisodio < kEsperasEpisodio.length) {
      final espera = kEsperasEpisodio[_cortesEpisodio++];
      if (espera > 0) {
        _isPlaying = false;
        _emitirEstado();
        _onError('Se ha cortado el audio. Reintentando…');
        await Future<void>.delayed(Duration(seconds: espera));
        if (gen != _playGeneration) return;
      }
      // Quizá el problema no era de ese cliente: se vuelve a contar con él.
      if (_cortesEpisodio > 3) _clientesExcluidosPista.clear();
      final video = _activeVideoId;
      if (video != null) _streamResolver.invalidate(video);
      ({MatchEntry match, ResolvedAudioStream stream})? audio;
      try {
        audio = await _resolverPistaYStream(
          track,
          forceStreamRefresh: true,
          excluirClientes: Set<String>.from(_clientesExcluidosPista),
        );
      } on YouTubeNoResponde {
        audio = null;
      }
      if (gen != _playGeneration) return;
      if (audio == null) continue;
      _activeVideoId = audio.match.videoId;
      _activeClientName = audio.stream.clientName;
      _caducaStream = audio.stream.expiresAt;
      if (!await _sidecar.ensureStarted().catchError((_) => false)) continue;
      await _ajustarVelocidad(track);
      if (gen != _playGeneration) return;
      final ok = await _sidecar.play(
        url: audio.stream.url,
        trackId: track.id,
        startMs: posicion,
        userAgent: audio.stream.userAgent,
        mimeType: audio.stream.mimeType,
      );
      if (ok || gen != _playGeneration) return;
    }

    _activeVideoId = null;
    _isPlaying = false;
    _positionMs = posicion;
    _emitirEstado();
    _onError(
      'Se ha cortado la conexión con YouTube. Pulsa reproducir para seguir donde estaba.',
    );
  }

  Future<void> _borrarSiYaSeEscucho(Track episodio) async {
    if (!_config.borrarEpisodiosEscuchados) return;
    await _descargas?.descartar(episodio.id);
  }

  Future<void> _recuperarAudio(AudioErrorEvent ev, Track track, int gen) async {
    if (track.isEpisode) return _recuperarEpisodio(ev, track, gen);
    final maxReintentos = ev.isHttpForbidden ? 3 : 2;
    if (_reintentosCuracion < maxReintentos &&
        (ev.isHttpForbidden || ev.code == 'decode_error' || ev.code == 'io_error')) {
      _reintentosCuracion++;
      if (_activeClientName == Descargas.via) {
        await _descargas?.descartar(track.id);
      }
      if (ev.isHttpForbidden && _activeClientName != null) {
        _clientesExcluidosPista.add(_activeClientName!);
        _streamResolver.reportarErrorHttp403(
          _activeClientName!,
          videoId: _activeVideoId,
        );
      }
      final segundoIntento = _reintentosCuracion >= 2;
      if (_activeVideoId != null) {
        _streamResolver.invalidate(_activeVideoId!);
      }
      if (segundoIntento) {
        await _matcher.invalidateTrack(track.id);
      }

      var reintento = await _resolverPistaYStream(
        track,
        bypassMatchCache: segundoIntento,
        forceStreamRefresh: true,
        excluirClientes: Set<String>.from(_clientesExcluidosPista),
      );
      if (reintento == null &&
          ev.isHttpForbidden &&
          _reintentosCuracion == 1 &&
          _clientesExcluidosPista.isNotEmpty) {
        // Si ningún otro cliente ni yt-dlp pudo resolver la pista, intentamos
        // una sola renovación limpia por si la URL anterior simplemente caducó.
        reintento = await _resolverPistaYStream(
          track,
          bypassMatchCache: false,
          forceStreamRefresh: true,
        );
      }
      if (gen != _playGeneration) return;
      if (reintento != null) {
        _activeVideoId = reintento.match.videoId;
        _activeClientName = reintento.stream.clientName;
        final ok = await _sidecar.play(
          url: reintento.stream.url,
          trackId: track.id,
          startMs: _positionMs,
          userAgent: reintento.stream.userAgent,
          mimeType: reintento.stream.mimeType,
        );
        if (ok) return;
      }
    }

    _isPlaying = false;
    _onError('No se pudo reproducir «${track.name}»: ${ev.message}');
    _marcarSinAudio(track);
    await _saltarTrasFalloPista(gen);
  }

  Future<void> _saltarTrasFalloPista(int gen) async {
    if (gen != _playGeneration) return;
    if (_peekSiguiente() != null) {
      final sigGen = ++_playGeneration;
      if (!_avanzarPunteroSiguiente()) return _pararAlPrincipio();
      await _reproducirPistaActual(
        startMs: 0,
        gen: sigGen,
        esSaltoAutomatico: true,
      );
    } else {
      _emitirEstado();
    }
  }

  void _emitirEstado() {
    final current = _currentTrack;
    final hasNext = _peekSiguiente() != null;
    final hasPrev = _contextIndex > 0 ||
        _deLaCola ||
        (_repeat == 'context' && _contextTracks.isNotEmpty);
    _onEstado(
      track: current,
      limpiarTrack: current == null,
      isPlaying: _isPlaying,
      progressMs: max(0, _positionMs - _latenciaSalidaMs),
      shuffle: _shuffle,
      smartShuffle: _smartShuffle,
      repeat: _repeat,
      contextUri: _contextUri,
      limpiarContextUri: _contextUri == null,
      canSkipNext: hasNext,
      canSkipPrevious: hasPrev,
      volume: _config.initialVolume,
      queue: upNextTracks,
    );
  }
}
