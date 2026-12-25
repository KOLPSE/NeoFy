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

/// Contrato de reproducción desacoplado bajo [PlayerController].
abstract interface class PlaybackBackend {
  PlaybackMode get modo;

  AccesoYouTube? get accesoYouTube;

  /// Verdadero si la sesión de YouTube se usa dentro de NeoFy.
  bool get youtubeEnLaApp;

  /// Muestra la ventana de YouTube de NeoFy. Devuelve `false` si no se puede
  /// abrir en este equipo.
  Future<bool> abrirYouTube({bool iniciarSesion = false});

  Future<void> olvidarSesionYouTube();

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

  Future<void> detener();

  void dispose();
}
