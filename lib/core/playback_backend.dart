import 'acceso_youtube.dart';
import 'app_config.dart';
import 'models.dart';

/// Modo activo de reproducción de NeoFy.
enum PlaybackMode {
  spotifyConnect,
  fallback,
}

/// Callback para sincronizar el estado de reproducción local hacia
/// [PlayerController] y la interfaz.
typedef FallbackStateSink = void Function({
  Track? track,
  bool limpiarTrack,
  bool? isPlaying,
  int? progressMs,
  bool? shuffle,
  bool? smartShuffle,
  String? repeat,
  String? contextUri,
  bool limpiarContextUri,
  bool? canSkipNext,
  bool? canSkipPrevious,
  int? volume,
  List<Track>? queue,
});

/// Lo que un motor sabe hacer solo con los pódcasts.
abstract interface class MotorDePodcasts {
  /// Reproduce el programa en el orden en que se ve la lista.
  Future<void> playPrograma({
    required String programaUri,
    required List<Track> episodios,
    required int desde,
  });

  Future<void> fijarVelocidad(double velocidad);

  /// Con Premium, quien decide si el siguiente episodio vuelve a Spotify.
  /// Devuelve `true` si ya se encarga de él.
  abstract Future<bool> Function(Track siguiente, String? contexto)? relevo;
}

/// Motor que puede bajar y subir la música sin cambiar el volumen elegido.
abstract interface class MotorConFundido {
  /// De 0 a 1: multiplica el volumen.
  set ganancia(double valor);
}

/// Contrato de reproducción desacoplado bajo [PlayerController].
abstract interface class PlaybackBackend {
  PlaybackMode get modo;

  AccesoYouTube? get accesoYouTube;

  /// Hay una cuenta de YouTube guardada para el modo sin Premium.
  bool get sesionYouTubeActiva;

  /// Inicia sesión en una ventana de NeoFy y retoma la canción que la esperaba.
  Future<void> iniciarSesionYouTube();

  Future<void> cerrarSesionYouTube();

  List<Track> get upNextTracks;

  /// Diferencia de duración en ms entre el audio real reproducido y la pista
  /// original de Spotify (`real - spotify`).
  int get diferenciaDuracionMs;

  Future<void> playContext(
    String contextUri, {
    int? offset,
    String? offsetUri,
  });

  Future<void> playLista(
    List<String> uris, {
    int desde = 0,
    bool esInteligente = false,
    int? posicionMs,
    List<Track>? pistas,
  });

  Future<void> playTrack(String uri, {Track? pista});

  Future<void> togglePlay();

  Future<void> pause();

  Future<void> next();

  Future<void> previous();

  Future<void> seek(int positionMs);

  Future<void> setVolume(int percent);

  void previsualizarVolumen(int percent);

  Future<void> alternarMute();

  Future<void> cycleRepeat();

  Future<void> setShuffle(bool on, {bool smart = false});

  Future<void> addToQueue(String uri, {Track? pista});

  void limpiarColaManual();

  Future<void> updateTransitionConfig({
    required ModoTransicion modo,
    required int crossfadeSegundos,
  });

  Future<void> seedAndResume({
    Track? track,
    int positionMs = 0,
    String? contextUri,
    List<Track> queue = const <Track>[],
    bool autoPlay = false,
    bool shuffle = false,
    String repeat = 'off',
    int? volume,
  });

  /// Al acabar la canción se queda en pausa, sin mezclar ni sonar la siguiente.
  /// Vuelve a `false` cuando ya ha parado.
  abstract bool pararAlAcabar;

  Future<void> detener();

  void dispose();
}
