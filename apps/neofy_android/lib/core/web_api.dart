import 'dart:async';
import 'dart:convert';
import 'dart:io' show Directory, SocketException;

import 'package:http/http.dart' as http;
import 'package:neofy_core/models.dart';
import 'package:neofy_core/podcasts.dart';
import 'package:neofy_core/spotify_pathfinder.dart';

import 'clave.dart';
import 'idioma.dart';
import 'motor.dart';
import 'red.dart';
import 'sesion_web.dart';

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
    if (albumId != null) 'albumId': albumId,
    if (artistaId != null) 'artistaId': artistaId,
    if (duracionMs > 0) 'ms': duracionMs,
    if (fecha.isNotEmpty) 'fecha': fecha,
    if (descripcion.isNotEmpty) 'descripcion': descripcion,
  };

  /// Para enseñarla en el reproductor antes de que el motor la cargue.
  Pista get comoPista => Pista(
    uri: uri,
    nombre: nombre,
    artistas: subtitulo,
    album: '',
    duracionMs: duracionMs,
    portada: imagen,
  );

  Item conAlbum(String? album) => _con(imagen, album ?? albumId);

  Item conImagen(String? otra) => _con(imagen ?? otra, albumId);

  Item conSubtitulo(String s) => _con(imagen, albumId, s);

  Item _con(String? imagen, String? albumId, [String? subtitulo]) => Item(
    uri: uri,
    id: id,
    tipo: tipo,
    nombre: nombre,
    subtitulo: subtitulo ?? this.subtitulo,
    imagen: imagen,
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
    albumId: j['albumId'] as String?,
    artistaId: j['artistaId'] as String?,
    duracionMs: (j['ms'] as num?)?.toInt() ?? 0,
    fecha: j['fecha'] as String? ?? '',
    descripcion: j['descripcion'] as String? ?? '',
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
    return Fichas.recordar(Item(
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
    ));
  }
}

/// Las últimas canciones vistas, para poner en cola una lista sin volver a
/// preguntar por cada una.
abstract final class Fichas {
  static const _maximo = 3000;
  static final _vistas = <String, Item>{};

  static Item recordar(Item i) {
    if (!i.suena) return i;
    _vistas.remove(i.uri);
    if (_vistas.length >= _maximo) _vistas.remove(_vistas.keys.first);
    return _vistas[i.uri] = i;
  }

  static Item? de(String uri) => _vistas[uri];
  static void olvidar() => _vistas.clear();
}

/// Los modelos de escritorio, que vienen de la via interna, como [Item].
Item _item(Object x) => Fichas.recordar(_convertir(x));

Item _convertir(Object x) => switch (x) {
  final Track t => Item(
    uri: t.uri,
    id: t.id,
    tipo: t.uri.startsWith('spotify:episode:') ? 'episode' : 'track',
    nombre: t.name,
    subtitulo: t.artists,
    imagen: t.artMedium ?? t.artSmall,
    artistaId: t.listaDeArtistas.firstOrNull?.id,
    duracionMs: t.durationMs,
    fecha: t.addedAt?.toIso8601String() ?? '',
  ),
  final PodcastEpisode e => Item(
    uri: e.track.uri,
    id: e.track.id,
    tipo: 'episode',
    nombre: e.track.name,
    subtitulo: e.track.artists,
    imagen: e.track.artMedium ?? e.track.artSmall,
    duracionMs: e.track.durationMs,
    fecha: e.releaseDate,
    descripcion: e.description,
  ),
  final Album a => Item(
    uri: a.uri,
    id: a.id,
    tipo: 'album',
    nombre: a.name,
    subtitulo: a.artists,
    imagen: a.art,
    artistaId: a.listaDeArtistas.firstOrNull?.id,
    fecha: a.releaseDate ?? '',
  ),
  final Artist a => Item(uri: a.uri, id: a.id, tipo: 'artist', nombre: a.name, subtitulo: '', imagen: a.art),
  final Playlist p => Item(
    uri: p.uri,
    id: p.id,
    tipo: 'playlist',
    nombre: p.name,
    subtitulo: p.owner,
    imagen: p.art,
    propietario: p.ownerId.isEmpty ? null : p.ownerId,
  ),
  final Podcast p => Item(
    uri: 'spotify:show:${p.id}',
    id: p.id,
    tipo: 'show',
    nombre: p.name,
    subtitulo: p.publisher,
    imagen: p.art,
    descripcion: p.description,
  ),
  _ => throw ArgumentError('elemento desconocido: ${x.runtimeType}'),
};

