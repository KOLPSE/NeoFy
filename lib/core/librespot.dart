import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'app_config.dart';
import 'procesos.dart';
import 'prioridad_proceso.dart';

enum LibrespotStatus { stopped, starting, running, failed }

/// Valor de `--cache-size-limit` para librespot: «1G», «512M»…
String argumentoLimiteCache(int mb) =>
    mb >= 1024 && mb % 1024 == 0 ? '${mb ~/ 1024}G' : '${mb}M';

/// Suma el tamaño de los ficheros de [carpeta]; 0 si no existe.
Future<int> tamanoDeCarpeta(Directory carpeta) async {
  if (!await carpeta.exists()) return 0;
  var total = 0;
  try {
    await for (final e in carpeta.list(recursive: true, followLinks: false)) {
      if (e is File) {
        try {
          total += await e.length();
        } on FileSystemException {
          // Un fichero que librespot está rotando: se ignora.
        }
      }
    }
  } on FileSystemException {
    return total;
  }
  return total;
}

/// Borra lo que hay dentro de [carpeta] sin borrar la carpeta. Lo que no se
/// pueda borrar (abierto por otro proceso) se deja y se sigue con el resto.
Future<void> borrarContenidoDeCarpeta(Directory carpeta) async {
  if (!await carpeta.exists()) return;
  await for (final e in carpeta.list(followLinks: false)) {
    try {
      await e.delete(recursive: true);
    } on FileSystemException {
      // Se queda para la próxima vez.
    }
  }
}

bool esFalloDeAudio(String linea) {
  final l = linea.toLowerCase();
  // Códigos WASAPI de dispositivo perdido o invalidado: rodio/cpal los
  // imprimen a veces como aviso, sin la palabra ERROR, y el audio se queda
  // mudo hasta reabrir la salida.
  if (l.contains('audclnt_e_device_invalidated') ||
      l.contains('audclnt_e_service_not_running') ||
      l.contains('device is no longer available') ||
      l.contains('device no longer available')) {
    return true;
  }
  if (!linea.contains('ERROR') && !linea.contains('WARN')) return false;
  final esDelSink = l.contains('audio sink') ||
      l.contains('audiosink') ||
      l.contains('rodio') ||
      l.contains('cpal') ||
      l.contains('wasapi') ||
      l.contains('pulseaudio') ||
      l.contains('alsa') ||
      l.contains('audio backend') ||
      l.contains('output device');
  if (!esDelSink) return false;
  if (linea.contains('ERROR')) return true;
  // Un WARN del sink solo cuenta si habla de stream o dispositivo perdido;
  // los avisos de formato o de volumen no justifican reabrir el audio.
  return (l.contains('stream') &&
          (l.contains('error') || l.contains('lost'))) ||
      l.contains('disconnected') ||
      l.contains('invalidated');
}

class LibrespotManager extends ChangeNotifier {
  LibrespotManager(this.config);

  final AppConfig config;

  Process? _proc;
  LibrespotStatus _status = LibrespotStatus.stopped;
  String? _lastError;
  int _restartAttempts = 0;

  /// Intentos seguidos antes de avisar. Después sigue probando, más despacio:
  /// un corte de red de unos minutos no puede dejar el equipo sin audio.
  static const _intentosRapidos = 5;
  static const _esperaLenta = Duration(minutes: 1);

  Completer<bool> _sesion = Completer<bool>();
  bool _sinPremium = false;
  bool _autenticado = false;
  Timer? _restartTimer;
  DateTime? _startedAt;
  bool _stopping = false;
  bool _reiniciando = false;
  bool _disposed = false;
  StreamSubscription<String>? _subOut;
  StreamSubscription<String>? _subErr;
  Future<void> _escrituraTransiciones = Future.value();

  int _generacion = 0;

  /// Un intento anterior terminó sin autenticar. Conserva la opción de elegir
  /// Free durante los reintentos, sin esperar al último de ellos.
  bool get falloAlConectar =>
      _status == LibrespotStatus.failed ||
      (_restartAttempts > 0 && !_autenticado && !_stopping);

  void _completarSesion(bool ok) {
    if (!_sesion.isCompleted) _sesion.complete(ok);
  }

  void Function(String linea)? onFalloDeAudio;
  void Function(String linea)? onCuentaSinPremium;

