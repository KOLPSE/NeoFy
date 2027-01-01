import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;

import 'models.dart';
import 'podcasts.dart';
import 'track_matcher.dart';

const String _kVersionCliente = '1.20261206.14.00';
const String _kOrigen = 'https://music.youtube.com';
const String _kFiltroPodcasts = 'EgWKAQJQAWoMEA4QChADEAQQCRAF';
const String _kFiltroVideos = 'EgWKAQIQAWoMEA4QChADEAQQCRAF';

/// Petición a YouTube Music. [ruta] es `search` o `browse`.
typedef PeticionYouTube =
    Future<Map<String, dynamic>?> Function(
      String ruta,
      Map<String, dynamic> cuerpo,
      String idioma,
    );

/// YouTube no ha contestado. No es lo mismo que no tener el episodio.
class YouTubeNoResponde implements Exception {
  const YouTubeNoResponde();
  @override
  String toString() => 'YouTube no responde.';
}

enum EstadoEpisodio { encontrado, dudoso, noEsta }

class BusquedaEpisodio {
  const BusquedaEpisodio(this.estado, {this.entrada, this.opciones = const []});

  final EstadoEpisodio estado;
  final MatchEntry? entrada;

  /// Episodios del programa, primero los que más se parecen.
  final List<InnertubeTrackCandidate> opciones;
}

@immutable
class EpisodioYouTube {
  const EpisodioYouTube({
    required this.videoId,
    required this.titulo,
    this.durationMs,
    this.fecha,
    this.listaId = '',
    this.lista = '',
    this.canalId = '',
    this.canal = '',
  });

  final String videoId;
  final String titulo;
  final int? durationMs;
  final DateTime? fecha;
  final String listaId;
  final String lista;
  final String canalId;
  final String canal;

  EpisodioYouTube con({int? durationMs, DateTime? fecha, String? canal}) =>
      EpisodioYouTube(
        videoId: videoId,
        titulo: titulo,
        durationMs: durationMs ?? this.durationMs,
        fecha: fecha ?? this.fecha,
        listaId: listaId,
        lista: lista,
        canalId: canalId,
        canal: canal ?? this.canal,
      );

  List<Object?> aJson() => [
    videoId,
    titulo,
    durationMs,
    fecha?.millisecondsSinceEpoch,
    listaId,
  ];

  static EpisodioYouTube deJson(List<dynamic> j) => EpisodioYouTube(
    videoId: j[0] as String,
    titulo: j[1] as String,
    durationMs: (j[2] as num?)?.toInt(),
    fecha: j[3] is num
        ? DateTime.fromMillisecondsSinceEpoch((j[3] as num).toInt())
        : null,
    listaId: j.length > 4 ? j[4] as String? ?? '' : '',
  );
}

@immutable
class ListaYouTube {
  const ListaYouTube({
    required this.id,
    required this.titulo,
    required this.canalId,
    required this.canal,
    required this.propia,
  });

  final String id;
  final String titulo;
  final String canalId;
  final String canal;

  /// Todo lo que contiene es del programa. Si no, es una sección de la cadena
  /// y el título del episodio tiene que nombrarla.
  final bool propia;

  Map<String, dynamic> aJson() => {
    'id': id,
    'titulo': titulo,
    'canalId': canalId,
    'canal': canal,
    if (propia) 'propia': true,
  };

  static ListaYouTube deJson(Map<dynamic, dynamic> j) => ListaYouTube(
    id: j['id'] as String,
    titulo: j['titulo'] as String? ?? '',
    canalId: j['canalId'] as String? ?? '',
    canal: j['canal'] as String? ?? '',
    propia: j['propia'] == true,
  );
}

class _Programa {
  _Programa(this.id);

  final String id;
  String idioma = 'es';
  List<ListaYouTube> listas = [];

  /// Canal dedicado al programa: su portada trae lo último de todas sus listas.
  String canalPropio = '';
  String nombreCanalPropio = '';
  final episodios = <String, EpisodioYouTube>{};
  int buscadoMs = 0;

  /// Solo en memoria: cuándo se miró cada lista o canal por última vez.
  final leido = <String, int>{};

  void sumar(Iterable<EpisodioYouTube> nuevos) {
    for (final e in nuevos) {
      final previo = episodios.remove(e.videoId);
      episodios[e.videoId] = previo == null
          ? e
          : e.con(
              durationMs: e.durationMs ?? previo.durationMs,
              fecha: previo.fecha ?? e.fecha,
            );
    }
    while (episodios.length > 400) {
      episodios.remove(episodios.keys.first);
    }
  }

  Map<String, dynamic> aJson() => {
    'idioma': idioma,
    'buscado': buscadoMs,
    if (canalPropio.isNotEmpty) 'canal': [canalPropio, nombreCanalPropio],
    'listas': [for (final l in listas) l.aJson()],
    'episodios': [for (final e in episodios.values) e.aJson()],
  };

  static _Programa deJson(String id, Map<dynamic, dynamic> j) {
    final g = _Programa(id)
      ..idioma = j['idioma'] as String? ?? 'es'
      ..buscadoMs = (j['buscado'] as num?)?.toInt() ?? 0
      ..listas = [
        for (final l in j['listas'] as List? ?? const [])
          ListaYouTube.deJson(l as Map),
      ];
    final canal = j['canal'];
    if (canal is List && canal.length == 2) {
      g
        ..canalPropio = canal[0] as String
        ..nombreCanalPropio = canal[1] as String;
    }
    for (final e in j['episodios'] as List? ?? const []) {
      final ep = EpisodioYouTube.deJson(e as List);
      g.episodios[ep.videoId] = ep;
    }
    return g;
  }
}

enum _Encaje { seguro, probable, dudoso, no }

typedef _Valorado = ({EpisodioYouTube ep, _Encaje encaje, double puntos});

/// Lo que dice un título, sin el nombre del programa.
@visibleForTesting
class TituloEpisodio {
  const TituloEpisodio({
    this.temporada,
    this.numero,
    this.parte,
    required this.etiquetas,
    required this.palabras,
  });

  final int? temporada;
  final int? numero;
  final int? parte;
  final Set<String> etiquetas;
  final Set<String> palabras;

  Set<String> get cifras =>
      palabras.where((x) => RegExp(r'^\d+$').hasMatch(x)).toSet();
}

/// Busca en YouTube Music el episodio exacto de un pódcast de Spotify.
///
/// Primero encuentra el programa (nombre y canal tienen que coincidir) y solo
/// mira dentro de sus listas. Si no está seguro, no elige.
class PodcastMatcher {
  PodcastMatcher({
    this._carpeta,
    http.Client? httpClient,
    this._pedirPropio,
    this._ficha,
    DateTime Function()? ahora,
    this._pausa = const Duration(milliseconds: 120),
  }) : _http = httpClient ?? http.Client(),
       _httpPropio = httpClient == null,
       _ahora = ahora ?? DateTime.now;

