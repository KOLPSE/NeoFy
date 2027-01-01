import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'acceso_youtube.dart';
import 'app_config.dart';
import 'home_store.dart';
import 'liked_store.dart';
import 'descargas_free.dart';
import 'models.dart';
import 'playback_backend.dart';
import 'podcasts.dart';
import 'reloj_posicion.dart';
import 'seleccion_letra.dart' show kToleranciaDuracionLetraMs;
import 'spotify_api.dart';
import 'ultima_reproduccion.dart';
import 'volumen_local.dart';

class ReproduccionEnCurso {
  const ReproduccionEnCurso({
    required this.sonaba,
    required this.posicionMs,
    required this.trackUri,
    required this.contextUri,
  });

  final bool sonaba;
  final int posicionMs;
  final String? trackUri;
  final String? contextUri;
}

class PlayerController extends ChangeNotifier {
  PlayerController(
    this.api,
    this.config, {
    VolumenLocal? volumenLocal,
    this._fallbackBackend,
    this._onEntrarModoFallback,
  }) : _volumenLocal = volumenLocal ?? VolumenLocal();

  final SpotifyApi api;

  final AppConfig config;

  final VolumenLocal _volumenLocal;

  Playback state = Playback.empty;
  String? ourDeviceId;

  /// Dispositivo que ya no responde aunque el último sondeo lo diera por activo.
  String? _dispositivoCaido;

  /// Donde está la música ahora: pausar, saltar o cambiar el volumen actúa
  /// allí, y no la trae de vuelta a este equipo.
  String? get _dispositivoActivo {
    final id = state.deviceId;
    return id == null || state.track == null || id == _dispositivoCaido
        ? ourDeviceId
        : id;
  }

  /// Música nueva: sigue en el otro dispositivo solo si está sonando allí.
  String? get _dispositivoParaEmpezar =>
      state.isPlaying ? _dispositivoActivo : ourDeviceId;
  String? lastError;

  /// La última canción sin audio en YouTube: la barra ofrece elegir otra versión.
  Track? get pistaSinAudio => usaMotorYouTube ? _pistaSinAudio : null;
  Track? _pistaSinAudio;

  void fijarPistaSinAudio(Track? pista) {
    if (_disposed || _pistaSinAudio?.uri == pista?.uri) return;
    _pistaSinAudio = pista;
    notifyListeners();
  }

  /// URI del último episodio que Spotify se negó a reproducir aquí incluso
  /// dentro de su programa (episodios en vídeo o exclusivos de la app
  /// oficial). La interfaz lo escucha para ofrecer «Abrir en Spotify».
  final ValueNotifier<String?> episodioRestringido = ValueNotifier(null);

  /// Episodio con varios candidatos en YouTube y ninguno seguro. La interfaz
  /// lo escucha para abrir «Elegir en YouTube».
  final ValueNotifier<Track?> elegirEpisodio = ValueNotifier(null);

  void pedirElegirEpisodio(Track episodio) {
    if (_disposed) return;
    elegirEpisodio.value = null;
    elegirEpisodio.value = episodio;
  }

  /// Minuto por el que va cada episodio, con cualquiera de los dos motores.
  ProgresoPodcasts? progreso;
  Timer? _relojDeProgreso;

  void _seguirProgreso() {
    final activo =
        !_disposed &&
        progreso != null &&
        state.isPlaying &&
        (state.track?.isEpisode ?? false);
    if (activo) {
      _relojDeProgreso ??= Timer.periodic(
        const Duration(seconds: 5),
        (_) => anotarProgreso(),
      );
    } else if (_relojDeProgreso != null) {
      _relojDeProgreso!.cancel();
      _relojDeProgreso = null;
      anotarProgreso();
    }
  }

  void anotarProgreso() {
    final t = state.track;
    if (t == null || !t.isEpisode || _esperandoConfirmacionReloj) return;
    progreso?.anotar(
      t,
      posicionActualMs,
      ficha: api.fichas.conocida(t.uri),
    );
  }

  /// Velocidad a la que avanza lo que suena. Solo los episodios de YouTube se
  /// pueden acelerar: Spotify no lo permite en otros dispositivos.
  double get velocidad => puedeCambiarVelocidad ? config.velocidadPodcasts : 1;

  bool get puedeCambiarVelocidad =>
      usaMotorYouTube && (state.track?.isEpisode ?? false);

  Future<void> cambiarVelocidad(double valor) async {
    final v = valor.clamp(0.8, 2.0);
    // Lo escuchado hasta ahora se cuenta a la velocidad de antes.
    if (puedeCambiarVelocidad) _fijarPosicion(posicionActualMs);
    config.velocidadPodcasts = v;
    notifyListeners();
    unawaited(config.save());
    if (_fallbackBackend case final MotorDePodcasts motor) {
      await motor.fijarVelocidad(v);
    }
  }

  /// Adelanta o atrasa sin salirse del episodio.
  Future<void> saltar(Duration cuanto) {
    final dura = state.track?.durationMs ?? 0;
    final destino = max(0, posicionActualMs + cuanto.inMilliseconds);
    return seek(dura > 0 ? min(destino, dura) : destino);
  }

  bool premiumChecked = false;
  bool isPremium = true;
  PlaybackBackend? _fallbackBackend;
  void Function()? _onEntrarModoFallback;
  String? avisoModoFallback;
  bool _transicionFallbackHecha = false;
  Future<void>? _transicionFallbackEnCurso;
  int _versionCola = 0;

  PlaybackMode get modoReproduccion =>
      isPremium ? PlaybackMode.spotifyConnect : PlaybackMode.fallback;

  bool get enModoFallback => !isPremium && _fallbackBackend != null;

  /// Deja listo el motor de YouTube la primera vez que hace falta con Premium.
  void Function()? alUsarYouTube;

  /// Con Premium, Spotify no deja oír aquí este episodio y suena el de YouTube.
  bool _episodioEnYouTube = false;

  /// Hay un motor para los episodios que Spotify no deja oír aquí.
  bool get puedeUsarYouTube => _fallbackBackend != null;

  /// Quién recibe ahora pausar, saltar o cambiar el volumen.
  bool get usaMotorYouTube =>
      enModoFallback || (_episodioEnYouTube && _fallbackBackend != null);

  /// Canciones guardadas en el equipo; `null` con Premium, donde no hacen falta.
  DescargasFree? get descargas => enModoFallback ? descargasFree : null;

  /// Los episodios se pueden guardar también con Premium: suenan con el mismo
  /// motor que los que Spotify no deja oír.
  DescargasFree? get descargasDeEpisodios =>
      _fallbackBackend == null ? null : descargasFree;

  /// Lo que hay guardado en el equipo y se puede ver o borrar.
  DescargasFree? get descargasGuardadas =>
      descargas ??
      ((descargasFree?.episodios ?? 0) > 0 ? descargasFree : null);
  DescargasFree? descargasFree;

  AccesoYouTube? get accesoYouTube =>
      usaMotorYouTube ? _fallbackBackend!.accesoYouTube : null;

  bool get sesionYouTubeActiva =>
      usaMotorYouTube && _fallbackBackend!.sesionYouTubeActiva;

  Future<void> iniciarSesionYouTube() async {
    if (usaMotorYouTube) await _fallbackBackend!.iniciarSesionYouTube();
    if (!_disposed) notifyListeners();
  }

  Future<void> cerrarSesionYouTube() async {
    if (usaMotorYouTube) await _fallbackBackend!.cerrarSesionYouTube();
    if (!_disposed) notifyListeners();
  }

  /// Diferencia de duración en ms entre el audio real del motor Free y la
  /// duración declarada por Spotify (`real - spotify`). Vale 0 en Premium.
  int get diferenciaDuracionFallbackMs =>
      usaMotorYouTube ? _fallbackBackend!.diferenciaDuracionMs : 0;

  /// Verdadero cuando el audio resuelto en Free difiere más de 2 s de la pista
  /// de Spotify (posible intro/outro distinto).
  bool get audioFallbackDifiereDeSpotify =>
      diferenciaDuracionFallbackMs.abs() > kToleranciaDuracionLetraMs;

  bool get puedeReproducir => isPremium || _fallbackBackend != null;

  /// Sin Premium, el propio motor sabe cuándo acaba la canción.
  bool get pararAlAcabar => usaMotorYouTube && _fallbackBackend!.pararAlAcabar;
  set pararAlAcabar(bool valor) => _fallbackBackend?.pararAlAcabar = valor;

  /// Cuánto antes del final hay que pausar Spotify para que no llegue a sonar
  /// la siguiente: la mezcla empieza antes y la orden tarda en llegar.
  int get margenFinalMs =>
      600 +
      (config.modoTransicion == ModoTransicion.crossfade
          ? config.crossfadeSegundos * 1000
          : 0);

  bool get puedeElegirModoFree =>
      !_disposed && isPremium && !premiumChecked && _fallbackBackend != null;

  bool get iniciarEnModoFree =>
      !isPremium || (puedeElegirModoFree && api.auth.modoFreeElegido);

  Future<void> elegirModoFree() async {
    if (!puedeElegirModoFree) return;
    final cambio = activarModoFallback(autoPlay: false);
    try {
      await api.auth.recordarModoFree();
    } catch (_) {
      if (!_disposed && enModoFallback) {
        avisoModoFallback = 'Modo Free activo. No se pudo guardar la preferencia.';
        notifyListeners();
      }
    }
    await cambio;
  }

  int get versionCola => _versionCola;

  List<Track> get colaFallback =>
      _fallbackBackend?.upNextTracks ?? const <Track>[];

  void conectarFallbackBackend(
    PlaybackBackend backend, {
    void Function()? onEntrarModoFallback,
  }) {
    _fallbackBackend = backend;
    if (onEntrarModoFallback != null) {
      _onEntrarModoFallback = onEntrarModoFallback;
    }
    notifyListeners();
  }

  void limpiarAvisoModoFallback() {
    if (avisoModoFallback == null) return;
    avisoModoFallback = null;
    notifyListeners();
  }

  String? currentUserId;
  String? currentDisplayName;

