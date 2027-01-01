import 'dart:async';
import 'dart:io';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:neofy_core/novedades.dart';
import 'package:neofy_core/traspaso_cuentas.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:path/path.dart' as p;
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'core/ambito_linux.dart';
import 'core/app_config.dart';
import 'core/art_cache.dart';
import 'core/audio_con_sesion.dart';
import 'core/audio_device.dart';
import 'core/audio_fallback_sidecar.dart';
import 'core/audio_stream_resolver.dart';
import 'core/artistas_favoritos_store.dart';
import 'core/auth.dart';
import 'core/barra_de_tareas.dart';
import 'core/carga_visible.dart';
import 'core/carpetas_store.dart';
import 'core/certificados_tls.dart';
import 'core/descargas_free.dart';
import 'core/discord_rpc.dart';
import 'core/followed_playlists_store.dart';
import 'core/home_store.dart';
import 'core/idiomas_spotify.dart';
import 'core/letras_service.dart';
import 'core/librespot.dart';
import 'core/liked_store.dart';
import 'core/local_fallback_backend.dart';
import 'core/media_keys.dart';
import 'core/metadata_sidecar.dart';
import 'core/mpris.dart';
import 'core/player_state.dart';
import 'core/podcast_matcher.dart';
import 'core/podcasts.dart';
import 'core/precarga_pistas.dart';
import 'core/relevo_actualizacion.dart';
import 'core/resource_monitor.dart';
import 'core/servidor_sonido.dart';
import 'core/sesion_youtube.dart';
import 'core/settings.dart';
import 'core/smtc.dart';
import 'core/spotify_api.dart';
import 'core/spotify_web_auth.dart';
import 'core/tema_store.dart';
import 'core/track_matcher.dart';
import 'core/traductor.dart';
import 'core/ultima_reproduccion.dart';
import 'core/updater.dart';
import 'core/volumen_local.dart';
import 'ui/actualizacion/anfitrion_actualizacion.dart';
import 'ui/actualizacion/app_instalacion.dart';
import 'ui/actualizacion/ventana.dart';
import 'ui/atajos.dart';
import 'ui/conectar_movil.dart';
import 'ui/cristal.dart';
import 'ui/login_screen.dart';
import 'ui/shell.dart';
import 'ui/novedades_screen.dart';
import 'ui/version_audio.dart';

final _lockPort = kDebugMode && Platform.environment['NEOFY_DEBUG_INSTANCE'] == '1' ? 53331 : 53330;

/// Mientras está abierto, no puede arrancar otro NeoFy.
ServerSocket? _instancia;

Future<bool> _acquireSingleInstance({VoidCallback? alMostrar}) async {
  try {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, _lockPort);
    _instancia = server;
    server.listen((socket) {
      socket.drain<void>().catchError((_) {});
      windowManager.show();
      windowManager.focus();
      alMostrar?.call();
      socket.destroy();
    });
    return true;
  } catch (_) {
    try {
      final socket = await Socket.connect(InternetAddress.loopbackIPv4, _lockPort,
          timeout: const Duration(seconds: 2));
      socket.write('show');
      await socket.flush();
      socket.destroy();
    } catch (_) {}
    return false;
  }
}

VoidCallback? _onMostrarOtraInstancia;

Future<void> main(List<String> args) async {
  if (runWebViewTitleBarWidget(args)) return;
  WidgetsFlutterBinding.ensureInitialized();
  if (args.contains(kArgInstalacion)) {
    return abrirPantallaDeInstalacion(puertoNeoFy: _lockPort);
  }

  final relevo = args.contains(kArgTrasActualizar)
      ? await _tomarElRelevo()
      : null;

  if (!await _acquireSingleInstance(alMostrar: () => _onMostrarOtraInstancia?.call())) {
    exit(0);
  }

  await agruparProcesosEnLinux();
  await instalarCertificadosTls();

  final novedades = await Novedades.pendientes(
    directorio: appDataDir(), version: kVersion,
    archivosPrevios: const ['config.json', 'tokens.json'],
    leerNotas: () => rootBundle.loadString('RELEASE_NOTES.md'),
  );
  final config = await AppConfig.load();
  final enDebug =
      kDebugMode && Platform.environment['NEOFY_DEBUG_INSTANCE'] == '1';
  final esPreviewInicial =
      config.canalActualizacion == CanalActualizacion.preview ||
      kEsCompilacionPreview;
  modoPreview.value = esPreviewInicial;

  await windowManager.ensureInitialized();
  final titulo = nombreVentanaNeoFy(preview: esPreviewInicial, debug: enDebug);
  if (relevo == null) {
    final options = WindowOptions(
      size: Size(1000, 680),
      minimumSize: Size(820, 560),
      center: true,
      title: titulo,
    );
    await windowManager.waitUntilReadyToShow(options, () async {
      await windowManager.show();
      await windowManager.focus();
    });
  } else {
    // Justo encima de la ventana anterior, que sigue a la vista hasta que esta
    // tenga algo pintado.
    await windowManager.setTitle(titulo);
    await windowManager.setMinimumSize(const Size(820, 560));
    await colocarVentana(relevo.ventana);
    // Pase lo que pase, la ventana no se queda sin verse.
    Timer(const Duration(seconds: 6), () => velarVentana(false));
  }
  await windowManager.setPreventClose(true);

  final temas = TemaStore(config);
  await temas.cargar();
  // Más tarde: al abrir, la pantalla está leyendo justo esas carátulas.
  Timer(const Duration(seconds: 30), () => unawaited(ArtCache.prune()));
  if (Platform.isWindows) {
    // Recién actualizado, la ventana anterior aún se está cerrando.
    Timer(
      Duration(seconds: relevo == null ? 0 : 15),
      () => unawaited(
        limpiarActualizaciones(
          programa: Directory(p.dirname(Platform.resolvedExecutable)),
        ),
      ),
    );
  }

  runApp(
    SpotifyNativeApp(
      config: config,
      temas: temas,
      novedades: novedades,
      relevo: relevo,
    ),
  );
}