  static const Duration _repetirLectura = Duration(minutes: 10);
  static const Duration _repetirBusqueda = Duration(days: 30);
  static const Duration _repetirVacio = Duration(days: 1);
  static const int _maxProgramas = 80;
  static const int _maxListas = 3;
  static const int _maxPaginas = 4;

  final Directory Function()? _carpeta;
  final http.Client _http;
  final bool _httpPropio;
  final PeticionYouTube? _pedirPropio;
  final Future<FichaEpisodio?> Function(Track track)? _ficha;
  final DateTime Function() _ahora;
  final Duration _pausa;

  final _programas = <String, _Programa>{};
  final _resultados = <String, ({BusquedaEpisodio busqueda, int cuando})>{};
  final _enVuelo = <String, Future<BusquedaEpisodio>>{};
  final _preparando = <String, Future<void>>{};
  final _rotos = <String>{};
  Future<void>? _carga;
  Future<void> _escritura = Future.value();
  Future<void> _turno = Future.value();

  void dispose() {
    if (_httpPropio) _http.close();
  }

  int get _ms => _ahora().millisecondsSinceEpoch;

  /// Localiza las listas del programa antes de que se pida ningún episodio.
  Future<void> preparar(Podcast programa) {
    if (programa.id.isEmpty || programa.name.isEmpty) return Future.value();
    return _preparando[programa.id] ??= () async {
      try {
        final g = await _programa(programa, const []);
        if (g.canalPropio.isNotEmpty) await _leerCanal(g, programa);
        await _guardar();
      } catch (_) {
        // Al pulsar reproducir se vuelve a intentar.
      } finally {
        unawaited(_preparando.remove(programa.id));
      }
    }();
  }

  /// Último resultado de un episodio, sin volver a buscar.
  BusquedaEpisodio? conocido(String uri) {
    final r = _resultados[uri];
    if (r == null || _ms - r.cuando > _repetirLectura.inMilliseconds) {
      return null;
    }
    return r.busqueda;
  }

  /// YouTube ha quitado el vídeo o no deja reproducirlo.
  void descartar(String videoId) {
    if (videoId.isEmpty) return;
    _rotos.add(videoId);
    _resultados.removeWhere((_, r) => r.busqueda.entrada?.videoId == videoId);
  }

  void olvidar(String uri) => _resultados.remove(uri);

  Future<BusquedaEpisodio> buscar(Track track) {
    final sabido = conocido(track.uri);
    if (sabido != null) return Future.value(sabido);
    final activa = _enVuelo[track.uri];
    if (activa != null) return activa;
    final futura = _buscar(track).then((r) {
      _resultados[track.uri] = (busqueda: r, cuando: _ms);
      if (_resultados.length > 500) _resultados.remove(_resultados.keys.first);
      return r;
    });
    _enVuelo[track.uri] = futura;
    return futura.whenComplete(() => _enVuelo.remove(track.uri));
  }

  /// Episodios del programa para elegir a mano, los más parecidos primero.
  Future<List<InnertubeTrackCandidate>> opciones(Track track) async {
    try {
      return (await buscar(track)).opciones;
    } on YouTubeNoResponde {
      return const [];
    }
  }

  Future<BusquedaEpisodio> _buscar(Track track) async {
    final ficha = await _fichaDe(track);
    final programa = ficha.programa;
    if (programa.name.isEmpty || track.name.trim().isEmpty) {
      return const BusquedaEpisodio(EstadoEpisodio.noEsta);
    }
    await _preparando[programa.id];
    final g = await _programa(programa, [ficha]);
    YouTubeNoResponde? fallo;
    final vistos = <String, EpisodioYouTube>{};

    BusquedaEpisodio? mirar() {
      final candidatos = {
        for (final e in _delPrograma(g, ficha)) e.videoId: e,
        ...vistos,
      };
      final mejor = _elegir(ficha, candidatos.values);
      return mejor == null ? null : _encontrado(ficha, g, mejor, candidatos.values);
    }

    Future<void> intentar(Future<void> Function() paso) async {
      try {
        await paso();
      } on YouTubeNoResponde catch (e) {
        fallo = e;
      }
    }

    // 1. Lo que ya se conoce del programa.
    var listo = mirar();
    if (listo != null) return listo;

    // 2. La portada del canal: lo último de todas sus listas en una petición.
    if (g.canalPropio.isNotEmpty && _tocaLeer(g, g.canalPropio)) {
      await intentar(() => _leerCanal(g, programa));
      if ((listo = mirar()) != null) return _cerrar(g, listo!);
    }

    // 3. Sus listas, primero la de la temporada o el número que toca.
    var leidas = 0;
    for (final lista in _ordenadas(g, ficha)) {
      if (leidas >= _maxListas) break;
      if (!_tocaLeer(g, lista.id)) continue;
      leidas++;
      await intentar(() => _leerLista(g, lista, ficha));
      if ((listo = mirar()) != null) return _cerrar(g, listo!);
    }

    // 4. Por su nombre, pero solo dentro de las listas del programa.
    if (g.listas.isNotEmpty) {
      await intentar(() async {
        for (final e in await _buscarEpisodios(g, ficha)) {
          vistos[e.videoId] = e;
        }
        await _completarDuracion(g, ficha, vistos);
      });
      if ((listo = mirar()) != null) {
        g.sumar(vistos.values.where((e) => e.listaId.isNotEmpty));
        return _cerrar(g, listo!);
      }
    }

    // 5. Hay canales que no meten el vídeo en ninguna lista de pódcast.
    await intentar(() async {
      for (final e in await _buscarVideos(g, ficha)) {
        vistos.putIfAbsent(e.videoId, () => e);
      }
    });
    if ((listo = mirar()) != null) return _cerrar(g, listo!);

    if (fallo != null) throw fallo!;
    await _guardar();
    final candidatos = {
      for (final e in _delPrograma(g, ficha)) e.videoId: e,
      ...vistos,
    }.values;
    final valorados = _valorar(ficha, candidatos);
    return BusquedaEpisodio(
      valorados.any((v) => v.encaje != _Encaje.no)
          ? EstadoEpisodio.dudoso
          : EstadoEpisodio.noEsta,
      opciones: _comoOpciones(g, valorados),
    );
  }

  Future<BusquedaEpisodio> _cerrar(_Programa g, BusquedaEpisodio r) async {
    await _guardar();
    return r;
  }

  bool _tocaLeer(_Programa g, String id) =>
      _ms - (g.leido[id] ?? 0) > _repetirLectura.inMilliseconds;

