import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'acceso_youtube.dart';
import 'app_config.dart';
import 'audio_fallback_sidecar.dart';
import 'spotify_web_auth.dart' show SpotifyWebAuth, WebviewFactory;

/// Reproduce con el reproductor oficial de YouTube en una ventana web propia de
/// NeoFy, oculta salvo cuando YouTube necesita algo del usuario (cookies, iniciar
/// sesión o confirmar que no es un bot).
///
/// La sesión vive solo en el perfil de esa ventana: NeoFy no lee sus cookies, no
/// contesta avisos por el usuario y no salta los anuncios.
class ReproductorYouTube {
  ReproductorYouTube({
    this._crearVentana,
    this._hayWebview,
    this.intervalo = const Duration(milliseconds: 500),
    this._titulo = _tituloPorDefecto,
    this._carpeta,
    DateTime Function()? reloj,
  }) : _reloj = reloj ?? DateTime.now;

  static const String _tituloPorDefecto = 'YouTube · NeoFy';
  static const MethodChannel _canalLinux = MethodChannel('neofy/youtube');

  /// Margen para que YouTube aplique una orden antes de fiarse de su estado.
  static const Duration _margenOrden = Duration(milliseconds: 1500);

  /// YouTube a veces pide sesión al cargar y se corrige solo en unos segundos.
  static const Duration _margenAviso = Duration(seconds: 5);
  static const Duration _esperaRecarga = Duration(seconds: 8);
  static const Duration _esperaDatos = Duration(seconds: 12);
  static const Duration _esperaMaxima = Duration(seconds: 25);

  final WebviewFactory? _crearVentana;
  final Future<bool> Function()? _hayWebview;
  final Duration intervalo;
  final String _titulo;
  final Directory? _carpeta;
  final DateTime Function() _reloj;

  final StreamController<AudioSidecarEvent> _eventos =
      StreamController<AudioSidecarEvent>.broadcast();

  Stream<AudioSidecarEvent> get eventos => _eventos.stream;

  Future<bool>? _disponible;
  Webview? _ventana;
  Future<Webview?>? _creando;
  Timer? _sondeo;
  bool _sondeando = false;

  /// La página ha contestado alguna vez desde la última carga.
  bool _responde = false;

  int _orden = 0;
  String? _videoId;
  String _trackId = '';
  int _posicionMs = 0;
  int _duracionMs = 0;
  bool _quiereSonar = false;
  bool _haSonado = false;
  bool _recargada = false;
  bool _enAnuncio = false;
  DateTime? _avisoDesde;
  DateTime? _esperandoDatos;
  DateTime _momentoOrden = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _momentoCarga = DateTime.fromMillisecondsSinceEpoch(0);
  int _volumen = 100;
  bool _silenciado = false;

  AccesoYouTube? _acceso;
  bool _ventanaVisible = false;
  bool _ocultarAlSonar = false;
  bool _accesoMostrado = false;
  bool _mostradaPorAtasco = false;

  @visibleForTesting
  Webview? get ventana => _ventana;

  /// Hay una pista cargada en YouTube, suene o no.
  bool get activo => _videoId != null;

  /// Si el equipo puede abrir la ventana web. Se comprueba una sola vez.
  Future<bool> disponible() => _disponible ??= () async {
        final comprobar = _hayWebview;
        try {
          return await (comprobar != null
              ? comprobar()
              : WebviewWindow.isWebviewAvailable());
        } catch (_) {
          return false;
        }
      }();

  Directory _dirPerfil() =>
      _carpeta ?? Directory(p.join(cacheDir().path, 'youtube_web'));

  Future<bool> play({
    required String videoId,
    required String trackId,
    int startMs = 0,
  }) async {
    final orden = ++_orden;
    _videoId = videoId;
    _trackId = trackId;
    _posicionMs = startMs;
    _duracionMs = 0;
    _quiereSonar = true;
    _haSonado = false;
    _recargada = false;
    _enAnuncio = false;
    _avisoDesde = null;
    _esperandoDatos = null;
    _momentoOrden = _momentoCarga = _reloj();

    final ventana = await _asegurarVentana();
    if (orden != _orden) return true;
    if (ventana == null) {
      _videoId = null;
      return false;
    }
    _momentoOrden = _momentoCarga = _reloj();
    // Con la página ya abierta el cambio tarda cerca de un segundo; abrirla de
    // nuevo, varios.
    final hecho = await _js(
      '(()=>{const p=document.getElementById("movie_player");'
      'if(location.hostname!=="www.youtube.com"||location.pathname!=="/watch"'
      '||!p||!p.loadVideoById)return "no";'
      '${_jsVolumen()}'
      'p.loadVideoById(${jsonEncode(videoId)},${startMs / 1000});return "si";})()',
    );
    if (orden != _orden) return true;
    if (hecho == null || !hecho.contains('si')) _navegar();
    _iniciarSondeo();
    return true;
  }