Pagina _deApi(ApiPage<Object> p, int desde) => Pagina(
  p.items.map(_item).toList(),
  p.total ?? desde + p.items.length,
  p.hasMore,
  crudos: p.rawCount,
);

Pagina _entera(Iterable<Object> l) => Pagina(l.map(_item).toList(), l.length, false, crudos: l.length);

typedef _Via = SpotifyPathfinderClient;

class Dispositivo {
  const Dispositivo({required this.id, required this.nombre, required this.tipo, required this.activo});
  final String id;
  final String nombre;
  final String tipo; // computer, smartphone, speaker, tv...
  final bool activo;
}

typedef _Perfil = ({
  Artist? artist,
  List<Track> topTracks,
  List<Album> albums,
  List<Artist> relacionados,
  List<Album> apareceEn,
});

class Pagina {
  const Pagina(this.items, this.total, this.siguiente, {required this.crudos});
  final List<Item> items;
  final int total;
  final bool siguiente;

  /// Entradas que devolvio la API, incluidas las que no se pueden mostrar.
  final int crudos;

  Map<String, dynamic> toJson() => {'items': items, 'total': total, 'siguiente': siguiente, 'crudos': crudos};

  factory Pagina.desdeJson(Map<String, dynamic> j) => Pagina(
    [for (final i in j['items'] as List) Item.desdeJson(i as Map<String, dynamic>)],
    (j['total'] as num).toInt(),
    j['siguiente'] == true,
    crudos: (j['crudos'] as num).toInt(),
  );
}

/// Catalogo y biblioteca, por dos caminos:
/// - Con API key propia, la API oficial: cupo para uno solo y sin esperar a que
///   conecte la sesion de musica. Lo que no da a esa app sale por el otro.
/// - Sin ella, la via interna de Spotify, la misma que usa el escritorio. Aqui la
///   API oficial queda de reserva: su cupo se reparte entre todos los clientes con
///   el identificador de la sesion y suele estar agotado.
class WebApi {
  WebApi(this.motor, {http.Client? cliente, this.conInterna = true, this.clave, this.carpeta})
    : _http = cliente ?? crearCliente();

  /// Sesión de Spotify recibida del PC, si no es Premium.
  SesionWeb? web;
  SesionWeb? get _web => web?.activa ?? false ? web : null;

  SpotifyWebMetadata get metadatos => _meta;
  http.Client get cliente => _http;

  /// Nombre de usuario de la sesión web.
  Future<String?> usuarioWeb() async => (await _mia.meProfile())['id'] as String?;

  /// Todas las canciones de un contexto del motor, página a página.
  Stream<List<Item>> pistasDe(String contexto) async* {
    final partes = contexto.split(':');
    final id = partes.last;
    final Future<Pagina> Function(int desde) pedir;
    if (contexto.endsWith(':collection')) {
      pedir = meGustan;
    } else if (partes.length == 3 && partes[1] == 'playlist') {
      pedir = (d) => pistasDePlaylist(id, d);
    } else if (partes.length == 3 && partes[1] == 'album') {
      pedir = (d) => pistasDeAlbum(id, d);
    } else if (partes.length == 3 && partes[1] == 'show') {
      pedir = (d) => episodiosDe(id, d);
    } else if (partes.length == 3 && partes[1] == 'artist') {
      yield await popularesDe(id);
      return;
    } else {
      final i = Fichas.de(contexto);
      if (i != null) yield [i];
      return;
    }
    var desde = 0;
    while (desde < 5000) {
      final p = await pedir(desde);
      yield p.items;
      desde += p.crudos;
      if (!p.siguiente || p.crudos == 0) return;
    }
  }

  /// Programa y fecha de los episodios vistos, para reconocerlos en YouTube.
  late final FichasDeEpisodios fichas = FichasDeEpisodios(buscar: _pedirFichaDeEpisodio);

  Future<FichaEpisodio?> _pedirFichaDeEpisodio(String uri) => _pedirA(
    'fichaDeEpisodio',
    (v) => v.fichaDeEpisodio(uri.split(':').last),
    () async {
      final j = await _get('/episodes/${uri.split(':').last}');
      final programa = j['show'];
      final pista = Track.fromJson(j);
      if (programa is! Map<String, dynamic> || pista == null) return null;
      return FichaEpisodio(
        track: pista,
        programa: Podcast.fromJson(programa),
        fecha: DateTime.tryParse(j['release_date'] as String? ?? ''),
      );
    },
    publico: true,
  );