  Future<FichaEpisodio> _fichaDe(Track track) async {
    FichaEpisodio? f;
    try {
      f = await _ficha?.call(track);
    } catch (_) {
      // Con el nombre del programa que trae la pista también se puede buscar.
    }
    final nombre = track.album.isNotEmpty ? track.album : track.artists;
    if (f == null) {
      return FichaEpisodio(
        track: track,
        programa: Podcast(
          id: nombre.isEmpty ? '' : 'nombre:${_norm(nombre)}',
          name: nombre,
          publisher: '',
          description: '',
          art: null,
        ),
      );
    }
    return FichaEpisodio(
      track: track.durationMs > 0 ? track : f.track,
      programa: f.programa.name.isNotEmpty
          ? f.programa
          : Podcast(
              id: f.programa.id,
              name: nombre,
              publisher: f.programa.publisher,
              description: f.programa.description,
              art: f.programa.art,
            ),
      fecha: f.fecha,
    );
  }

  // ---------------------------------------------------------------------
  // Programa y canal

  Future<_Programa> _programa(Podcast d, List<FichaEpisodio> muestra) async {
    await _cargar();
    final previo = _programas[d.id];
    if (previo != null) {
      final caduca = previo.listas.isEmpty ? _repetirVacio : _repetirBusqueda;
      if (_ms - previo.buscadoMs < caduca.inMilliseconds) return previo;
    }
    final idioma = idiomaDe(
      '${d.name} ${d.description} ${muestra.map((m) => m.track.name).join(' ')}',
    );
    final j = await _pedir('search', {
      'query': d.name,
      'params': _kFiltroPodcasts,
    }, idioma);
    final g = previo ?? _Programa(d.id);
    final listas = <ListaYouTube>[];
    final vistas = <String>{};
    for (final fila in _nodos(j, 'musicResponsiveListItemRenderer')) {
      final id = _ruta(fila, const [
        'navigationEndpoint',
        'browseEndpoint',
        'browseId',
      ]);
      // Las `MPSPOL…` son copias del RSS, sin canal y sin vídeo propio.
      if (id is! String || !id.startsWith('MPSPPL') || !vistas.add(id)) continue;
      final columnas = _columnas(fila);
      if (columnas.length < 2) continue;
      final canal = _texto(columnas[1]).trim();
      final canalId = _enlace(columnas[1], 'UC') ?? '';
      if (canalId.isEmpty) continue;
      final lista = _aceptar(
        d,
        ListaYouTube(
          id: id,
          titulo: _texto(columnas[0]).trim(),
          canalId: canalId,
          canal: canal,
          propia: false,
        ),
      );
      if (lista == null) continue;
      listas.add(lista);
      if (relacionConCanal(d, canal) == RelacionCanal.propio &&
          g.canalPropio.isEmpty) {
        g
          ..canalPropio = canalId
          ..nombreCanalPropio = canal;
      }
    }
    // Con un canal propio, lo que hayan subido otros no hace falta.
    g
      ..idioma = idioma
      ..buscadoMs = _ms
      ..listas = g.canalPropio.isEmpty
          ? listas
          : [
              for (final l in listas)
                if (l.canalId == g.canalPropio) l,
              for (final l in listas)
                if (l.canalId != g.canalPropio && l.propia) l,
            ];
    _programas
      ..remove(d.id)
      ..[d.id] = g;
    while (_programas.length > _maxProgramas) {
      _programas.remove(_programas.keys.first);
    }
    return g;
  }

  /// La lista con [ListaYouTube.propia] decidida, o `null` si no es del
  /// programa ni de su cadena.
  static ListaYouTube? _aceptar(Podcast d, ListaYouTube l) {
    final bool propia;
    switch (relacionConCanal(d, l.canal)) {
      case RelacionCanal.propio:
        propia = true;
      case RelacionCanal.editor:
        propia = _dice(l.titulo, d.name);
      case RelacionCanal.autor:
        final siglas = _siglas(d.name);
        if (_nucleo(l.titulo) != _nucleo(d.name) &&
            !(siglas.isNotEmpty && l.titulo.contains(siglas))) {
          return null;
        }
        propia = true;
      case RelacionCanal.ninguna:
        return null;
    }
    return ListaYouTube(
      id: l.id,
      titulo: l.titulo,
      canalId: l.canalId,
      canal: l.canal,
      propia: propia,
    );
  }

  /// Qué tiene que ver un canal de YouTube con un programa de Spotify.
  @visibleForTesting
  static RelacionCanal relacionConCanal(Podcast d, String canal) {
    final c = _nucleo(canal);
    if (c.isEmpty) return RelacionCanal.ninguna;
    final n = _nucleo(d.name);
    if (c == n || c.replaceAll(' ', '') == n.replaceAll(' ', '')) {
      return RelacionCanal.propio;
    }
    if (d.publisher.isNotEmpty && c == _nucleo(d.publisher)) {
      return RelacionCanal.editor;
    }
    // «PowerfulJRE» para The Joe Rogan Experience.
    final siglas = _siglas(d.name);
    if (siglas.isNotEmpty && canal.contains(siglas)) return RelacionCanal.autor;
    // «Andrew Huberman» aparece con nombre y apellido en la descripción.
    final entero = _norm(canal);
    if (entero.contains(' ') && _dice(d.description, entero)) {
      return RelacionCanal.autor;
    }
    return RelacionCanal.ninguna;
  }

  Future<void> _leerCanal(_Programa g, Podcast d) async {
    if (!_tocaLeer(g, g.canalPropio)) return;
    final j = await _pedir('browse', {'browseId': g.canalPropio}, g.idioma);
    g.leido[g.canalPropio] = _ms;
    g.sumar(_episodios(j, canalId: g.canalPropio, canal: g.nombreCanalPropio));
    final ids = {for (final l in g.listas) l.id};
    for (final m in _nodos(j, 'musicTwoRowItemRenderer')) {
      final id = _ruta(m, const [
        'navigationEndpoint',
        'browseEndpoint',
        'browseId',
      ]);
      if (id is! String || !id.startsWith('MPSPPL') || !ids.add(id)) continue;
      g.listas.add(ListaYouTube(
        id: id,
        titulo: _texto(m['title']).trim(),
        canalId: g.canalPropio,
        canal: g.nombreCanalPropio,
        propia: true,
      ));
    }
  }