/// Prepara la ventana sin enseñarla y, si el NeoFy anterior sigue abierto,
/// espera a que termine de guardar. Hasta entonces no se puede leer la sesión ni
/// los ajustes.
Future<DatosDeRelevo?> _tomarElRelevo() async {
  final relevo = Relevo();
  final datos = await relevo.leer();
  if (datos == null) return null;
  quitarAnimacionesDeVentana(true);
  velarVentana(true);
  CargaVisible.encender();
  if (!datos.sigueAbierto) return datos;
  await relevo.avisar(relevo.nuevoEsperando);
  await Relevo.esperarA(relevo.cedido, const Duration(seconds: 20));
  return await relevo.leer() ?? datos;
}

class SpotifyNativeApp extends StatelessWidget {
  const SpotifyNativeApp({
    super.key,
    required this.config,
    required this.temas,
    this.novedades,
    this.relevo,
  });

  final Novedades? novedades;

  /// Solo al abrirse justo después de actualizar.
  final DatosDeRelevo? relevo;

  final AppConfig config;
  final TemaStore temas;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([temas, modoPreview]),
      builder: (context, _) => MaterialApp(
        title: nombreVentanaNeoFy(preview: modoPreview.value),
        debugShowCheckedModeBanner: false,
        theme: temas.themeDataClaro,
        darkTheme: temas.themeDataOscuro,
        themeMode: temas.modo,
        themeAnimationDuration: Duration.zero,
        builder: (context, hijo) => AnfitrionActualizacion(
          relevo: relevo,
          localeEfectivo: () => localeSpotifyEfectivo(config.idiomaPreferido),
          alVerse: () => unawaited(_mostrarTrasActualizar()),
          child: FondoDelTema(child: hijo ?? const SizedBox.shrink()),
        ),
        home: RootScreen(
          config: config,
          temas: temas,
          novedades: novedades,
          retomar: relevo?.sonaba ?? false,
        ),
      ),
    );
  }

  Future<void> _mostrarTrasActualizar() async {
    final minimizada = relevo?.minimizada ?? false;
    try {
      if (minimizada) {
        await windowManager.minimize();
      } else {
        await windowManager.show();
        if (relevo?.maximizada ?? false) await windowManager.maximize();
        // Hasta que no está pintada a su tamaño, se ve la ventana anterior.
        for (var i = 0; i < 3; i++) {
          await WidgetsBinding.instance.endOfFrame.timeout(
            const Duration(milliseconds: 300),
            onTimeout: () {},
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 60));
      }
    } finally {
      velarVentana(false);
      final r = Relevo();
      await r.avisar(r.neofyAbierto);
    }
    if (!minimizada && (relevo?.enfocada ?? true)) await windowManager.focus();
    Timer(
      const Duration(seconds: 2),
      () => quitarAnimacionesDeVentana(false),
    );
  }
}

class RootScreen extends StatefulWidget {
  const RootScreen({
    super.key,
    required this.config,
    required this.temas,
    this.novedades,
    this.retomar = false,
  });

  /// Sonaba música al actualizar: se sigue con ella.
  final bool retomar;

  final Novedades? novedades;

  final AppConfig config;
  final TemaStore temas;

  @override
  State<RootScreen> createState() => _RootScreenState();
}

