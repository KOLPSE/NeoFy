import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

import 'models.dart';

class DiscordRpc {
  DiscordRpc({
    DiscordTransport? transporte,
    Duration timeoutPausa = const Duration(minutes: 5),
    this._agrupar = const Duration(milliseconds: 250),
    DateTime Function()? reloj,
  })  : _transporte = transporte ?? _crearTransporte(),
        _duracionTimeoutPausa = timeoutPausa,
        _reloj = reloj ?? DateTime.now;

  final DiscordTransport _transporte;
  final Duration _duracionTimeoutPausa;
  final DateTime Function() _reloj;
  String _clientId = '';
  bool _activo = false;
  Timer? _reintentoTimer;
  bool _conectando = false;
  Timer? _timeoutPausa;
  bool _pausaExpirada = false;
  int _nonce = 0;

  /// Mirar si Discord está abierto cuesta microsegundos, así que se pregunta a
  /// menudo: al abrirlo, la canción sale enseguida.
  static const Duration _revision = Duration(seconds: 5);

  /// Discord admite 5 cambios cada 20 s. Los que sobran los retiene él y el
  /// perfil se queda en una canción anterior, así que aquí se juntan los
  /// cambios seguidos (pista nueva, cola, empieza a sonar) en un solo envío.
  static const int _maxEnvios = 5;
  static const Duration _ventanaEnvios = Duration(seconds: 20);
  static const Duration _agruparConPrisa = Duration(milliseconds: 900);
  final Duration _agrupar;
  final List<DateTime> _envios = [];
  Timer? _envioPendiente;
  String? _firmaPendiente;

  /// Entre dos canciones el reproductor pasa un momento parado. No es una
  /// pausa: enseñarla gastaría un envío y haría parpadear el perfil.
  static const Duration _cargaNormal = Duration(seconds: 2);
  Timer? _finDeCarga;

  /// Diferencia de posición que solo se explica por un salto del usuario.
  static const int _saltoMs = 2500;

  String? _ultimoTrackUri;
  Track? _siguienteTrack;

  Track? _ultimoTrack;
  bool _ultimoSonando = false;

  /// Momento en el que habría empezado la canción de sonar sin interrupción.
  int _inicioMs = 0;
  int _inicioEnviadoMs = 0;
  String? _ultimaFirma;

  String get clientId => _clientId;
  bool get activo => _activo;
  bool get conectado => _transporte.conectado;

  void start(String clientId) {
    final nuevoId = clientId.trim();
    if (nuevoId.isEmpty) {
      unawaited(stop());
      return;
    }
    if (_activo && _clientId == nuevoId && _transporte.conectado) {
      return;
    }
    _clientId = nuevoId;
    _activo = true;
    _reintentoTimer?.cancel();
    _reintentoTimer = Timer.periodic(_revision, (_) => _revisar());
    unawaited(_conectar());
  }

  void _revisar() {
    if (!_activo) return;
    _transporte.atender();
    if (!_transporte.conectado) unawaited(_conectar());
  }

  Future<void> _conectar() async {
    if (_conectando || !_activo || _clientId.isEmpty) return;
    _conectando = true;
    final id = _clientId;
    try {
      final ok = await _transporte.conectar(id);
      if (!_activo) {
        await _transporte.desconectar();
      } else if (ok && id == _clientId) {
        // Conexión nueva: Discord no sabe nada de lo que suena.
        _ultimaFirma = null;
        _envios.clear();
        await _enviarActividad();
      }
    } catch (_) {
    } finally {
      _conectando = false;
    }
    // Se ha cambiado el Client ID mientras se conectaba con el anterior.
    if (_activo && id != _clientId) unawaited(_conectar());
  }

  void _olvidarPista() {
    _timeoutPausa?.cancel();
    _timeoutPausa = null;
    _finDeCarga?.cancel();
    _finDeCarga = null;
    _envioPendiente?.cancel();
    _envioPendiente = null;
    _firmaPendiente = null;
    _ultimoTrackUri = null;
    _siguienteTrack = null;
    _ultimoTrack = null;
    _ultimaFirma = null;
  }

