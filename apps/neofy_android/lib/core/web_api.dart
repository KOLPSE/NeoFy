import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'motor.dart';

class ApiException implements Exception {
  ApiException(this.codigo, this.mensaje);
  final int codigo;
  final String mensaje;
  @override
  String toString() => mensaje;
}

/// Elemento ligero de catalogo: solo lo que pintan las listas.
class Item {
  const Item({
    required this.uri,
    required this.id,
    required this.tipo,
    required this.nombre,
    this.subtitulo = '',
    this.imagen,
  });

  final String uri;
  final String id;
  final String tipo; // track, album, artist, playlist
  final String nombre;
  final String subtitulo;
  final String? imagen;

  Map<String, dynamic> toJson() => {
    'uri': uri,
    'id': id,
    'tipo': tipo,
    'nombre': nombre,
    'subtitulo': subtitulo,
    'imagen': imagen,
  };

  factory Item.desdeJson(Map<String, dynamic> j) => Item(
    uri: j['uri'] as String,
    id: j['id'] as String,
    tipo: j['tipo'] as String,
    nombre: j['nombre'] as String,
    subtitulo: j['subtitulo'] as String? ?? '',
    imagen: j['imagen'] as String?,
  );

  /// Convierte un objeto de la API web (track, album, artist o playlist).
  static Item? desdeApi(Map<String, dynamic>? j, {String? tipo}) {
    if (j == null) return null;
    final uri = j['uri'] as String?;
    final id = j['id'] as String?;
    final t = tipo ?? j['type'] as String?;
    if (uri == null || id == null || t == null) return null;
    final imgs = (j['images'] ?? (j['album'] as Map?)?['images']) as List?;
    // La imagen mas pequena que cubra una miniatura: decodificar al tamaño de pantalla.
    String? imagen;
    if (imgs != null && imgs.isNotEmpty) {
      final orden = imgs.whereType<Map>().toList()
        ..sort(
          (a, b) => ((a['width'] ?? 9999) as num).compareTo((b['width'] ?? 9999) as num),
        );
      final buena = orden.firstWhere(
        (i) => ((i['width'] ?? 0) as num) >= 160,
        orElse: () => orden.last,
      );
      imagen = buena['url'] as String?;
    }
    final artistas = (j['artists'] as List?)
        ?.whereType<Map>()
        .map((a) => a['name'])
        .join(', ');
    final sub = switch (t) {
      'track' => artistas ?? '',
      'album' => artistas ?? '',
      'playlist' => (j['owner'] as Map?)?['display_name'] as String? ?? '',
      _ => '',
    };
    return Item(
      uri: uri,
      id: id,
      tipo: t,
      nombre: (j['name'] as String?) ?? '',
      subtitulo: sub,
      imagen: imagen,
    );
  }
}

class Pagina {
  const Pagina(this.items, this.total, this.siguiente);
  final List<Item> items;
  final int total;
  final bool siguiente;
}

/// Cliente minimo de la API web. El token sale de la sesion nativa (permisos
/// pedidos al motor), no de un segundo inicio de sesion.
class WebApi {
  WebApi(this.motor, {http.Client? cliente}) : _http = cliente ?? http.Client();

  final Motor motor;
  final http.Client _http;
  static const _scopes =
      'playlist-read-private,playlist-read-collaborative,user-library-read,user-read-private';
  String? _token;
  DateTime _caduca = DateTime.fromMillisecondsSinceEpoch(0);

  Future<String> _obtenerToken({bool forzar = false}) async {
    if (!forzar && _token != null && DateTime.now().isBefore(_caduca)) return _token!;
    final t = await motor.token(_scopes);
    if (t.isEmpty || t.startsWith('ERROR:')) {
      throw ApiException(401, 'Sin sesión de Spotify: $t');
    }
    _token = t;
    _caduca = DateTime.now().add(const Duration(minutes: 45));
    return t;
  }

  Future<Map<String, dynamic>> _get(String ruta, [Map<String, String>? q]) async {
    final uri = Uri.https('api.spotify.com', '/v1$ruta', q);
    for (var intento = 0; intento < 3; intento++) {
      final res = await _http
          .get(uri, headers: {'Authorization': 'Bearer ${await _obtenerToken(forzar: intento == 1)}'})
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      }
      if (res.statusCode == 401) continue; // renovar token y reintentar
      if (res.statusCode == 429) {
        final espera = int.tryParse(res.headers['retry-after'] ?? '') ?? 2;
        await Future<void>.delayed(Duration(seconds: espera.clamp(1, 10)));
        continue;
      }
      throw ApiException(res.statusCode, 'Spotify respondió ${res.statusCode}');
    }
    throw ApiException(0, 'No se pudo completar la petición');
  }

  Pagina _pagina(Map<String, dynamic> j, {String? tipo, String? clave}) {
    final lista = (clave == null ? j['items'] : j[clave]?['items']) as List? ?? const [];
    final items = <Item>[];
    for (final e in lista) {
      final m = e as Map<String, dynamic>?;
      final it = Item.desdeApi((m?['track'] as Map<String, dynamic>?) ?? m, tipo: tipo);
      if (it != null) items.add(it);
    }
    return Pagina(items, (j['total'] as num?)?.toInt() ?? items.length, j['next'] != null);
  }

  Future<Pagina> misPlaylists(int desde) async =>
      _pagina(await _get('/me/playlists', {'limit': '50', 'offset': '$desde'}), tipo: 'playlist');

  Future<Pagina> meGustan(int desde) async =>
      _pagina(await _get('/me/tracks', {'limit': '50', 'offset': '$desde'}), tipo: 'track');

  Future<Pagina> pistasDePlaylist(String id, int desde) async => _pagina(
    await _get('/playlists/$id/tracks', {'limit': '100', 'offset': '$desde'}),
    tipo: 'track',
  );

  Future<Pagina> pistasDeAlbum(String id, int desde) async => _pagina(
    await _get('/albums/$id/tracks', {'limit': '50', 'offset': '$desde'}),
    tipo: 'track',
  );

  Future<Map<String, List<Item>>> buscar(String texto) async {
    final j = await _get('/search', {
      'q': texto,
      'type': 'track,album,artist,playlist',
      'limit': '10',
    });
    List<Item> de(String clave, String tipo) =>
        _pagina(j[clave] as Map<String, dynamic>? ?? const {}, tipo: tipo).items;
    return {
      'Canciones': de('tracks', 'track'),
      'Álbumes': de('albums', 'album'),
      'Artistas': de('artists', 'artist'),
      'Listas': de('playlists', 'playlist'),
    };
  }

  void dispose() => _http.close();
}