class _RootScreenState extends State<RootScreen> with WindowListener, TrayListener {
  late Novedades? _novedades = widget.novedades;
  late final SpotifyAuth _auth = SpotifyAuth(widget.config);
  late final Settings _settings = Settings(widget.config)
    ..onCambioDeModo = _alCambiarDeModo
    ..onCambioDiscord = _alCambiarDiscord
    ..onCambioCanalActualizacion = _alCambiarCanalActualizacion
    ..onCambioTransiciones = () async {
      await _librespot.actualizarTransiciones();
      await _player.actualizarTransicionesFallback();
    }
    ..onCambioIdioma = () {
      _traductor.refrescar();
    };
  late final Traductor _traductor = Traductor(
    localeEfectivo: () => _settings.localeEfectivo,
  );
  late final LibrespotManager _librespot = LibrespotManager(widget.config);
  late final MetadataSidecar _sidecar = MetadataSidecar(
    localeEfectivo: () => localeSpotifyEfectivo(widget.config.idiomaPreferido),
    puedeArrancar: () =>
        _sessionStarted && _player.isPremium && _librespot.hasCredentials,
  );
  final AudioFallbackSidecar _audioFallbackSidecar = AudioFallbackSidecar();
  late final TrackMatcher _trackMatcher = TrackMatcher(
    cache: MatchCache(cacheDirResolver: cacheDir, directorioPreferencias: appDataDir),
    letraOriginal: LetrasService().texto,
    podcasts: PodcastMatcher(
      carpeta: cacheDir,
      ficha: (episodio) => _api.fichaDeEpisodio(episodio),
    ),
  );
  final ProgresoPodcasts _progreso = ProgresoPodcasts(carpeta: appDataDir);
  final SesionYouTube _sesionYouTube = SesionYouTube();
  final RegistroDeArranque _registroFree = RegistroDeArranque();
  late final AudioConSesion _audioConSesion = AudioConSesion(
    sesion: _sesionYouTube,
    anotar: _registroFree.anotar,
    visitorData: () => _streamResolver.obtenerVisitorData(),
  );
  late final AudioStreamResolver _streamResolver = AudioStreamResolver(
    conSesion: _audioConSesion.resolver,
    ytDlpResolverFn: AudioConSesion.anonimoConYtDlp,
    visitanteDeSesion: _audioConSesion.visitanteDeSesion,
    sesionValida: _audioConSesion.sesionValida,
    archivoCache: () => File(p.join(cacheDir().path, 'audio_direcciones.json')),
    anotar: _registroFree.anotar,
  );
  late final SpotifyApi _api = SpotifyApi(
    _auth,
    localeEfectivo: () => localeSpotifyEfectivo(widget.config.idiomaPreferido),
  );
  late final PlayerController _player = PlayerController(
    _api,
    widget.config,
    volumenLocal: VolumenLocal(pidReproductor: () => _librespot.pid),
  );
  late final DescargasFree _descargas = DescargasFree(
    buscar: (pista, {renovar = false}) async {
      final match = await _trackMatcher.resolveTrack(pista, verificar: true);
      if (match == null) return null;
      final stream =
          await _streamResolver.resolve(match.videoId, forceRefresh: renovar);
      return stream == null ? null : (match: match, stream: stream);
    },
  );
  late final LocalFallbackBackend _fallbackBackend = LocalFallbackBackend(
    api: _api,
    config: widget.config,
    catalog: _api.catalog,
    matcher: _trackMatcher,
    streamResolver: _streamResolver,
    sesion: _sesionYouTube,
    registro: _registroFree,
    descargas: _descargas,
    sidecar: _audioFallbackSidecar,
    onEstado: _player.aplicarEstadoFallback,
    onSinAudio: _player.fijarPistaSinAudio,
    onElegirEpisodio: _player.pedirElegirEpisodio,
    progreso: _progreso,
    onError: (msg) {
      _player.lastError = msg.isEmpty ? null : msg;
      _player.notificar();
    },
  );
  late final LikedStore _likes =
      LikedStore(api: _api, auth: _auth, onReauth: _reauth)
        ..cargarUrisDesdeDisco();
  late final FollowedPlaylistsStore _followed = FollowedPlaylistsStore(
    api: _api,
    auth: _auth,
    obtenerUserId: () => _player.currentUserId,
    onReauth: _reauth,
  );
  late final ArtistasFavoritosStore _favoritos = ArtistasFavoritosStore(
    api: _api,
    auth: _auth,
    onReauth: _reauth,
  );
  late final HomeStore _home = HomeStore(api: _api, auth: _auth);
  late final CarpetasStore _carpetas = CarpetasStore()..cargar();
  final UltimaReproduccionStore _memoria = UltimaReproduccionStore();

  late final ResourceMonitor _ram = ResourceMonitor(
    pidsDeSidecars: () => [
      _audioFallbackSidecar.pid ?? _librespot.pid,
      _sidecar.pid,
    ],
    pidsParaPodar: _procesosPodables,
    antesDePodar: _soltarLoQueSobra,
  );

  /// Procesos cuya memoria se puede devolver al sistema. El del audio queda
  /// fuera mientras suena: vaciar su working set cada 30 s (Modo
  /// rendimiento) o al minimizar obliga a recargar del disco los búferes y,
  /// en equipos justos de RAM o con el archivo de paginación tocado, se oye
  /// a tirones o se queda en silencio unos segundos.
  /// Al acercarse al tope se sueltan de verdad las portadas que no están en
  /// pantalla y el proceso de metadatos si no trabaja, no solo el working set.
  void _soltarLoQueSobra() {
    PaintingBinding.instance.imageCache.clear();
    unawaited(_sidecar.detenerSiInactivo(inmediato: true));
  }

  List<int?> _procesosPodables() => [
    if (!_player.state.isPlaying) _audioFallbackSidecar.pid ?? _librespot.pid,
    _sidecar.pid,
  ];

  late final DiscordRpc _discordRpc = DiscordRpc();
  late final Updater _updater = Updater(
    canalInicial: widget.config.canalActualizacion,
  );

  late final MediaKeys _mediaKeys = MediaKeys(
    onPlayPause: () => _mandoDeFuera('playPause', _alternar),
    onNext: () => _mandoDeFuera('next', _siguiente),
    onPrevious: () => _mandoDeFuera('previous', _anterior),
    onPause: () => _mandoDeFuera('pause', _pausar),
  );

  late final BarraDeTareas _barra = BarraDeTareas(
    alCrearse: () async {
      // Sin quitarlo antes, el icono se daría por puesto y no volvería a salir.
      try {
        await trayManager.destroy();
      } catch (_) {}
      await _setupTray();
    },
  );

  Future<void> _alternar() => _player.togglePlay();

  Future<void> _siguiente() => _player.next();

  Future<void> _anterior() => _player.previous();

  Future<void> _pausar() => _player.pause();

  Future<void> _saltarA(int ms) => _player.seek(ms);

  late final SmtcService _smtc = SmtcService(
    onPlayPause: () => _mandoDeFuera('playPause', _alternar),
    onPlay: () => _mandoDeFuera('play', _reproducirSiEstaParado),
    onPause: () => _mandoDeFuera('pause', _pausar),
    onNext: () => _mandoDeFuera('next', _siguiente),
    onPrevious: () => _mandoDeFuera('previous', _anterior),
    onSeek: (ms) => _mandoDeFuera('seek', () => _saltarA(ms)),
    estado: _estadoParaElSistema,
  );

  EstadoDelSistema _estadoParaElSistema() => EstadoDelSistema(
        track: _player.state.track,
        sonando: _player.state.isPlaying,
        posicionMs: _player.progressMs.value,
        puedeSaltar: _player.state.canSkipNext,
        puedeVolver: _player.state.canSkipPrevious,
        volumen: _player.state.volumePercent,
      );

  DateTime _ultimoMando = DateTime.fromMillisecondsSinceEpoch(0);
  String? _ultimoMandoQue;