  Future<void> pause() async {
    _quiereSonar = false;
    _momentoOrden = _reloj();
    await _enReproductor('p.pauseVideo();');
    if (activo) _emitirEstado('paused');
  }

  Future<void> resume() async {
    final video = _videoId;
    if (video == null) return;
    if (_acceso != null) {
      await abrirVentana();
      return;
    }
    if (_ventana == null) {
      await play(videoId: video, trackId: _trackId, startMs: _posicionMs);
      return;
    }
    _quiereSonar = true;
    _momentoOrden = _reloj();
    if (!_haSonado) _momentoCarga = _momentoOrden;
    await _enReproductor('p.playVideo();');
    _iniciarSondeo();
  }

  Future<void> seek(int positionMs) async {
    _posicionMs = positionMs < 0 ? 0 : positionMs;
    _momentoOrden = _reloj();
    await _enReproductor('p.seekTo(${_posicionMs / 1000},true);');
  }

  Future<void> setVolume({required int volume, required bool muted}) async {
    _volumen = volume.clamp(0, 100);
    _silenciado = muted;
    await _enReproductor(_jsVolumen());
  }

  /// Quita la pista. La ventana sigue abierta para la siguiente canción.
  Future<void> stopPlayback() async {
    if (!activo) return;
    _olvidarPista();
    await _enReproductor('p.stopVideo();');
  }

  /// Cierra la ventana web y libera su memoria.
  Future<void> stop() async {
    _olvidarPista();
    _acceso = null;
    final ventana = _ventana ?? await _creando;
    _ventana = null;
    _ventanaVisible = false;
    try {
      ventana?.close();
    } catch (_) {}
  }

  /// Muestra la ventana de YouTube. Con [iniciarSesion], o si YouTube lo está
  /// pidiendo, abre su página de acceso y vuelve a la canción al terminar.
  Future<bool> abrirVentana({bool iniciarSesion = false}) async {
    if (!await disponible()) return false;
    final nueva = _ventana == null;
    final ventana = await _asegurarVentana();
    if (ventana == null) return false;
    final pideSesion = _acceso == AccesoYouTube.inicioSesion ||
        _acceso == AccesoYouTube.verificacion;
    if (iniciarSesion || pideSesion) {
      // La página actual deja de contar hasta que cargue la siguiente.
      await _js('window.__neofySale=true;""');
      _haSonado = false;
      _avisoDesde = null;
      _momentoCarga = _reloj();
      ventana.launch(
        Uri.https('www.youtube.com', '/signin', {'next': _rutaPista()})
            .toString(),
      );
    } else if (nueva) {
      _navegar();
    }
    _ocultarAlSonar = _acceso != null || iniciarSesion;
    await _mostrar(ventana);
    if (activo) _iniciarSondeo();
    return true;
  }