  /// Lee una lista hasta llegar a la fecha del episodio.
  Future<void> _leerLista(
    _Programa g,
    ListaYouTube lista,
    FichaEpisodio f,
  ) async {
    var j = await _pedir('browse', {'browseId': lista.id}, g.idioma);
    g.leido[lista.id] = _ms;
    for (var pagina = 1; ; pagina++) {
      final eps = _episodios(
        j,
        listaId: lista.id,
        canalId: lista.canalId,
        canal: lista.canal,
      );
      g.sumar(eps);
      final fecha = f.fecha;
      final fechas = [for (final e in eps) ?e.fecha]..sort();
      if (pagina >= _maxPaginas || fecha == null || fechas.length < 2) return;
      // Solo merece la pena seguir si el episodio cae un poco más abajo.
      final falta = fechas.first.difference(fecha);
      final tramo = fechas.last.difference(fechas.first);
      if (falta.inDays < 1 || falta > tramo * (_maxPaginas - pagina)) return;
      if (_elegir(f, eps) != null) return;
      final sigue = _nodos(j, 'nextContinuationData')
          .map((n) => n['continuation'])
          .whereType<String>()
          .firstOrNull;
      if (sigue == null) return;
      j = await _pedir('browse', {'continuation': sigue}, g.idioma);
    }
  }

  List<ListaYouTube> _ordenadas(_Programa g, FichaEpisodio f) {
    final t = analizar(f.track.name, _nombres(f, g));
    int orden(ListaYouTube l) {
      final texto = _norm(l.titulo);
      if (t.temporada != null &&
          RegExp('\\b(t|s|temporada|season|temp) ?0?${t.temporada}\\b')
              .hasMatch(texto)) {
        return 0;
      }
      final rango = RegExp(r'(\d{1,5})\s*[-–a]\s*#?(\d{1,5})').firstMatch(l.titulo);
      if (rango != null && t.numero != null) {
        final dentro =
            t.numero! >= int.parse(rango[1]!) && t.numero! <= int.parse(rango[2]!);
        return dentro ? 0 : 4;
      }
      if (!l.propia) return _nombraSeccion(f.track.name, l.titulo) ? 1 : 9;
      return _nucleo(l.titulo) == _nucleo(f.programa.name) ? 1 : 2;
    }

    final conOrden = [
      for (final (i, l) in g.listas.indexed) (orden: orden(l), i: i, lista: l),
    ]..sort((a, b) => a.orden != b.orden ? a.orden - b.orden : a.i - b.i);
    return [for (final x in conOrden) if (x.orden < 9) x.lista];
  }

  /// Los episodios conocidos que pueden ser de este programa.
  Iterable<EpisodioYouTube> _delPrograma(_Programa g, FichaEpisodio f) sync* {
    final listas = {for (final l in g.listas) l.id: l};
    for (final e in g.episodios.values) {
      if (_rotos.contains(e.videoId)) continue;
      final l = listas[e.listaId];
      if (l == null || l.propia || _nombraSeccion(f.track.name, l.titulo)) {
        yield l == null
            ? e
            : EpisodioYouTube(
                videoId: e.videoId,
                titulo: e.titulo,
                durationMs: e.durationMs,
                fecha: e.fecha,
                listaId: l.id,
                lista: l.titulo,
                canalId: l.canalId,
                canal: l.canal,
              );
      }
    }
  }

  // ---------------------------------------------------------------------
  // Búsquedas por nombre

  Future<List<EpisodioYouTube>> _buscarEpisodios(
    _Programa g,
    FichaEpisodio f,
  ) async {
    final j = await _pedir('search', {
      'query': _consulta(f),
      'params': kInnertubeSearchEpisodesParams,
    }, g.idioma);
    final listas = {for (final l in g.listas) l.id: l};
    final salida = <EpisodioYouTube>[];
    for (final fila in _nodos(j, 'musicResponsiveListItemRenderer')) {
      final id = _ruta(fila, const ['playlistItemData', 'videoId']);
      final columnas = _columnas(fila);
      if (id is! String || columnas.length < 2 || _rotos.contains(id)) continue;
      final lista = listas[_enlace(columnas[1], 'MPSP')];
      if (lista == null ||
          !(lista.propia || _nombraSeccion(f.track.name, lista.titulo))) {
        continue;
      }
      final cuando = _texto(columnas[1]).split('•').first;
      if (_programado(cuando)) continue;
      salida.add(EpisodioYouTube(
        videoId: id,
        titulo: _texto(columnas[0]).trim(),
        durationMs: g.episodios[id]?.durationMs,
        fecha: fechaDe(cuando, _ahora()),
        listaId: lista.id,
        lista: lista.titulo,
        canalId: lista.canalId,
        canal: lista.canal,
      ));
    }
    return salida;
  }

  /// La búsqueda no dice cuánto dura cada episodio: se pregunta por los dos
  /// que más se parecen antes de darlos por buenos.
  Future<void> _completarDuracion(
    _Programa g,
    FichaEpisodio f,
    Map<String, EpisodioYouTube> vistos,
  ) async {
    final dudosos = _valorar(f, vistos.values)
        .where((v) => v.encaje != _Encaje.no && v.ep.durationMs == null)
        .take(2);
    for (final v in dudosos.toList()) {
      final j = await _pedir('browse', {
        'browseId': 'MPED${v.ep.videoId}',
      }, g.idioma);
      final dura = _nodos(j, 'musicPlaybackProgressRenderer')
          .map((n) => duracionDe(_texto(n['durationText'])))
          .nonNulls
          .firstOrNull;
      if (dura != null) vistos[v.ep.videoId] = v.ep.con(durationMs: dura);
    }
  }

  Future<List<EpisodioYouTube>> _buscarVideos(
    _Programa g,
    FichaEpisodio f,
  ) async {
    final j = await _pedir('search', {
      'query': _consulta(f),
      'params': _kFiltroVideos,
    }, g.idioma);
    final canales = {for (final l in g.listas) if (l.propia) l.canalId};
    final salida = <EpisodioYouTube>[];
    for (final fila in _nodos(j, 'musicResponsiveListItemRenderer')) {
      final id = _ruta(fila, const ['playlistItemData', 'videoId']);
      final columnas = _columnas(fila);
      if (id is! String || columnas.length < 2 || _rotos.contains(id)) continue;
      final canalId = _enlace(columnas[1], 'UC') ?? '';
      final canal = _textoDeEnlace(columnas[1], 'UC');
      final titulo = _texto(columnas[0]).trim();
      final propio =
          canales.contains(canalId) ||
          switch (relacionConCanal(f.programa, canal)) {
            RelacionCanal.propio => true,
            RelacionCanal.editor ||
            RelacionCanal.autor => _dice(titulo, f.programa.name),
            RelacionCanal.ninguna => false,
          };
      if (!propio) continue;
      final ms = RegExp(r'\b(\d{1,2}:\d{2}(?::\d{2})?)\b')
          .allMatches(_texto(columnas[1]))
          .map((m) => TrackMatcher.parseDurationMs(m[1]))
          .nonNulls
          .lastOrNull;
      salida.add(EpisodioYouTube(
        videoId: id,
        titulo: titulo,
        durationMs: ms,
        canalId: canalId,
        canal: canal,
      ));
    }
    return salida;
  }