  Future<void> _mandoDeFuera(String que, Future<void> Function() accion) async {
    final ahora = DateTime.now();
    if (que == _ultimoMandoQue &&
        ahora.difference(_ultimoMando) < const Duration(milliseconds: 250)) {
      return;
    }
    _ultimoMandoQue = que;
    _ultimoMando = ahora;
    await accion();
  }

  late final AudioDeviceWatcher _audio =
      AudioDeviceWatcher(
          onCambio: () => _reiniciarAudio(motivo: 'Windows cambió de altavoz'));

  late final MprisService _mpris = MprisService(
    onPlayPause: _alternar,
    onPlay: _reproducirSiEstaParado,
    onPause: _pausar,
    onNext: _siguiente,
    onPrevious: _anterior,
    onSeek: (us) => _saltarA(us ~/ 1000),
    onRaise: () {
      windowManager.show();
      windowManager.focus();
      _alVerse();
    },
    estado: _estadoParaElSistema,
  );

  bool _booting = true;
  bool _sessionStarted = false;
  int _generacionSesion = 0;
  bool _reiniciandoAudio = false;

  bool _ventanaVisible = true;
  bool _bibliotecaLiberada = false;
  Timer? _podaAlEsconder;
  Timer? _podaAlEsconderTardia;
  DateTime _ultimoReinicioDeAudio = DateTime.fromMillisecondsSinceEpoch(0);
  static const _pausaEntreReinicios = Duration(seconds: 20);
  Timer? _reinicioAplazado;

  @override
  void initState() {
    super.initState();
    _onMostrarOtraInstancia = () {
      if (mounted) _alVerse();
    };
    AnfitrionActualizacion.de(context)
      ?..reproduccion = (() => (
        sonando: _player.state.isPlaying,
        suenaAqui: _player.suenaAqui,
        sinPremium: _player.enModoFallback,
      ))
      ..ceder = _cederAlNuevo
      ..prestar = (() => (
        ceder: () => _cederAlNuevo(conservarSesion: true),
        token: _auth.accessToken,
        clientId: widget.config.clientId,
      ));
    windowManager.addListener(this);
    trayManager.addListener(this);
    _mediaKeys.start();
    _barra.start();
    unawaited(_mpris.start());
    _smtc.start();
    if (_settings.discordRpcEnabled && _settings.discordClientId.isNotEmpty) {
      _discordRpc.start(_settings.discordClientId);
    }
    _player.addListener(_avisarAlSistema);
    _player.onSalto = (ms) {
      _mpris.notificarSalto(ms * 1000);
      _smtc.notificarSalto(ms);
    };
    _audio.start();
    _player.progreso = _progreso;
    unawaited(_progreso.cargar());
    _player.alUsarYouTube = _prepararYouTube;
    _player.descargasFree = _descargas;
    unawaited(_descargas.cargar().then((_) => _player.notificar()));
    _player.conectarFallbackBackend(
      _fallbackBackend,
      onEntrarModoFallback: _alEntrarModoFallback,
    );
    _librespot.onCuentaSinPremium = (_) {
      if (!_sessionStarted || _player.enModoFallback) return;
      unawaited(
        _player.activarModoFallback(
          motivo: 'Spotify Connect requiere Premium. Se activó el modo Free.',
          autoPlay: false,
        ),
      );
    };
    _librespot.onClavesRechazadas = () {
      unawaited(
        _player.activarModoFallback(
          motivo:
              'Spotify no entrega el audio a tu cuenta · Reproduciendo con el motor alternativo',
          autoPlay: true,
        ),
      );
    };
    _librespot.onSalidaReabierta = _player.reaplicarVolumen;
    _librespot.onFalloDeAudio = (linea) {
      if (Platform.isLinux) {
        unawaited(_esperarServidorDeSonido());
        return;
      }
      unawaited(_reiniciarAudio(motivo: 'error en el log: $linea'));
    };
    _ram.start();
    unawaited(_updater.buscar());
    _aplicarTechoDeMemoria(_settings.performanceMode);
    unawaited(_setupTray());
    unawaited(_boot());
  }

  @override
  void dispose() {
    _onMostrarOtraInstancia = null;
    _podaAlEsconder?.cancel();
    _podaAlEsconderTardia?.cancel();
    _reinicioAplazado?.cancel();
    windowManager.removeListener(this);
    trayManager.removeListener(this);
    _mediaKeys.stop();
    _barra.stop();
    _player.removeListener(_avisarAlSistema);
    _player.onSalto = null;
    unawaited(_mpris.stop());
    unawaited(_smtc.stop());
    _audio.stop();
    _player.anotarProgreso();
    unawaited(_progreso.guardar());
    _player.dispose();
    _likes.dispose();
    _followed.dispose();
    _favoritos.dispose();
    _traductor.dispose();
    _home.dispose();
    _carpetas.dispose();
    _ram.dispose();
    _settings.dispose();
    _discordRpc.dispose();
    _updater.dispose();
    _librespot.dispose();
    _sidecar.dispose();
    _audioFallbackSidecar.dispose();
    _descargas.dispose();
    _trackMatcher.dispose();
    _streamResolver.dispose();
    _api.close();
    _auth.close();
    super.dispose();
  }

  DateTime _ultimoRecuerdo = DateTime.fromMillisecondsSinceEpoch(0);
  String? _uriRecordada;

  Future<void> _recordarReproduccion({bool forzar = false}) async {
    if (_soltando != null) return;
    final ultima = _player.paraRecordar();
    if (ultima == null) return;
    final ahora = DateTime.now();
    if (!forzar &&
        ultima.track.uri == _uriRecordada &&
        ahora.difference(_ultimoRecuerdo) < const Duration(seconds: 20)) {
      return;
    }
    _uriRecordada = ultima.track.uri;
    _ultimoRecuerdo = ahora;
    await _memoria.guardar(ultima);
  }