  void aplicarPerfilSpotify(Map<String, dynamic> perfil) {
    currentUserId = perfil['id'] is String ? perfil['id'] as String : null;
    currentDisplayName = perfil['display_name'] as String?;
    final producto = perfil['product'];
    final sinPremium = producto == 'free' || producto == 'open';
    premiumChecked = producto == 'premium' || sinPremium;
    final estabaSonandoAntes = isPremium &&
        (state.track != null || (state.contextUri?.isNotEmpty ?? false));
    isPremium = !sinPremium;
    if (isPremium) _transicionFallbackHecha = false;
    if (sinPremium) {
      _pollTimer?.cancel();
      _reintentoVolumen?.cancel();
      _revisionPosicion++;
      _porRetomar = null;
      ourDeviceId = null;
      if (_fallbackBackend == null) {
        state = Playback.empty;
        _fijarPosicion(0);
        currentUri.value = null;
        _actualizarTickTimer();
      } else if (estabaSonandoAntes) {
        unawaited(
          activarModoFallback(
            motivo:
                'Tu suscripción Premium ha finalizado · Reproduciendo en modo Free',
            autoPlay: state.isPlaying,
          ),
        );
        return;
      } else {
        _onEntrarModoFallback?.call();
      }
    }
    notifyListeners();
  }

  /// Recibe instantaneas de estado del [LocalFallbackBackend] sin tocar Connect.
  void aplicarEstadoFallback({
    Track? track,
    bool limpiarTrack = false,
    bool? isPlaying,
    int? progressMs,
    bool? shuffle,
    bool? smartShuffle,
    String? repeat,
    String? contextUri,
    bool limpiarContextUri = false,
    bool? canSkipNext,
    bool? canSkipPrevious,
    int? volume,
    List<Track>? queue,
  }) {
    if (_disposed) return;
    if (smartShuffle != null) {
      _aleatorioInteligente = smartShuffle;
    }
    state = state.copyWith(
      track: track,
      limpiarTrack: limpiarTrack,
      isPlaying: isPlaying,
      progressMs: progressMs,
      shuffle: shuffle,
      repeat: repeat,
      contextUri: contextUri,
      limpiarContextUri: limpiarContextUri,
      canSkipNext: canSkipNext,
      canSkipPrevious: canSkipPrevious,
      volumePercent: volume,
    );
    if (progressMs != null) {
      _liberarConfirmacionReloj();
      _fijarPosicion(progressMs);
    }
    currentUri.value = state.track?.uri;
    if (_episodioEnYouTube) _porRetomar = null;
    if (queue != null) {
      final nuevasUris = queue.map((t) => t.uri).toList(growable: false);
      if (!listEquals(_lastUris, nuevasUris)) {
        _lastUris = nuevasUris;
        _versionCola++;
      }
    }
    _actualizarTickTimer();
    notifyListeners();
  }

  /// Activa el modo Free en caliente preservando pista, posicion y contexto.
  Future<void> activarModoFallback({
    String? motivo,
    bool autoPlay = true,
  }) {
    final backend = _fallbackBackend;
    if (backend == null || _disposed) return Future<void>.value();
    if (!isPremium && _transicionFallbackHecha) {
      if (motivo != null && motivo.isNotEmpty && avisoModoFallback != motivo) {
        avisoModoFallback = motivo;
        notifyListeners();
      }
      return _transicionFallbackEnCurso ?? Future<void>.value();
    }
    final enCurso = _transicionFallbackEnCurso;
    if (enCurso != null) return enCurso;

    final tarea = _activarModoFallbackInterno(
      backend,
      motivo: motivo,
      autoPlay: autoPlay,
    );
    _transicionFallbackEnCurso = tarea;
    return tarea.whenComplete(() {
      if (identical(_transicionFallbackEnCurso, tarea)) {
        _transicionFallbackEnCurso = null;
      }
    });
  }

  Future<void> _activarModoFallbackInterno(
    PlaybackBackend backend, {
    String? motivo,
    required bool autoPlay,
  }) async {
    final arranqueReciente = _arranqueLocal != null &&
        DateTime.now().difference(_arranqueLocal!) < const Duration(seconds: 15);
    final antesContexto = state.contextUri ?? _lastContextUri;
    final antesUris = _lastUris;
    final antesIndiceUris = _indiceColaLocal;
    final uriPedida = (arranqueReciente &&
            _uriDeArranque != null &&
            _uriDeArranque!.isNotEmpty)
        ? _uriDeArranque
        : state.track?.uri;
    final offsetPedido = arranqueReciente ? _offsetDeArranque : null;
    final mismaPistaQueEstado =
        uriPedida != null && state.track?.uri == uriPedida;
    final antesTrack = mismaPistaQueEstado
        ? state.track
        : (uriPedida != null
              ? api.catalog.buscarPorUri(uriPedida)
              : state.track);
    final antesPosMs =
        (antesTrack != null && antesTrack.uri == state.track?.uri)
            ? posicionActualMs
            : 0;
    final antesEstabaSonando = state.isPlaying;
    final antesShuffle = state.shuffle;
    final antesRepeat = state.repeat;
    final antesVol = state.volumePercent;

    final yaEnYouTube = _episodioEnYouTube;
    _episodioEnYouTube = false;
    _ponerRelevo(null);
    isPremium = false;
    premiumChecked = true;
    _transicionFallbackHecha = true;
    _revisionPosicion++;
    _pollTimer?.cancel();
    _reintentoVolumen?.cancel();
    _liberarConfirmacionReloj();
    _porRetomar = null;
    ourDeviceId = null;
    lastError = null;
    if (motivo != null && motivo.isNotEmpty) {
      avisoModoFallback = motivo;
    }
    notifyListeners();

    _onEntrarModoFallback?.call();
    // El episodio ya sonaba desde YouTube: no hay nada que traspasar.
    if (yaEnYouTube) return;

    final queriaSonar = autoPlay &&
        (antesEstabaSonando ||
            arranqueReciente ||
            antesTrack != null ||
            (antesContexto?.isNotEmpty ?? false) ||
            (antesUris != null && antesUris.isNotEmpty));

    if (queriaSonar &&
        antesUris != null &&
        antesUris.isNotEmpty &&
        (antesContexto == null || antesContexto.isEmpty)) {
      await backend.playLista(
        antesUris,
        desde: antesIndiceUris.clamp(0, antesUris.length - 1),
        posicionMs: antesPosMs,
      );
      return;
    }
    if (queriaSonar &&
        antesTrack == null &&
        antesContexto != null &&
        antesContexto.isNotEmpty) {
      await backend.playContext(
        antesContexto,
        offset: offsetPedido,
        offsetUri: uriPedida,
      );
      return;
    }
    if (queriaSonar &&
        antesTrack == null &&
        uriPedida != null &&
        uriPedida.isNotEmpty) {
      await backend.playTrack(uriPedida);
      return;
    }
    if (antesTrack != null || (antesContexto?.isNotEmpty ?? false)) {
      await backend.seedAndResume(
        track: antesTrack,
        positionMs: antesPosMs,
        contextUri: antesContexto,
        autoPlay: queriaSonar,
        shuffle: antesShuffle,
        repeat: antesRepeat,
        volume: antesVol,
      );
    }
  }

  Future<void> actualizarTransicionesFallback() async {
    final backend = _fallbackBackend;
    if (backend == null) return;
    await backend.updateTransitionConfig(
      modo: config.modoTransicion,
      crossfadeSegundos: config.crossfadeSegundos,
    );
  }

  void notificar() => notifyListeners();

  String? _lastContextUri;

  List<String>? _lastUris;

  bool _colaLocalActiva = false;
  int _indiceColaLocal = 0;
  String? _albumDeRespaldoActual;
  bool _avanzandoColaLocal = false;

  String? get contextUri => state.contextUri ?? _lastContextUri;

  final ValueNotifier<int> progressMs = ValueNotifier(0);

  int get posicionActualMs {
    final pista = state.track;
    final anclaje = _ultimoAnclajeMs;
    if (!state.isPlaying || pista == null || anclaje == null) {
      return progressMs.value;
    }
    if (_esperandoConfirmacionReloj) {
      final esperandoMs =
          _relojDePosicion.elapsedMilliseconds - _inicioEsperaRelojMs;
      if (esperandoMs < _limiteEsperaConfirmacionMs) {
        return _posicionCongeladaMs;
      }
      _liberarConfirmacionReloj();
      _lastSyncedProgress = _posicionCongeladaMs;
      _ultimoAnclajeMs = _relojDePosicion.elapsedMilliseconds;
    }
    final transcurrido = _relojDePosicion.elapsedMilliseconds - anclaje;
    return interpolarPosicionMs(
      anclaMs: _lastSyncedProgress,
      transcurridoMs: (transcurrido * velocidad).round(),
      duracionMs: pista.durationMs,
    );
  }

  final ValueNotifier<String?> currentUri = ValueNotifier(null);
  final List<String> _colaManual = [];
  List<String> get colaManual => List.unmodifiable(_colaManual);

  void limpiarColaManual() {
    if (_colaManual.isEmpty && !usaMotorYouTube) return;
    _colaManual.clear();
    if (usaMotorYouTube) {
      _fallbackBackend!.limpiarColaManual();
    }
    _versionCola++;
    notifyListeners();
  }

  bool _windowVisible = true;
  Timer? _pollTimer;
  Timer? _tickTimer;
  final Stopwatch _relojDePosicion = Stopwatch()..start();
  int? _ultimoAnclajeMs;
  int _lastSyncedProgress = 0;
  int _revisionPosicion = 0;
  bool _polling = false;
  bool _disposed = false;

  static const _ventanaPendiente = Duration(seconds: 5);
  static const List<Duration> _rafagaConfirmacion = [
    Duration(milliseconds: 300),
    Duration(milliseconds: 500),
    Duration(milliseconds: 700),
  ];
  static const int _limiteEsperaConfirmacionMs = 2500;

  bool _esperandoConfirmacionReloj = false;
  int _posicionCongeladaMs = 0;
  int _inicioEsperaRelojMs = 0;
  int? _ultimoProgresoEnEsperaMs;
  String? _pistaAnteriorAlSalto;
  int _indiceRafagaSondeo = _rafagaConfirmacion.length;

  /// Verdadero mientras un comando en Premium (reanudar, saltar, siguiente)
  /// espera confirmación real del audio para no adelantar el reloj ni la letra.
  bool get esperandoConfirmacionAudio => _esperandoConfirmacionReloj;

  int? _pendingVolume;
  DateTime _pendingVolumeAt = DateTime.fromMillisecondsSinceEpoch(0);
  int? _volumenAntesDeMutear;
  Timer? _reintentoVolumen;

  int? _pendingSeekMs;
  int _inicioSaltoMs = 0;

  String? _uriDeArranque;
  int? _offsetDeArranque;
  DateTime? _arranqueLocal;
  bool _yaCorregiArranque = false;

  UltimaReproduccion? _porRetomar;

  bool get hayAlgoPorRetomar => _porRetomar != null;