  /// Con el editor y la descripción del programa, que es lo que permite saber
  /// si un canal de YouTube es el suyo.
  Future<FichaEpisodio?> fichaDeEpisodio(Track episodio) async {
    final ficha = await fichas.de(episodio.uri);
    if (ficha == null || ficha.programa.publisher.isNotEmpty && ficha.programa.description.isNotEmpty) return ficha;
    Item? p;
    try {
      p = await elemento('spotify:show:${ficha.programa.id}');
    } catch (_) {
      // Con el nombre del programa basta para intentarlo.
    }
    if (p == null) return ficha;
    fichas.anotar(FichaEpisodio(track: ficha.track, programa: programaDe(p), fecha: ficha.fecha));
    return fichas.conocida(episodio.uri);
  }

  Future<String?> programaDeEpisodio(String uri) async {
    final id = (await fichas.de(uri))?.programa.id ?? '';
    return id.isEmpty ? null : 'spotify:show:$id';
  }

  static Podcast programaDe(Item show) => Podcast(
    id: show.id,
    name: show.nombre,
    publisher: show.subtitulo,
    description: show.descripcion,
    art: show.imagen,
  );

  /// Datos de una canción para reproducirla sin Premium.
  Future<Item?> fichaDe(String uri) async {
    final vista = Fichas.de(uri);
    if (vista != null && vista.duracionMs > 0) return vista;
    return await elemento(uri) ?? vista;
  }

  /// Donde recordar los identificadores de consulta que cambia Spotify.
  final Directory? carpeta;

  final ClaveSpotify? clave;
  bool get conClave => clave?.activa ?? false;

  /// Falso solo en pruebas de la API oficial.
  final bool conInterna;

  final Motor motor;
  final http.Client _http;
  String? _token;
  int _sesion = 0;
  Future<String>? _pidiendoToken;
  Future<String>? _pidiendoCliente;
  DateTime _caduca = DateTime.fromMillisecondsSinceEpoch(0);

  void olvidarToken() {
    _sesion++;
    _pidiendoToken = _pidiendoCliente = null;
    _token = null;
    _tokenCliente = null;
    _perfiles.clear();
    _discos.clear();
    _soloInternas.clear();
    _enCola.clear();
    Fichas.olvidar();
  }

  String? _tokenCliente;
  late final _meta = SpotifyWebMetadata(carpeta: carpeta == null ? null : () => carpeta!);

  late final _Via _mia = _Via(
    client: _http,
    getUserWebToken: ({bool forceRefresh = false}) => _obtenerToken(forzar: forceRefresh),
    getClientToken: () => _tokenCliente,
    getClientTokenExpiresAt: () => null,
    saveClientToken: (t, _) => _tokenCliente = t,
    getIdioma: () => idioma.value,
    metadata: _meta,
    autoAnonymousForPublic: false,
  );

  String? _tokenPublico;
  DateTime? _tokenPublicoCaduca;

  /// Sin cuenta: sirve para lo que cualquiera puede ver.
  late final _Via _publica = _Via(
    client: _http,
    getUserWebToken: ({bool forceRefresh = false}) async => null,
    getClientToken: () => _tokenPublico,
    getClientTokenExpiresAt: () => _tokenPublicoCaduca,
    saveClientToken: (t, c) {
      _tokenPublico = t;
      _tokenPublicoCaduca = c;
    },
    getIdioma: () => idioma.value,
    metadata: _meta,
  );

  /// Deja lista la via interna. Antes de conectar no hay a quien preguntar, y
  /// probar entonces con la API publica solo gasta su cupo: se avisa y la lista
  /// se vuelve a pedir sola al conectar.
  Future<void> _prepararInterna() async {
    await _meta.cargarCacheDiscoSiExiste();
    if (_web != null) return; // la propia vía pide el token de cliente
    if (_tokenCliente != null && _token != null && DateTime.now().isBefore(_caduca)) return;
    if (!motor.conectado && motor.conCuenta) await _esperarSesion();
    if (_tokenCliente != null) return;
    final sesion = _sesion;
    final solicitud = _pidiendoCliente ??= motor.tokenCliente();
    final String t;
    try {
      t = await solicitud;
    } finally {
      if (identical(_pidiendoCliente, solicitud)) _pidiendoCliente = null;
    }
    if (sesion != _sesion) throw ApiException(401, tr('Sin conexión con Spotify'));
    if (t.isNotEmpty) {
      _tokenCliente = t;
    } else if (!motor.conectado) {
      throw ApiException(401, tr('Sin conexión con Spotify'));
    }
    // Conectado y sin token de cliente: la propia via pide uno.
  }

