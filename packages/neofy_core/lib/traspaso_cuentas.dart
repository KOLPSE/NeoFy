import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

/// Cuentas que el PC puede pasar al móvil.
enum CuentaTraspaso { spotify, youtube }

class TraspasoException implements Exception {
  const TraspasoException(this.mensaje);
  final String mensaje;
  @override
  String toString() => mensaje;
}

/// Lo que lleva el QR: dónde está el PC y la clave de un solo uso. Ninguna
/// cuenta aparece en él, así que una foto del código no sirve cuando caduca.
class EnlaceTraspaso {
  const EnlaceTraspaso({
    required this.clave,
    required this.puerto,
    required this.direcciones,
  });

  static const _marca = 'NEOFY1';

  final List<int> clave;
  final int puerto;
  final List<String> direcciones;

  String aTexto() =>
      '$_marca:${base64Url.encode(clave)}:$puerto:${direcciones.join(',')}';

  /// `null` si no es un código de NeoFy o apunta fuera de la red local.
  static EnlaceTraspaso? leer(String texto) {
    final partes = texto.trim().split(':');
    if (partes.length != 4 || partes[0] != _marca) return null;
    try {
      final clave = base64Url.decode(partes[1]);
      final puerto = int.parse(partes[2]);
      final direcciones = partes[3].split(',').where(esLocal).toList();
      if (clave.length != 32 || puerto < 1024 || puerto > 65535) return null;
      if (direcciones.isEmpty || direcciones.length > 8) return null;
      return EnlaceTraspaso(
        clave: clave,
        puerto: puerto,
        direcciones: direcciones,
      );
    } on FormatException {
      return null;
    }
  }

  static bool esLocal(String direccion) {
    final ip = InternetAddress.tryParse(direccion);
    if (ip == null || ip.type != InternetAddressType.IPv4) return false;
    final [a, b, ...] = ip.rawAddress;
    return a == 10 ||
        a == 127 ||
        (a == 172 && b >= 16 && b < 32) ||
        (a == 192 && b == 168) ||
        (a == 169 && b == 254) ||
        (a == 100 && b >= 64 && b < 128);
  }
}

final _aes = AesGcm.with256bits();

Future<List<int>> _cifrar(List<int> clave, String uso, Object? datos) async {
  final caja = await _aes.encrypt(
    utf8.encode(jsonEncode(datos)),
    secretKey: SecretKey(clave),
    aad: utf8.encode(uso),
  );
  return caja.concatenation();
}

Future<Object?> _descifrar(List<int> clave, String uso, List<int> bytes) async {
  final claro = await _aes.decrypt(
    SecretBox.fromConcatenation(bytes, nonceLength: 12, macLength: 16),
    secretKey: SecretKey(clave),
    aad: utf8.encode(uso),
  );
  return jsonDecode(utf8.decode(claro));
}

Future<List<int>> _leer(Stream<List<int>> entrada, int maximo) async {
  final bytes = <int>[];
  await for (final parte in entrada) {
    bytes.addAll(parte);
    if (bytes.length > maximo) throw const FormatException('demasiado grande');
  }
  return bytes;
}

const _pide = 'neofy/pide';
const _da = 'neofy/da';
const _ruta = '/neofy/cuentas';

/// Lado del PC. Atiende a un solo móvil y se cierra al enviarle las cuentas o al
/// caducar el código.
class ServidorTraspaso {
  ServidorTraspaso._(
    this._servidor,
    this.enlace,
    this.caduca,
    this._cuentas,
    this._alEnviar,
  );

  static const Duration vida = Duration(minutes: 2);
  static const int _maxIntentos = 20;

  final HttpServer _servidor;
  final EnlaceTraspaso enlace;
  final DateTime caduca;
  final Future<Map<String, dynamic>> Function(Set<CuentaTraspaso> pide) _cuentas;
  final void Function(String movil, Set<CuentaTraspaso> enviadas)? _alEnviar;
  final _fin = Completer<void>();
  Timer? _reloj;
  bool _usado = false;
  int _intentos = 0;

  /// Termina al enviarse, caducar o cerrarse.
  Future<void> get cerrado => _fin.future;

  /// [cuentas] devuelve los datos de las que pide el móvil y el PC tiene.
  static Future<ServidorTraspaso> abrir({
    required Future<Map<String, dynamic>> Function(Set<CuentaTraspaso> pide)
    cuentas,
    void Function(String movil, Set<CuentaTraspaso> enviadas)? alEnviar,
    Duration vida = vida,
    List<String>? direcciones,
  }) async {
    final ips = direcciones ?? await direccionesLocales();
    if (ips.isEmpty) {
      throw const TraspasoException(
        'Conecta el PC a la misma red Wi-Fi que el móvil.',
      );
    }
    final azar = Random.secure();
    final servidor = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    final s = ServidorTraspaso._(
      servidor,
      EnlaceTraspaso(
        clave: List.generate(32, (_) => azar.nextInt(256)),
        puerto: servidor.port,
        direcciones: ips,
      ),
      DateTime.now().add(vida),
      cuentas,
      alEnviar,
    );
    s._reloj = Timer(vida, s.cerrar);
    servidor.listen(s._atender, onError: (_) {});
    return s;
  }

