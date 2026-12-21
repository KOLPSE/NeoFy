import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'idioma.dart';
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
    this.propietario,
    this.fecha = '',
    this.descripcion = '',
  });

  final String uri;
  final String id;
  final String tipo; // track, album, artist, playlist, show, episode
  final String nombre;
  final String subtitulo;
  final String? imagen;
  final String? albumId;
  final String? artistaId;
  final int duracionMs;

  /// Usuario al que pertenece una playlist: solo las propias se editan.
  final String? propietario;

  /// Publicacion (discos y episodios) o fecha en que se añadio a una lista.
  final String fecha;
  final String descripcion;

  bool get suena => tipo == 'track' || tipo == 'episode';

  /// Enlace publico, para compartir.
  String? get enlace => uri.split(':').length == 3 ? 'https://open.spotify.com/$tipo/$id' : null;

  Map<String, dynamic> toJson() => {
    'uri': uri,
    'id': id,
    'tipo': tipo,
    'nombre': nombre,
    'subtitulo': subtitulo,
    'imagen': imagen,
    if (propietario != null) 'propietario': propietario,
  };

  Item conImagen(String? otra) => Item(
    uri: uri,
    id: id,
    tipo: tipo,
    nombre: nombre,
    subtitulo: subtitulo,
    imagen: imagen ?? otra,
    albumId: albumId,
    artistaId: artistaId,
    duracionMs: duracionMs,
    propietario: propietario,
    fecha: fecha,
    descripcion: descripcion,
  );

  factory Item.desdeJson(Map<String, dynamic> j) => Item(
    uri: j['uri'] as String,
    id: j['id'] as String,
    tipo: j['tipo'] as String,
    nombre: j['nombre'] as String,
    subtitulo: j['subtitulo'] as String? ?? '',
    imagen: j['imagen'] as String?,
    propietario: j['propietario'] as String?,
  );

  /// Convierte un objeto de la API web (track, album, artist o playlist).
  static Item? desdeApi(Map<String, dynamic>? j, {String? tipo, String? anadida}) {
    if (j == null) return null;
    final uri = j['uri'] as String?;
    final id = j['id'] as String?;
    // En una playlist puede haber episodios entre las canciones.
    final t = j['type'] == 'episode' ? 'episode' : tipo ?? j['type'] as String?;
    if (uri == null || id == null || t == null) return null;
    final programa = j['show'] as Map?;
    final imgs = (j['images'] ?? (j['album'] as Map?)?['images'] ?? programa?['images']) as List?;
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
      'show' => j['publisher'] as String? ?? '',
      'episode' => programa?['name'] as String? ?? '',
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
      propietario: (j['owner'] as Map?)?['id'] as String?,
      fecha: anadida ?? j['release_date'] as String? ?? '',
      descripcion: ((j['description'] as String?) ?? '').replaceAll(RegExp(r'<[^>]*>'), '').trim(),
    );
  }
}

class Dispositivo {
  const Dispositivo({required this.id, required this.nombre, required this.tipo, required this.activo});
  final String id;
  final String nombre;
  final String tipo; // computer, smartphone, speaker, tv...
  final bool activo;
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
      throw ApiException(
        401,
        t.contains('sin sesion') ? tr('Sin conexión con Spotify') : '${tr('Sin sesión de Spotify')}: $t',
      );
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