  // ── Cambios rápidos de canción ────────────────────────────────────────────
  //
  // Cada clic en una canción o en siguiente/anterior era una petición propia a
  // /me/player sin esperar a la anterior: llegaban desordenadas, se pisaban en
  // librespot y, con un 429, los reintentos apilados dejaban el audio mudo.

  /// Generación de la última orden de «reproducir esto»: solo la más reciente
  /// llega a Spotify; las que se quedaron esperando se descartan.
  int _generacionPlay = 0;
  Future<void>? _playEnCurso;

  /// Saltos (siguiente = +1, anterior = −1) pulsados mientras otro salto
  /// estaba en vuelo. Se envían después, uno a uno y con tope.
  int _saltosPendientes = 0;
  Future<void>? _saltoEnCurso;
  static const int maxSaltosEncadenados = 4;

  /// Pista para la que ya se intentó despertar el audio atascado.
  String? _recuperacionIntentadaPara;

  /// Ejecuta [accion] cuando termina la orden de reproducción anterior, y solo
  /// si nadie ha pedido otra cosa mientras tanto («el último gana»). La
  /// primera orden sale al instante: un clic suelto no espera nada.
  Future<void> _ultimoGana(Future<void> Function() accion) async {
    final mia = ++_generacionPlay;
    while (_playEnCurso != null) {
      try {
        await _playEnCurso;
      } catch (_) {
        // El error ya se ha mostrado en su propia orden.
      }
      if (mia != _generacionPlay || _disposed) return;
    }
    if (mia != _generacionPlay || _disposed) return;
    final tarea = accion();
    _playEnCurso = tarea;
    try {
      await tarea;
    } finally {
      if (identical(_playEnCurso, tarea)) _playEnCurso = null;
    }
  }

  /// `true` si hay órdenes de reproducción en vuelo o pendientes.
  @visibleForTesting
  bool get hayOrdenesEnCurso => _playEnCurso != null || _saltoEnCurso != null;

  /// Serializa siguiente/anterior: si ya hay un salto en vuelo, el nuevo se
  /// acumula (siguiente y anterior se compensan) y se envía al terminar.
  Future<void> _saltoSerializado(int direccion) {
    final enCurso = _saltoEnCurso;
    if (enCurso != null) {
      _saltosPendientes = (_saltosPendientes + direccion).clamp(
        -maxSaltosEncadenados,
        maxSaltosEncadenados,
      );
      return enCurso;
    }
    final tarea = _ejecutarSaltos(direccion);
    _saltoEnCurso = tarea;
    return tarea.whenComplete(() {
      if (identical(_saltoEnCurso, tarea)) _saltoEnCurso = null;
    });
  }

  Future<void> _ejecutarSaltos(int primera) async {
    _saltosPendientes = 0;
    try {
      await (primera > 0 ? _nextAhora() : _previousAhora());
      while (_saltosPendientes != 0 && !_disposed && !enModoFallback) {
        // Spotify ha pedido frenar: los saltos acumulados ya no tienen sentido.
        if (api.frenoCortoDe('/me/player') != null ||
            api.esperaDe('/me/player') != null) {
          break;
        }
        final dir = _saltosPendientes.sign;
        _saltosPendientes -= dir;
        await (dir > 0 ? _nextAhora() : _previousAhora());
      }
    } finally {
      _saltosPendientes = 0;
    }
  }

  void _fijarPosicion(int ms) {
    _lastSyncedProgress = ms;
    _ultimoAnclajeMs = _relojDePosicion.elapsedMilliseconds;
    progressMs.value = ms;
  }

  void _congelarHastaConfirmar(int ms, {String? pistaAnterior}) {
    _esperandoConfirmacionReloj = true;
    _posicionCongeladaMs = ms < 0 ? 0 : ms;
    _inicioEsperaRelojMs = _relojDePosicion.elapsedMilliseconds;
    _ultimoProgresoEnEsperaMs = null;
    _pistaAnteriorAlSalto = pistaAnterior;
    _fijarPosicion(_posicionCongeladaMs);
  }

  void _liberarConfirmacionReloj() {
    _esperandoConfirmacionReloj = false;
    _ultimoProgresoEnEsperaMs = null;
    _pistaAnteriorAlSalto = null;
    _indiceRafagaSondeo = _rafagaConfirmacion.length;
  }

  void _programarRafagaSondeos() {
    _indiceRafagaSondeo = 0;
    _schedulePoll(_rafagaConfirmacion.first);
  }

  void restaurar(UltimaReproduccion ultima) {
    if (state.track != null) return;
    _porRetomar = ultima;
    _lastContextUri = ultima.contextUri;
    _lastUris = ultima.uris;
    state = Playback(
      track: ultima.track,
      isPlaying: false,
      progressMs: ultima.posicionMs,
      deviceId: null,
      deviceName: null,
      volumePercent: state.volumePercent,
      shuffle: false,
      repeat: 'off',
      contextUri: ultima.contextUri,
    );
    currentUri.value = ultima.track.uri;
    _fijarPosicion(ultima.posicionMs);
    _actualizarTickTimer();
    notifyListeners();
    if (enModoFallback) {
      unawaited(
        _fallbackBackend!.seedAndResume(
          track: ultima.track,
          positionMs: ultima.posicionMs,
          contextUri: ultima.contextUri,
          autoPlay: false,
          volume: config.initialVolume,
        ),
      );
    }
  }

  /// Suena por este equipo y no por otro dispositivo de Spotify Connect.
  bool get suenaAqui =>
      state.isPlaying &&
      (usaMotorYouTube ||
          state.deviceId == null ||
          state.deviceId == ourDeviceId);

  /// De 0 a 1: multiplica el volumen del audio, no el que se enseña.
  double _ganancia = 1;
  int _turnoFundido = 0;