  String _consulta(FichaEpisodio f) =>
      _dice(f.track.name, f.programa.name)
      ? f.track.name
      : '${f.programa.name} ${f.track.name}';

  // ---------------------------------------------------------------------
  // Comparación

  List<_Valorado> _valorar(FichaEpisodio f, Iterable<EpisodioYouTube> eps) {
    final quitar = _nombres(f, null);
    final pares = [
      for (final e in eps)
        (
          ep: e,
          pedido: analizar(_sinSeccion(f.track.name, e.lista), quitar),
          suyo: analizar(_sinSeccion(e.titulo, e.lista), [...quitar, e.canal]),
        ),
    ];
    // «SYSK Warm and Fuzzy Playlist: …» se repite en muchos episodios: esas
    // palabras dicen de qué serie es, no cuál.
    final veces = <String, int>{};
    for (final x in pares) {
      for (final palabra in x.suyo.palabras) {
        veces[palabra] = (veces[palabra] ?? 0) + 1;
      }
    }
    final repetidas = {
      for (final v in veces.entries)
        if (v.value >= 4) v.key,
    };
    return [
      for (final x in pares) _comparar(f, x.pedido, x.suyo, repetidas, x.ep),
    ]..sort((a, b) => b.puntos.compareTo(a.puntos));
  }

  EpisodioYouTube? _elegir(FichaEpisodio f, Iterable<EpisodioYouTube> eps) {
    final valorados = _valorar(f, eps);
    final seguro = valorados
        .where((v) => v.encaje == _Encaje.seguro)
        .firstOrNull;
    if (seguro != null) return seguro.ep;
    final probables = valorados
        .where((v) => v.encaje == _Encaje.probable)
        .toList();
    // Mismo día, misma duración y algo del título: vale si no hay otro igual.
    return probables.length == 1 ? probables.single.ep : null;
  }

  static _Valorado _comparar(
    FichaEpisodio f,
    TituloEpisodio a,
    TituloEpisodio b,
    Set<String> repetidas,
    EpisodioYouTube e,
  ) {
    final comunes = a.palabras.intersection(b.palabras).length;
    final menor = min(a.palabras.length, b.palabras.length);
    final dentro = menor == 0 ? 0.0 : comunes / menor;
    final union = a.palabras.union(b.palabras).length;
    final parecido = union == 0 ? 0.0 : comunes / union;

    final ra = a.palabras.difference(repetidas);
    final rb = b.palabras.difference(repetidas);
    final propias = ra.intersection(rb).length;
    final menorPropias = min(ra.length, rb.length);
    final dentroPropias = menorPropias == 0 ? 0.0 : propias / menorPropias;

    final pedida = f.track.durationMs;
    final suya = e.durationMs ?? 0;
    final margen = max(180000, pedida * 0.05) + 60000;
    final diferencia = (pedida - suya).abs();
    final sabeDuracion = pedida > 0 && suya > 0;
    final duraIgual = sabeDuracion && diferencia <= margen;

    final dias = f.fecha != null && e.fecha != null
        ? (f.fecha!.difference(e.fecha!).inHours.abs() / 24)
        : null;
    final mismoDia = dias != null && dias <= 2.5;
    final cerca = dias != null && dias <= 21;

    final ambosNumero = a.numero != null && b.numero != null;
    final mismoNumero =
        ambosNumero &&
        a.numero == b.numero &&
        (a.temporada == null || b.temporada == null || a.temporada == b.temporada);

    final puntos =
        dentro * 50 +
        parecido * 30 +
        (mismoNumero ? 40 : 0) +
        (dias == null ? 0 : 25 * max(0, 1 - dias / 30)) +
        (duraIgual ? 10 + 15 * (1 - diferencia / margen) : 0);

    _Valorado como(_Encaje x) =>
        (ep: e, encaje: x, puntos: x == _Encaje.no ? puntos - 200 : puntos);

    if (ambosNumero && !mismoNumero) return como(_Encaje.no);
    if (a.etiquetas.length != b.etiquetas.length ||
        !a.etiquetas.containsAll(b.etiquetas)) {
      return como(_Encaje.no);
    }
    if (a.parte != b.parte && max(a.parte ?? 0, b.parte ?? 0) > 1) {
      return como(_Encaje.no);
    }
    // Mucho más corto es un fragmento, aunque lleve el mismo título.
    if (sabeDuracion && suya < pedida * 0.5) return como(_Encaje.no);

    final cifrasDistintas =
        a.cifras.isNotEmpty &&
        b.cifras.isNotEmpty &&
        a.cifras.intersection(b.cifras).isEmpty;
    final mismoTitulo =
        !cifrasDistintas &&
        (ra.isEmpty ? rb.isEmpty : dentroPropias >= 0.5) &&
        (parecido >= 0.8 || (dentro >= 0.85 && menor >= 3));

    final reconocido =
        (mismoNumero &&
            (dentro >= 0.5 || mismoDia || (menor == 0 && (dias == null || cerca)))) ||
        (mismoTitulo && (comunes >= 3 || cerca)) ||
        (mismoDia &&
            dentroPropias >= 0.5 &&
            propias >= 2 &&
            !cifrasDistintas);
    if (reconocido) return como(duraIgual ? _Encaje.seguro : _Encaje.dudoso);
    if (mismoDia &&
        duraIgual &&
        propias >= 1 &&
        diferencia <= 90000 &&
        !cifrasDistintas) {
      return como(_Encaje.probable);
    }
    // Otro título, pero salió a la vez y dura lo mismo: puede ser él.
    final gemelo =
        duraIgual && diferencia <= 90000 && dias != null && dias <= 1.2;
    if (mismoNumero || mismoTitulo || gemelo) {
      return como(_Encaje.dudoso);
    }
    return como(_Encaje.no);
  }

  BusquedaEpisodio _encontrado(
    FichaEpisodio f,
    _Programa g,
    EpisodioYouTube e,
    Iterable<EpisodioYouTube> todos,
  ) => BusquedaEpisodio(
    EstadoEpisodio.encontrado,
    entrada: MatchEntry(
      spotifyTrackId: f.track.id,
      videoId: e.videoId,
      title: e.titulo,
      channel: e.canal.isNotEmpty ? e.canal : g.nombreCanalPropio,
      album: e.lista,
      durationMs: e.durationMs,
      confidence: 99,
      verifiedAtMs: _ms,
      revisada: true,
    ),
    opciones: _comoOpciones(g, _valorar(f, todos)),
  );

