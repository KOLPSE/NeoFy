import 'dart:convert';

import 'package:http/http.dart' as http;

/// Qué sabe Spotify de un Client ID.
enum ResultadoClientId {
  /// Spotify tiene una app con ese Client ID.
  reconocido,

  /// Spotify no conoce ese Client ID.
  desconocido,

  /// No se pudo preguntar (sin red, tiempo agotado, Spotify caído).
  sinConexion,
}

typedef ComprobadorClientId = Future<ResultadoClientId> Function(String id);

/// Un Client ID son 32 caracteres hexadecimales.
final RegExp _reClientId = RegExp(r'^[0-9a-fA-F]{32}$');

bool esClientIdValido(String id) => _reClientId.hasMatch(id);

/// Pregunta a Spotify si el Client ID existe, sin cuenta ni secretos.
///
/// Intercambia un código inventado en `/api/token`: con un Client ID que no
/// existe Spotify contesta `invalid_client`; con uno real, `invalid_grant`
/// (el código es falso). No se envía nada de la cuenta del usuario.
Future<ResultadoClientId> comprobarClientIdEnSpotify(
  String id, {
  http.Client? cliente,
  Duration espera = const Duration(seconds: 8),
}) async {
  final propio = cliente == null;
  final conexion = cliente ?? http.Client();
  try {
    final res = await conexion
        .post(
          Uri.https('accounts.spotify.com', '/api/token'),
          body: {
            'grant_type': 'authorization_code',
            'code': 'comprobacion',
            'redirect_uri': 'http://127.0.0.1/callback',
            'client_id': id,
            'code_verifier': List.filled(64, 'a').join(),
          },
        )
        .timeout(espera);
    if (res.statusCode >= 500 || res.statusCode == 429) {
      return ResultadoClientId.sinConexion;
    }
    String error = '';
    try {
      final j = jsonDecode(res.body);
      if (j is Map) error = j['error']?.toString() ?? '';
    } catch (_) {}
    if (error == 'invalid_client') return ResultadoClientId.desconocido;
    if (error.isEmpty) return ResultadoClientId.sinConexion;
    return ResultadoClientId.reconocido;
  } catch (_) {
    return ResultadoClientId.sinConexion;
  } finally {
    if (propio) conexion.close();
  }
}