  Future<void> _atender(HttpRequest req) async {
    final res = req.response;
    try {
      if (_usado || req.method != 'POST' || req.uri.path != _ruta) {
        res.statusCode = HttpStatus.notFound;
        return;
      }
      if (++_intentos > _maxIntentos) {
        res.statusCode = HttpStatus.tooManyRequests;
        unawaited(cerrar());
        return;
      }
      final Map<dynamic, dynamic> peticion;
      try {
        peticion =
            await _descifrar(
                  enlace.clave,
                  _pide,
                  await _leer(req, 4096).timeout(const Duration(seconds: 5)),
                )
                as Map;
      } catch (_) {
        res.statusCode = HttpStatus.forbidden;
        return;
      }
      if (_usado) {
        res.statusCode = HttpStatus.notFound;
        return;
      }
      _usado = true;
      final pide = {
        for (final n in peticion['cuentas'] as List)
          ?CuentaTraspaso.values.asNameMap()[n],
      };
      final datos = await _cuentas(pide);
      res.add(await _cifrar(enlace.clave, _da, datos));
      await res.close();
      _alEnviar?.call('${peticion['movil'] ?? ''}', {
        for (final n in datos.keys) ?CuentaTraspaso.values.asNameMap()[n],
      });
      await cerrar();
    } catch (_) {
      res.statusCode = HttpStatus.internalServerError;
    } finally {
      try {
        await res.close();
      } catch (_) {}
    }
  }

  Future<void> cerrar() async {
    if (_fin.isCompleted) return;
    _fin.complete();
    _reloj?.cancel();
    await _servidor.close();
  }

  static final _virtual = RegExp(
    r'docker|veth|virbr|br-|vethernet|wsl|virtualbox|vbox|vmware|vmnet|hyper-v|loopback',
    caseSensitive: false,
  );

  /// Direcciones con las que un móvil de la misma red puede llegar al PC.
  static Future<List<String>> direccionesLocales() async {
    final redes = await NetworkInterface.list(type: InternetAddressType.IPv4);
    final todas = [
      for (final r in redes)
        if (!_virtual.hasMatch(r.name))
          for (final d in r.addresses)
            if (!d.isLoopback && EnlaceTraspaso.esLocal(d.address)) d.address,
    ];
    // Las de casa, primero: las demás suelen ser VPN.
    todas.sort((a, b) => _orden(a).compareTo(_orden(b)));
    return todas.take(4).toList();
  }

  static int _orden(String ip) => ip.startsWith('192.168.')
      ? 0
      : ip.startsWith('10.')
      ? 1
      : 2;
}

/// Lado del móvil: pide al PC las cuentas que le faltan.
Future<Map<String, dynamic>> pedirCuentas(
  EnlaceTraspaso enlace,
  Set<CuentaTraspaso> pide, {
  required String movil,
}) async {
  final ip = await _alcanzable(enlace);
  final cliente = HttpClient()..connectionTimeout = const Duration(seconds: 4);
  try {
    final req = await cliente.postUrl(
      Uri.parse('http://$ip:${enlace.puerto}$_ruta'),
    );
    req.add(
      await _cifrar(enlace.clave, _pide, {
        'cuentas': [for (final c in pide) c.name],
        'movil': movil,
      }),
    );
    final res = await req.close().timeout(const Duration(seconds: 20));
    if (res.statusCode != HttpStatus.ok) {
      throw const TraspasoException(
        'El código ya no vale. Genera otro en el PC.',
      );
    }
    return (await _descifrar(enlace.clave, _da, await _leer(res, 256 * 1024))
            as Map)
        .cast<String, dynamic>();
  } on TraspasoException {
    rethrow;
  } catch (_) {
    throw const TraspasoException(
      'No se pudieron recibir las cuentas. Genera otro código en el PC.',
    );
  } finally {
    cliente.close(force: true);
  }
}

Future<String> _alcanzable(EnlaceTraspaso enlace) async {
  final primera = Completer<String>();
  var quedan = enlace.direcciones.length;
  for (final ip in enlace.direcciones) {
    unawaited(() async {
      try {
        final s = await Socket.connect(
          ip,
          enlace.puerto,
          timeout: const Duration(seconds: 4),
        );
        s.destroy();
        if (!primera.isCompleted) primera.complete(ip);
      } catch (_) {
        if (--quedan == 0 && !primera.isCompleted) {
          primera.completeError(
            const TraspasoException(
              'No se llega al PC. Comprueba que los dos usan la misma red Wi-Fi y que el cortafuegos permite NeoFy.',
            ),
          );
        }
      }
    }());
  }
  return primera.future;
}