  /// Lleva la música hasta [a] poco a poco. Manda el último que se pide.
  Future<void> fundir({required double a, required Duration en}) async {
    final turno = ++_turnoFundido;
    // El oído no nota igual un cambio a volumen alto que a volumen bajo.
    final desde = sqrt(_ganancia);
    final hasta = sqrt(a);
    final reloj = Stopwatch()..start();
    while (!_disposed && turno == _turnoFundido) {
      final t = min(1.0, reloj.elapsedMicroseconds / en.inMicroseconds);
      final paso = desde + (hasta - desde) * t;
      await _ponerGanancia(t >= 1 ? a : paso * paso);
      if (t >= 1) break;
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
  }

  Future<void> _ponerGanancia(double valor) async {
    _ganancia = valor;
    if (_fallbackBackend case final MotorConFundido motor) {
      motor.ganancia = valor;
    }
    if (isPremium && !usaMotorYouTube) {
      await _volumenLocal.aplicar(_conGanancia(muteado ? 0 : volumeShown));
    }
  }

  int _conGanancia(int percent) => (percent * _ganancia).round();

  /// Tras actualizar: sigue con lo que sonaba, desde cero y subiendo.
  Future<void> retomarConFundido(
    UltimaReproduccion ultima, {
    Duration en = const Duration(milliseconds: 2400),
  }) async {
    if (_disposed || state.isPlaying || state.track?.uri != ultima.track.uri) {
      return;
    }
    await _ponerGanancia(0);
    try {
      if (enModoFallback) {
        final uris = ultima.uris;
        if ((ultima.contextUri ?? '').isEmpty &&
            uris != null &&
            uris.length > 1) {
          await _fallbackBackend!.playLista(
            uris,
            posicionMs: ultima.posicionMs,
          );
        } else {
          await _fallbackBackend!.seedAndResume(
            track: ultima.track,
            positionMs: ultima.posicionMs,
            contextUri: ultima.contextUri,
            autoPlay: true,
            volume: config.initialVolume,
          );
        }
      } else {
        await togglePlay();
      }
      // Si subiese antes de que se oiga, empezaría ya a medio volumen.
      final espera = Stopwatch()..start();
      while (!_disposed &&
          state.isPlaying &&
          !_seOye(ultima.posicionMs) &&
          espera.elapsed < const Duration(seconds: 5)) {
        // Windows abre cada salida nueva con el volumen que recuerda.
        await _ponerGanancia(0);
        await Future<void>.delayed(const Duration(milliseconds: 60));
      }
    } finally {
      await fundir(a: 1, en: en);
      if (!_disposed && isPremium && !usaMotorYouTube) reaplicarVolumen();
    }
  }

  bool _seOye(int desdeMs) => usaMotorYouTube
      ? _lastSyncedProgress > desdeMs
      : !_esperandoConfirmacionReloj;

  bool _sitioCedido = false;

  /// Otra ventana de NeoFy lleva ya la reproducción: esta deja de preguntar.
  void cederSitio() {
    _sitioCedido = true;
    _pollTimer?.cancel();
    _tickTimer?.cancel();
    _tickTimer = null;
    _reintentoVolumen?.cancel();
  }

  UltimaReproduccion? paraRecordar() {
    final t = state.track;
    if (t == null || t.uri.isEmpty) return _porRetomar;
    return UltimaReproduccion(
      track: t,
      posicionMs: progressMs.value,
      contextUri: contextUri,
      uris: UltimaReproduccion.colaDesde(_lastUris, t.uri),
    );
  }

  Future<void> _retomarGuardada(UltimaReproduccion ultima) async {
    _revisionPosicion++;
    if (ourDeviceId == null) await resolveDevice();

    state = state.copyWith(isPlaying: true);
    _congelarHastaConfirmar(ultima.posicionMs);
    _actualizarTickTimer();
    notifyListeners();

    final cola = ultima.uris;
    final ok = await _withDevice(
      () => ultima.contextUri == null
          ? _reproducirUris(
              cola != null && cola.isNotEmpty ? cola : [ultima.track.uri],
              posicionMs: ultima.posicionMs,
            )
          : api.play(
              deviceId: ourDeviceId,
              contextUri: ultima.contextUri,
              offsetUri: ultima.track.uri,
              positionMs: ultima.posicionMs,
            ),
      usarRafaga: true,
    );

    if (ok) {
      _porRetomar = null;
    } else {
      _liberarConfirmacionReloj();
      state = state.copyWith(isPlaying: false);
      _actualizarTickTimer();
      notifyListeners();
    }
  }

  void _actualizarTickTimer() {
    final debeCorrer = !_disposed &&
        _windowVisible &&
        puedeReproducir &&
        state.isPlaying &&
        state.track != null;
    if (debeCorrer) {
      _tickTimer ??=
          Timer.periodic(const Duration(milliseconds: 500), (_) => _tick());
    } else {
      _tickTimer?.cancel();
      _tickTimer = null;
    }
    _seguirProgreso();
  }

  static bool _mismoEstadoVisible(Playback a, Playback b) =>
      a.track?.uri == b.track?.uri &&
      a.track?.name == b.track?.name &&
      a.track?.artists == b.track?.artists &&
      a.track?.artSmall == b.track?.artSmall &&
      a.track?.artMedium == b.track?.artMedium &&
      a.track?.durationMs == b.track?.durationMs &&
      a.isPlaying == b.isPlaying &&
      a.deviceId == b.deviceId &&
      a.volumePercent == b.volumePercent &&
      a.shuffle == b.shuffle &&
      a.repeat == b.repeat &&
      a.contextUri == b.contextUri &&
      a.canSkipNext == b.canSkipNext &&
      a.canSkipPrevious == b.canSkipPrevious;

  void start() {
    if (!isPremium) return;
    _actualizarTickTimer();
    _schedulePoll(const Duration(milliseconds: 200));
    _aplicarVolumenAlAudio(volumeShown);
  }

  void setWindowVisible(bool visible) {
    if (_windowVisible == visible) return;
    _windowVisible = visible;
    _actualizarTickTimer();
    if (visible) {
      if (puedeReproducir && state.isPlaying && state.track != null) {
        progressMs.value = posicionActualMs;
      }
      if (isPremium) _schedulePoll(Duration.zero);
    }
  }

  Duration get _pollInterval {
    final espera = api.esperaDe('/me/player');
    if (espera != null) {
      return espera < const Duration(minutes: 1)
          ? espera + const Duration(seconds: 2)
          : const Duration(minutes: 1);
    }
    if (!_windowVisible) return const Duration(seconds: 30);
    if (!state.isPlaying) return const Duration(seconds: 5);
    return const Duration(seconds: 3);
  }

  void _schedulePoll(Duration d) {
    if (_disposed || _sitioCedido || !isPremium || _episodioEnYouTube) return;
    _pollTimer?.cancel();
    _pollTimer = Timer(d, _poll);
  }

  Future<void> _poll() async {
    if (!isPremium) {
      _pollTimer?.cancel();
      _actualizarTickTimer();
      return;
    }
    if (_polling || _disposed || _episodioEnYouTube) return;
    _polling = true;
    final revision = _revisionPosicion;
    try {
      final pb = await api.playbackState();
      if (_disposed || revision != _revisionPosicion) return;
      var next = pb ?? Playback.empty;

      if (next.track == null) {
        if (state.track != null) {
          _porRetomar = paraRecordar();
          if (state.isPlaying) {
            final posicion = posicionActualMs;
            state = state.copyWith(isPlaying: false);
            _fijarPosicion(posicion);
            _actualizarTickTimer();
            notifyListeners();
          }
        }
        lastError = null;
        return;
      }
      _porRetomar = null;

      if (next.track?.uri != state.track?.uri) {
        if (_colaLocalActiva &&
            !_avanzandoColaLocal &&
            _lastUris != null &&
            _indiceColaLocal < _lastUris!.length) {
          final esperada = _lastUris![_indiceColaLocal];
          final contextoCambioExterno =
              _albumDeRespaldoActual != null &&
              next.contextUri != null &&
              next.contextUri != _albumDeRespaldoActual;
          if (contextoCambioExterno) {
            _colaLocalActiva = false;
            _albumDeRespaldoActual = null;
          } else if (state.track?.uri == esperada &&
              next.track?.uri != null &&
              next.track!.uri != esperada &&
              next.progressMs < 15000) {
            // La pista de la lista terminó y Spotify pasó a la siguiente del
            // álbum de respaldo: interceptamos y avanzamos en nuestra lista.
            unawaited(_avanzarColaLocalAutomatico());
            return;
          }
        }
        _pendingSeekMs = null;
        _yaCorregiArranque = false;
      }

      next = _conservarVolumenPendiente(next);

      final anterior = state;
      final localAntes = posicionActualMs;
      final teniaAnclaje = _ultimoAnclajeMs != null;
      final habiaPendingSeek = _pendingSeekMs != null;
      final esperandoAntes = _esperandoConfirmacionReloj;
      final esperandoMs = esperandoAntes
          ? _relojDePosicion.elapsedMilliseconds - _inicioEsperaRelojMs
          : 0;

      if (esperandoAntes) {
        if (_pistaAnteriorAlSalto != null &&
            next.track?.uri == _pistaAnteriorAlSalto &&
            esperandoMs < 1800) {
          lastError = null;
          return;
        }
        if (_pistaAnteriorAlSalto == null &&
            !habiaPendingSeek &&
            anterior.isPlaying &&
            !next.isPlaying &&
            esperandoMs < 1500) {
          lastError = null;
          return;
        }
      }

      final aceptarProgreso = _aceptarProgresoDelServidor(next);

      if (esperandoAntes && aceptarProgreso) {
        final pistaCambio = _pistaAnteriorAlSalto != null &&
            next.track?.uri != _pistaAnteriorAlSalto;
        final avanzo = next.progressMs > _posicionCongeladaMs ||
            (_ultimoProgresoEnEsperaMs != null &&
                next.progressMs > _ultimoProgresoEnEsperaMs!);
        final confirmado = !next.isPlaying ||
            avanzo ||
            (pistaCambio && next.progressMs > 0) ||
            esperandoMs >= _limiteEsperaConfirmacionMs;
        final atascado = next.isPlaying &&
            !avanzo &&
            esperandoMs >= _limiteEsperaConfirmacionMs;
        if (atascado) _despertarAudioAtascado(next);
        if (confirmado) {
          _liberarConfirmacionReloj();
        } else {
          _ultimoProgresoEnEsperaMs = next.progressMs;
        }
      }

      if (next.contextUri != null) _lastContextUri = next.contextUri;

      final errorAntes = lastError;
      state = next;
      if (aceptarProgreso && !_esperandoConfirmacionReloj) {
        final cambioExplicito =
            !teniaAnclaje || habiaPendingSeek || esperandoAntes;
        final posicionFinal = reconciliarPosicionSondeoMs(
          localMs: localAntes,
          servidorMs: next.progressMs,
          mismaPista: anterior.track?.uri == next.track?.uri,
          estabaSonando: anterior.isPlaying,
          estaSonando: next.isPlaying,
          cambioExplicito: cambioExplicito,
          duracionMs: next.track?.durationMs ?? 0,
        );
        _fijarPosicion(posicionFinal);
      }
      currentUri.value = next.track?.uri;
      if (next.track?.uri case final u? when u.isNotEmpty) {
        _colaManual.remove(u);
      }
      lastError = null;
      _actualizarTickTimer();
      if (!_mismoEstadoVisible(anterior, next) ||
          errorAntes != null ||
          esperandoAntes != _esperandoConfirmacionReloj) {
        notifyListeners();
      }
    } on ApiException catch (e) {
      if (_disposed || !isPremium || revision != _revisionPosicion) return;
      if (e.isPremiumRequired && _fallbackBackend != null) {
        unawaited(
          activarModoFallback(
            motivo:
                'Tu suscripción Premium ha finalizado · Reproduciendo en modo Free',
            autoPlay: state.isPlaying,
          ),
        );
      } else {
        lastError = '$e';
        notifyListeners();
      }
    } catch (e) {
      if (!_disposed && revision == _revisionPosicion) {
        lastError = '$e';
        notifyListeners();
      }
    } finally {
      _polling = false;
      final Duration siguienteEspera;
      if (revision != _revisionPosicion) {
        siguienteEspera = const Duration(milliseconds: 300);
      } else if (_esperandoConfirmacionReloj &&
          _indiceRafagaSondeo + 1 < _rafagaConfirmacion.length) {
        _indiceRafagaSondeo++;
        siguienteEspera = _rafagaConfirmacion[_indiceRafagaSondeo];
      } else {
        siguienteEspera = _pollInterval;
      }
      _schedulePoll(siguienteEspera);
    }
  }

  /// Spotify dice que suena pero la posición no avanza tras un cambio de
  /// canción: librespot se ha quedado sin audio (típico tras varios saltos
  /// seguidos). Un seek a la posición actual le obliga a reabrir el stream.
  /// Se intenta una sola vez por pista para no entrar en bucle.
  void _despertarAudioAtascado(Playback next) {
    final uri = next.track?.uri;
    if (uri == null || uri.isEmpty || _recuperacionIntentadaPara == uri) return;
    if (_playEnCurso != null || _saltoEnCurso != null) return;
    _recuperacionIntentadaPara = uri;
    unawaited(
      api.seek(next.progressMs).then((_) {}, onError: (Object _) {}),
    );
  }

  Playback _conservarVolumenPendiente(Playback next) {
    final pedido = _pendingVolume;
    if (pedido == null) return next;
    final caducado = DateTime.now().difference(_pendingVolumeAt) > _ventanaPendiente;
    if (caducado || next.volumePercent == pedido) {
      _pendingVolume = null;
      return next;
    }
    return next.copyWith(volumePercent: pedido);
  }

  bool _aceptarProgresoDelServidor(Playback next) {
    if (_esRearranqueEspurio(next)) {
      final ms = _progresoLocalDe(next);
      if (next.track?.uri != state.track?.uri) {
        _fijarPosicion(ms);
      }
      if (!_yaCorregiArranque) {
        _yaCorregiArranque = true;
        unawaited(seek(ms));
      }
      return false;
    }

    final objetivo = _pendingSeekMs;
    if (objetivo == null) return true;

    final desde = _relojDePosicion.elapsedMilliseconds - _inicioSaltoMs;
    if (desde > _ventanaPendiente.inMilliseconds) {
      _pendingSeekMs = null;
      return true;
    }
    final aceptable = next.isPlaying
        ? next.progressMs >= objetivo - 500 &&
            next.progressMs <= objetivo + desde + 750
        : (next.progressMs - objetivo).abs() < 750;
    if (aceptable) {
      _pendingSeekMs = null;
      return true;
    }
    return false;
  }

  int _progresoLocalDe(Playback next) {
    if (next.track?.uri == state.track?.uri) return posicionActualMs;
    if (next.track?.uri == _uriDeArranque && _arranqueLocal != null) {
      return DateTime.now().difference(_arranqueLocal!).inMilliseconds;
    }
    return 0;
  }

  bool _esRearranqueEspurio(Playback next) {
    if (_pendingSeekMs != null) return false;
    if (!next.isPlaying) return false;
    final uri = next.track?.uri;
    if (uri == null || uri.isEmpty) return false;

    final local = _progresoLocalDe(next);
    final duracion = next.track?.durationMs ?? 0;
    if (duracion > 0 && local > duracion - 2000) return false;
    return local >= 2000 && local <= 12000 && next.progressMs < 1500;
  }

  void _marcarArranque(String? uri, {int? offset}) {
    _revisionPosicion++;
    _uriDeArranque = uri;
    _offsetDeArranque = offset;
    _arranqueLocal = DateTime.now();
    _yaCorregiArranque = false;
  }

  void _tick() {
    if (!puedeReproducir || !state.isPlaying || state.track == null) return;
    progressMs.value = posicionActualMs;
  }

  Future<bool> resolveDevice({bool transfer = true}) async {
    if (!isPremium) return false;
    try {
      final list = await api.devices();
      if (_disposed || !isPremium) return false;
      final ours = list
          .where((d) => d.name == kDeviceName)
          .toList();
      if (ours.isEmpty) return false;
      ourDeviceId = ours.first.id;
      if (transfer && !ours.first.isActive) {
        await api.transfer(ourDeviceId!, play: false);
      }
      return !_disposed && isPremium;
    } catch (e) {
      if (_disposed || !isPremium) return false;
      lastError = '$e';
      notifyListeners();
      return false;
    }
  }

  void olvidarDispositivo() {
    ourDeviceId = null;
    notifyListeners();
  }

  ReproduccionEnCurso instantanea() => ReproduccionEnCurso(
        sonaba: state.isPlaying,
        posicionMs: posicionActualMs,
        trackUri: state.track?.uri,
        contextUri: contextUri,
      );

  Future<void> retomar(ReproduccionEnCurso antes) async {
    final device = ourDeviceId;
    if (!isPremium || device == null) return;
    _revisionPosicion++;
    try {
      await api.transfer(device, play: antes.sonaba);
      if (antes.sonaba) {
        await api.seek(antes.posicionMs);
        _pendingSeekMs = antes.posicionMs;
        _inicioSaltoMs = _relojDePosicion.elapsedMilliseconds;
      }
      state = state.copyWith(isPlaying: antes.sonaba);
      _fijarPosicion(antes.posicionMs);
      lastError = null;
      _actualizarTickTimer();
      notifyListeners();
    } catch (_) {
      await _arrancarDeNuevo(antes);
    }
    _schedulePoll(const Duration(milliseconds: 500));
  }

  Future<void> _arrancarDeNuevo(ReproduccionEnCurso antes) async {
    final uri = antes.trackUri;
    if (!antes.sonaba || uri == null) return;
    try {
      if (antes.contextUri == null) {
        await _reproducirUris(
          [uri],
          posicionMs: antes.posicionMs,
          destino: ourDeviceId,
        );
      } else {
        await api.play(
          deviceId: ourDeviceId,
          contextUri: antes.contextUri,
          offsetUri: uri,
          positionMs: antes.posicionMs,
        );
      }
      lastError = null;
    } catch (e) {
      lastError = 'No se pudo retomar la reproducción tras reiniciar el '
          'audio: $e';
    }
    notifyListeners();
  }

  bool _mandoDelUsuario = false;

  Future<void> ensurePausedAtStartup() async {
    if (!isPremium || _mandoDelUsuario) return;
    try {
      final pb = await api.playbackState();
      if (pb == null || !pb.isPlaying || _mandoDelUsuario || _disposed) return;
      final revision = ++_revisionPosicion;
      await api.pause();
      if (_disposed || revision != _revisionPosicion) return;
      state = pb.copyWith(isPlaying: false);
      _fijarPosicion(pb.progressMs);
      currentUri.value = pb.track?.uri;
      _actualizarTickTimer();
      notifyListeners();
    } catch (_) {
    }
  }

  Future<bool> _withDevice(
    Future<void> Function() action, {
    Future<bool> Function()? siProhibido,
    bool autoPlayEnFallback = true,
    bool usarRafaga = false,
  }) async {
    if (!isPremium) return false;
    try {
      await action();
    } on ApiException catch (e) {
      if (e.isDeviceNotFound) _dispositivoCaido = state.deviceId;
      if (e.isDeviceNotFound && await resolveDevice()) {
        try {
          await action();
          _dispositivoCaido = null;
        } catch (e2) {
          lastError = '$e2';
          notifyListeners();
          return false;
        }
      } else if (e.isPremiumRequired && _fallbackBackend != null) {
        await activarModoFallback(
          motivo:
              'Tu suscripción Premium ha finalizado · Reproduciendo en modo Free',
          autoPlay: autoPlayEnFallback,
        );
        return false;
      } else if (e.isForbidden && siProhibido != null && await siProhibido()) {
        return false;
      } else if (_episodioEnYouTube && e.message == avisoEpisodioRestringido) {
        // Ya lo está abriendo YouTube: no hay nada que avisar.
        return false;
      } else {
        lastError = e.message == avisoEpisodioRestringido
            ? e.message
            : e.isForbidden
            ? 'Spotify rechazó la acción: ${e.message}'
            : '$e';
        notifyListeners();
        return false;
      }
    } catch (e) {
      lastError = '$e';
      notifyListeners();
      return false;
    }
    if (usarRafaga) {
      _programarRafagaSondeos();
    } else {
      _schedulePoll(const Duration(milliseconds: 500));
    }
    return true;
  }

  Future<void> togglePlay() async {
    if (usaMotorYouTube) return _fallbackBackend!.togglePlay();
    if (!isPremium) return;
    _mandoDelUsuario = true;
    final guardada = _porRetomar;
    if (guardada != null && !state.isPlaying) return _retomarGuardada(guardada);
    if (!state.isPlaying && state.track == null && await _volverAlPrincipio()) {
      return;
    }

    await _cambiarPausaSpotify();
  }

  Future<void> pause() async {
    if (usaMotorYouTube) return _fallbackBackend!.pause();
    if (!isPremium) return;
    if (!state.isPlaying) return;
    await _cambiarPausaSpotify();
  }

  Future<void> _cambiarPausaSpotify() async {
    final sonaba = state.isPlaying;
    final posicion = posicionActualMs;
    final inicio = _relojDePosicion.elapsedMilliseconds;
    final pista = state.track?.uri;
    final revision = ++_revisionPosicion;
    state = state.copyWith(isPlaying: !sonaba);
    if (!sonaba) {
      _congelarHastaConfirmar(posicion);
    } else {
      _liberarConfirmacionReloj();
      _fijarPosicion(posicion);
    }
    _actualizarTickTimer();
    notifyListeners();
    final ok = await _withDevice(
      () => sonaba ? api.pause() : api.play(deviceId: _dispositivoActivo),
      autoPlayEnFallback: !sonaba,
      usarRafaga: !sonaba,
    );
    if (ok || _disposed || revision != _revisionPosicion ||
        state.track?.uri != pista) {
      return;
    }
    _liberarConfirmacionReloj();
    state = state.copyWith(isPlaying: sonaba);
    final delta = sonaba ? _relojDePosicion.elapsedMilliseconds - inicio : 0;
    _fijarPosicion((posicion + delta).clamp(0, state.track?.durationMs ?? posicion));
    _actualizarTickTimer();
    notifyListeners();
    _schedulePoll(Duration.zero);
  }

  Future<void> next() async {
    if (usaMotorYouTube) return _fallbackBackend!.next();
    if (!isPremium) return;
    return _saltoSerializado(1);
  }

  Future<void> _nextAhora() async {
    if (usaMotorYouTube) return _fallbackBackend!.next();
    if (!isPremium) return;
    _mandoDelUsuario = true;
    final guardada = _porRetomar;
    if (guardada != null) return _retomarGuardada(guardada);
    if (_colaLocalActiva && _lastUris != null && _lastUris!.isNotEmpty) {
      await _saltarEnColaLocal(1);
      return;
    }
    final sinSiguiente = !state.canSkipNext || state.track == null;
    if (sinSiguiente && await _volverAlPrincipio()) return;

    _revisionPosicion++;
    _congelarHastaConfirmar(0, pistaAnterior: state.track?.uri);
    notifyListeners();
    if (await _withDevice(
      api.next,
      siProhibido: _volverAlPrincipio,
      autoPlayEnFallback: false,
      usarRafaga: true,
    )) {
      await _reanudarTrasSaltar();
    } else if (enModoFallback) {
      await _fallbackBackend!.next();
    } else {
      _liberarConfirmacionReloj();
      notifyListeners();
    }
  }

  Future<void> previous() async {
    if (usaMotorYouTube) return _fallbackBackend!.previous();
    if (!isPremium) return;
    return _saltoSerializado(-1);
  }

  Future<void> _previousAhora() async {
    if (usaMotorYouTube) return _fallbackBackend!.previous();
    if (!isPremium) return;
    _mandoDelUsuario = true;
    final guardada = _porRetomar;
    if (guardada != null) return _retomarGuardada(guardada);
    if (_colaLocalActiva && _lastUris != null && _lastUris!.isNotEmpty) {
      if (progressMs.value > 3000) {
        await seek(0);
        return;
      }
      await _saltarEnColaLocal(-1);
      return;
    }
    if (progressMs.value > 3000 || !state.canSkipPrevious) {
      await seek(0);
      return;
    }
    _revisionPosicion++;
    _congelarHastaConfirmar(0, pistaAnterior: state.track?.uri);
    notifyListeners();
    if (await _withDevice(
      api.previous,
      autoPlayEnFallback: false,
      usarRafaga: true,
    )) {
      await _reanudarTrasSaltar();
    } else if (enModoFallback) {
      await _fallbackBackend!.previous();
    } else {
      _liberarConfirmacionReloj();
      notifyListeners();
    }
  }

  Future<void> _avanzarColaLocalAutomatico() async {
    if (_avanzandoColaLocal || !_colaLocalActiva) return;
    final uris = _lastUris;
    if (uris == null || uris.isEmpty) return;
    if (state.repeat == 'off' && _indiceColaLocal + 1 >= uris.length) {
      _colaLocalActiva = false;
      _albumDeRespaldoActual = null;
      await pause();
      return;
    }
    await _saltarEnColaLocal(1);
  }

  Future<void> _saltarEnColaLocal(int delta) async {
    final uris = _lastUris;
    if (uris == null || uris.isEmpty) return;
    _avanzandoColaLocal = true;
    try {
      final int siguiente;
      if (state.repeat == 'track') {
        siguiente = _indiceColaLocal.clamp(0, uris.length - 1);
      } else if (delta > 0) {
        siguiente = (_indiceColaLocal + delta) % uris.length;
      } else {
        siguiente = _indiceColaLocal > 0
            ? _indiceColaLocal - 1
            : (state.repeat == 'context' ? uris.length - 1 : 0);
      }
      _indiceColaLocal = siguiente;
      final cola = uris.sublist(siguiente);
      _marcarArranque(cola.first);
      _congelarHastaConfirmar(0, pistaAnterior: state.track?.uri);
      await _withDevice(() => _reproducirUris(cola), usarRafaga: true);
    } finally {
      _avanzandoColaLocal = false;
    }
  }

  Future<void> _reanudarTrasSaltar() async {
    if (state.isPlaying) return;
    state = state.copyWith(isPlaying: true);
    _actualizarTickTimer();
    _congelarHastaConfirmar(0, pistaAnterior: _pistaAnteriorAlSalto);
    notifyListeners();
    await _withDevice(
      () => api.play(deviceId: _dispositivoActivo),
      usarRafaga: true,
    );
  }

  Future<bool> _volverAlPrincipio() async {
    final ctx = contextUri;
    final uris = _lastUris;
    if (ctx == null && uris == null) return false;
    _revisionPosicion++;
    _congelarHastaConfirmar(0);
    await _withDevice(
      () => ctx != null
          ? api.play(
              deviceId: _dispositivoActivo,
              contextUri: ctx,
              offsetPosition: 0,
            )
          : _reproducirUris(uris!),
      usarRafaga: true,
    );
    return true;
  }

  void Function(int ms)? onSalto;

  Future<void> seek(int ms) async {
    if (usaMotorYouTube) {
      onSalto?.call(ms);
      if (state.track case final t? when t.isEpisode) {
        progreso?.anotar(t, ms, ficha: api.fichas.conocida(t.uri));
      }
      return _fallbackBackend!.seek(ms);
    }
    if (!isPremium) return;
    final guardada = _porRetomar;
    if (guardada != null) {
      _porRetomar = guardada.conPosicion(ms);
      state = state.copyWith(progressMs: ms);
      _fijarPosicion(ms);
      notifyListeners();
      return;
    }
    final revision = ++_revisionPosicion;
    final posicionPrevia = _lastSyncedProgress;
    final anclajePrevio = _ultimoAnclajeMs;
    _pendingSeekMs = ms;
    _inicioSaltoMs = _relojDePosicion.elapsedMilliseconds;
    if (state.track case final t? when t.isEpisode) {
      progreso?.anotar(t, ms, ficha: api.fichas.conocida(t.uri));
    }
    if (state.isPlaying) {
      _congelarHastaConfirmar(ms);
    } else {
      _liberarConfirmacionReloj();
      _fijarPosicion(ms);
    }
    onSalto?.call(ms);
    final ok = await _withDevice(
      () => api.seek(ms),
      usarRafaga: state.isPlaying,
    );
    if (!ok && !_disposed && revision == _revisionPosicion) {
      _pendingSeekMs = null;
      _liberarConfirmacionReloj();
      _lastSyncedProgress = posicionPrevia;
      _ultimoAnclajeMs = anclajePrevio;
      progressMs.value = state.isPlaying ? posicionActualMs : posicionPrevia;
      _schedulePoll(Duration.zero);
    }
  }

  bool get muteado => _volumenAntesDeMutear != null;

  int get volumeShown =>
      _volumenAntesDeMutear ?? state.volumePercent ?? config.initialVolume;

  void _aplicarVolumenAlAudio(int percent, {int intentos = 0}) {
    unawaited(_volumenLocal.aplicar(_conGanancia(percent)).then((ok) {
      if (ok || _disposed || intentos >= 8) return;
      _reintentoVolumen?.cancel();
      _reintentoVolumen = Timer(const Duration(milliseconds: 800), () {
        if (!_disposed) {
          _aplicarVolumenAlAudio(percent, intentos: intentos + 1);
        }
      });
    }));
  }

  /// librespot se ha pausado solo por falta de salida. El sondeo puede tardar
  /// hasta 30 s en verlo y, mientras, reproducir no haría nada.
  void marcarPausadoSinSalida() {
    if (_disposed || !isPremium || _episodioEnYouTube || !state.isPlaying) {
      return;
    }
    final posicion = posicionActualMs;
    state = state.copyWith(isPlaying: false);
    _liberarConfirmacionReloj();
    _fijarPosicion(posicion);
    _actualizarTickTimer();
    notifyListeners();
  }

  /// La salida se ha abierto de nuevo y el sistema puede haberla puesto al
  /// 100 %: se le devuelve el volumen que muestra NeoFy.
  void reaplicarVolumen() {
    if (_disposed || !isPremium) return;
    _aplicarVolumenAlAudio(muteado ? 0 : volumeShown);
  }

  /// Solo el audio, sin hablar con Spotify. El arrastre del slider lo usa
  /// para no disparar un PUT por cada pixel (eso acaba en 429).
  void previsualizarVolumen(int percent) {
    if (usaMotorYouTube) {
      final v = percent.clamp(0, 100);
      if (_volumenAntesDeMutear != null) _volumenAntesDeMutear = null;
      state = state.copyWith(volumePercent: v);
      _fallbackBackend!.previsualizarVolumen(v);
      return;
    }
    if (!isPremium) return;
    final v = percent.clamp(0, 100);
    if (_volumenAntesDeMutear != null) {
      _volumenAntesDeMutear = null;
    }
    state = state.copyWith(volumePercent: v);
    _aplicarVolumenAlAudio(v);
  }

  Future<void> alternarMute() async {
    if (usaMotorYouTube) {
      if (muteado) {
        final v = _volumenAntesDeMutear!;
        _volumenAntesDeMutear = null;
        await setVolume(v);
      } else {
        _volumenAntesDeMutear = volumeShown == 0 ? 50 : volumeShown;
        state = state.copyWith(volumePercent: 0);
        notifyListeners();
        await _fallbackBackend!.setVolume(0);
      }
      return;
    }
    if (!isPremium) return;
    if (muteado) {
      final v = _volumenAntesDeMutear!;
      _volumenAntesDeMutear = null;
      await setVolume(v);
      return;
    }
    _volumenAntesDeMutear = volumeShown == 0 ? 50 : volumeShown;
    notifyListeners();
    _aplicarVolumenAlAudio(0);
    _pendingVolume = 0;
    _pendingVolumeAt = DateTime.now();
    await _withDevice(() => api.setVolume(0, deviceId: _dispositivoActivo));
  }

  Future<void> setVolume(int percent) async {
    if (usaMotorYouTube) {
      _volumenAntesDeMutear = null;
      final v = percent.clamp(0, 100);
      state = state.copyWith(volumePercent: v);
      notifyListeners();
      await _fallbackBackend!.setVolume(v);
      return;
    }
    if (!isPremium) return;
    _volumenAntesDeMutear = null;
    final v = percent.clamp(0, 100);
    _pendingVolume = v;
    _pendingVolumeAt = DateTime.now();
    state = state.copyWith(volumePercent: v);
    notifyListeners();
    if (config.initialVolume != v) {
      config.initialVolume = v;
      unawaited(config.save());
    }
    _aplicarVolumenAlAudio(v);
    await _withDevice(() => api.setVolume(v, deviceId: _dispositivoActivo));
  }

  static List<int> calcularOffsetsEstratificados(
    int total, {
    Random? random,
    int tamanoVentana = 25,
  }) {
    if (total <= 0) return const [0, 0, 0];
    final maxOffset = (total - tamanoVentana).clamp(0, total);
    if (maxOffset == 0) return const [0, 0, 0];

    final rand = random ?? Random();

    final b0Min = 0;
    final b0Max = (maxOffset / 3).floor();

    final b1Min = (b0Max + 1).clamp(0, maxOffset);
    final b1Max = ((2 * maxOffset) / 3).floor().clamp(b1Min, maxOffset);

    final b2Min = (b1Max + 1).clamp(0, maxOffset);
    final b2Max = maxOffset;

    int randRango(int min, int max) {
      if (min >= max) return min;
      return min + rand.nextInt(max - min + 1);
    }

    return [
      randRango(b0Min, b0Max),
      randRango(b1Min, b1Max),
      randRango(b2Min, b2Max),
    ];
  }

  static const int kMaxPistasTopEnAleatorio = 10;

  static const double kProporcionConocidasModoInteligente = 0.60;

  bool _aleatorioInteligente = false;

  bool get esAleatorioInteligente => _aleatorioInteligente;

  ModoAleatorio get modoAleatorio {
    if (_aleatorioInteligente) return ModoAleatorio.inteligente;
    if (state.shuffle) return ModoAleatorio.estandar;
    return ModoAleatorio.apagado;
  }

  Future<void> ciclarModoAleatorio({LikedStore? likes, HomeStore? home}) async {
    if (usaMotorYouTube) {
      final activar = !state.shuffle;
      _aleatorioInteligente = false;
      await _fallbackBackend!.setShuffle(activar);
      return;
    }
    if (!isPremium) return;
    switch (modoAleatorio) {
      case ModoAleatorio.apagado:
        _aleatorioInteligente = false;
        state = state.copyWith(shuffle: true);
        notifyListeners();
        await _withDevice(() => api.setShuffle(true));
        break;

      case ModoAleatorio.estandar:
        state = state.copyWith(shuffle: false);
        _aleatorioInteligente = true;
        notifyListeners();
        await _withDevice(() => api.setShuffle(false));
        await activarAleatorioInteligente(likes: likes, home: home);
        break;

      case ModoAleatorio.inteligente:
        _aleatorioInteligente = false;
        state = state.copyWith(shuffle: false);
        notifyListeners();
        await _withDevice(() => api.setShuffle(false));
        break;
    }
  }

  Future<void> activarAleatorioInteligente({LikedStore? likes, HomeStore? home}) async {
    if (enModoFallback) {
      _aleatorioInteligente = false;
      await _fallbackBackend!.setShuffle(true);
      return;
    }
    if (!isPremium) return;
    try {
      final urisConocidas = <String>{};
      final pistasConocidas = <String>[];
      final pistasNuevas = <String>[];
      final urisRecientesExcluidas = <String>{};

      if (home != null && home.cargado) {
        for (final t in home.recientes) {
          if (t.uri.isNotEmpty) urisRecientesExcluidas.add(t.uri);
        }
      } else {
        try {
          final rec = await api.recentlyPlayed(limit: 20);
          for (final t in rec) {
            if (t.uri.isNotEmpty) urisRecientesExcluidas.add(t.uri);
          }
        } catch (_) {}
      }

      if (_lastUris != null && _lastUris!.isNotEmpty) {
        for (final u in _lastUris!) {
          if (u.isNotEmpty && !urisRecientesExcluidas.contains(u) && urisConocidas.add(u)) {
            pistasConocidas.add(u);
          }
        }
      }
      if (state.track?.uri != null && state.track!.uri.isNotEmpty) {
        urisConocidas.add(state.track!.uri);
      }

      if (likes != null && likes.bibliotecaCompleta && likes.biblioteca.isNotEmpty) {
        for (final t in likes.biblioteca) {
          if (t.uri.isNotEmpty && !urisRecientesExcluidas.contains(t.uri) && urisConocidas.add(t.uri)) {
            pistasConocidas.add(t.uri);
          }
        }
      } else if (likes != null && likes.tieneUrisDeBiblioteca) {
        for (final u in likes.urisGuardadas) {
          if (u.isNotEmpty && !urisRecientesExcluidas.contains(u) && urisConocidas.add(u)) {
            pistasConocidas.add(u);
          }
        }
      } else {
        try {
          final primerPagina = await api.savedTracks(limit: 1, offset: 0);
          final total = primerPagina.total ?? primerPagina.rawCount;
          if (total > 0) {
            final paginasGuardadas = <ApiPage<Track>>[];
            if (total <= 50) {
              paginasGuardadas.add(await api.savedTracks(limit: 50, offset: 0));
            } else {
              final offsets = calcularOffsetsEstratificados(total, tamanoVentana: 25);
              const paginaVacia = ApiPage<Track>(items: [], hasMore: false, rawCount: 0);
              paginasGuardadas.addAll(await Future.wait([
                api.savedTracks(limit: 25, offset: offsets[0]).catchError((_) => paginaVacia),
                api.savedTracks(limit: 25, offset: offsets[1]).catchError((_) => paginaVacia),
                api.savedTracks(limit: 25, offset: offsets[2]).catchError((_) => paginaVacia),
              ]));
            }
            for (final pag in paginasGuardadas) {
              for (final t in pag.items) {
                if (t.uri.isNotEmpty && !urisRecientesExcluidas.contains(t.uri) && urisConocidas.add(t.uri)) {
                  pistasConocidas.add(t.uri);
                }
              }
            }
          }
        } catch (_) {}
      }

      List<Track> topPistas = const [];
      if (home != null && home.cargado) {
        topPistas = home.masEscuchadas.take(kMaxPistasTopEnAleatorio).toList();
      } else {
        try {
          topPistas = await api.topTracks(limit: kMaxPistasTopEnAleatorio);
        } catch (_) {}
      }
      for (final t in topPistas) {
        if (t.uri.isNotEmpty && !urisRecientesExcluidas.contains(t.uri) && urisConocidas.add(t.uri)) {
          pistasConocidas.add(t.uri);
        }
      }

      List<Artist> artistasTop = const [];
      if (home != null && home.artistas.isNotEmpty) {
        artistasTop = home.artistas;
      } else {
        try {
          artistasTop = await api.topArtists(limit: 20);
        } catch (_) {}
      }

      if (artistasTop.isNotEmpty) {
        final artistasBase = artistasTop.take(8).toList();
        final listasPistasArtista = await Future.wait([
          for (final a in artistasBase)
            api
                .artistTopTracks(a.id, discosDeRespaldo: 1)
                .catchError((_) => const <Track>[]),
        ]);
        final vistasNuevas = <String>{};
        for (final lista in listasPistasArtista) {
          for (final t in lista) {
            if (t.uri.isEmpty || urisConocidas.contains(t.uri) || urisRecientesExcluidas.contains(t.uri)) continue;
            if (vistasNuevas.add(t.uri)) {
              pistasNuevas.add(t.uri);
            }
          }
        }
      }

      const totalObjetivo = 40;
      var cantidadConocidasObjetivo =
          (totalObjetivo * kProporcionConocidasModoInteligente).round();
      var cantidadNuevasObjetivo = totalObjetivo - cantidadConocidasObjetivo;

      final conocidasBarajadas = List<String>.from(pistasConocidas)..shuffle();
      final nuevasBarajadas = List<String>.from(pistasNuevas)..shuffle();

      if (nuevasBarajadas.length < cantidadNuevasObjetivo) {
        cantidadNuevasObjetivo = nuevasBarajadas.length;
        cantidadConocidasObjetivo = (totalObjetivo - cantidadNuevasObjetivo)
            .clamp(0, conocidasBarajadas.length);
      } else if (conocidasBarajadas.length < cantidadConocidasObjetivo) {
        cantidadConocidasObjetivo = conocidasBarajadas.length;
        cantidadNuevasObjetivo =
            (totalObjetivo - cantidadConocidasObjetivo).clamp(0, nuevasBarajadas.length);
      }

      final conocidasSeleccionadas =
          conocidasBarajadas.take(cantidadConocidasObjetivo).toList();
      final nuevasSeleccionadas =
          nuevasBarajadas.take(cantidadNuevasObjetivo).toList();

      final uriPistaActual = state.track?.uri;
      final colaFinal = <String>[];

      final int? posicionActualMs =
          (uriPistaActual != null && progressMs.value > 0) ? progressMs.value : null;

      if (uriPistaActual != null && uriPistaActual.isNotEmpty) {
        colaFinal.add(uriPistaActual);
        conocidasSeleccionadas.remove(uriPistaActual);
        nuevasSeleccionadas.remove(uriPistaActual);
      }

      int mcd(int a, int b) => b == 0 ? a : mcd(b, a % b);
      final numConocidas = (kProporcionConocidasModoInteligente * 10).round().clamp(1, 9);
      final numNuevas = 10 - numConocidas;
      final divisorComun = mcd(numConocidas, numNuevas);
      final pasoConocidas = numConocidas ~/ divisorComun;
      final pasoNuevas = numNuevas ~/ divisorComun;

      var i = 0, j = 0;
      while (i < conocidasSeleccionadas.length || j < nuevasSeleccionadas.length) {
        for (var k = 0; k < pasoConocidas && i < conocidasSeleccionadas.length; k++) {
          if (!colaFinal.contains(conocidasSeleccionadas[i])) {
            colaFinal.add(conocidasSeleccionadas[i]);
          }
          i++;
        }
        for (var k = 0; k < pasoNuevas && j < nuevasSeleccionadas.length; k++) {
          if (!colaFinal.contains(nuevasSeleccionadas[j])) {
            colaFinal.add(nuevasSeleccionadas[j]);
          }
          j++;
        }
      }

      if (colaFinal.isEmpty) {
        _aleatorioInteligente = false;
        notifyListeners();
        return;
      }

      await playLista(
        colaFinal,
        desde: 0,
        esInteligente: true,
        posicionMs: posicionActualMs,
      );
    } catch (_) {
      _aleatorioInteligente = false;
      notifyListeners();
    }
  }

  Future<void> cycleRepeat() async {
    if (usaMotorYouTube) return _fallbackBackend!.cycleRepeat();
    if (!isPremium) return;
    const order = ['off', 'context', 'track'];
    final next = order[(order.indexOf(state.repeat) + 1) % order.length];
    state = state.copyWith(repeat: next);
    notifyListeners();
    await _withDevice(() => api.setRepeat(next));
  }

  Future<void> playContext(
    String contextUri, {
    int? offset,
    String? offsetUri,
    Track? pista,
  }) async {
    if (pista != null) api.catalog.registrar(pista);
    if (enModoFallback) {
      return _fallbackBackend!.playContext(
        contextUri,
        offset: offset,
        offsetUri: offsetUri,
      );
    }
    if (!isPremium) return;
    _dejarYouTube();
    _mandoDelUsuario = true;
    _porRetomar = null;
    _colaLocalActiva = false;
    _albumDeRespaldoActual = null;
    _marcarArranque(offsetUri, offset: offset);
    _aleatorioInteligente = false;
    _lastContextUri = contextUri;
    _lastUris = null;
    var enviadoAConnect = false;
    await _ultimoGana(() async {
      enviadoAConnect = await _withDevice(
        () async {
          try {
            await api.play(
              deviceId: _dispositivoParaEmpezar,
              contextUri: contextUri,
              offsetPosition: offsetUri == null ? offset : null,
              offsetUri: offsetUri,
            );
          } on ApiException catch (e) {
            if (offsetUri == null ||
                offset == null ||
                (e.status != 400 && !e.isForbidden) ||
                e.isPremiumRequired) {
              rethrow;
            }
            await api.play(
              deviceId: _dispositivoParaEmpezar,
              contextUri: contextUri,
              offsetPosition: offset,
            );
          }
        },
        autoPlayEnFallback: false,
      );
    });
    if (enModoFallback && !enviadoAConnect) {
      await _fallbackBackend!.playContext(
        contextUri,
        offset: offset,
        offsetUri: offsetUri,
      );
    }
  }

  Future<void> playLista(
    List<String> uris, {
    int desde = 0,
    bool esInteligente = false,
    int? posicionMs,
    List<Track>? pistas,
  }) async {
    if (uris.isEmpty) return;
    if (pistas != null) api.catalog.registrarTodas(pistas);
    if (enModoFallback) {
      return _fallbackBackend!.playLista(
        uris,
        desde: desde,
        esInteligente: esInteligente,
        posicionMs: posicionMs,
        pistas: pistas,
      );
    }
    if (!isPremium) return;
    _dejarYouTube();
    _mandoDelUsuario = true;
    _porRetomar = null;
    _colaLocalActiva = false;
    _albumDeRespaldoActual = null;
    final inicio = desde.clamp(0, uris.length - 1);
    _indiceColaLocal = inicio;
    _marcarArranque(uris[inicio], offset: inicio);
    if (!esInteligente) {
      _aleatorioInteligente = false;
    }
    _lastContextUri = null;
    _lastUris = List.unmodifiable(uris);
    // Spotify solo admite offset con un contexto de álbum o playlist.
    // Para una cola de URIs, la primera de la petición es la que debe sonar.
    final cola = uris.sublist(inicio);
    var enviadoAConnect = false;
    await _ultimoGana(() async {
      enviadoAConnect = await _withDevice(
        () => _reproducirUris(cola, posicionMs: posicionMs),
        autoPlayEnFallback: false,
      );
    });
    if (enModoFallback && !enviadoAConnect) {
      await _fallbackBackend!.playLista(
        uris,
        desde: desde,
        esInteligente: esInteligente,
        posicionMs: posicionMs,
        pistas: pistas,
      );
    }
  }

  Future<void> playTrack(String uri, {Track? pista}) async {
    if (pista != null) api.catalog.registrar(pista);
    if (enModoFallback) return _fallbackBackend!.playTrack(uri, pista: pista);
    if (!isPremium) return;
    _dejarYouTube();
    _mandoDelUsuario = true;
    _porRetomar = null;
    _colaLocalActiva = false;
    _albumDeRespaldoActual = null;
    _marcarArranque(uri);
    _aleatorioInteligente = false;
    _lastContextUri = null;
    _lastUris = null;
    var enviadoAConnect = false;
    await _ultimoGana(() async {
      enviadoAConnect = await _withDevice(
        () => _reproducirUris([uri]),
        autoPlayEnFallback: false,
      );
    });
    if (enModoFallback && !enviadoAConnect) {
      await _fallbackBackend!.playTrack(uri, pista: pista);
    }
  }

  /// Reproduce un episodio desde el minuto en que se dejó. Con [programaUri]
  /// (la ficha del pódcast ya lo conoce) se envía como `context_uri` del
  /// programa con el episodio de `offset`, que es como lo hace la app oficial;
  /// sin él se prueba la URI suelta y, si Spotify responde «Restriction
  /// violated», se busca su programa y se reintenta con ese contexto.
  ///
  /// [orden] es la lista tal como se ve, para seguir con el que toca al
  /// acabar. [bloqueado] significa que Spotify ya ha dicho que no lo deja oír.
  Future<void> playEpisodio(
    Track episodio, {
    String? programaUri,
    List<Track>? orden,
    bool bloqueado = false,
  }) async {
    if (enModoFallback) {
      return _episodioEnMotor(episodio, programaUri: programaUri, orden: orden);
    }
    if (!isPremium) return;
    _mandoDelUsuario = true;
    api.catalog.registrar(episodio);
    final guardado = descargasDeEpisodios?.de(episodio.id) != null;
    if ((bloqueado || guardado) && _fallbackBackend != null) {
      return _pasarAYouTube(episodio, programaUri: programaUri, orden: orden);
    }
    _dejarYouTube();
    _porRetomar = null;
    _colaLocalActiva = false;
    _albumDeRespaldoActual = null;
    _marcarArranque(episodio.uri);
    _aleatorioInteligente = false;
    episodioRestringido.value = null;
    final programa = programaUri != null &&
            programaUri.startsWith('spotify:show:')
        ? programaUri
        : null;
    _lastContextUri = programa;
    _lastUris = null;
    final minuto = progreso?.reanudarEn(episodio) ?? 0;
    final posicion = minuto > 0 ? minuto : null;
    _ordenDeEpisodios = orden;
    await _ultimoGana(() => _withDevice(
      () async {
        if (programa != null) {
          try {
            await api.play(
              deviceId: _dispositivoParaEmpezar,
              contextUri: programa,
              offsetUri: episodio.uri,
              positionMs: posicion,
            );
            return;
          } on ApiException catch (e) {
            if (!e.isPlaybackRestriction) rethrow;
            // Algunos programas no aceptan offset por URI: se prueba la URI
            // suelta (y su propio respaldo) antes de rendirse.
          }
        }
        await _reproducirUris([episodio.uri], posicionMs: posicion);
      },
      autoPlayEnFallback: false,
    ));
  }

  List<Track>? _ordenDeEpisodios;

  Future<void> _episodioEnMotor(
    Track episodio, {
    String? programaUri,
    List<Track>? orden,
  }) async {
    final backend = _fallbackBackend!;
    final pedido = ++_pedidoDeEpisodio;
    String? programa = programaUri;
    programa ??= await api
        .programaDeEpisodio(episodio.uri)
        .timeout(const Duration(seconds: 3), onTimeout: () => null);
    if (_disposed || pedido != _pedidoDeEpisodio) return;
    final i = orden?.indexWhere((t) => t.uri == episodio.uri) ?? -1;
    if (i >= 0 && programa != null && backend is MotorDePodcasts) {
      return (backend as MotorDePodcasts).playPrograma(
        programaUri: programa,
        episodios: orden!,
        desde: i,
      );
    }
    await backend.seedAndResume(
      track: episodio,
      contextUri: programa,
      autoPlay: true,
      shuffle: state.shuffle,
      repeat: state.repeat,
    );
  }

  int _pedidoDeEpisodio = 0;

  /// Spotify no deja oír aquí el episodio: lo pone YouTube, sin salir de NeoFy.
  Future<void> _pasarAYouTube(
    Track episodio, {
    String? programaUri,
    List<Track>? orden,
  }) async {
    final sonaba = state.isPlaying && !_episodioEnYouTube;
    _revisionPosicion++;
    _generacionPlay++;
    _pollTimer?.cancel();
    _reintentoVolumen?.cancel();
    _liberarConfirmacionReloj();
    _pendingSeekMs = null;
    _porRetomar = null;
    _colaLocalActiva = false;
    _albumDeRespaldoActual = null;
    episodioRestringido.value = null;
    lastError = null;
    _episodioEnYouTube = true;
    _ponerRelevo(_devolverASpotify);
    alUsarYouTube?.call();
    // Lo anterior puede seguir sonando en Spotify por debajo del episodio.
    if (sonaba) {
      unawaited(api.pause().then<void>((_) {}, onError: (Object _) {}));
    }
    notifyListeners();
    await _episodioEnMotor(episodio, programaUri: programaUri, orden: orden);
  }

  /// Solo mientras suena un episodio con Premium: sin relevo el motor deja
  /// preparada la pista siguiente él solo.
  void _ponerRelevo(Future<bool> Function(Track, String?)? relevo) {
    if (_fallbackBackend case final MotorDePodcasts motor) {
      motor.relevo = relevo;
    }
  }

  void _dejarYouTube() {
    if (!_episodioEnYouTube) return;
    anotarProgreso();
    _ponerRelevo(null);
    _episodioEnYouTube = false;
    _pistaSinAudio = null;
    lastError = null;
    unawaited(_fallbackBackend!.detener());
  }

  /// Al acabar un episodio de YouTube con Premium, el siguiente se intenta
  /// primero en Spotify, que puede que sí lo permita.
  Future<bool> _devolverASpotify(Track siguiente, String? contexto) async {
    if (!_episodioEnYouTube || _disposed) return false;
    if (siguiente.isEpisode) {
      await playEpisodio(
        siguiente,
        programaUri: contexto,
        orden: _ordenDeEpisodios,
      );
    } else {
      await playTrack(siguiente.uri, pista: siguiente);
    }
    return true;
  }

  /// Mensaje claro cuando ni la URI suelta ni el programa funcionan.
  static const String avisoEpisodioRestringido =
      'Spotify no permite reproducir este episodio fuera de su app '
      '(suele pasar con episodios en vídeo o exclusivos). Ábrelo en Spotify.';

  static const _maxUrisPorEnvio = 500;

  Future<void> _reproducirUris(
    List<String> uris, {
    int? posicionMs,
    String? destino,
  }) async {
    final revision = _revisionPosicion;
    destino ??= _dispositivoParaEmpezar;
    try {
      // Una petición con miles de canciones puede rechazarse por su tamaño.
      await api.play(
        deviceId: destino,
        uris: uris.length > _maxUrisPorEnvio
            ? uris.sublist(0, _maxUrisPorEnvio)
            : uris,
        positionMs: posicionMs,
      );
      _colaLocalActiva = false;
      _albumDeRespaldoActual = null;
    } on ApiException catch (e) {
      if (!e.isPlaybackRestriction) rethrow;
      if (uris.first.startsWith('spotify:episode:')) {
        await _reproducirEpisodioEnPrograma(uris.first, e, revision, posicionMs);
        return;
      }
      if (!uris.first.startsWith('spotify:track:')) rethrow;
      if (_disposed || revision != _revisionPosicion) return;
      final contexto = await api.contextoDePista(uris.first);
      if (_disposed || revision != _revisionPosicion) return;
      if (contexto == null) rethrow;
      await api.play(
        deviceId: destino,
        contextUri: contexto.album,
        offsetUri: contexto.pista,
        positionMs: posicionMs,
      );
      if (_lastUris != null && _lastUris!.length > 1) {
        _colaLocalActiva = true;
        _albumDeRespaldoActual = contexto.album;
      }
    }
  }

  Future<void> _reproducirEpisodioEnPrograma(
    String episodio,
    ApiException original,
    int revision,
    int? posicionMs,
  ) async {
    if (_disposed || revision != _revisionPosicion) return;
    final programa = await api.programaDeEpisodio(episodio);
    if (_disposed || revision != _revisionPosicion) return;
    if (programa == null) {
      _marcarEpisodioRestringido(episodio);
      throw ApiException(original.status, avisoEpisodioRestringido);
    }
    try {
      await api.play(
        deviceId: _dispositivoParaEmpezar,
        contextUri: programa,
        offsetUri: episodio,
        positionMs: posicionMs,
      );
      _lastContextUri = programa;
      _lastUris = null;
      _colaLocalActiva = false;
      _albumDeRespaldoActual = null;
    } on ApiException catch (e) {
      if (!e.isPlaybackRestriction) rethrow;
      _marcarEpisodioRestringido(episodio);
      throw ApiException(e.status, avisoEpisodioRestringido);
    }
  }

  void _marcarEpisodioRestringido(String uri) {
    final episodio = api.catalog.buscarPorUri(uri);
    if (_fallbackBackend != null && conPodcasts && episodio != null) {
      unawaited(
        _pasarAYouTube(
          episodio,
          programaUri: _lastContextUri,
          orden: _ordenDeEpisodios,
        ),
      );
      return;
    }
    // Se pone a null antes para que dos fallos seguidos con el mismo episodio
    // vuelvan a avisar.
    episodioRestringido.value = null;
    episodioRestringido.value = uri;
  }

  Future<void> addToQueue(String uri, {Track? pista}) async {
    if (_disposed || uri.isEmpty || !puedeReproducir) return;
    if (usaMotorYouTube) return _fallbackBackend!.addToQueue(uri, pista: pista);
    if (!isPremium) return;
    await _withDevice(() => api.addToQueue(uri));
    if (enModoFallback) return _fallbackBackend!.addToQueue(uri, pista: pista);
    if (uri.isEmpty) return;
    _colaManual.add(uri);
    if (_colaManual.length > 100) {
      _colaManual.removeRange(0, _colaManual.length - 100);
    }
    notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _pollTimer?.cancel();
    _tickTimer?.cancel();
    _relojDeProgreso?.cancel();
    _reintentoVolumen?.cancel();
    _liberarConfirmacionReloj();
    _fallbackBackend?.dispose();
    elegirEpisodio.dispose();
    progressMs.dispose();
    currentUri.dispose();
    episodioRestringido.dispose();
    super.dispose();
  }
}