  Future<void> stop() async {
    _activo = false;
    _reintentoTimer?.cancel();
    _reintentoTimer = null;
    _pausaExpirada = false;
    _olvidarPista();

    if (_transporte.conectado) {
      try {
        await _enviarPayloadLimpiar();
      } catch (_) {}
    }
    await _transporte.desconectar();
  }

  Future<void> limpiar() async {
    _olvidarPista();

    if (_transporte.conectado) {
      try {
        await _enviarPayloadLimpiar();
      } catch (_) {}
    }
  }

  void actualizarActividad({
    required Track? track,
    required bool sonando,
    required int progresoMs,
    required Future<List<Track>> Function() obtenerCola,
  }) {
    if (track == null) {
      final habia = _ultimoTrack != null || _ultimaFirma != null;
      _pausaExpirada = false;
      if (habia) unawaited(limpiar());
      return;
    }

    final cambiaDePista = track.uri != _ultimoTrackUri;
    final venia = _ultimoTrack != null && _sonando;
    _ultimoTrack = track;
    _ultimoSonando = sonando;
    _inicioMs = _reloj().millisecondsSinceEpoch - progresoMs;

    if (!_activo || _clientId.isEmpty) return;

    if (sonando || cambiaDePista) {
      _pausaExpirada = false;
      _timeoutPausa?.cancel();
      _timeoutPausa = null;
      _finDeCarga?.cancel();
      _finDeCarga = null;
    }
    if (!sonando) {
      if (cambiaDePista && venia) {
        _finDeCarga = Timer(_cargaNormal, () {
          _finDeCarga = null;
          _programarEnvio();
        });
      }
      if (!_pausaExpirada) {
        _timeoutPausa ??= Timer(_duracionTimeoutPausa, () {
          _timeoutPausa = null;
          _pausaExpirada = true;
          _envioPendiente?.cancel();
          _envioPendiente = null;
          _firmaPendiente = null;
          // Se recuerda la pista: con ella aún en pausa no debe reaparecer.
          _ultimaFirma = null;
          if (_transporte.conectado) unawaited(_enviarPayloadLimpiar());
        });
      }
    }

    if (_pausaExpirada) return;

    if (cambiaDePista) {
      _ultimoTrackUri = track.uri;
      _siguienteTrack = null;
      unawaited(_pedirSiguiente(track.uri, obtenerCola));
    }
    _programarEnvio();
  }

  Future<void> _pedirSiguiente(
    String uri,
    Future<List<Track>> Function() obtenerCola,
  ) async {
    try {
      final cola = await obtenerCola();
      if (_ultimoTrackUri != uri || _pausaExpirada) return;
      _siguienteTrack = cola.firstOrNull;
      _programarEnvio();
    } catch (_) {
      // Sin la cola se enseña solo la canción.
    }
  }

  /// Lo que ve la gente: cargar la siguiente canción cuenta como sonar.
  bool get _sonando => _ultimoSonando || _finDeCarga != null;

  String? get _firma => _ultimoTrack == null
      ? null
      : '${_ultimoTrack!.uri}|$_sonando|${_siguienteTrack?.uri}';

  bool get _hayCambios =>
      _firma != _ultimaFirma ||
      (_ultimoSonando && (_inicioMs - _inicioEnviadoMs).abs() > _saltoMs);

  void _programarEnvio() {
    if (!_activo || !_hayCambios) return;
    if (!_transporte.conectado) {
      unawaited(_conectar());
      return;
    }
    // Si lo nuevo llega con otro cambio en espera, se cuenta desde el último.
    if (_envioPendiente != null && _firma == _firmaPendiente) return;
    _firmaPendiente = _firma;
    _envioPendiente?.cancel();
    final ahora = _reloj();
    _envios.removeWhere((e) => ahora.difference(e) >= _ventanaEnvios);
    final espera = _envios.length >= _maxEnvios
        ? _ventanaEnvios - ahora.difference(_envios.first)
        : _envios.length >= 3
            ? _agruparConPrisa
            : _agrupar;
    _envioPendiente = Timer(espera, () {
      _envioPendiente = null;
      _firmaPendiente = null;
      unawaited(_enviarActividad());
    });
  }

