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
    this.albumId,
    this.artistaId,
    this.duracionMs = 0,
  });

  final String uri;
  final String id;
  final String tipo; // track, album, artist, playlist
  final String nombre;
  final String subtitulo;
  final String? imagen;
  final String? albumId;
  final String? artistaId;
  final int duracionMs;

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
    // La imagen mas pequena que cubra una tarjeta: se decodifica al tamaño de pantalla.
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
      albumId: (j['album'] as Map?)?['id'] as String?,
      artistaId: (j['artists'] as List?)?.whereType<Map>().firstOrNull?['id'] as String?,
      duracionMs: (j['duration_ms'] as num?)?.toInt() ?? 0,
    );
  }
}

class Pagina {
  const Pagina(this.items, this.total, this.siguiente, {required this.crudos});
  final List<Item> items;
  final int total;
  final bool siguiente;

  /// Entradas que devolvio la API, incluidas las que no se pueden mostrar.
  final int crudos;
}

/// Cliente minimo de la API web. El token sale de la sesion nativa, que lo
/// guarda y renueva; aqui solo se retiene unos minutos.
class WebApi {
  WebApi(this.motor, {http.Client? cliente}) : _http = cliente ?? http.Client();

  final Motor motor;
  final http.Client _http;
  String? _token;
  DateTime _caduca = DateTime.fromMillisecondsSinceEpoch(0);

  void olvidarToken() => _token = null;

  Future<String> _obtenerToken({bool forzar = false}) async {
    if (!forzar && _token != null && DateTime.now().isBefore(_caduca)) return _token!;
    final t = await motor.token();
    if (t.isEmpty || t.startsWith('ERROR:')) {
      throw ApiException(401, 'Sin sesión de Spotify: $t');
    }
    _token = t;
    _caduca = DateTime.now().add(const Duration(minutes: 5));
    return t;
  }

  Future<Map<String, dynamic>> _get(String ruta, [Map<String, String>? q]) async =>
      switch (await _pedir('GET', ruta, q)) {
        final Map<String, dynamic> j => j,
        _ => const {},
      };

  Future<Object?> _pedir(String metodo, String ruta, [Map<String, String>? q]) async {
    final uri = Uri.https('api.spotify.com', '/v1$ruta', q);
    var caducado = false;
    for (var intento = 0; intento < 3; intento++) {
      final peticion = http.Request(metodo, uri)
        ..headers['Authorization'] = 'Bearer ${await _obtenerToken(forzar: caducado)}';
      caducado = false;
      final res = await http.Response.fromStream(
        await _http.send(peticion).timeout(const Duration(seconds: 15)),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return res.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(res.bodyBytes));
      }
      if (res.statusCode == 401) {
        caducado = true; // renovar token y reintentar
        continue;
      }
      if (res.statusCode == 429) {
        final espera = int.tryParse(res.headers['retry-after'] ?? '') ?? 2;
        if (espera > 10) {
          throw ApiException(429, 'Spotify ha limitado las peticiones. Prueba en unos minutos.');
        }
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
      // Las playlists traen `item` (o `track`, el nombre antiguo) y la
      // biblioteca `track` o `album`; en el resto el objeto va suelto. En una
      // cancion `album` es un dato suyo, no el elemento.
      Object? dentro;
      if (m != null) {
        dentro = m['item'] ?? m['track'];
        if (dentro == null && m['uri'] == null) dentro = m['album'];
      }
      final it = Item.desdeApi((dentro is Map<String, dynamic> ? dentro : null) ?? m, tipo: tipo);
      if (it != null) items.add(it);
    }
    return Pagina(
      items,
      (j['total'] as num?)?.toInt() ?? items.length,
      j['next'] != null,
      crudos: lista.length,
    );
  }

  Future<Pagina> misPlaylists(int desde) async =>
      _pagina(await _get('/me/playlists', {'limit': '50', 'offset': '$desde'}), tipo: 'playlist');

  Future<Pagina> meGustan(int desde) async =>
      _pagina(await _get('/me/tracks', {'limit': '50', 'offset': '$desde'}), tipo: 'track');

  Future<Pagina> misAlbumes(int desde) async =>
      _pagina(await _get('/me/albums', {'limit': '50', 'offset': '$desde'}), tipo: 'album');

  /// Artistas seguidos (la API pagina por cursor; basta la primera tanda).
  Future<Pagina> misArtistas(int desde) async {
    final j = await _get('/me/following', {'type': 'artist', 'limit': '50'});
    final p = _pagina(j, tipo: 'artist', clave: 'artists');
    return Pagina(p.items, p.items.length, false, crudos: p.crudos);
  }

  Future<List<Item>> recientes() async {
    final p = _pagina(await _get('/me/player/recently-played', {'limit': '40'}), tipo: 'track');
    final vistas = <String>{};
    return p.items.where((i) => vistas.add(i.uri)).toList();
  }

  Future<List<Item>> misArtistasTop() async => _pagina(
    await _get('/me/top/artists', {'limit': '20', 'time_range': 'short_term'}),
    tipo: 'artist',
  ).items;

  Future<List<Item>> masEscuchadas() async => _pagina(
    await _get('/me/top/tracks', {'limit': '20', 'time_range': 'short_term'}),
    tipo: 'track',
  ).items;

  Future<List<Item>> novedades() async => _pagina(
    await _get('/browse/new-releases', {'limit': '20'}),
    tipo: 'album',
    clave: 'albums',
  ).items;

  Future<Pagina> pistasDePlaylist(String id, int desde) async {
    final q = {'limit': '50', 'offset': '$desde'};
    try {
      return _pagina(await _get('/playlists/$id/items', q), tipo: 'track');
    } on ApiException catch (e) {
      if (e.codigo != 403 && e.codigo != 404) rethrow;
      return _pagina(await _get('/playlists/$id/tracks', q), tipo: 'track');
    }
  }

  Future<Item?> artista(String id) async =>
      Item.desdeApi(await _get('/artists/$id'), tipo: 'artist');

  Future<Item?> album(String id) async => Item.desdeApi(await _get('/albums/$id'), tipo: 'album');

  Future<List<Item>> popularesDe(String id) async {
    final j = await _get('/artists/$id/top-tracks', {'market': 'from_token'});
    return _pagina({'items': j['tracks']}, tipo: 'track').items;
  }

  Future<List<Item>> discosDe(String id) async => _pagina(
    await _get('/artists/$id/albums', {'limit': '20', 'include_groups': 'album,single'}),
    tipo: 'album',
  ).items;

  Future<bool> estaGuardado(String uri) async {
    final j = await _pedir('GET', '/me/library/contains', {'uris': uri});
    return j is List && j.isNotEmpty && j.first == true;
  }

  Future<void> guardar(String uri, bool si) =>
      _pedir(si ? 'PUT' : 'DELETE', '/me/library', {'uris': uri});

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