  /// Varias pistas seguidas sin clave y ninguna cargada entre medias: Spotify
  /// no se las da a esta cuenta y reintentar no sirve.
  void Function()? onClavesRechazadas;

  /// librespot ha vuelto a abrir la salida tras caerse el servidor de sonido.
  void Function()? onSalidaReabierta;

  static const kRechazosDeClaveSeguidos = 3;
  int _pistasSinClave = 0;
  bool _claveRechazada = false;

  static bool esErrorSinPremium(String linea) {
    final lower = linea.toLowerCase();
    return (lower.contains('premium account required') &&
            (lower.contains('login failed') || lower.contains('error'))) ||
        lower.contains('premiumaccountrequired') ||
        lower.contains('premium_required') ||
        lower.contains('notavailableforfree') ||
        lower.contains('productrequirement') ||
        lower.contains('requires a spotify premium') ||
        lower.contains('user is not premium') ||
        lower.contains('free users are not allowed');
  }

  /// Detecta el rechazo explícito de clave de descifrado (`AesKeyError` /
  /// `error audio key 0 1`) por parte de los servidores AP de Spotify.
  /// No incluye tiempos de espera de red (`audio key response timeout`).
  static bool esClaveAudioRechazada(String linea) {
    final lower = linea.toLowerCase();
    return lower.contains('error audio key ') ||
        lower.contains('audio key error') ||
        (lower.contains('no audio key') &&
            lower.contains('file is encrypted'));
  }

  final List<String> logTail = [];

  LibrespotStatus get status => _status;
  String? get lastError => _lastError;

  int? get pid => _proc?.pid;

  /// También desbloquea el reinicio si Connect rechaza la sesión o se cierra.
  Future<bool> esperarSesion(Duration limite) =>
      _sesion.future.timeout(limite, onTimeout: () => false);

  // En Windows el main de librespot se compila como neofy_reproductor.
  // El filtro por defecto solo incluye los módulos librespot y libmdns.
  static const filtroLogDll =
      'libmdns=info,librespot=info,neofy_reproductor=warn';

  @visibleForTesting
  static Duration esperaDeReintento(int intentos) => intentos < _intentosRapidos
      ? Duration(seconds: 1 << intentos)
      : _esperaLenta;