  /// La sesion guardada suele tardar uno o dos segundos en entrar: se espera a
  /// eso en vez de dar un error que habria que reintentar.
  Future<void> _esperarSesion() async {
    final lista = Completer<void>();
    void mirar() {
      if (!lista.isCompleted && (motor.conectado || !motor.conCuenta)) lista.complete();
    }

    motor.addListener(mirar);
    try {
      await lista.future.timeout(const Duration(seconds: 12), onTimeout: () {});
    } finally {
      motor.removeListener(mirar);
    }
  }

  /// [publico]: lo puede ver cualquiera, asi que tambien vale sin la cuenta.
  /// [propia]: con API key se pregunta antes a la API oficial.
  /// [cambia]: modifica algo. Tras un fallo a medias no se repite por otra via.
  Future<T> _pedirA<T>(
    String que,
    Future<T> Function(_Via v) interna,
    Future<T> Function() oficial, {
    bool publico = false,
    bool propia = true,
    bool cambia = false,
  }) async {
    ApiException? rechazo;
    if (propia && conClave) {
      try {
        return await oficial();
      } on ApiException catch (e) {
        if (cambia && e.codigo >= 500) rethrow;
        motor.anotar('$que: API propia ${e.codigo}');
        rechazo = e;
      }
    }
    if (conInterna) {
      await _prepararInterna();
      for (final v in [_mia, if (publico) _publica]) {
        try {
          return await interna(v);
        } on ApiException {
          rethrow; // sin sesion no hay otra via que probar
        } on http.ClientException {
          rethrow;
        } on SocketException {
          rethrow;
        } catch (e) {
          final m = e is SpotifyPathfinderException ? '${e.status}' : '${e.runtimeType}';
          motor.anotar('$que: vía ${identical(v, _mia) ? 'interna' : 'pública'} $m');
        }
      }
    }
    if (rechazo != null) throw rechazo;
    return oficial();
  }

  Future<String> _tokenOficial({bool forzar = false}) async {
    if (!conClave) return _obtenerToken(forzar: forzar);
    try {
      return await clave!.token(forzar: forzar);
    } on ClaveRechazada {
      throw ApiException(401, tr('Spotify ya no acepta tu API key. Vuelve a entrar con ella en Ajustes.'));
    }
  }

