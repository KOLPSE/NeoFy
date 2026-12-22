import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'red.dart';

/// Spotify ya no acepta la autorizacion guardada: hay que volver a entrar.
class ClaveRechazada implements Exception {}

/// La app de Spotify de cada uno (su Client ID, el mismo que en escritorio). Con
/// ella la API oficial tiene cupo propio y contesta sin esperar a la sesion de
/// musica. Vive en el almacenamiento privado; no hay Client Secret.
class ClaveSpotify extends ChangeNotifier {
  ClaveSpotify({this.archivo, http.Client? cliente}) : _http = cliente ?? crearCliente();

  final File? archivo;
  final http.Client _http;

  String clientId = '';
  String? _acceso;
  String? _refresco;
  DateTime _caduca = DateTime.fromMillisecondsSinceEpoch(0);

  /// Habia una autorizacion y Spotify la retiro.
  bool rechazada = false;

  bool get activa => clientId.isNotEmpty && _refresco != null;

  static Future<ClaveSpotify> abrir(String dir, {http.Client? cliente}) async {
    final c = ClaveSpotify(archivo: File(p.join(dir, 'clave.json')), cliente: cliente);
    try {
      final j = jsonDecode(await c.archivo!.readAsString()) as Map<String, dynamic>;
      c
        ..clientId = j['cliente'] as String? ?? ''
        .._acceso = j['acceso'] as String?
        .._refresco = j['refresco'] as String?
        ..rechazada = j['rechazada'] == true
        .._caduca = DateTime.fromMillisecondsSinceEpoch((j['caduca'] as num?)?.toInt() ?? 0);
    } catch (_) {
      // Primera vez, o un archivo a medias: se empieza sin clave.
    }
    return c;
  }

  Future<void> _escribir() async {
    final f = archivo;
    if (f == null) return;
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(
      jsonEncode({
        'cliente': clientId,
        'acceso': _acceso,
        'refresco': _refresco,
        'rechazada': rechazada,
        'caduca': _caduca.millisecondsSinceEpoch,
      }),
      flush: true,
    );
    await tmp.rename(f.path);
  }

  void _aplicar(Map<String, dynamic> r) {
    _acceso = r['access_token'] as String?;
    _refresco = r['refresh_token'] as String? ?? _refresco;
    _caduca = DateTime.now().add(Duration(seconds: (r['expires_in'] as num?)?.toInt() ?? 3600));
  }

  /// [respuesta] de `/api/token` al terminar la autorizacion.
  Future<void> guardar(String id, Map<String, dynamic> respuesta) async {
    clientId = id;
    _refresco = null;
    rechazada = false;
    _aplicar(respuesta);
    await _escribir();
    notifyListeners();
  }

  Future<void>? _renovando;

  Future<String> token({bool forzar = false}) async {
    final a = _acceso;
    if (!forzar && a != null && DateTime.now().isBefore(_caduca.subtract(const Duration(minutes: 1)))) return a;
    await (_renovando ??= _renovar().whenComplete(() => _renovando = null));
    return _acceso ?? (throw ClaveRechazada());
  }

  Future<void> _renovar() async {
    final refresco = _refresco;
    if (refresco == null) throw ClaveRechazada();
    final res = await _http
        .post(
          Uri.https('accounts.spotify.com', '/api/token'),
          body: {'grant_type': 'refresh_token', 'refresh_token': refresco, 'client_id': clientId},
        )
        .timeout(const Duration(seconds: 15));
    if (_refresco != refresco) return; // se cerro o se cambio mientras tanto
    if (res.statusCode == 200) {
      _aplicar(jsonDecode(res.body) as Map<String, dynamic>);
      await _escribir();
      return;
    }
    if (res.statusCode == 400 || res.statusCode == 401) {
      _acceso = _refresco = null;
      rechazada = true;
      await _escribir();
      notifyListeners();
      throw ClaveRechazada();
    }
    throw http.ClientException('accounts.spotify.com: ${res.statusCode}');
  }

  /// Cierra la sesion; el Client ID se queda para volver a entrar.
  Future<void> cerrar() async {
    _acceso = _refresco = null;
    rechazada = false;
    await _escribir();
    notifyListeners();
  }

  Future<void> olvidar() {
    clientId = '';
    return cerrar();
  }
}