  Future<void> _enviarActividad() async {
    final track = _ultimoTrack;
    if (!_activo ||
        _pausaExpirada ||
        !_transporte.conectado ||
        track == null ||
        !_hayCambios) {
      return;
    }

    final ahora = _reloj();
    final firma = _firma;
    _ultimaFirma = firma;
    _inicioEnviadoMs = _inicioMs;
    _envios.add(ahora);

    final actividad = construirActividad(
      track: track,
      siguiente: _siguienteTrack,
      sonando: _sonando,
      progresoMs: ahora.millisecondsSinceEpoch - _inicioMs,
      ahora: ahora,
    );

    final payload = construirPayloadSetActivity(
      pid: pid,
      nonce: (++_nonce).toString(),
      activity: actividad,
    );

    if (!await _transporte.enviar(1, jsonEncode(payload))) {
      // Discord se ha cerrado o reiniciado: al reconectar se repite.
      _ultimaFirma = null;
      unawaited(_conectar());
    }
  }

  Future<void> _enviarPayloadLimpiar() async {
    final payload = construirPayloadSetActivity(
      pid: pid,
      nonce: (++_nonce).toString(),
      activity: null,
    );
    _envios.add(_reloj());
    await _transporte.enviar(1, jsonEncode(payload));
  }

  static Map<String, dynamic> construirActividad({
    required Track track,
    Track? siguiente,
    required bool sonando,
    required int progresoMs,
    DateTime? ahora,
  }) {
    final stateStr = siguiente != null && siguiente.name.isNotEmpty
        ? '${track.artists} · Siguiente: ${siguiente.name}'
        : track.artists;
    final startEpoch =
        (ahora ?? DateTime.now()).millisecondsSinceEpoch - progresoMs;
    final endEpoch = startEpoch + track.durationMs;

    final caratula = sonando ? (track.artMedium ?? track.artSmall) : null;

    return {
      'type': 2,
      'details': track.name,
      'state': stateStr,
      if (!track.isLocal && track.id.isNotEmpty) 'sync_id': track.id,
      if (!track.isLocal && track.id.isNotEmpty) 'flags': 48,
      // Sin duración conocida solo se manda el inicio: con `end == start`
      // Discord enseñaría la barra rota en 0:00.
      if (sonando)
        'timestamps': {
          'start': startEpoch,
          if (track.durationMs > 0) 'end': endEpoch,
        },
      'assets': {
        'large_image': caratula ?? 'logo',
        'large_text': track.album.isNotEmpty ? track.album : 'NeoFy',
        'small_image': 'logo',
        'small_text': 'git.neogex.xyz/apps/neofy',
      },
      'buttons': const [
        {
          'label': 'GitLab',
          'url': 'https://git.neogex.xyz/apps/neofy',
        },
      ],
    };
  }

  static Map<String, dynamic> construirPayloadSetActivity({
    required int pid,
    required String nonce,
    Map<String, dynamic>? activity,
  }) =>
      {
        'cmd': 'SET_ACTIVITY',
        'nonce': nonce,
        'args': {
          'pid': pid,
          'activity': activity,
        },
      };

  static Uint8List empaquetar(int opcode, String jsonStr) {
    final payloadBytes = utf8.encode(jsonStr);
    final bytes = Uint8List(8 + payloadBytes.length);
    final data = ByteData.sublistView(bytes);
    data.setUint32(0, opcode, Endian.little);
    data.setUint32(4, payloadBytes.length, Endian.little);
    bytes.setRange(8, 8 + payloadBytes.length, payloadBytes);
    return bytes;
  }

  void dispose() {
    unawaited(stop());
  }
}

abstract class DiscordTransport {
  bool get conectado;
  Future<bool> conectar(String clientId);
  Future<bool> enviar(int opcode, String jsonStr);

