import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:neofy_core/spotify_pathfinder.dart';

import 'boveda.dart';

/// Spotify ya no acepta la sesión que dio el PC.
class SesionWebCaducada implements Exception {}

/// Sesión de Spotify sin Premium recibida del PC con el QR. Da los mismos
/// tokens que la web de Spotify: sirve para la biblioteca y las búsquedas.
class SesionWeb {
  SesionWeb({required this.boveda, required this.meta, required this._http});

  static const _nombre = 'spotify_web';

  final Boveda boveda;
  final SpotifyWebMetadata meta;
  final http.Client _http;

  String? _cookie;
  String? _token;
  DateTime _caduca = DateTime.fromMillisecondsSinceEpoch(0);
  Future<String>? _pidiendo;

  /// Spotify la rechazó: hay que volver a recibirla.
  bool caducada = false;

  bool get activa => (_cookie ?? '').isNotEmpty;

  Future<void> abrir() async => _cookie = await boveda.leer(_nombre);

  Future<void> guardar(String cookie) async {
    await boveda.guardar(_nombre, cookie);
    _cookie = cookie;
    _token = null;
    caducada = false;
  }

  Future<void> cerrar() async {
    _cookie = _token = null;
    await boveda.borrar(_nombre);
  }

  Future<String> token({bool forzar = false}) async {
    if (!forzar && _token != null && DateTime.now().isBefore(_caduca)) return _token!;
    return _pidiendo ??= _pedir().whenComplete(() {
      _pidiendo = null;
    });
  }

  Future<String> _pedir() async {
    final cookie = _cookie;
    if (cookie == null) throw SesionWebCaducada();
    final r = await meta.requestApiToken(_http, spDc: cookie);
    final j = r.json;
    if (r.statusCode == 401 || r.statusCode == 403 || (r.statusCode == 200 && j?['isAnonymous'] == true)) {
      caducada = true;
      throw SesionWebCaducada();
    }
    final token = j?['accessToken']?.toString() ?? '';
    if (r.statusCode != 200 || token.isEmpty) throw http.ClientException('open.spotify.com: ${r.statusCode}');
    if (cookie != _cookie) throw SesionWebCaducada();
    final ms = (j!['accessTokenExpirationTimestampMs'] as num?)?.toInt() ?? 0;
    _caduca = ms > 0
        ? DateTime.fromMillisecondsSinceEpoch(ms).subtract(const Duration(minutes: 2))
        : DateTime.now().add(const Duration(minutes: 30));
    return _token = token;
  }
}