  void _avisarAlSistema() {
    unawaited(_recordarReproduccion());
    caratulaDeFondo.value =
        _player.state.track?.artMedium ?? _player.state.track?.artSmall;
    _mpris.notificarCambio();
    _smtc.notificarCambio();
    _discordRpc.actualizarActividad(
      track: _player.state.track,
      sonando: _player.state.isPlaying,
      progresoMs: _player.posicionActualMs,
      obtenerCola: _player.usaMotorYouTube || !_player.isPremium
          ? () async => _player.colaFallback
          : _api.queue,
    );
  }

  Future<void> _boot() async {
    await _auth.loadStored();
    if (_auth.isLoggedIn) {
      await _startSession();
    }
    if (!mounted) return;
    setState(() => _booting = false);
    AnfitrionActualizacion.de(context)?.interfazLista();
  }

  Future<void> _startSession({bool interactivo = false}) async {
    if (_sessionStarted) return;
    _sessionStarted = true;
    final generacion = ++_generacionSesion;
    _player.aplicarPerfilSpotify(
      _auth.isWebSession ? const {'product': 'free'} : const {},
    );

    // Preparar Free antes de mostrar la biblioteca. Si el perfil tarda,
    // inicializar el motor después podría interrumpir la primera canción.
    if (_auth.isWebSession) {
      await _player.activarModoFallback(autoPlay: false);
      if (!mounted || generacion != _generacionSesion) return;
    }
    unawaited(_favoritos.cargar());
    CargaVisible.empieza(_memoria);
    unawaited(
      _iniciarReproduccionSpotify(
        generacion,
        interactivo,
      ).whenComplete(() => CargaVisible.termina(_memoria)),
    );
  }

  late bool _retomar = widget.retomar;

  /// Recién actualizado, la música vuelve sola y poco a poco.
  void _retomarTrasActualizar(UltimaReproduccion? ultima) {
    if (!_retomar) return;
    _retomar = false;
    if (ultima != null) unawaited(_player.retomarConFundido(ultima));
  }

  void _alEntrarModoFallback() {
    unawaited(_sidecar.stop());
    unawaited(_librespot.stop());
    _prepararYouTube();
    prepararPista = (pista, {visible = false}) {
      if (_player.enModoFallback) {
        _fallbackBackend.prepararPista(pista, visible: visible);
      }
    };
  }

  /// También con Premium, cuando Spotify no deja oír un episodio.
  void _prepararYouTube() {
    _fallbackBackend.precalentar();
    unawaited(_audioConSesion.preparar().then((_) => _player.notificar()));
  }

  Future<void> _entrarEnFreeLimpio(UltimaReproduccion? ultima) async {
    unawaited(_sidecar.stop());
    unawaited(_librespot.stop());
    await _player.activarModoFallback(autoPlay: false);
    if (ultima != null) _player.restaurar(ultima);
    _retomarTrasActualizar(ultima);
  }

  Future<void> _iniciarReproduccionSpotify(int generacion, bool interactivo) async {
    // Una renovación fallida puede borrar el modo de la sesión guardada.
    final sesionFree = _auth.isWebSession;
    try {
      final perfil = await _api.perfilReproduccion();
      if (!mounted || generacion != _generacionSesion) return;
      _player.aplicarPerfilSpotify(perfil);
    } catch (_) {
      // Un fallo de perfil no determina la suscripción del usuario.
    }

    if (!mounted || generacion != _generacionSesion) return;
    if (!_auth.isLoggedIn) {
      setState(() => _sessionStarted = false);
      return;
    }

    final ultima = await _memoria.cargar();
    if (!mounted || generacion != _generacionSesion) return;

    if (sesionFree) {
      if (ultima != null) _player.restaurar(ultima);
      _retomarTrasActualizar(ultima);
      return;
    }
    if (_player.iniciarEnModoFree) {
      await _entrarEnFreeLimpio(ultima);
      return;
    }

    // Si falta product, solo una respuesta explícita de Connect confirma
    // que la cuenta no admite reproducción directa.
    if (!_player.premiumChecked) {
      var requierePremium = false;
      try {
        await _api.playbackState();
      } on ApiException catch (e) {
        requierePremium = e.isPremiumRequired;
      } catch (_) {}
      if (!mounted || generacion != _generacionSesion) return;
      if (requierePremium || !_player.isPremium) {
        await _entrarEnFreeLimpio(ultima);
        return;
      }
    }

    if (ultima != null) _player.restaurar(ultima);
    // El reproductor tarda más, pero la barra ya tiene su canción.
    CargaVisible.termina(_memoria);

    if (!_auth.isLoggedIn) return;
    await _librespot.start(interactivo: interactivo);
    if (!mounted || generacion != _generacionSesion) return;
    if (!_player.isPremium) {
      unawaited(_librespot.stop());
      return;
    }
    _player.start();
    await _waitForDevice(generacion);
    if (!mounted || generacion != _generacionSesion) return;
    _retomarTrasActualizar(ultima);
  }

  bool _esperandoSonido = false;
  DateTime _ultimaVueltaDelSonido = DateTime.fromMillisecondsSinceEpoch(0);