  Future<String> _obtenerToken({bool forzar = false}) async {
    if (!forzar && _token != null && DateTime.now().isBefore(_caduca)) return _token!;
    // Las secciones de Inicio comparten la misma petición nativa.
    final sesion = _sesion;
    if (_web case final w?) {
      try {
        return await w.token(forzar: forzar);
      } on SesionWebCaducada {
        throw ApiException(401, tr('Tu sesión de Spotify ha caducado. Escanea otra vez el código QR del PC.'));
      }
    }
    final solicitud = _pidiendoToken ??= motor.token();
    final String t;
    try {
      t = await solicitud;
    } finally {
      if (identical(_pidiendoToken, solicitud)) _pidiendoToken = null;
    }
    if (sesion != _sesion) throw ApiException(401, tr('Sin conexión con Spotify'));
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

  /// Hasta cuando no insistir. El cupo de la clave propia es otro.
  final _frenadas = <bool, DateTime>{};

  ApiException _limitada() =>
      ApiException(429, tr('Spotify ha limitado las peticiones. Prueba en unos minutos.'));

  Future<Object?> _pedir(String metodo, String ruta, [Map<String, String>? q, Object? cuerpo]) async {
    final mia = conClave;
    if (_frenadas[mia] case final hasta? when DateTime.now().isBefore(hasta)) throw _limitada();
    final uri = Uri.https('api.spotify.com', '/v1$ruta', q);
    var caducado = false;
    for (var intento = 0; intento < 3; intento++) {
      final peticion = http.Request(metodo, uri)
        ..headers['Authorization'] = 'Bearer ${await _tokenOficial(forzar: caducado)}'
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
        // Hay otra via: esperar aqui solo retrasa la respuesta.
        if (espera > (conInterna ? 1 : 10) || intento == 2) {
          // Insistir antes de tiempo alarga el castigo.
          _frenadas[mia] = DateTime.now().add(Duration(seconds: espera));
          motor.anotar('$ruta: API limitada $espera s');
          throw _limitada();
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

  Future<Pagina> misPlaylists(int desde) => _pedirA(
    'misPlaylists',
    (v) async => _deApi(await v.myPlaylists(offset: desde), desde),
    () async => _pagina(await _get('/me/playlists', {'limit': '50', 'offset': '$desde'}), tipo: 'playlist'),
  );

  Future<Pagina> meGustan(int desde) => _pedirA(
    'meGustan',
    (v) async => _deApi(await v.savedTracks(offset: desde), desde),
    () async => _pagina(await _get('/me/tracks', {'limit': '50', 'offset': '$desde'}), tipo: 'track'),
  );

  Future<Pagina> misAlbumes(int desde) => _pedirA(
    'misAlbumes',
    (v) async => _deApi(await v.myAlbums(offset: desde), desde),
    () async => _pagina(await _get('/me/albums', {'limit': '50', 'offset': '$desde'}), tipo: 'album'),
  );

  String? _cursorArtistas;
  bool _cursorOficial = false;

  /// Artistas seguidos: la API pagina por el ultimo artista, no por posicion.
  Future<Pagina> misArtistas(int desde) => _pedirA(
    'misArtistas',
    (v) async {
      if (desde == 0) {
        _cursorArtistas = null;
        _cursorOficial = false;
      }
      if (_cursorOficial) throw ApiException(0, tr('No se pudo completar la petición'));
      final r = await v.followedArtists(after: _cursorArtistas);
      _cursorArtistas = r.nextAfter;
      return Pagina(
        r.items.map(_item).toList(),
        desde + r.items.length,
        r.nextAfter != null,
        crudos: r.items.length,
      );
    },
    () => _artistasOficial(desde),
  );

  Future<Pagina> _artistasOficial(int desde) async {
    if (desde == 0) {
      _cursorArtistas = null;
      _cursorOficial = true;
    }
    if (!_cursorOficial) throw ApiException(404, tr('No se pudo completar la petición'));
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

  Future<Pagina> misProgramas(int desde) => _pedirA(
    'misProgramas',
    (v) async => _entera(await v.misProgramas()),
    () async => _pagina(await _get('/me/shows', {'limit': '50', 'offset': '$desde'}), tipo: 'show'),
  );

  /// Con [programa] cada episodio lleva su nombre, que Spotify no repite aquí.
  Future<Pagina> episodiosDe(String id, int desde, {Item? programa}) async {
    if (programa != null && programa.nombre.isNotEmpty) _programas[id] = programa;
    final pedida = _episodiosDe(id, desde);
    programa ??= _programas[id];
    if (programa == null) {
      try {
        programa = await elemento('spotify:show:$id');
        if (programa != null) _programas[id] = programa;
      } catch (_) {
        // Sin su nombre los episodios se oyen igual.
      }
    }
    final p = await pedida;
    final nombre = programa?.nombre ?? '';
    final items = [
      for (final e in p.items)
        e.subtitulo.isNotEmpty || nombre.isEmpty ? e : Fichas.recordar(e.conSubtitulo(nombre)),
    ];
    for (final e in items) {
      fichas.anotar(FichaEpisodio(
        track: Track(
          id: e.id,
          uri: e.uri,
          name: e.nombre,
          artists: e.subtitulo,
          album: e.subtitulo,
          artSmall: null,
          artMedium: e.imagen,
          durationMs: e.duracionMs,
          isLocal: false,
        ),
        programa: programa == null
            ? Podcast(id: id, name: e.subtitulo, publisher: '', description: '', art: null)
            : programaDe(programa),
        fecha: DateTime.tryParse(e.fecha),
      ));
    }
    return Pagina(items, p.total, p.siguiente, crudos: p.crudos);
  }

  final _programas = <String, Item>{};

  Future<Pagina> _episodiosDe(String id, int desde) => _pedirA(
    'episodiosDe',
    (v) async => _deApi(await v.podcastEpisodes(id, offset: desde, limit: 50), desde),
    () async => _pagina(await _get('/shows/$id/episodes', {'limit': '50', 'offset': '$desde'}), tipo: 'episode'),
    publico: true,
  );

  /// Ficha de un elemento cualquiera a partir de su URI.
  Future<Item?> elemento(String uri) => _pedirA(
    'elemento',
    (v) => _elementoInterno(v, uri),
    () => _elementoOficial(uri),
    publico: true,
  );

  Future<Item?> _elementoOficial(String uri) async {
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

  Future<Pagina> pistasDePlaylist(String id, int desde) => _pedirA(
    'pistasDePlaylist',
    (v) async => _deApi((await v.playlistDetails(id, limit: 50, offset: desde)).tracks, desde),
    () => _playlistOficial(id, desde),
    publico: true,
    propia: !_soloInternas.contains(id),
  );

  /// A una app propia Spotify solo le abre las playlists de su dueño: las demas
  /// se piden directamente por la otra via.
  final _soloInternas = <String>{};

  Future<Pagina> _playlistOficial(String id, int desde) async {
    final q = {'limit': '50', 'offset': '$desde'};
    try {
      final p = _pagina(await _get('/playlists/$id/items', q), tipo: 'track');
      if (conClave && desde == 0 && p.crudos == 0 && p.total > 0) throw ApiException(403, '');
      return p;
    } on ApiException catch (e) {
      if (e.codigo != 403 && e.codigo != 404) rethrow;
      if (conClave && conInterna) {
        _soloInternas.add(id);
        rethrow;
      }
      return _pagina(await _get('/playlists/$id/tracks', q), tipo: 'track');
    }
  }

  Future<Item?> artista(String id) => _pedirA(
    'artista',
    (v) async => _ficha((await _perfil(v, id)).artist),
    () async => Item.desdeApi(await _get('/artists/$id'), tipo: 'artist'),
    publico: true,
    propia: false, // una sola consulta trae toda la pagina del artista
  );

  Future<Item?> album(String id) => _pedirA(
    'album',
    (v) async => _ficha((await _disco(v, id)).album),
    () async => Item.desdeApi(await _get('/albums/$id'), tipo: 'album'),
    publico: true,
  );

  /// Si Spotify no da las populares, salen de sus ultimos [discos].
  Future<List<Item>> popularesDe(String id, {int discos = 4}) => _pedirA(
    'popularesDe',
    (v) async => (await _perfil(v, id)).topTracks.map(_item).toList(),
    () => _popularesOficial(id, discos: discos),
    publico: true,
    propia: false,
  );

  Future<List<Item>> _popularesOficial(String id, {int discos = 4}) async {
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
  Future<List<Item>> discosDe(String id, {String grupos = 'album,single'}) => _pedirA(
    'discosDe',
    (v) async {
      final p = await _perfil(v, id);
      if (grupos == 'appears_on') return p.apareceEn.map(_item).toList();
      final vistos = <String>{};
      return [
        for (final a in p.albums)
          if (grupos.split(',').contains(a.albumGroup == 'single' ? 'single' : 'album') &&
              vistos.add(a.name.toLowerCase()))
            _item(a),
      ];
    },
    () => _discosOficial(id, grupos: grupos),
    publico: true,
    propia: false,
  );

  Future<List<Item>> _discosOficial(String id, {String grupos = 'album,single'}) async {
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
  Future<List<Item>> parecidosA(String id) => _pedirA(
    'parecidosA',
    (v) async => (await _perfil(v, id)).relacionados.map(_item).toList(),
    () => _parecidosOficial(id),
    publico: true,
    propia: false,
  );

  Future<List<Item>> _parecidosOficial(String id) async {
    try {
      final j = await _get('/artists/$id/related-artists');
      return _pagina({'items': j['artists']}, tipo: 'artist').items;
    } on ApiException {
      return const [];
    }
  }

  // ---- fichas de la via interna: una consulta trae toda la pagina ------

  static const _vigencia = Duration(minutes: 5);
  final _perfiles = <String, (DateTime, Object, Future<_Perfil>)>{};
  final _discos = <String, (DateTime, Object, Future<({Album? album, List<Track> tracks})>)>{};

  Future<T> _recordada<T>(Map<String, (DateTime, Object, Future<T>)> en, _Via v, String id, Future<T> Function() pedir) {
    final previa = en[id];
    if (previa != null && identical(previa.$2, v) && DateTime.now().difference(previa.$1) < _vigencia) {
      return previa.$3;
    }
    if (en.length > 20) en.remove(en.keys.first);
    final f = pedir();
    en[id] = (DateTime.now(), v, f);
    f.then<void>((_) {}, onError: (_) => en.remove(id));
    return f;
  }

  Future<_Perfil> _perfil(_Via v, String id) => _recordada(_perfiles, v, id, () => v.artistOverview(id));

  Future<({Album? album, List<Track> tracks})> _disco(_Via v, String id) => _recordada(_discos, v, id, () async {
    final r = await v.albumDetails(id);
    final pistas = [...r.tracks];
    while (pistas.length < (r.album?.totalTracks ?? 0)) {
      final mas = await v.albumDetails(id, offset: pistas.length);
      if (mas.tracks.isEmpty) break;
      pistas.addAll(mas.tracks);
    }
    return (album: r.album, tracks: pistas);
  });

  /// Sin ficha no hay respuesta util: que lo intente la via siguiente.
  Item _ficha(Object? x) => x == null ? throw SpotifyPathfinderException(404, 'sin ficha') : _item(x);

  Future<Item?> _elementoInterno(_Via v, String uri) async {
    final [_, tipo, id] = uri.split(':');
    switch (tipo) {
      case 'track':
        final r = await v.trackDetails(id);
        return _ficha(r?.track).conAlbum(r?.albumUri?.split(':').last);
      case 'album':
        return _ficha((await _disco(v, id)).album);
      case 'artist':
        return _ficha((await _perfil(v, id)).artist);
      case 'playlist':
        return _ficha((await v.playlistDetails(id, limit: 1)).playlist);
      case 'show':
        return _ficha(await v.podcastMetadata(id));
      default:
        return _ficha(null);
    }
  }

  /// Inicio con las secciones que prepara Spotify. Vacio si no las da.
  Future<List<(String, List<Item>)>> secciones() => _pedirA(
    'inicio',
    (v) async => [
      for (final s in await v.seccionesDeInicio())
        if (s.titulo.isNotEmpty) (s.titulo, s.elementos.map(_item).toList()),
    ],
    () async => const [],
    publico: true,
    propia: false,
  );

  // ---- playlists propias ----------------------------------------------

  Future<Item?> crearPlaylist(String nombre) => _pedirA(
    'crearPlaylist',
    (v) async => _item(await v.createPlaylist(nombre, username: motor.usuario ?? '')),
    () async => Item.desdeApi(
    await _pedir('POST', '/me/playlists', null, {'name': nombre, 'public': false}) as Map<String, dynamic>?,
    tipo: 'playlist',
  ),
    cambia: true,
  );

  Future<void> renombrarPlaylist(String id, String nombre) => _pedirA(
    'renombrarPlaylist',
    (v) => v.renombrarPlaylist(id, nombre),
    () => _pedir('PUT', '/playlists/$id', null, {'name': nombre}),
    cambia: true,
  );

  Future<void> anadirAPlaylist(String id, List<String> uris) => _pedirA(
    'anadirAPlaylist',
    (v) => v.addToPlaylist(id, uris),
    () => _pedir('POST', '/playlists/$id/items', null, {'uris': uris}),
    cambia: true,
  );

  Future<void> quitarDePlaylist(String id, String uri) => _pedirA(
    'quitarDePlaylist',
    (v) => v.removeFromPlaylist(id, [uri]),
    () => _pedir('DELETE', '/playlists/$id/items', null, {
    'tracks': [
      {'uri': uri},
    ],
  }),
    cambia: true,
  );

  // ---- dispositivos ----------------------------------------------------

  /// Lo que anuncia Spotify Connect a este movil; si aun no ha llegado, se pregunta.
  Future<Map<String, dynamic>> _cuenta() async {
    final j = await motor.estadoConnect();
    return j.isEmpty ? const {} : jsonDecode(j) as Map<String, dynamic>;
  }

  Future<List<Dispositivo>> dispositivos() async => [
    for (final d
        in (await _cuenta())['devices'] as List? ??
            (await _get('/me/player/devices'))['devices'] as List? ??
            const [])
      if (d is Map && d['id'] is String)
        Dispositivo(
          id: d['id'] as String,
          nombre: d['name'] as String? ?? '',
          tipo: (d['type'] as String? ?? '').toLowerCase(),
          activo: d['is_active'] == true,
        ),
  ];

  Future<void> transferir(String id, {required bool sonar}) => _oConnect(
    () => _pedir('PUT', '/me/player', null, {
      'device_ids': [id],
      'play': sonar,
    }),
    'transferir',
    id,
  );

  bool get _oficialPrimero => conClave || !conInterna;

  /// Orden de reproduccion: por Connect, o con API key por la API oficial, y si
  /// uno no la acepta por el otro.
  Future<void> _oConnect(Future<Object?> Function() oficial, String orden, String arg) async {
    if (motor.usaLibre && orden == 'encolar') {
      await motor.comando(orden, arg);
      return;
    }
    if (!_oficialPrimero) {
      if (await motor.comando(orden, arg) == null) return;
      await oficial();
      return;
    }
    try {
      await oficial();
    } on ApiException {
      final fallo = await motor.comando(orden, arg);
      if (fallo != null) throw ApiException(0, fallo);
    }
  }

  /// Lo que viene despues, tal como lo ve Spotify en el dispositivo activo.
  Future<List<Item>> cola() async {
    if (motor.usaLibre) {
      final fichas = await Future.wait([
        for (final u in motor.libre!.proximas) fichaDe(u).then<Item?>((i) => i, onError: (_) => null),
      ]);
      return fichas.nonNulls.toList();
    }
    if (!_oficialPrimero) return await _colaConnect() ?? await _colaOficial();
    try {
      return await _colaOficial();
    } on ApiException {
      final otra = await _colaConnect();
      if (otra == null) rethrow;
      return otra;
    }
  }

  Future<List<Item>> _colaOficial() async =>
      _pagina({'items': (await _get('/me/player/queue'))['queue']}, tipo: 'track').items;

  final _enCola = <String, Item>{};

  Future<List<Item>?> _colaConnect() async {
    final uris = (await _cuenta())['siguientes'] as List?;
    if (uris == null) return null;
    if (_enCola.length > 100) _enCola.clear();
    final fichas = await Future.wait([
      for (final u in uris.take(15).cast<String>())
        _enCola[u] != null
            ? Future<Item?>.value(_enCola[u])
            : elemento(u).then<Item?>((i) => i == null ? null : _enCola[u] = i, onError: (_) => null),
    ]);
    return fichas.nonNulls.toList();
  }

  /// Se dirige a este movil: nunca a otro dispositivo de la cuenta.
  Future<void> anadirACola(String uri) => _oConnect(
    () => _pedir('POST', '/me/player/queue', {
    'uri': uri,
    if (motor.dispositivo != null) 'device_id': motor.dispositivo!,
  }),
    'encolar',
    uri,
  );

  Future<bool> estaGuardado(String uri) => _pedirA(
    'estaGuardado',
    (v) async => uri.startsWith('spotify:playlist:')
        ? await v.isFollowingPlaylist(uri.split(':').last)
        : (await v.areEntitiesInLibrary([uri])).firstOrNull ?? false,
    () => _guardadoOficial(uri),
  );

  Future<bool> _guardadoOficial(String uri) async {
    final j = await _conSeguidores(
      uri,
      () => _pedir('GET', '/me/library/contains', {'uris': uri}),
      (id) => _pedir('GET', '/playlists/$id/followers/contains', {'ids': motor.usuario ?? ''}),
    );
    return j is List && j.isNotEmpty && j.first == true;
  }

  Future<void> guardar(String uri, bool si) => _pedirA('guardar', (v) {
    if (!uri.startsWith('spotify:playlist:')) return si ? v.addToLibrary([uri]) : v.removeFromLibrary([uri]);
    final id = uri.split(':').last;
    final yo = motor.usuario ?? '';
    return si ? v.followPlaylist(id, username: yo) : v.unfollowPlaylist(id, username: yo);
  }, () => _guardarOficial(uri, si), cambia: true);

  Future<void> _guardarOficial(String uri, bool si) {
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

  Future<Pagina> pistasDeAlbum(String id, int desde) => _pedirA(
    'pistasDeAlbum',
    (v) async => _entera((await _disco(v, id)).tracks),
    () async => _pagina(
    await _get('/albums/$id/tracks', {'limit': '50', 'offset': '$desde'}),
    tipo: 'track',
  ),
    publico: true,
  );

  Future<Map<String, List<Item>>> buscar(String texto) => _pedirA(
    'buscar',
    (v) async {
      final r = await v.searchDesktop(texto, limit: 10);
      List<Item> de(Iterable<Object> l) => l.map(_item).toList();
      return {
        'Canciones': de(r.tracks.items),
        'Álbumes': de(r.albums.items),
        'Artistas': de(r.artists.items),
        'Playlists': de(r.playlists.items),
        'Pódcasts': de(r.podcasts.items),
        'Episodios': de(r.episodios),
      };
    },
    () => _buscarOficial(texto),
    publico: true,
  );

  Future<Map<String, List<Item>>> _buscarOficial(String texto) async {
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