  /// Lee lo que haya contestado Discord y se entera de si se ha cerrado.
  void atender();
  Future<void> desconectar();
}

DiscordTransport _crearTransporte() {
  if (Platform.isWindows) return _WindowsPipeTransport();
  if (Platform.isLinux) return _LinuxSocketTransport();
  return _NoopTransport();
}

class _NoopTransport implements DiscordTransport {
  @override
  bool get conectado => false;

  @override
  Future<bool> conectar(String clientId) async => false;

  @override
  Future<bool> enviar(int opcode, String jsonStr) async => false;

  @override
  void atender() {}

  @override
  Future<void> desconectar() async {}
}

typedef _CreateFileWC = IntPtr Function(
  Pointer<Utf16> lpFileName,
  Uint32 dwDesiredAccess,
  Uint32 dwShareMode,
  Pointer<Void> lpSecurityAttributes,
  Uint32 dwCreationDisposition,
  Uint32 dwFlagsAndAttributes,
  IntPtr hTemplateFile,
);
typedef _CreateFileWDart = int Function(
  Pointer<Utf16> lpFileName,
  int dwDesiredAccess,
  int dwShareMode,
  Pointer<Void> lpSecurityAttributes,
  int dwCreationDisposition,
  int dwFlagsAndAttributes,
  int hTemplateFile,
);

typedef _ReadFileC = Int32 Function(
  IntPtr hFile,
  Pointer<Uint8> lpBuffer,
  Uint32 nNumberOfBytesToRead,
  Pointer<Uint32> lpNumberOfBytesRead,
  Pointer<Void> lpOverlapped,
);
typedef _ReadFileDart = int Function(
  int hFile,
  Pointer<Uint8> lpBuffer,
  int nNumberOfBytesToRead,
  Pointer<Uint32> lpNumberOfBytesRead,
  Pointer<Void> lpOverlapped,
);

typedef _WriteFileC = Int32 Function(
  IntPtr hFile,
  Pointer<Uint8> lpBuffer,
  Uint32 nNumberOfBytesToWrite,
  Pointer<Uint32> lpNumberOfBytesWritten,
  Pointer<Void> lpOverlapped,
);
typedef _WriteFileDart = int Function(
  int hFile,
  Pointer<Uint8> lpBuffer,
  int nNumberOfBytesToWrite,
  Pointer<Uint32> lpNumberOfBytesWritten,
  Pointer<Void> lpOverlapped,
);

typedef _CloseHandleC = Int32 Function(IntPtr hObject);
typedef _CloseHandleDart = int Function(int hObject);

typedef _PeekNamedPipeC = Int32 Function(
  IntPtr hNamedPipe,
  Pointer<Void> lpBuffer,
  Uint32 nBufferSize,
  Pointer<Uint32> lpBytesRead,
  Pointer<Uint32> lpTotalBytesAvail,
  Pointer<Uint32> lpBytesLeftThisMessage,
);
typedef _PeekNamedPipeDart = int Function(
  int hNamedPipe,
  Pointer<Void> lpBuffer,
  int nBufferSize,
  Pointer<Uint32> lpBytesRead,
  Pointer<Uint32> lpTotalBytesAvail,
  Pointer<Uint32> lpBytesLeftThisMessage,
);

class _WindowsPipeTransport implements DiscordTransport {
  int _handle = 0;
  bool _conectado = false;

  static final _kernel32 =
      Platform.isWindows ? DynamicLibrary.open('kernel32.dll') : null;

  static final _createFile = _kernel32
      ?.lookupFunction<_CreateFileWC, _CreateFileWDart>('CreateFileW');
  static final _readFile =
      _kernel32?.lookupFunction<_ReadFileC, _ReadFileDart>('ReadFile');
  static final _writeFile =
      _kernel32?.lookupFunction<_WriteFileC, _WriteFileDart>('WriteFile');
  static final _closeHandle =
      _kernel32?.lookupFunction<_CloseHandleC, _CloseHandleDart>('CloseHandle');
  static final _peekNamedPipe = _kernel32
      ?.lookupFunction<_PeekNamedPipeC, _PeekNamedPipeDart>('PeekNamedPipe');