  Future<Object?> _pedir(String metodo, String ruta, [Map<String, String>? q, Object? cuerpo]) async {
    final uri = Uri.https('api.spotify.com', '/v1$ruta', q);
    var caducado = false;
    for (var intento = 0; intento < 3; intento++) {
      final peticion = http.Request(metodo, uri)
        ..headers['Authorization'] = 'Bearer ${await _obtenerToken(forzar: caducado)}'
        ..headers['Accept-Language'] = idioma.value;
      if (cuerpo != null) {
        peticion
          ..headers['Content-Type'] = 'application/json'
          ..body = jsonEncode(cuerpo);
      }
      caducado = false;
      final res = await http.Response.fromStream(
        await _http.send(peticion).timeout(const Duration(seconds: 15)),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        // Las ordenes (POST, PUT, DELETE) a veces contestan texto que no es JSON.
        if (res.bodyBytes.isEmpty) return null;
        try {
          return jsonDecode(utf8.decode(res.bodyBytes));
        } on FormatException {
          if (metodo != 'GET') return null;
          rethrow;
        }
      }
      if (res.statusCode == 401) {
        caducado = true; // renovar token y reintentar
        continue;
      }
      if (res.statusCode == 429) {
        final espera = int.tryParse(res.headers['retry-after'] ?? '') ?? 2;
        if (espera > 10) {
          throw ApiException(429, tr('Spotify ha limitado las peticiones. Prueba en unos minutos.'));
        }
        await Future<void>.delayed(Duration(seconds: espera.clamp(1, 10)));
        continue;
      }
      throw ApiException(res.statusCode, tr('Spotify respondió {n}', {'n': res.statusCode}));
    }
    throw ApiException(0, tr('No se pudo completar la petición'));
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
        if (dentro == null && m['uri'] == null) dentro = m['album'] ?? m['show'];
      }
      final it = Item.desdeApi(
        (dentro is Map<String, dynamic> ? dentro : null) ?? m,
        tipo: tipo,
        anadida: m?['added_at'] as String?,
      );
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

  String? _cursorArtistas;

  /// Artistas seguidos: la API pagina por el ultimo artista, no por posicion.
  Future<Pagina> misArtistas(int desde) async {
    if (desde == 0) _cursorArtistas = null;
    final j = await _get('/me/following', {
      'type': 'artist',
      'limit': '50',
      'after': ?_cursorArtistas,
    });
    final a = j['artists'] as Map<String, dynamic>? ?? const {};
    _cursorArtistas = (a['cursors'] as Map?)?['after'] as String?;
    final p = _pagina(a, tipo: 'artist');
    return Pagina(p.items, p.total, p.siguiente && _cursorArtistas != null, crudos: p.crudos);
  }

  Future<Pagina> misProgramas(int desde) async =>
      _pagina(await _get('/me/shows', {'limit': '50', 'offset': '$desde'}), tipo: 'show');

  Future<Pagina> episodiosDe(String id, int desde) async =>
      _pagina(await _get('/shows/$id/episodes', {'limit': '50', 'offset': '$desde'}), tipo: 'episode');