  /// En Linux librespot abre la salida cada vez que reproduce, así que
  /// reiniciarlo no aporta nada si PipeWire o PulseAudio se han caído: se avisa,
  /// se espera a que vuelvan y se sigue si estaba sonando.
  Future<void> _esperarServidorDeSonido() async {
    if (_esperandoSonido || !_sessionStarted || _player.usaMotorYouTube) return;
    _esperandoSonido = true;
    // Si acaba de volver y falla otra vez, el servidor contesta pero no
    // funciona: insistir solo repetiría el error cada pocos segundos.
    final seguir = _player.state.isPlaying &&
        DateTime.now().difference(_ultimaVueltaDelSonido) >
            _pausaEntreReinicios;
    _player.marcarPausadoSinSalida();
    try {
      for (var i = 0; i < 30; i++) {
        _player.lastError =
            'El servidor de sonido no responde. Inicia PipeWire o PulseAudio.';
        _player.notificar();
        await Future<void>.delayed(const Duration(seconds: 2));
        if (!mounted || _player.usaMotorYouTube) return;
        if (await servidorDeSonidoResponde() == false) continue;
        if (!mounted) return;
        _ultimaVueltaDelSonido = DateTime.now();
        _player.lastError = null;
        _player.notificar();
        if (seguir) await _reproducirSiEstaParado();
        return;
      }
    } finally {
      _esperandoSonido = false;
    }
  }