  @override
  bool get conectado => _conectado && _handle != 0 && _handle != -1;

  @override
  Future<bool> conectar(String clientId) async {
    await desconectar();

    final createFile = _createFile;
    final writeFile = _writeFile;
    final closeHandle = _closeHandle;
    final peekNamedPipe = _peekNamedPipe;
    final readFile = _readFile;

    if (createFile == null ||
        writeFile == null ||
        closeHandle == null ||
        peekNamedPipe == null ||
        readFile == null) {
      return false;
    }

    for (var i = 0; i < 10; i++) {
      final nombrePipe = r'\\.\pipe\discord-ipc-' + i.toString();
      final pathPtr = nombrePipe.toNativeUtf16();
      final handle = createFile(pathPtr, 0xC0000000, 0, nullptr, 3, 0, 0);
      calloc.free(pathPtr);

      if (handle == 0 || handle == -1) {
        continue;
      }

      final handshakeJson = jsonEncode({'v': 1, 'client_id': clientId});
      final paquete = DiscordRpc.empaquetar(0, handshakeJson);
      final buf = calloc<Uint8>(paquete.length);
      buf.asTypedList(paquete.length).setAll(0, paquete);
      final escritos = calloc<Uint32>();

      final okEscritura =
          writeFile(handle, buf, paquete.length, escritos, nullptr);
      calloc.free(buf);
      calloc.free(escritos);

      if (okEscritura == 0) {
        closeHandle(handle);
        continue;
      }

      var listo = false;
      final bytesDisp = calloc<Uint32>();
      try {
        for (var intento = 0; intento < 40; intento++) {
          final okPeek =
              peekNamedPipe(handle, nullptr, 0, nullptr, bytesDisp, nullptr);
          if (okPeek != 0 && bytesDisp.value >= 8) {
            final totalDisp = bytesDisp.value;
            final bufLectura = calloc<Uint8>(totalDisp);
            final leidos = calloc<Uint32>();
            final okRead =
                readFile(handle, bufLectura, totalDisp, leidos, nullptr);
            if (okRead != 0 && leidos.value >= 8) {
              final data = ByteData.sublistView(
                  bufLectura.asTypedList(leidos.value));
              final opcode = data.getUint32(0, Endian.little);
              final len = data.getUint32(4, Endian.little);
              if (leidos.value >= 8 + len) {
                final jsonStr = utf8.decode(
                    bufLectura.asTypedList(leidos.value).sublist(8, 8 + len));
                final decoded = jsonDecode(jsonStr);
                if (decoded is Map &&
                    (decoded['evt'] == 'READY' || opcode == 1)) {
                  listo = true;
                }
              }
            }
            calloc.free(bufLectura);
            calloc.free(leidos);
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      } catch (_) {
      } finally {
        calloc.free(bytesDisp);
      }

      if (listo) {
        _handle = handle;
        _conectado = true;
        return true;
      } else {
        closeHandle(handle);
      }
    }

    return false;
  }

  /// Discord contesta a cada envío. Sin leerlo, la tubería se va llenando y
  /// tampoco se nota que la ha cerrado hasta el siguiente cambio de canción.
  @override
  void atender() {
    final peek = _peekNamedPipe;
    final readFile = _readFile;
    if (!conectado || peek == null || readFile == null) return;
    final disponibles = calloc<Uint32>();
    final leidos = calloc<Uint32>();
    final buf = calloc<Uint8>(4096);
    try {
      while (true) {
        if (peek(_handle, nullptr, 0, nullptr, disponibles, nullptr) == 0) {
          unawaited(desconectar());
          return;
        }
        final pendientes = disponibles.value;
        if (pendientes == 0) return;
        final n = pendientes < 4096 ? pendientes : 4096;
        if (readFile(_handle, buf, n, leidos, nullptr) == 0 ||
            leidos.value == 0) {
          unawaited(desconectar());
          return;
        }
      }
    } finally {
      calloc.free(disponibles);
      calloc.free(leidos);
      calloc.free(buf);
    }
  }

  @override
  Future<bool> enviar(int opcode, String jsonStr) async {
    atender();
    final handle = _handle;
    final writeFile = _writeFile;
    if (!_conectado || handle == 0 || handle == -1 || writeFile == null) {
      return false;
    }

    final paquete = DiscordRpc.empaquetar(opcode, jsonStr);
    final buf = calloc<Uint8>(paquete.length);
    buf.asTypedList(paquete.length).setAll(0, paquete);
    final escritos = calloc<Uint32>();

    try {
      final ok = writeFile(handle, buf, paquete.length, escritos, nullptr);
      if (ok == 0) {
        await desconectar();
        return false;
      }
      return true;
    } catch (_) {
      await desconectar();
      return false;
    } finally {
      calloc.free(buf);
      calloc.free(escritos);
    }
  }

  @override
  Future<void> desconectar() async {
    _conectado = false;
    final handle = _handle;
    final closeHandle = _closeHandle;
    if (handle != 0 && handle != -1 && closeHandle != null) {
      closeHandle(handle);
    }
    _handle = 0;
  }
}

class _LinuxSocketTransport implements DiscordTransport {
  Socket? _socket;
  bool _conectado = false;

  @override
  bool get conectado => _conectado && _socket != null;

  @override
  Future<bool> conectar(String clientId) async {
    await desconectar();

    final directorios = [
      Platform.environment['XDG_RUNTIME_DIR'],
      Platform.environment['TMPDIR'],
      '/tmp',
    ].whereType<String>().where((d) => d.isNotEmpty && Directory(d).existsSync());

    for (final dir in directorios) {
      for (var i = 0; i < 10; i++) {
        final ruta = p.join(dir, 'discord-ipc-$i');
        if (!File(ruta).existsSync()) continue;

        try {
          final s = await Socket.connect(
            InternetAddress(ruta, type: InternetAddressType.unix),
            0,
            timeout: const Duration(seconds: 2),
          );

          final completer = Completer<bool>();
          final sub = s.listen(
            (bytes) {
              if (!completer.isCompleted && bytes.length >= 8) {
                try {
                  final data = ByteData.sublistView(Uint8List.fromList(bytes));
                  final len = data.getUint32(4, Endian.little);
                  if (bytes.length >= 8 + len) {
                    final jsonStr = utf8.decode(bytes.sublist(8, 8 + len));
                    final decoded = jsonDecode(jsonStr);
                    if (decoded is Map &&
                        (decoded['evt'] == 'READY' ||
                            decoded['cmd'] == 'DISPATCH')) {
                      completer.complete(true);
                      return;
                    }
                  }
                } catch (_) {}
              }
            },
            onDone: () => desconectar(),
            onError: (_) => desconectar(),
          );

          final paquete = DiscordRpc.empaquetar(
              0, jsonEncode({'v': 1, 'client_id': clientId}));
          s.add(paquete);
          await s.flush();

          final ok = await completer.future.timeout(
            const Duration(seconds: 2),
            onTimeout: () => false,
          );

          if (ok) {
            _socket = s;
            _conectado = true;
            return true;
          } else {
            await sub.cancel();
            s.destroy();
          }
        } catch (_) {
        }
      }
    }

    return false;
  }

  // El socket ya se lee solo: `listen` avisa también cuando se cierra.
  @override
  void atender() {}

  @override
  Future<bool> enviar(int opcode, String jsonStr) async {
    final s = _socket;
    if (s == null || !_conectado) return false;
    try {
      final paquete = DiscordRpc.empaquetar(opcode, jsonStr);
      s.add(paquete);
      await s.flush();
      return true;
    } catch (_) {
      await desconectar();
      return false;
    }
  }

  @override
  Future<void> desconectar() async {
    _conectado = false;
    try {
      _socket?.destroy();
    } catch (_) {}
    _socket = null;
  }
}