  /// Ficha de un elemento cualquiera a partir de su URI.
  Future<Item?> elemento(String uri) async {
    final [_, tipo, id] = uri.split(':');
    return Item.desdeApi(await _get('/${tipo}s/$id'), tipo: tipo);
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

  /// Si Spotify no da las populares, salen de sus ultimos [discos].
  Future<List<Item>> popularesDe(String id, {int discos = 4}) async {
    try {
      final j = await _get('/artists/$id/top-tracks', {'market': 'from_token'});
      final l = _pagina({'items': j['tracks']}, tipo: 'track').items;
      if (l.isNotEmpty) return l;
    } on ApiException catch (e) {
      if (e.codigo != 403 && e.codigo != 404) rethrow;
    }
    final suyos = await discosDe(id);
    final vistas = <String>{};
    return [
      for (final d in suyos.take(discos))
        for (final t in (await pistasDeAlbum(d.id, 0)).items)
          if (vistas.add(t.nombre.toLowerCase())) t.conImagen(d.imagen),
    ];
  }

  /// [grupos]: `album`, `single` o `appears_on`.
  Future<List<Item>> discosDe(String id, {String grupos = 'album,single'}) async {
    // Spotify rechaza mas de diez por pagina.
    final vistos = <String>{};
    final salida = <Item>[];
    for (var desde = 0; desde < 20; desde += 10) {
      final p = _pagina(
        await _get('/artists/$id/albums', {'limit': '10', 'offset': '$desde', 'include_groups': grupos}),
        tipo: 'album',
      );
      salida.addAll(p.items.where((d) => vistos.add(d.nombre.toLowerCase())));
      if (!p.siguiente) break;
    }
    return salida;
  }

  /// Spotify ya no los da a todas las cuentas: sin ellos no hay seccion.
  Future<List<Item>> parecidosA(String id) async {
    try {
      final j = await _get('/artists/$id/related-artists');
      return _pagina({'items': j['artists']}, tipo: 'artist').items;
    } on ApiException {
      return const [];
    }
  }

  // ---- playlists propias ----------------------------------------------

  Future<Item?> crearPlaylist(String nombre) async => Item.desdeApi(
    await _pedir('POST', '/me/playlists', null, {'name': nombre, 'public': false}) as Map<String, dynamic>?,
    tipo: 'playlist',
  );

  Future<void> renombrarPlaylist(String id, String nombre) =>
      _pedir('PUT', '/playlists/$id', null, {'name': nombre});

  Future<void> anadirAPlaylist(String id, List<String> uris) =>
      _pedir('POST', '/playlists/$id/items', null, {'uris': uris});

  Future<void> quitarDePlaylist(String id, String uri) => _pedir('DELETE', '/playlists/$id/items', null, {
    'tracks': [
      {'uri': uri},
    ],
  });

  // ---- dispositivos ----------------------------------------------------

  Future<List<Dispositivo>> dispositivos() async => [
    for (final d in (await _get('/me/player/devices'))['devices'] as List? ?? const [])
      if (d is Map && d['id'] is String)
        Dispositivo(
          id: d['id'] as String,
          nombre: d['name'] as String? ?? '',
          tipo: (d['type'] as String? ?? '').toLowerCase(),
          activo: d['is_active'] == true,
        ),
  ];

  Future<void> transferir(String id, {required bool sonar}) => _pedir('PUT', '/me/player', null, {
    'device_ids': [id],
    'play': sonar,
  });

  /// Lo que viene despues, tal como lo ve Spotify en el dispositivo activo.
  Future<List<Item>> cola() async {
    final j = await _get('/me/player/queue');
    return _pagina({'items': j['queue']}, tipo: 'track').items;
  }

  /// Se dirige a este movil: nunca a otro dispositivo de la cuenta.
  Future<void> anadirACola(String uri) => _pedir('POST', '/me/player/queue', {
    'uri': uri,
    if (motor.dispositivo != null) 'device_id': motor.dispositivo!,
  });

  Future<bool> estaGuardado(String uri) async {
    final j = await _conSeguidores(
      uri,
      () => _pedir('GET', '/me/library/contains', {'uris': uri}),
      (id) => _pedir('GET', '/playlists/$id/followers/contains', {'ids': motor.usuario ?? ''}),
    );
    return j is List && j.isNotEmpty && j.first == true;
  }

  Future<void> guardar(String uri, bool si) {
    final metodo = si ? 'PUT' : 'DELETE';
    return _conSeguidores(
      uri,
      () => _pedir(metodo, '/me/library', {'uris': uri}),
      (id) => _pedir(metodo, '/playlists/$id/followers'),
    );
  }

  /// Las playlists se siguen con otra ruta en las cuentas donde la biblioteca
  /// comun no las admite.
  Future<Object?> _conSeguidores(
    String uri,
    Future<Object?> Function() biblioteca,
    Future<Object?> Function(String id) seguidores,
  ) async {
    try {
      return await biblioteca();
    } on ApiException catch (e) {
      if (!uri.startsWith('spotify:playlist:') || !const {400, 403, 404}.contains(e.codigo)) rethrow;
      return seguidores(uri.split(':').last);
    }
  }

  Future<Pagina> pistasDeAlbum(String id, int desde) async => _pagina(
    await _get('/albums/$id/tracks', {'limit': '50', 'offset': '$desde'}),
    tipo: 'track',
  );

  Future<Map<String, List<Item>>> buscar(String texto) async {
    final j = await _get('/search', {
      'q': texto,
      'type': 'track,album,artist,playlist,show,episode',
      'limit': '10',
    });
    List<Item> de(String clave, String tipo) =>
        _pagina(j[clave] as Map<String, dynamic>? ?? const {}, tipo: tipo).items;
    return {
      'Canciones': de('tracks', 'track'),
      'Álbumes': de('albums', 'album'),
      'Artistas': de('artists', 'artist'),
      'Playlists': de('playlists', 'playlist'),
      'Pódcasts': de('shows', 'show'),
      'Episodios': de('episodes', 'episode'),
    };
  }

  void dispose() => _http.close();
}