  Future<void> _reiniciarAudio({bool porElUsuario = false, String motivo = '?'}) async {
    if (!_sessionStarted || _reiniciandoAudio || !_player.puedeReproducir) {
      return;
    }
    if (_player.usaMotorYouTube) {
      _reiniciandoAudio = true;
      try {
        final track = _player.state.track;
        final pos = _player.posicionActualMs;
        final sonaba = _player.state.isPlaying;
        await _audioFallbackSidecar.stop();
        if (track != null) {
          await _fallbackBackend.seedAndResume(
            track: track,
            positionMs: pos,
            contextUri: _player.state.contextUri,
            autoPlay: sonaba,
            shuffle: _player.state.shuffle,
            repeat: _player.state.repeat,
            volume: _player.state.volumePercent,
          );
        }
      } finally {
        _reiniciandoAudio = false;
      }
      return;
    }
    if (!_player.isPremium || !_auth.isLoggedIn || _auth.isWebSession) return;
    debugPrint('Reiniciando el audio (motivo: $motivo)');
    final desde = DateTime.now().difference(_ultimoReinicioDeAudio);
    if (!porElUsuario && desde < _pausaEntreReinicios) {
      // Antes el segundo cambio de altavoz en menos de 20 s se ignoraba y el
      // audio seguía saliendo por el dispositivo viejo (o por ninguno). Ahora
      // se aplaza hasta que termina la pausa.
      _reinicioAplazado ??= Timer(_pausaEntreReinicios - desde, () {
        _reinicioAplazado = null;
        unawaited(_reiniciarAudio(motivo: '$motivo (aplazado)'));
      });
      return;
    }
    _reinicioAplazado?.cancel();
    _reinicioAplazado = null;

    _reiniciandoAudio = true;
    _ultimoReinicioDeAudio = DateTime.now();
    try {
      final antes = _player.instantanea();
      _player.olvidarDispositivo();
      await _librespot.reiniciar(interactivo: porElUsuario);
      // El identificador del equipo no cambia al reiniciar: hasta que el proceso
      // nuevo entra en la cuenta, Spotify puede listar todavía al anterior.
      final conectada = await _librespot.esperarSesion(const Duration(seconds: 20));
      if (!conectada) return;

      for (var i = 0; i < 20; i++) {
        if (!mounted || !_player.isPremium) return;
        if (await _player.resolveDevice(transfer: false)) {
          break;
        }
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      if (!mounted || !_player.isPremium) return;
      await _player.retomar(antes);
    } finally {
      _reiniciandoAudio = false;
    }
  }

  void _alCambiarDeModo(bool activo) {
    _aplicarTechoDeMemoria(activo);
    if (activo) {
      unawaited(_sidecar.stop());
      ResourceMonitor.devolverMemoriaAlSistema(_procesosPodables());
    }
  }

  void _alCambiarDiscord(bool activo, String clientId) {
    if (activo && clientId.isNotEmpty) {
      _discordRpc.start(clientId);
      _avisarAlSistema();
    } else {
      unawaited(_discordRpc.stop());
    }
  }

  void _alCambiarCanalActualizacion(CanalActualizacion canal) {
    unawaited(_actualizarTituloVentana());
    unawaited(_updater.cambiarCanal(canal));
  }

  Future<void> _actualizarTituloVentana() async {
    final enDebug =
        kDebugMode && Platform.environment['NEOFY_DEBUG_INSTANCE'] == '1';
    final titulo = nombreVentanaNeoFy(
      preview: _settings.enModoPreview,
      debug: enDebug,
    );
    try {
      await windowManager.setTitle(titulo);
    } catch (_) {}
    if (Platform.isWindows && _bandejaDisponible) {
      try {
        await trayManager.setToolTip(
          nombreVentanaNeoFy(preview: _settings.enModoPreview),
        );
      } catch (_) {}
    }
  }

  static const _techoRendimiento = 75 << 20;
  static const _techoNormal = 140 << 20; // para no pasar de 150 MB

  void _aplicarTechoDeMemoria(bool activo) {
    _ram.techoBytes = activo ? _techoRendimiento : _techoNormal;
    if (activo) {
      ResourceMonitor.devolverMemoriaAlSistema(_procesosPodables());
    }
  }

  Future<void> _waitForDevice(int generacion) async {
    for (var i = 0; i < 15; i++) {
      if (!mounted ||
          generacion != _generacionSesion ||
          !_player.isPremium) {
        return;
      }
      if (await _player.resolveDevice()) {
        if (!mounted ||
            generacion != _generacionSesion ||
            !_player.isPremium) {
          return;
        }
        await _player.ensurePausedAtStartup();
        return;
      }
      await Future<void>.delayed(const Duration(seconds: 2));
    }
  }

  Future<void> _reproducirSiEstaParado() async {
    if (_player.state.isPlaying) return;
    await _player.togglePlay();
  }

  Future<void> _onLoggedIn() async {
    _smtc.start();
    await _startSession(interactivo: true);
    if (mounted) setState(() {});
  }

  Future<void> _reauth() async {
    try {
      await (_auth.isWebSession || widget.config.clientId.isEmpty
          ? _auth.loginWithWeb()
          : _auth.login());
      unawaited(_favoritos.cargar(forzar: true));
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('No se pudo reautorizar: $e')));
      }
    }
  }

  Future<void> _conectarCatalogoWeb() async {
    try {
      await _auth.vincularSesionWebCatalogo();
      _api.limpiarCacheHomeWeb();
      if (widget.temas.preset == PresetDeInterfaz.reducido) {
        unawaited(_home.cargarRecientes(forzar: true));
      } else {
        unawaited(_home.cargar(forzar: true));
      }
      unawaited(_likes.cargarBiblioteca(forzar: true));
      unawaited(_favoritos.cargar(forzar: true));
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo conectar la sesión web: $e')),
        );
      }
    }
  }

  bool _bandejaDisponible = false;

  Future<void> _setupTray() async {
    try {
      final icon = _trayIconPath();
      if (icon == null) {
        debugPrint('Bandeja: no se encuentra el icono; la X cerrará la app.');
        return;
      }
      await trayManager.setIcon(icon);
      await _refreshTrayMenu();
      if (mounted) setState(() => _bandejaDisponible = true);
    } catch (e) {
      debugPrint('Bandeja no disponible ($e); la X cerrará la app.');
      return;
    }

    if (Platform.isWindows) {
      try {
        await trayManager.setToolTip(
          nombreVentanaNeoFy(preview: _settings.enModoPreview),
        );
      } catch (_) {}
    }
  }

  String? _trayIconPath() {
    final nombre = Platform.isWindows ? 'tray.ico' : 'tray.png';
    final exeDir = p.dirname(Platform.resolvedExecutable);
    for (final c in [
      p.join(exeDir, 'data', 'flutter_assets', 'assets', nombre),
      p.join(Directory.current.path, 'assets', nombre),
    ]) {
      if (File(c).existsSync()) return c;
    }
    return null;
  }

  Future<void> _refreshTrayMenu() async {
    try {
      await trayManager.setContextMenu(Menu(items: [
        MenuItem(key: 'playpause', label: 'Reproducir / Pausar'),
        MenuItem(key: 'next', label: 'Siguiente'),
        MenuItem(key: 'previous', label: 'Anterior'),
        MenuItem.separator(),
        MenuItem(key: 'show', label: 'Mostrar ventana'),
        MenuItem(key: 'exit', label: 'Salir'),
      ]));
    } catch (_) {}
  }

  @override
  void onTrayIconMouseDown() {
    windowManager.show();
    windowManager.focus();
    _alVerse();
  }

  @override
  void onTrayIconRightMouseDown() {
    if (!Platform.isWindows) return;
    trayManager.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'playpause':
        unawaited(_alternar());
      case 'next':
        unawaited(_siguiente());
      case 'previous':
        unawaited(_anterior());
      case 'show':
        windowManager.show();
        windowManager.focus();
        _alVerse();
      case 'exit':
        unawaited(_quit());
    }
  }

  Future<void> _quit() async {
    await _soltarTodo();
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }

  /// Cede el sitio a otra versión, con la ventana aún abierta. Con
  /// [conservarSesion], esta sigue siendo la que habla con Spotify para renovarla.
  Future<void> _cederAlNuevo({bool conservarSesion = false}) async {
    var ultima = _player.paraRecordar();
    if (_player.suenaAqui) {
      ultima = ultima?.conPosicion(_player.posicionActualMs);
      await _player.fundir(a: 0, en: const Duration(milliseconds: 1600));
      // Se retoma donde empezó a bajar, salvo que haya cambiado la canción.
      final ahora = _player.paraRecordar();
      if (ahora?.track.uri != ultima?.track.uri) ultima = ahora;
    }
    ++_generacionSesion;
    _sessionStarted = false;
    _player.removeListener(_avisarAlSistema);
    _player.cederSitio();
    await _soltarTodo(ultima);
    await _discordRpc.stop().timeout(
      const Duration(seconds: 1), onTimeout: () {},
    );
    _api.close();
    if (!conservarSesion) _auth.cortar();
    await _instancia?.close();
    // Lo que queda debajo no se ve, pero seguiría pidiendo cosas a Spotify.
    if (mounted) setState(() => _booting = true);
  }

  Future<void>? _soltando;

  /// Guarda lo que estaba sonando y suelta lo que solo puede tener un NeoFy: el
  /// audio, la bandeja y los mandos del sistema.
  Future<void> _soltarTodo([UltimaReproduccion? ultima]) =>
      _soltando ??= _soltarTodoAhora(ultima ?? _player.paraRecordar());

  Future<void> _soltarTodoAhora(UltimaReproduccion? ultima) async {
    if (ultima != null) await _memoria.guardar(ultima);
    _player.anotarProgreso();
    await _progreso.guardar();
    await _sidecar.stop();
    await _librespot.stop();
    await _audioFallbackSidecar.stop();
    await _streamResolver.guardarPendientes().timeout(
      const Duration(seconds: 2), onTimeout: () {},
    );
    await _mpris.stop();
    await _smtc.stop();
    try {
      await trayManager.destroy();
    } catch (_) {}
  }

  @override
  void onWindowClose() {
    if (!_bandejaDisponible) {
      unawaited(_quit());
      return;
    }
    windowManager.hide();
    _alEsconderse();
  }

  @override
  void onWindowMinimize() => _alEsconderse();

  @override
  void onWindowRestore() => _alVerse();

  @override
  void onWindowFocus() => _alVerse();

  void _alVerse() {
    _podaAlEsconder?.cancel();
    _podaAlEsconder = null;
    _podaAlEsconderTardia?.cancel();
    _podaAlEsconderTardia = null;
    final cambio = !_ventanaVisible;
    _ventanaVisible = true;
    _ram.setVisible(true);
    _ajustarSondeo();
    if (cambio && mounted) {
      setState(() {});
      if (_bibliotecaLiberada) {
        _bibliotecaLiberada = false;
        unawaited(_likes.cargarBiblioteca());
      }
    }
  }

  void _alEsconderse() {
    final cambio = _ventanaVisible;
    _ventanaVisible = false;
    _ram.setVisible(false);
    _ajustarSondeo();
    if (cambio && mounted) setState(() {});

    unawaited(_recordarReproduccion(forzar: true));
    unawaited(_sidecar.detenerSiInactivo(inmediato: true));
    _liberarBibliotecaAlEsconder();

    final cache = PaintingBinding.instance.imageCache;
    cache.clear();
    cache.clearLiveImages();
    ResourceMonitor.devolverMemoriaAlSistema(_procesosPodables());

    _podaAlEsconder?.cancel();
    _podaAlEsconder = Timer(const Duration(milliseconds: 500), () {
      if (!mounted || _ventanaVisible) return;
      final c = PaintingBinding.instance.imageCache;
      c.clear();
      c.clearLiveImages();
      ResourceMonitor.devolverMemoriaAlSistema(_procesosPodables());
    });

    _podaAlEsconderTardia?.cancel();
    _podaAlEsconderTardia = Timer(const Duration(seconds: 3), () {
      if (!mounted || _ventanaVisible) return;
      final c = PaintingBinding.instance.imageCache;
      c.clear();
      c.clearLiveImages();
      _liberarBibliotecaAlEsconder();
      ResourceMonitor.devolverMemoriaAlSistema(_procesosPodables());
    });
  }

  void _liberarBibliotecaAlEsconder() {
    if (_likes.liberarMemoriaDeBiblioteca()) _bibliotecaLiberada = true;
  }

  void _ajustarSondeo() => _player.setWindowVisible(_ventanaVisible);

  /// Lo que pide el móvil al escanear el QR. Con Premium pasa Spotify Connect;
  /// sin él, la sesión web, que es la que da la biblioteca.
  Future<Map<String, dynamic>> _cuentasParaMovil(Set<CuentaTraspaso> pide) async {
    final salida = <String, dynamic>{};
    if (pide.contains(CuentaTraspaso.spotify)) {
      final cred = await _librespot.credencialesParaMovil();
      final cookie = _player.isPremium && cred != null
          ? null
          : await _auth.cookieParaMovil();
      if (cookie != null && cookie.isNotEmpty) {
        salida['spotify'] = {'tipo': 'web', 'cookie': cookie};
      } else if (cred != null) {
        salida['spotify'] = {'tipo': 'librespot', 'credenciales': cred};
      }
    }
    if (pide.contains(CuentaTraspaso.youtube)) {
      await _audioConSesion.visitanteDeSesion();
      if (_sesionYouTube.activa) salida['youtube'] = _sesionYouTube.sesionAJson();
    }
    return salida;
  }

  @override
  Widget build(BuildContext context) {
    return TraductorScope(
      notifier: _traductor,
      child: TickerMode(
        enabled: _ventanaVisible,
        child: ValueListenableBuilder<bool>(
          valueListenable:
              AnfitrionActualizacion.de(context)?.ocupado ??
              const AlwaysStoppedAnimation(false),
          builder: (context, tapado, _) {
            final novedades = tapado ? null : _novedades;
            return Stack(
              fit: StackFit.expand,
              children: [
                ExcludeFocus(
                  excluding: novedades != null,
                  child: _buildContenido(),
                ),
                if (novedades != null)
                  NovedadesScreen(
                    resumen: novedades,
                    continuar: () => setState(() => _novedades = null),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildContenido() {
    if (_booting) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!_auth.isLoggedIn) {
      return LoginScreen(
        auth: _auth,
        config: widget.config,
        onLoggedIn: _onLoggedIn,
      );
    }
    return CuentasParaMovil(
      cuentas: _cuentasParaMovil,
      child: VersionesAudio(
      player: _player,
      matcher: _trackMatcher,
      cambiar: _fallbackBackend.cambiarVersion,
      child: AtajosDeReproduccion(
      onPlayPause: () => unawaited(_alternar()),
      onNext: () => unawaited(_siguiente()),
      onPrevious: () => unawaited(_anterior()),
      child: AppShell(
        api: _api,
        auth: _auth,
        player: _player,
        likes: _likes,
        followed: _followed,
        favoritos: _favoritos,
        home: _home,
        carpetas: _carpetas,
        ram: _ram,
        settings: _settings,
        temas: widget.temas,
        updater: _updater,
        onSalirParaActualizar: _quit,
        onReiniciarAudio: () =>
            _reiniciarAudio(porElUsuario: true, motivo: 'botón de Ajustes'),
        librespot: _librespot,
        sidecar: _sidecar,
        onReauth: _reauth,
        onConectarWebCatalogo: _conectarCatalogoWeb,
        onLogout: () async {
          ++_generacionSesion;
          await _sidecar.stop();
          await _librespot.stop();
          await _fallbackBackend.detener();
          _player.limpiarAvisoModoFallback();
          _player.olvidarDispositivo();
          await _auth.logout();
          await SpotifyWebAuth.limpiarCache();
          _favoritos.limpiar();
          await _smtc.stop();
          _sessionStarted = false;
          if (mounted) setState(() {});
        },
      ),
      ),
      ),
    );
  }
}