  Directory get _credencialesDir {
    final d = Directory(p.join(appDataDir().path, 'librespot'));
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  bool get hasCredentials =>
      File(p.join(_credencialesDir.path, 'credentials.json')).existsSync();

  /// Credenciales de Spotify Connect para el móvil del usuario.
  Future<Map<String, dynamic>?> credencialesParaMovil() async {
    try {
      final f = File(p.join(_credencialesDir.path, 'credentials.json'));
      return jsonDecode(await f.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  File get _archivoTransiciones =>
      File(p.join(_credencialesDir.path, 'transiciones'));

  Future<void> actualizarTransiciones() {
    final actualizacion = _escrituraTransiciones.then((_) async {
      await _archivoTransiciones.writeAsString(
        '${config.modoTransicion.name} ${config.crossfadeSegundos}\n',
      );
    });
    _escrituraTransiciones = actualizacion.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return actualizacion;
  }

  static File? findBinary() {
    final dll = bibliotecaAuxiliar('neofy_reproductor');
    if (dll != null) return dll;
    final nombre = 'librespot$sufijoEjecutable';
    final candidates = <String>[
      p.join(p.dirname(Platform.resolvedExecutable), nombre),
      p.join(Directory.current.path, 'tool', 'librespot-build', 'bin', nombre),
    ];
    for (final c in candidates) {
      final f = File(c);
      if (f.existsSync()) return f;
    }
    return null;
  }

  void _setStatus(LibrespotStatus s, {String? error}) {
    _status = s;
    _lastError = error;
    if (!_disposed) notifyListeners();
  }

  // Solo una acción del usuario puede iniciar el OAuth de Connect.
  // El propio librespot abre el navegador y también imprime la URL.
  Future<void> start({bool interactivo = false}) async {
    if (_disposed || _proc != null || _arrancando) return;
    if (!interactivo && !hasCredentials) {
      _setStatus(LibrespotStatus.failed,
          error: 'Para enlazar Spotify Connect, reinicia el audio desde Ajustes.');
      return;
    }
    final generacion = ++_generacion;
    _arrancando = true;
    try {
      await _arrancar(generacion, interactivo);
    } finally {
      if (_generacion == generacion) _arrancando = false;
    }
  }

  bool _arrancando = false;

  Future<void> _arrancar(int generacion, bool interactivo) async {
    _stopping = false;
    _restartTimer?.cancel();

    final bin = findBinary();
    if (bin == null) {
      _setStatus(LibrespotStatus.failed,
          error: Platform.isWindows
              ? 'No se encuentra librespot.exe. Ejecuta tool\\build_librespot.ps1.'
              : 'No se encuentra librespot. Ejecuta tool/build_sidecars.sh.');
      return;
    }

    _setStatus(LibrespotStatus.starting);

    await matarHuerfano('librespot', bin);
    if (generacion != _generacion) return;

    final args = <String>[
      '--name', kDeviceName,
      '--device-type', 'computer',
      '--bitrate', '${config.bitrate}',
      '--backend', Platform.isWindows ? 'rodio' : 'pulseaudio',
      '--system-cache', _credencialesDir.path,
      '--cache', directorioCacheAudio().path,
      '--cache-size-limit', argumentoLimiteCache(config.cacheAudioMb),
      '--initial-volume', '100',
      // El mixer se queda al 100 %: el volumen lo mueve la sesión de audio
      // del proceso (instantáneo). Si Connect también atenuara, se apilarían.
      '--volume-ctrl', 'fixed',
      '--disable-discovery',
      if (interactivo && !hasCredentials) ...['--enable-oauth', '--oauth-port', '$kLibrespotOAuthPort'],
    ];

    try {
      await actualizarTransiciones();
      if (generacion != _generacion) return;
      final proc = await lanzarAuxiliar(
        bin,
        args,
        entorno: {
          'TOKIO_WORKER_THREADS': '2',
          if (esBiblioteca(bin)) 'RUST_LOG': filtroLogDll,
          'NEOFY_TRANSITIONS_FILE': _archivoTransiciones.path,
        },
      );
      if (generacion != _generacion) {
        proc.kill();
        return;
      }
      anotarPid('librespot', proc.pid);
      // En CPU de 2 núcleos y Windows sin MMCSS, el hilo de audio compite con
      // todo lo demás: una prioridad «por encima de lo normal» evita los
      // vaciados del búfer sin llegar a tiempo real.
      subirPrioridadDeAudio(proc.pid);

      vigilarProceso(proc);
    } catch (e) {
      if (generacion != _generacion) return;
      _setStatus(LibrespotStatus.failed, error: 'No se pudo lanzar librespot: $e');
    }
  }

  @visibleForTesting
  void vigilarProceso(Process proc) {
    _proc = proc;
    _startedAt = DateTime.now();
    _sesion = Completer<bool>();
    _sinPremium = false;
    _autenticado = false;

    StreamSubscription<String> escuchar(Stream<List<int>> datos) => datos
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((linea) {
          if (identical(_proc, proc) && !_stopping) _onLogLine(linea);
        });

    _subOut = escuchar(proc.stdout);
    _subErr = escuchar(proc.stderr);
    // exitCode puede llegar antes que la última línea de stderr en Windows.
    final finLog = Future.wait([
      _subOut!.asFuture<void>(),
      _subErr!.asFuture<void>(),
    ]).then<void>((_) {}, onError: (Object _) {});
    unawaited(proc.exitCode.then((code) => _onExit(proc, code, finLog)));
    _setStatus(LibrespotStatus.running);
  }

  /// Carpeta donde librespot guarda el audio ya escuchado.
  static Directory directorioCacheAudio() =>
      Directory(p.join(cacheDir().path, 'audio'));

  /// Bytes que ocupa ahora la caché de audio.
  static Future<int> tamanoCacheAudio([Directory? carpeta]) =>
      tamanoDeCarpeta(carpeta ?? directorioCacheAudio());

  /// Borra el audio guardado. librespot tiene los ficheros abiertos, así que
  /// se para antes y vuelve a arrancar después si estaba en marcha.
  Future<void> vaciarCacheAudio() async {
    final estaba = _proc != null || _status == LibrespotStatus.starting;
    if (estaba) await stop();
    try {
      await borrarContenidoDeCarpeta(directorioCacheAudio());
    } finally {
      if (estaba) {
        _restartAttempts = 0;
        await start();
      }
    }
  }

  Future<void> reiniciar({bool interactivo = false}) async {
    if (_reiniciando) return;
    _reiniciando = true;
    try {
      await stop();
      _restartAttempts = 0;
      await start(interactivo: interactivo);
    } finally {
      _reiniciando = false;
    }
  }

  void _onLogLine(String line) {
    if (line.contains('https://accounts.spotify.com/')) return;
    logTail.add(line);
    if (logTail.length > 200) logTail.removeAt(0);
    if (line.contains('Authenticated as') && !_autenticado) {
      _autenticado = true;
      _completarSesion(true);
      if (_restartAttempts > 0 && !_disposed) notifyListeners();
    }

    // Una clave puede ser de la pista que se está precargando. Conservar
    // el diagnóstico sin detener el audio actual ni cambiar de cuenta.
    if (esClaveAudioRechazada(line)) {
      _claveRechazada = true;
      return;
    }
    _contarPistasSinClave(line);
    if (line.contains('Reconnected to the sound server')) {
      onSalidaReabierta?.call();
    }
    if (!_sinPremium && esErrorSinPremium(line)) {
      _sinPremium = true;
      _completarSesion(false);
      onCuentaSinPremium?.call(line);
    }
    if (esFalloDeAudio(line)) onFalloDeAudio?.call(line);
  }

  @visibleForTesting
  void procesarLineaDeLog(String linea) => _onLogLine(linea);

  void _contarPistasSinClave(String linea) {
    if (linea.contains(' ms) loaded')) {
      _pistasSinClave = 0;
      _claveRechazada = false;
      return;
    }
    // Solo sale con la pista en curso; la que se precarga no lo escribe.
    if (!_claveRechazada || !linea.contains('unable to load track')) return;
    _claveRechazada = false;
    if (++_pistasSinClave < kRechazosDeClaveSeguidos) return;
    _pistasSinClave = 0;
    onClavesRechazadas?.call();
  }

  Future<void> _onExit(Process proc, int code, Future<void> finLog) async {
    if (!identical(_proc, proc) || _stopping) return;
    await finLog.timeout(const Duration(seconds: 1), onTimeout: () {});
    if (!identical(_proc, proc) || _stopping) return;
    _proc = null;
    _completarSesion(false);
    if (_sinPremium) {
      _setStatus(
        LibrespotStatus.failed,
        error: 'Spotify Connect requiere Premium.',
      );
      return;
    }

    final ranFor = _startedAt == null
        ? Duration.zero
        : DateTime.now().difference(_startedAt!);
    if (ranFor > const Duration(minutes: 1)) _restartAttempts = 0;

    final aviso = 'No se pudo iniciar Spotify Connect (código $code). '
        'Consulta el diagnóstico de audio en Ajustes.';
    if (!hasCredentials) {
      _setStatus(LibrespotStatus.failed, error: aviso);
      return;
    }

    final delay = esperaDeReintento(_restartAttempts);
    if (_restartAttempts >= _intentosRapidos) {
      _setStatus(LibrespotStatus.failed, error: aviso);
    } else {
      _restartAttempts++;
      _setStatus(LibrespotStatus.starting,
          error: 'librespot se cerró (código $code); reintentando en ${delay.inSeconds} s.');
    }
    _restartTimer = Timer(delay, start);
  }

  Future<void> stop() async {
    _generacion++;
    _arrancando = false;
    _stopping = true;
    _completarSesion(false);
    _restartTimer?.cancel();
    await _subOut?.cancel();
    await _subErr?.cancel();
    _subOut = null;
    _subErr = null;
    final proc = _proc;
    _proc = null;
    if (proc != null) {
      proc.kill(ProcessSignal.sigterm);
      await proc.exitCode.timeout(const Duration(seconds: 2), onTimeout: () {
        proc.kill(ProcessSignal.sigkill);
        return -1;
      });
      olvidarPid('librespot');
    }
    _setStatus(LibrespotStatus.stopped);
  }

  @override
  void dispose() {
    _disposed = true;
    _restartTimer?.cancel();
    unawaited(stop());
    super.dispose();
  }
}