  /// Cierra la sesión de YouTube borrando el perfil de la ventana web.
  Future<void> olvidarSesion() async {
    await stop();
    _accesoMostrado = false;
    // WebView2 tarda un momento en soltar los archivos tras cerrarse.
    for (var i = 0; i < 6; i++) {
      try {
        final dir = _dirPerfil();
        if (await dir.exists()) await dir.delete(recursive: true);
        return;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
  }

  void dispose() {
    unawaited(stop());
    unawaited(_eventos.close());
  }

  // ------------------------------------------------------------------ ventana

  Future<Webview?> _asegurarVentana() {
    final actual = _ventana;
    if (actual != null) return Future.value(actual);
    return _creando ??= _abrir().whenComplete(() => _creando = null);
  }

  Future<Webview?> _abrir() async {
    if (!await disponible()) return null;
    try {
      final dir = _dirPerfil();
      if (!dir.existsSync()) dir.createSync(recursive: true);
      if (_crearVentana == null && Platform.isLinux) {
        await _canalLinux.invokeMethod<void>(
          'guardarCookies',
          p.join(dir.path, 'cookies.sqlite'),
        );
      }
      final config = CreateConfiguration(
        windowWidth: 1000,
        windowHeight: 720,
        title: _titulo,
        titleBarHeight: 0,
        userDataFolderWindows: dir.path,
        openHidden: true,
        denyCameraAndMicrophone: true,
      );
      final crear = _crearVentana;
      final ventana = crear != null
          ? await crear(config)
          : await WebviewWindow.create(configuration: config);
      _ventana = ventana;
      _ventanaVisible = false;
      if (crear == null && Platform.isLinux) await _ocultar(ventana);
      unawaited(ventana.onClose.whenComplete(() => _alCerrarse(ventana)));
      return ventana;
    } catch (_) {
      return null;
    }
  }

  /// El usuario cerró la ventana: si sonaba, la música sigue en otra oculta.
  void _alCerrarse(Webview ventana) {
    if (!identical(_ventana, ventana)) return;
    _ventana = null;
    _ventanaVisible = false;
    _sondeo?.cancel();
    _sondeo = null;
    final video = _videoId;
    if (video == null || _acceso != null) return;
    if (_quiereSonar) {
      unawaited(
        play(videoId: video, trackId: _trackId, startMs: _posicionMs),
      );
    } else {
      _quiereSonar = false;
      _emitirEstado('paused');
    }
  }

  Future<void> _mostrar(Webview ventana) async {
    _ventanaVisible = true;
    try {
      if (_crearVentana == null && Platform.isLinux) {
        await _canalLinux.invokeMethod<void>('mostrar', _titulo);
        return;
      }
      await ventana.setWebviewWindowVisibility(true);
      await ventana.bringToForeground();
    } catch (_) {}
  }

  Future<void> _ocultar(Webview ventana) async {
    _ventanaVisible = false;
    try {
      if (_crearVentana == null && Platform.isLinux) {
        await _canalLinux.invokeMethod<void>('ocultar', _titulo);
        return;
      }
      await ventana.setWebviewWindowVisibility(false);
    } catch (_) {}
  }

  String _rutaPista() {
    final video = _videoId;
    if (video == null) return '/';
    final segundos = _posicionMs ~/ 1000;
    return Uri(path: '/watch', queryParameters: {
      'v': video,
      if (segundos > 0) 't': '${segundos}s',
    }).toString();
  }

  void _navegar() {
    _responde = false;
    _momentoCarga = _reloj();
    _ventana?.launch('https://www.youtube.com${_rutaPista()}');
  }

  // --------------------------------------------------------------- JavaScript

  Future<String?> _js(String codigo) async {
    final ventana = _ventana;
    if (ventana == null) return null;
    try {
      return await ventana
          .evaluateJavaScript(codigo)
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      return null;
    }
  }

  Future<void> _enReproductor(String cuerpo) => _js(
        '(()=>{const p=document.getElementById("movie_player");'
        'if(p&&p.getPlayerState){$cuerpo}return "";})()',
      );

  String _jsVolumen() =>
      'p.setVolume($_volumen);${_silenciado ? 'p.mute();' : 'p.unMute();'}';

  static const String jsEstado = r'''
(()=>{try{
  const p=document.getElementById('movie_player');
  const listo=!!(p&&p.getPlayerState);
  const r=listo&&p.getPlayerResponse?p.getPlayerResponse():null;
  const s=(r&&r.playabilityStatus)||{};
  const c=document.querySelector('ytd-consent-bump-v2-lightbox tp-yt-paper-dialog');
  return JSON.stringify({
    host:location.hostname,
    sale:!!window.__neofySale,
    consentimiento:location.hostname.startsWith('consent.')||!!(c&&c.offsetWidth>0),
    listo:listo,
    id:listo&&p.getVideoData?(p.getVideoData()||{}).video_id||'':'',
    estado:listo?p.getPlayerState():-1,
    t:listo?p.getCurrentTime()||0:0,
    d:listo?p.getDuration()||0:0,
    anuncio:!!(p&&p.classList.contains('ad-showing')),
    codecs:!!(window.MediaSource&&['audio/webm; codecs="opus"','audio/mp4; codecs="mp4a.40.2"'].some(x=>MediaSource.isTypeSupported(x))),
    status:s.status||'',
    motivo:s.reason||''
  });
}catch(e){return JSON.stringify({host:location.hostname});}})()
''';

  // ------------------------------------------------------------------- sondeo

  void _iniciarSondeo() {
    _sondeo ??= Timer.periodic(intervalo, (_) => unawaited(_sondear()));
  }

  Future<void> _sondear() async {
    if (_sondeando || _ventana == null || !activo) return;
    _sondeando = true;
    final orden = _orden;
    try {
      final m = SpotifyWebAuth.parseJsJsonResult(await _js(jsEstado));
      if (orden != _orden || !activo) return;
      if (m != null) _responde = true;
      _procesar(m ?? const {});
    } finally {
      _sondeando = false;
    }
  }

  void _procesar(Map<String, dynamic> m) {
    final ahora = _reloj();
    final reciente = ahora.difference(_momentoOrden) < _margenOrden;
    final cargando = ahora.difference(_momentoCarga);
    final estado = (m['estado'] as num?)?.toInt() ?? -1;
    final id = m['id']?.toString() ?? '';
    final host = m['host']?.toString() ?? '';

    if (m['sale'] == true) return;
    if (m['consentimiento'] == true) {
      _pedirAcceso(AccesoYouTube.consentimiento);
      return;
    }
    // Está escribiendo sus datos en la página de Google.
    if (_ventanaVisible && host.isNotEmpty && host != 'www.youtube.com') return;

    if (_acceso == AccesoYouTube.consentimiento) {
      _acceso = null;
      _momentoCarga = ahora;
      _emitir(AudioAccessEvent(_trackId, null));
      if (_quiereSonar) unawaited(_enReproductor('p.playVideo();'));
    }

    if (m['anuncio'] == true) {
      _momentoCarga = ahora;
      if (estado == 2 && _quiereSonar && !reciente) {
        _pausadaDesdeYouTube();
      } else if (!_enAnuncio) {
        _enAnuncio = true;
        _emitir(AudioAccessEvent(_trackId, AccesoYouTube.anuncio));
      }
      return;
    }
    if (_enAnuncio) {
      _enAnuncio = false;
      _emitir(AudioAccessEvent(_trackId, null));
    }

    final esNuestra = id == _videoId;
    if (esNuestra && !reciente && estado != 1) {
      final status = m['status']?.toString() ?? '';
      final motivo = m['motivo']?.toString() ?? '';
      final bot = AccesoYouTube.esAvisoDeBot(motivo);
      if (bot || status == 'LOGIN_REQUIRED' || status.startsWith('AGE_')) {
        final desde = _avisoDesde ??= ahora;
        if (ahora.difference(desde) >= _margenAviso) {
          _pedirAcceso(
            bot ? AccesoYouTube.verificacion : AccesoYouTube.inicioSesion,
          );
        }
        return;
      }
      _avisoDesde = null;
      if (m['codecs'] == false) {
        _fallar(
          Platform.isLinux
              ? 'Faltan códecs para YouTube. Instala gst-plugins-good, gst-plugins-bad y gst-libav.'
              : 'El sistema no puede reproducir el audio de YouTube.',
          codigo: codigoSinCodecs,
        );
        return;
      }
      if (status == 'ERROR' || status == 'UNPLAYABLE') {
        _fallar(motivo.isEmpty ? 'YouTube no permite reproducirla.' : motivo);
        return;
      }
    }

    // Al acabar, YouTube puede pasar por su cuenta a un vídeo recomendado.
    if (_haSonado && !reciente && id.isNotEmpty && !esNuestra) {
      _terminar();
      return;
    }

    if (esNuestra) {
      final t = ((m['t'] as num?)?.toDouble() ?? 0) * 1000;
      final d = ((m['d'] as num?)?.toDouble() ?? 0) * 1000;
      if (d.isFinite && d > 0) _duracionMs = d.round();
      switch (estado) {
        case 1:
          if (!_quiereSonar) {
            if (reciente || !_haSonado) {
              // Volver de iniciar sesión recarga la página y arranca sola.
              unawaited(_enReproductor('p.pauseVideo();'));
              return;
            }
            _quiereSonar = true;
          }
          if (!_haSonado) {
            _haSonado = true;
            // Una página nueva recupera el volumen que YouTube recuerda.
            unawaited(_enReproductor(_jsVolumen()));
          }
          _alSonar();
          _esperandoDatos = null;
          if (!reciente || t >= _posicionMs) _posicionMs = t.round();
          _emitirEstado('playing');
          return;
        case 3:
          if (_haSonado && _quiereSonar) {
            _emitirEstado('playing');
            final desde = _esperandoDatos ??= ahora;
            if (ahora.difference(desde) >= _esperaDatos) {
              // Atascada tras un salto o un corte: se vuelve a abrir ahí.
              _esperandoDatos = null;
              _haSonado = false;
              _recargada = true;
              _navegar();
            }
            return;
          }
        case 2:
          if (!_quiereSonar) return;
          if (_haSonado) {
            if (!reciente) _pausadaDesdeYouTube();
            return;
          }
          if (!reciente) unawaited(_enReproductor('p.playVideo();'));
        case 0:
          if (_haSonado && !reciente) {
            _terminar();
            return;
          }
      }
    }

    if (!_quiereSonar || _acceso != null) return;
    if (cargando >= _esperaRecarga && !_recargada) {
      _recargada = true;
      final ventana = _ventana;
      if (host == 'www.youtube.com' &&
          !_ventanaVisible &&
          !_mostradaPorAtasco &&
          ventana != null) {
        // Hay sistemas que no empiezan a reproducir en una ventana que nunca
        // se ha visto. Se enseña una vez y se oculta en cuanto suene.
        _mostradaPorAtasco = true;
        _ocultarAlSonar = true;
        unawaited(_mostrar(ventana));
      }
      _navegar();
    } else if (_recargada && cargando >= _esperaMaxima - _esperaRecarga) {
      if (!_responde) {
        // El proceso web se cerró: la próxima vez se abre otra ventana.
        final rota = _ventana;
        _ventana = null;
        _ventanaVisible = false;
        _fallar(
          'No se pudo abrir el reproductor de YouTube. Prueba otra vez.',
          codigo: codigoSinVentana,
        );
        try {
          rota?.close();
        } catch (_) {}
        return;
      }
      _fallar('YouTube no respondió a tiempo.');
    }
  }

  /// El usuario la pausó en la ventana, o YouTube preguntó si sigue ahí.
  void _pausadaDesdeYouTube() {
    _quiereSonar = false;
    _emitirEstado('paused');
  }

  void _alSonar() {
    _acceso = null;
    if (!_ocultarAlSonar) return;
    _ocultarAlSonar = false;
    final ventana = _ventana;
    if (ventana != null && _ventanaVisible) unawaited(_ocultar(ventana));
  }

  void _pedirAcceso(AccesoYouTube acceso) {
    if (_acceso == acceso) return;
    _acceso = acceso;
    _haSonado = false;
    _emitir(AudioAccessEvent(_trackId, acceso));
    // Solo se abre sola la primera vez; después, desde el botón de la barra,
    // para no quitar el foco si pasa con la música ya en marcha.
    if (_accesoMostrado && !_ventanaVisible) return;
    _accesoMostrado = true;
    unawaited(abrirVentana());
  }

  void _terminar() {
    final pista = _trackId;
    _olvidarPista();
    // Sin esto, YouTube encadena el siguiente vídeo recomendado.
    unawaited(_enReproductor('p.pauseVideo();'));
    _emitir(AudioEndedEvent(pista));
  }

  /// Fallo del equipo, no de la canción: con la siguiente pasaría lo mismo.
  static const String codigoSinCodecs = 'youtube_codecs';
  static const String codigoSinVentana = 'youtube_ventana';

  void _fallar(String mensaje, {String codigo = 'youtube'}) {
    final pista = _trackId;
    _olvidarPista();
    unawaited(_enReproductor('p.stopVideo();'));
    _emitir(
      AudioErrorEvent(trackId: pista, code: codigo, message: mensaje),
    );
  }

  void _olvidarPista() {
    _orden++;
    _videoId = null;
    _quiereSonar = false;
    _haSonado = false;
    _enAnuncio = false;
    _sondeo?.cancel();
    _sondeo = null;
  }

  void _emitirEstado(String estado) => _emitir(
        AudioStateEvent(
          status: estado,
          trackId: _trackId,
          positionMs: _posicionMs,
          durationMs: _duracionMs,
          crossfadeActive: false,
        ),
      );

  void _emitir(AudioSidecarEvent evento) {
    if (!_eventos.isClosed) _eventos.add(evento);
  }
}

/// Reparte las órdenes del modo Free entre el motor de audio propio y el
/// reproductor de YouTube. Solo suena uno a la vez.
class MotorFree implements AudioSidecarClient {
  MotorFree({required this.audio, required this.youtube}) {
    _subAudio = audio.events.listen((e) {
      // Un aviso tardío del motor parado no debe afectar a YouTube.
      if (!youtube.activo || e is AudioReadyEvent) _eventos.add(e);
    });
    _subYouTube = youtube.eventos.listen(_eventos.add);
  }

  /// `mimeType` con el que el modo Free pide una pista a YouTube. La `url` es
  /// entonces el identificador del vídeo.
  static const String mimeYouTube = 'neofy/youtube';

  final AudioSidecarClient audio;
  final ReproductorYouTube youtube;
  final StreamController<AudioSidecarEvent> _eventos =
      StreamController<AudioSidecarEvent>.broadcast();
  late final StreamSubscription<AudioSidecarEvent> _subAudio;
  late final StreamSubscription<AudioSidecarEvent> _subYouTube;

  @override
  Stream<AudioSidecarEvent> get events => _eventos.stream;

  @override
  bool get isRunning => youtube.activo || audio.isRunning;

  @override
  int? get pid => audio.pid;

  @override
  Future<bool> ensureStarted() => audio.ensureStarted();

  @override
  Future<bool> play({
    required String url,
    required String trackId,
    int startMs = 0,
    String? userAgent,
    String? mimeType,
  }) async {
    if (mimeType == mimeYouTube) {
      if (audio.isRunning) await audio.stopPlayback();
      return youtube.play(videoId: url, trackId: trackId, startMs: startMs);
    }
    await youtube.stopPlayback();
    return audio.play(
      url: url,
      trackId: trackId,
      startMs: startMs,
      userAgent: userAgent,
      mimeType: mimeType,
    );
  }

  @override
  Future<bool> prepareCrossfade({
    required String url,
    required String trackId,
    String? userAgent,
    String? mimeType,
  }) async {
    // Con YouTube no hay dos pistas a la vez: la siguiente entra al acabar.
    if (youtube.activo || mimeType == mimeYouTube) return false;
    return audio.prepareCrossfade(
      url: url,
      trackId: trackId,
      userAgent: userAgent,
      mimeType: mimeType,
    );
  }

  @override
  Future<bool> crossfade({
    required String url,
    required String trackId,
    int startMs = 0,
    required int durationMs,
    String? userAgent,
    String? mimeType,
  }) {
    if (youtube.activo || mimeType == mimeYouTube) {
      return play(
        url: url,
        trackId: trackId,
        startMs: startMs,
        userAgent: userAgent,
        mimeType: mimeType,
      );
    }
    return audio.crossfade(
      url: url,
      trackId: trackId,
      startMs: startMs,
      durationMs: durationMs,
      userAgent: userAgent,
      mimeType: mimeType,
    );
  }

  @override
  Future<void> pause() => youtube.activo ? youtube.pause() : audio.pause();

  @override
  Future<void> resume() => youtube.activo ? youtube.resume() : audio.resume();

  @override
  Future<void> seek(int positionMs) =>
      youtube.activo ? youtube.seek(positionMs) : audio.seek(positionMs);

  @override
  Future<void> setVolume({required int volume, required bool muted}) async {
    await audio.setVolume(volume: volume, muted: muted);
    await youtube.setVolume(volume: volume, muted: muted);
  }

  @override
  Future<void> setCrossfade(bool enabled, int durationMs) =>
      audio.setCrossfade(enabled, durationMs);

  @override
  Future<void> stopPlayback() async {
    await youtube.stopPlayback();
    await audio.stopPlayback();
  }

  @override
  Future<void> stop() async {
    await youtube.stop();
    await audio.stop();
  }

  void dispose() {
    unawaited(_subAudio.cancel());
    unawaited(_subYouTube.cancel());
    youtube.dispose();
    unawaited(_eventos.close());
  }
}