  static List<InnertubeTrackCandidate> _comoOpciones(
    _Programa g,
    List<_Valorado> valorados,
  ) => [
    for (final v in valorados.take(40))
      InnertubeTrackCandidate(
        videoId: v.ep.videoId,
        title: v.ep.titulo,
        channel: v.ep.canal.isNotEmpty ? v.ep.canal : g.nombreCanalPropio,
        album: v.ep.lista,
        durationMs: v.ep.durationMs,
      ),
  ];

  static List<String> _nombres(FichaEpisodio f, _Programa? g) => [
    f.programa.name,
    f.programa.publisher,
    if (g != null) g.nombreCanalPropio,
  ];

  static final _temporadaYNumero = [
    RegExp(r'\b(\d{1,2})\s?[x×]\s?(\d{1,3})\b', caseSensitive: false),
    RegExp(
      r'\b[ST]\s?(\d{1,2})\s*[-:·,.|]?\s*E(?:p)?\.?\s?(\d{1,4})\b',
      caseSensitive: false,
    ),
    RegExp(
      r'\b(?:temporada|season|temp\.?)\s*(\d{1,2})\s*[-:·,.|]?\s*(?:episodio|episode|ep\.?|cap[ií]tulo|cap\.?)\s*(\d{1,4})\b',
      caseSensitive: false,
    ),
  ];
  static final _soloNumero = [
    RegExp(r'#\s?(\d{1,5})\b'),
    RegExp(
      r'\b(?:ep|eps|episodio|episode|cap|cap[ií]tulo|podcast|programa)\b\.?\s*(?:n[º°.]\s*)?(\d{1,5})\b',
      caseSensitive: false,
    ),
  ];
  // Al principio o al final un año no es el número del episodio.
  static final _numeroSuelto = [
    RegExp(r'^\s*(?!(?:19|20)\d\d\b)(\d{1,5})\s*[.\-–—:|)]\s+'),
    RegExp(r'[|\-–—]\s*(?!(?:19|20)\d\d\b)(\d{1,5})\s*$'),
  ];
  static final _parte = RegExp(
    r'\b(?:part|parte|pt)\b\.?\s*(\d{1,2}|one|two|three|four|uno|dos|tres|cuatro|i{1,3}|iv)\b',
    caseSensitive: false,
  );
  static const _partes = {
    'one': 1, 'uno': 1, 'i': 1,
    'two': 2, 'dos': 2, 'ii': 2,
    'three': 3, 'tres': 3, 'iii': 3,
    'four': 4, 'cuatro': 4, 'iv': 4,
  };

  /// Si uno la lleva y el otro no, no es el mismo audio.
  static final _etiquetas = {
    'trailer': RegExp(r'\b(trailer|avance|teaser|preview|adelanto)\b'),
    'clip': RegExp(r'\b(clips?|shorts?|highlights?|mejores momentos|resumen|lo mejor)\b'),
    'essentials': RegExp(r'\bessentials\b'),
    'selects': RegExp(r'\bselects\b'),
    'reaccion': RegExp(r'\b(reaccion|reaccionando|reaction|reacts)\b'),
    'mma': RegExp(r'\b(mma show|fight companion)\b'),
  };

  static const _vacias = {
    'a', 'al', 'and', 'con', 'de', 'del', 'el', 'en', 'es', 'for', 'ft',
    'feat', 'in', 'is', 'la', 'las', 'lo', 'los', 'of', 'on', 'or', 'para',
    'por', 'que', 'se', 'su', 'the', 'to', 'un', 'una', 'with', 'y', 'o',
    'an', 'at', 'encore', 'video', 'audio', 'podcast', 'episodio', 'episode',
    'programa', 'completo', 'full', 's',
  };

  @visibleForTesting
  static TituloEpisodio analizar(String bruto, List<String> quitar) {
    var texto = bruto;
    int? temporada;
    int? numero;
    for (final r in _temporadaYNumero) {
      final m = r.firstMatch(texto);
      if (m == null) continue;
      temporada = int.parse(m[1]!);
      numero = int.parse(m[2]!);
      texto = texto.replaceRange(m.start, m.end, ' ');
      break;
    }
    if (numero == null) {
      for (final r in [..._soloNumero, ..._numeroSuelto]) {
        final m = r.firstMatch(texto);
        if (m == null) continue;
        numero = int.parse(m[1]!);
        texto = texto.replaceRange(m.start, m.end, ' ');
        break;
      }
    }
    int? parte;
    final mp = _parte.firstMatch(texto);
    if (mp != null) {
      final v = mp[1]!.toLowerCase();
      parte = int.tryParse(v) ?? _partes[v];
      texto = texto.replaceRange(mp.start, mp.end, ' ');
    }
    var limpio = ' ${_norm(texto)} ';
    final etiquetas = {
      for (final e in _etiquetas.entries)
        if (e.value.hasMatch(limpio)) e.key,
    };
    for (final q in quitar) {
      final nombre = _norm(q);
      if (nombre.length < 3) continue;
      final siglas = _siglas(q).toLowerCase();
      for (final x in [nombre, if (siglas.isNotEmpty) siglas]) {
        final sin = limpio.replaceAll(' $x ', ' ');
        limpio = sin.trim().isEmpty && numero == null ? limpio : sin;
      }
    }
    return TituloEpisodio(
      temporada: temporada,
      numero: numero,
      parte: parte,
      etiquetas: etiquetas,
      palabras: limpio
          .split(' ')
          .where((x) => x.isNotEmpty && !_vacias.contains(x))
          .toSet(),
    );
  }

  /// «Acontece que no es poco | Canalejas…» nombra la lista «Acontece que no
  /// es poco», que es como la cadena separa las secciones de un programa.
  static bool _nombraSeccion(String titulo, String lista) {
    final n = _norm(lista);
    if (n.isEmpty) return false;
    return titulo.split(RegExp(r'[|•]| [-–—] ')).map(_norm).any(
      // La lista puede llevar detrás quién la presenta: «… con Nieves».
      (t) => t == n || (t.split(' ').length >= 3 && n.startsWith('$t ')),
    );
  }

  /// El trozo del título que solo dice en qué sección va.
  static String _sinSeccion(String titulo, String lista) {
    final n = _norm(lista);
    if (n.isEmpty || !titulo.contains('|')) return titulo;
    final trozos = titulo.split('|');
    final propios = [
      for (final t in trozos)
        if (_norm(t) case final x
            when x != n && !(x.split(' ').length >= 3 && n.startsWith('$x ')))
          t,
    ];
    return propios.isEmpty ? titulo : propios.join('|');
  }

  // ---------------------------------------------------------------------
  // Texto

  static String _norm(String s) => TrackMatcher.normalizeText(s);

  // «Show» no es relleno: The Daily y The Daily Show son dos programas.
  static final _genericas = RegExp(
    r'^the\b|\b(podcasts?|oficial|official|canal|channel)\b',
  );

  static String _nucleo(String s) {
    final n = _norm(s);
    final corto = n
        .replaceAll(_genericas, ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return corto.isEmpty ? n : corto;
  }

  static bool _dice(String texto, String frase) {
    final f = _norm(frase);
    return f.isNotEmpty && ' ${_norm(texto)} '.contains(' $f ');
  }

  /// «JRE» para «The Joe Rogan Experience». Menos de tres letras no dice nada.
  static String _siglas(String nombre) {
    final letras = _nucleo(nombre)
        .split(' ')
        .where((x) => x.isNotEmpty && !RegExp(r'^\d').hasMatch(x))
        .map((x) => x[0].toUpperCase())
        .join();
    return letras.length >= 3 ? letras : '';
  }

  static const _comunesPorIdioma = {
    'es': {'el', 'la', 'los', 'las', 'de', 'del', 'que', 'con', 'por', 'para', 'una', 'un', 'y', 'en', 'su', 'se', 'como', 'mas'},
    'en': {'the', 'of', 'and', 'with', 'to', 'is', 'in', 'for', 'on', 'you', 'your', 'how', 'what', 'this', 'from', 'by', 'an'},
    'pt': {'o', 'os', 'do', 'da', 'dos', 'das', 'que', 'com', 'uma', 'um', 'em', 'nao', 'mais', 'e', 'seu', 'voce'},
    'fr': {'le', 'les', 'des', 'du', 'et', 'est', 'une', 'dans', 'pour', 'avec', 'qui', 'sur', 'vous', 'au'},
    'de': {'der', 'die', 'das', 'und', 'mit', 'von', 'ist', 'ein', 'eine', 'nicht', 'auf', 'zu', 'im', 'den'},
    'it': {'il', 'gli', 'di', 'che', 'con', 'per', 'una', 'non', 'sono', 'del', 'della', 'e', 'nel', 'piu'},
  };

  /// YouTube traduce los títulos al idioma de quien pregunta, así que hay que
  /// preguntar en el del programa o no se parecerían a los de Spotify.
  @visibleForTesting
  static String idiomaDe(String texto) {
    final palabras = _norm(texto).split(' ');
    var mejor = 'es';
    var maximo = 0;
    for (final e in _comunesPorIdioma.entries) {
      final n = palabras.where(e.value.contains).length;
      if (n > maximo) {
        maximo = n;
        mejor = e.key;
      }
    }
    return mejor;
  }

  static final _unidadDuracion = RegExp(
    r'(\d+)\s*(horas?|hours?|hrs?|hr|h|std|ore|ora|minutos?|minutes?|mins?|min|m|segundos?|seconds?|secs?|sec|seg|sek|s)\b',
    caseSensitive: false,
  );

  /// «1 h 4 min», «53 min», «1 hr 55 min» → milisegundos.
  @visibleForTesting
  static int? duracionDe(String texto) {
    final reloj = TrackMatcher.parseDurationMs(texto.replaceAll('•', ' ').trim());
    if (reloj != null) return reloj;
    var s = 0;
    for (final m in _unidadDuracion.allMatches(texto)) {
      final n = int.parse(m[1]!);
      final u = m[2]!.toLowerCase();
      s += u.startsWith('h') || u.startsWith('std') || u.startsWith('or')
          ? n * 3600
          : u.startsWith('m')
          ? n * 60
          : n;
    }
    return s == 0 ? null : s * 1000;
  }

  static final _paraMasTarde = RegExp(
    r'program|schedul|premier|estren|geplant|prevu|agendad|estreia',
  );

  static bool _programado(String texto) => _paraMasTarde.hasMatch(_norm(texto));

  static const _meses = {
    'ene': 1, 'jan': 1, 'gen': 1, 'janv': 1,
    'feb': 2, 'fev': 2, 'fevr': 2,
    'mar': 3, 'mars': 3, 'marz': 3, 'mrz': 3,
    'abr': 4, 'apr': 4, 'avr': 4,
    'may': 5, 'mai': 5, 'mag': 5, 'maio': 5,
    'jun': 6, 'juin': 6, 'giu': 6,
    'jul': 7, 'juil': 7, 'lug': 7,
    'ago': 8, 'aug': 8, 'aout': 8,
    'sep': 9, 'sept': 9, 'set': 9,
    'oct': 10, 'okt': 10, 'ott': 10, 'out': 10,
    'nov': 11,
    'dic': 12, 'dec': 12, 'dez': 12,
  };
  static final _relativa = RegExp(
    r'(\d+)\s*(minutos?|minutes?|mins?|min|horas?|hours?|heures?|stunden?|hrs?|hr|h|std|ore|ora|dias?|days?|jours?|tag|tagen?|giorni|giorno|d|j|gg|g|semanas?|weeks?|sem|wk|wochen?|w|meses|mes|months?|mois|mo|monate?n?|mesi|anos?|years?|yr|y|ans?|a|jahren?|anni)\b',
  );

  /// «hace 6 d», «19 dic 2026» o «Dec 19, 2026» → fecha.
  @visibleForTesting
  static DateTime? fechaDe(String texto, DateTime ahora) {
    final t = _norm(texto);
    final palabras = t.split(' ');
    for (var i = 0; i < palabras.length; i++) {
      final mes =
          _meses[palabras[i]] ??
          (palabras[i].length > 4 ? _meses[palabras[i].substring(0, 3)] : null);
      if (mes == null) continue;
      int? n(int j) => j >= 0 && j < palabras.length
          ? int.tryParse(palabras[j])
          : null;
      final antes = n(i - 1) ?? (i > 1 ? n(i - 2) : null);
      final dia = antes ?? n(i + 1);
      if (dia == null || dia < 1 || dia > 31) continue;
      final anno = [
        for (final j in [i + 1, i + 2, i + 3])
          if (n(j) case final a? when a > 1990 && a < 2200) a,
      ].firstOrNull;
      if (anno != null) return DateTime(anno, mes, dia);
      final este = DateTime(ahora.year, mes, dia);
      return este.isAfter(ahora.add(const Duration(days: 1)))
          ? DateTime(ahora.year - 1, mes, dia)
          : este;
    }
    final m = _relativa.allMatches(t).lastOrNull;
    if (m == null) return null;
    final n = int.parse(m[1]!);
    final u = m[2]!;
    final Duration hace;
    if (u.startsWith('min')) {
      hace = Duration(minutes: n);
    } else if (u.startsWith('h') || u.startsWith('st') || u.startsWith('or')) {
      hace = Duration(hours: n);
    } else if (u.startsWith('sem') || u.startsWith('w')) {
      hace = Duration(days: n * 7);
    } else if (u.startsWith('m')) {
      hace = Duration(days: n * 30);
    } else if (u.startsWith('a') || u.startsWith('y') || u.startsWith('ja')) {
      hace = Duration(days: n * 365);
    } else {
      hace = Duration(days: n);
    }
    return ahora.subtract(hace);
  }

  List<EpisodioYouTube> _episodios(
    Map<String, dynamic> j, {
    String listaId = '',
    String canalId = '',
    String canal = '',
  }) {
    final salida = <EpisodioYouTube>[];
    for (final m in _nodos(j, 'musicMultiRowListItemRenderer')) {
      final id = _ruta(m, const ['onTap', 'watchEndpoint', 'videoId']);
      final titulo = _texto(m['title']).trim();
      if (id is! String || id.isEmpty || titulo.isEmpty) continue;
      final cuando = _texto(m['subtitle']).split('•').last;
      if (_programado(_texto(m['subtitle']))) continue;
      final barra = m['playbackProgress'] is Map
          ? (m['playbackProgress'] as Map)['musicPlaybackProgressRenderer']
          : null;
      salida.add(EpisodioYouTube(
        videoId: id,
        titulo: titulo,
        durationMs: barra is Map
            ? duracionDe(_texto(barra['durationText']))
            : null,
        fecha: fechaDe(cuando, _ahora()),
        listaId: listaId,
        canalId: canalId,
        canal: canal,
      ));
    }
    return salida;
  }

  static Iterable<Map<dynamic, dynamic>> _nodos(Object? raiz, String clave) sync* {
    if (raiz is Map) {
      for (final e in raiz.entries) {
        if (e.key == clave && e.value is Map) {
          yield e.value as Map;
        } else {
          yield* _nodos(e.value, clave);
        }
      }
    } else if (raiz is List) {
      for (final x in raiz) {
        yield* _nodos(x, clave);
      }
    }
  }

  static Object? _ruta(Object? nodo, List<String> claves) {
    Object? actual = nodo;
    for (final c in claves) {
      if (actual is! Map) return null;
      actual = actual[c];
    }
    return actual;
  }

  static List<Object?> _columnas(Map<dynamic, dynamic> fila) => [
    for (final c in fila['flexColumns'] as List? ?? const [])
      _ruta(c, const ['musicResponsiveListItemFlexColumnRenderer', 'text']),
  ];

  static String _texto(Object? nodo) {
    final trozos = nodo is Map ? nodo['runs'] : null;
    return trozos is List
        ? trozos.map((r) => r is Map ? r['text'] ?? '' : '').join()
        : '';
  }

  static Map<dynamic, dynamic>? _trozo(Object? nodo, String prefijo) {
    final trozos = nodo is Map ? nodo['runs'] : null;
    if (trozos is! List) return null;
    for (final r in trozos.whereType<Map>()) {
      final id = _ruta(r, const [
        'navigationEndpoint',
        'browseEndpoint',
        'browseId',
      ]);
      if (id is String && id.startsWith(prefijo)) return r;
    }
    return null;
  }

  static String? _enlace(Object? nodo, String prefijo) =>
      _ruta(_trozo(nodo, prefijo), const [
            'navigationEndpoint',
            'browseEndpoint',
            'browseId',
          ])
          as String?;

  static String _textoDeEnlace(Object? nodo, String prefijo) =>
      _trozo(nodo, prefijo)?['text']?.toString().trim() ?? '';

  // ---------------------------------------------------------------------
  // Red y disco

  /// De una en una y con un respiro: una ráfaga hace que YouTube pida
  /// demostrar que no eres un robot.
  Future<Map<String, dynamic>> _pedir(
    String ruta,
    Map<String, dynamic> cuerpo,
    String idioma,
  ) async {
    final previo = _turno;
    final mio = Completer<void>();
    _turno = mio.future;
    await previo;
    try {
      final j = await (_pedirPropio ?? _pedirRed)(ruta, cuerpo, idioma);
      if (j == null) throw const YouTubeNoResponde();
      return j;
    } finally {
      if (_pausa == Duration.zero) {
        mio.complete();
      } else {
        Timer(_pausa, mio.complete);
      }
    }
  }

  Future<Map<String, dynamic>?> _pedirRed(
    String ruta,
    Map<String, dynamic> cuerpo,
    String idioma,
  ) async {
    final sigue = cuerpo['continuation'];
    try {
      final r = await _http
          .post(
            Uri.https('music.youtube.com', '/youtubei/v1/$ruta', {
              'prettyPrint': 'false',
              if (sigue is String) ...{
                'ctoken': sigue,
                'continuation': sigue,
                'type': 'next',
              },
            }),
            headers: const {
              'Content-Type': 'application/json',
              'Origin': _kOrigen,
              'Referer': '$_kOrigen/',
              'X-Youtube-Client-Name': '67',
              'X-Youtube-Client-Version': _kVersionCliente,
              'User-Agent':
                  'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36',
            },
            body: jsonEncode({
              'context': {
                'client': {
                  'clientName': 'WEB_REMIX',
                  'clientVersion': _kVersionCliente,
                  'platform': 'DESKTOP',
                  'hl': idioma,
                  'gl': idioma == 'en' ? 'US' : 'ES',
                },
              },
              if (sigue is! String) ...cuerpo,
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(r.bodyBytes, allowMalformed: true));
      return j is Map ? j.cast<String, dynamic>() : null;
    } catch (_) {
      return null;
    }
  }

  File? get _archivo => _carpeta == null
      ? null
      : File(p.join(_carpeta().path, 'podcasts_youtube.json'));

  Future<void> _cargar() => _carga ??= () async {
    try {
      final f = _archivo;
      if (f == null || !await f.exists()) return;
      final j = jsonDecode(await f.readAsString()) as Map;
      for (final e in j.entries) {
        try {
          final id = e.key as String;
          _programas[id] = _Programa.deJson(id, e.value as Map);
        } catch (_) {
          // Un programa ilegible se vuelve a buscar.
        }
      }
    } catch (_) {
      // Sin caché legible se empieza de cero.
    }
  }();

  Future<void> _guardar() {
    final f = _archivo;
    if (f == null) return Future.value();
    return _escritura = _escritura.then((_) async {
      try {
        await f.parent.create(recursive: true);
        final tmp = File('${f.path}.tmp');
        await tmp.writeAsString(
          jsonEncode({for (final g in _programas.values) g.id: g.aJson()}),
        );
        await tmp.rename(f.path);
      } catch (_) {
        // Solo es una caché.
      }
    });
  }
}

/// Relación entre un canal de YouTube y el programa de Spotify.
enum RelacionCanal {
  /// El canal se llama como el programa.
  propio,

  /// Es el canal de quien lo publica, con más programas dentro.
  editor,

  /// Lleva las siglas del programa o el nombre de quien lo presenta.
  autor,
  ninguna,
}
