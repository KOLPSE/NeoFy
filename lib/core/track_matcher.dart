import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'app_config.dart';
import 'models.dart';

/// Parametro de filtro `Canciones` (`Songs`) en Innertube `WEB_REMIX`.
const String kInnertubeSearchSongsParams = 'EgWKAQIIAWoKEAoQAxAEEAkQBQ%3D%3D';

const String _kWebRemixClientVersion = '1.20261206.14.00';
const String _kWebRemixOrigin = 'https://music.youtube.com';

/// Resultado persistente de correspondencia entre una pista de Spotify y un
/// `videoId` de YouTube Music.
@immutable
class MatchEntry {
  const MatchEntry({
    required this.spotifyTrackId,
    required this.videoId,
    required this.title,
    required this.channel,
    required this.confidence,
    required this.verifiedAtMs,
    this.durationMs,
    this.isrc,
  });

  final String spotifyTrackId;
  final String videoId;
  final int? durationMs;
  final String title;
  final String channel;
  final int confidence;
  final int verifiedAtMs;
  final String? isrc;

  Map<String, dynamic> toJson() => {
        'videoId': videoId,
        if (durationMs != null) 'durationMs': durationMs,
        'title': title,
        'channel': channel,
        'confidence': confidence,
        'verifiedAt': verifiedAtMs,
        if (isrc != null && isrc!.isNotEmpty) 'isrc': isrc,
      };

  static MatchEntry? fromJson(String spotifyTrackId, Map<String, dynamic> m) {
    final vid = (m['videoId'] as String?)?.trim();
    if (vid == null || vid.isEmpty) return null;
    return MatchEntry(
      spotifyTrackId: spotifyTrackId,
      videoId: vid,
      durationMs: (m['durationMs'] as num?)?.toInt(),
      title: (m['title'] as String?) ?? '',
      channel: (m['channel'] as String?) ?? '',
      confidence: (m['confidence'] as num?)?.toInt() ?? 0,
      verifiedAtMs: (m['verifiedAt'] as num?)?.toInt() ?? 0,
      isrc: m['isrc'] as String?,
    );
  }
}

/// Candidato extraido de Innertube `WEB_REMIX` antes de puntuarlo.
@immutable
class InnertubeTrackCandidate {
  const InnertubeTrackCandidate({
    required this.videoId,
    required this.title,
    required this.channel,
    this.artists = const <String>[],
    this.album = '',
    this.durationMs,
    this.isSong = false,
    this.isOfficialVideo = false,
    this.subtitle = '',
  });

  final String videoId;
  final String title;
  final String channel;
  final List<String> artists;
  final String album;
  final int? durationMs;
  final bool isSong;
  final bool isOfficialVideo;
  final String subtitle;
}

/// Cache en disco (`match_cache.json`) con auto-curacion de correspondencias
/// Spotify -> YouTube Music.
class MatchCache {
  MatchCache({
    Directory Function()? cacheDirResolver,
    this._maxAge = const Duration(days: 30),
    this._persistToDisk = true,
  }) : _cacheDirResolver = cacheDirResolver ?? cacheDir;

  final Directory Function() _cacheDirResolver;
  final Duration _maxAge;
  final bool _persistToDisk;

  final Map<String, MatchEntry> _entries = <String, MatchEntry>{};
  static const int _maxEntriesEnMemoria = 1500;
  bool _loaded = false;
  Future<void>? _loadFuture;
  Future<void> _writeChain = Future<void>.value();

  Future<void> _ensureLoaded() {
    if (_loaded) return Future<void>.value();
    if (!_persistToDisk) {
      _loaded = true;
      return Future<void>.value();
    }
    return _loadFuture ??= _cargarDesdeDisco();
  }

  Future<File> _archivo() async {
    final dir = _cacheDirResolver();
    return File(p.join(dir.path, 'match_cache.json'));
  }

  Future<void> _cargarDesdeDisco() async {
    if (!_persistToDisk) {
      _loaded = true;
      return;
    }
    try {
      final f = await _archivo();
      if (await f.exists()) {
        final raw = await f.readAsString();
        if (raw.trim().isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            for (final entry in decoded.entries) {
              final k = entry.key?.toString() ?? '';
              final v = entry.value;
              if (k.isEmpty || v is! Map) continue;
              final parsed = MatchEntry.fromJson(k, v.cast<String, dynamic>());
              if (parsed != null) {
                if (_entries.length >= _maxEntriesEnMemoria &&
                    !_entries.containsKey(k)) {
                  _entries.remove(_entries.keys.first);
                }
                _entries[k] = parsed;
              }
            }
          }
        }
      }
    } catch (_) {
      // Archivo corrupto o inaccesible: empezamos vacios sin bloquear la app.
    } finally {
      _loaded = true;
    }
  }

  Future<void> _persistir() {
    if (!_persistToDisk) return Future<void>.value();
    _writeChain = _writeChain.then((_) async {
      try {
        final f = await _archivo();
        await f.parent.create(recursive: true);
        final payload = <String, dynamic>{
          for (final e in _entries.entries) e.key: e.value.toJson(),
        };
        final tmp = File('${f.path}.tmp');
        await tmp.writeAsString(jsonEncode(payload));
        if (await tmp.exists()) {
          await tmp.rename(f.path);
        }
      } catch (_) {}
    });
    return _writeChain;
  }

  Future<MatchEntry?> get(String spotifyTrackId) async {
    if (spotifyTrackId.isEmpty) return null;
    await _ensureLoaded();
    final entry = _entries[spotifyTrackId];
    if (entry == null) return null;
    final ageMs = DateTime.now().millisecondsSinceEpoch - entry.verifiedAtMs;
    if (entry.verifiedAtMs > 0 && ageMs > _maxAge.inMilliseconds) {
      _entries.remove(spotifyTrackId);
      unawaited(_persistir());
      return null;
    }
    return entry;
  }

  Future<void> put(MatchEntry entry) async {
    if (entry.spotifyTrackId.isEmpty || entry.videoId.isEmpty) return;
    await _ensureLoaded();
    _entries.remove(entry.spotifyTrackId);
    if (_entries.length >= _maxEntriesEnMemoria) {
      _entries.remove(_entries.keys.first);
    }
    _entries[entry.spotifyTrackId] = entry;
    await _persistir();
  }

  Future<void> invalidate(String spotifyTrackId) async {
    if (spotifyTrackId.isEmpty) return;
    await _ensureLoaded();
    if (_entries.remove(spotifyTrackId) != null) {
      await _persistir();
    }
  }

  Future<void> invalidateByVideoId(String videoId) async {
    if (videoId.isEmpty) return;
    await _ensureLoaded();
    final keys = _entries.entries
        .where((e) => e.value.videoId == videoId)
        .map((e) => e.key)
        .toList();
    if (keys.isEmpty) return;
    for (final k in keys) {
      _entries.remove(k);
    }
    await _persistir();
  }

  Future<void> clear() async {
    await _ensureLoaded();
    if (_entries.isNotEmpty) {
      _entries.clear();
      await _persistir();
    }
  }
}

typedef InnertubeSearchPostFn = Future<Map<String, dynamic>?> Function(
  String query, {
  String? params,
});

/// Motor de correspondencia exacta entre pistas de Spotify y YouTube Music.
///
/// Sigue la cascada:
/// 1. Cache persistente `match_cache.json`.
/// 2. Busqueda por ISRC (`external_ids.isrc`) cuando existe.
/// 3. Busqueda `WEB_REMIX` filtrada por `Songs` (`EgWKAQIIAWoKEAoQAxAEEAkQBQ%3D%3D`).
/// 4. Respaldo `WEB_REMIX` sin filtro (podcasts, bandas sonoras, versiones raras).
class TrackMatcher {
  TrackMatcher({
    MatchCache? cache,
    http.Client? httpClient,
    this._searchFn,
  })  : _cache = cache ?? MatchCache(),
        _http = httpClient ?? http.Client(),
        _ownsHttp = httpClient == null;

  final MatchCache _cache;
  final http.Client _http;
  final bool _ownsHttp;
  final InnertubeSearchPostFn? _searchFn;

  final Map<String, Future<MatchEntry?>> _enVuelo =
      <String, Future<MatchEntry?>>{};

  static const List<String> _palabrasProhibidas = <String>[
    'live',
    'cover',
    'remix',
    'slowed',
    'reverb',
    'sped up',
    'nightcore',
    'karaoke',
    'instrumental',
    'acoustic',
    'en vivo',
    'acustico',
    'parody',
    'parodia',
    '8d audio',
    'bass boosted',
    'reaction',
    'tutorial',
    'teaser',
  ];

  static const Map<String, String> _diacriticos = <String, String>{
    'á': 'a',
    'à': 'a',
    'ä': 'a',
    'â': 'a',
    'ã': 'a',
    'é': 'e',
    'è': 'e',
    'ë': 'e',
    'ê': 'e',
    'í': 'i',
    'ì': 'i',
    'ï': 'i',
    'î': 'i',
    'ó': 'o',
    'ò': 'o',
    'ö': 'o',
    'ô': 'o',
    'õ': 'o',
    'ú': 'u',
    'ù': 'u',
    'ü': 'u',
    'û': 'u',
    'ñ': 'n',
    'ç': 'c',
  };

  MatchCache get cache => _cache;

  void dispose() {
    if (_ownsHttp) _http.close();
  }

  /// Resuelve una pista de Spotify al `MatchEntry` mas fiable.
  ///
  /// Deduplica peticiones concurrentes sobre la misma pista.
  Future<MatchEntry?> resolveTrack(
    Track track, {
    bool bypassCache = false,
  }) async {
    final clave = _clavePista(track);
    if (clave.isEmpty) return null;

    if (!bypassCache && track.id.isNotEmpty) {
      final hit = await _cache.get(track.id);
      if (hit != null) return hit;
    }

    final activa = _enVuelo[clave];
    if (activa != null) return activa;

    final futura = _resolverInterno(track);
    _enVuelo[clave] = futura;
    try {
      return await futura;
    } finally {
      if (identical(_enVuelo[clave], futura)) {
        _enVuelo.remove(clave);
      }
    }
  }

  /// Precarga en segundo plano la correspondencia sin propagar errores.
  void precacheTrack(Track track) {
    if (_clavePista(track).isEmpty) return;
    unawaited(resolveTrack(track).catchError((_) => null));
  }

  Future<void> invalidateTrack(String spotifyTrackId) =>
      _cache.invalidate(spotifyTrackId);

  Future<void> invalidateVideoId(String videoId) =>
      _cache.invalidateByVideoId(videoId);

  String _clavePista(Track track) {
    if (track.id.isNotEmpty) return track.id;
    final clean = '${track.artists}|${track.name}|${track.durationMs}'.trim();
    return clean == '||' ? '' : clean;
  }

  Future<MatchEntry?> _resolverInterno(Track track) async {
    final consulta = _construirConsulta(track);
    final isrc = track.isrc?.trim();

    // 1. Busqueda por ISRC si la API devolvio `external_ids.isrc`.
    // Si tarda mas de 120 ms en red, adelantamos en paralelo la busqueda por
    // titulo+artista para no pagar dos viajes completos cuando el ISRC no
    // aparece en YouTube Music.
    Future<MatchEntry?>? cancionesAdelantada;
    if (isrc != null && isrc.isNotEmpty) {
      Timer? adelanto;
      if (consulta.isNotEmpty) {
        adelanto = Timer(const Duration(milliseconds: 120), () {
          cancionesAdelantada = _buscarYValorar(
            track,
            consulta,
            params: kInnertubeSearchSongsParams,
          );
        });
      }
      final MatchEntry? porIsrc;
      try {
        porIsrc = await _buscarYValorar(
          track,
          '"$isrc"',
          params: null,
          esIsrc: true,
        );
      } finally {
        adelanto?.cancel();
      }
      if (porIsrc != null) {
        if (cancionesAdelantada != null) {
          unawaited(cancionesAdelantada!.catchError((_) => null));
        }
        await _guardarSiTieneId(track, porIsrc);
        return porIsrc;
      }
    }

    if (consulta.isEmpty) return null;

    // 2. Filtro especifico Songs en WEB_REMIX.
    final enCanciones = await (cancionesAdelantada ??
        _buscarYValorar(
          track,
          consulta,
          params: kInnertubeSearchSongsParams,
        ));
    if (enCanciones != null && enCanciones.confidence >= 45) {
      await _guardarSiTieneId(track, enCanciones);
      return enCanciones;
    }

    // 3. Respaldo sin filtro (podcasts, conciertos declarados o OSTs).
    final general = await _buscarYValorar(
      track,
      consulta,
      params: null,
    );
    final mejor = _elegirMejor(enCanciones, general);
    if (mejor != null) {
      await _guardarSiTieneId(track, mejor);
    }
    return mejor;
  }

  Future<void> _guardarSiTieneId(Track track, MatchEntry entry) async {
    if (track.id.isEmpty) return;
    await _cache.put(entry);
  }

  MatchEntry? _elegirMejor(MatchEntry? a, MatchEntry? b) {
    if (a == null) return b;
    if (b == null) return a;
    return b.confidence > a.confidence ? b : a;
  }

  Future<MatchEntry?> _buscarYValorar(
    Track track,
    String query, {
    required String? params,
    bool esIsrc = false,
  }) async {
    final json = await _postSearch(query, params: params);
    if (json == null) return null;

    final candidatos = parseSearchCandidates(json);
    if (candidatos.isEmpty) return null;

    InnertubeTrackCandidate? mejor;
    var mejorScore = -999;

    for (final c in candidatos) {
      var s = scoreCandidate(track, c);
      if (s == null) continue;
      if (esIsrc) {
        // Un resultado exacto por ISRC que cumple duracion (+/-15s) y no cae en
        // palabras prohibidas recibe prima de certeza.
        s += 35;
      }
      if (s > mejorScore) {
        mejorScore = s;
        mejor = c;
      }
    }

    final umbral = esIsrc ? 30 : 35;
    if (mejor == null || mejorScore < umbral) return null;

    return MatchEntry(
      spotifyTrackId: track.id,
      videoId: mejor.videoId,
      durationMs: mejor.durationMs ?? (track.durationMs > 0 ? track.durationMs : null),
      title: mejor.title,
      channel: mejor.artists.isNotEmpty
          ? mejor.artists.join(', ')
          : mejor.channel,
      confidence: mejorScore,
      verifiedAtMs: DateTime.now().millisecondsSinceEpoch,
      isrc: track.isrc,
    );
  }

  Future<Map<String, dynamic>?> _postSearch(
    String query, {
    String? params,
  }) async {
    if (_searchFn != null) {
      return _searchFn(query, params: params);
    }
    try {
      final resp = await _http
          .post(
            Uri.https('music.youtube.com', '/youtubei/v1/search', const {
              'prettyPrint': 'false',
            }),
            headers: const <String, String>{
              'Content-Type': 'application/json',
              'Origin': _kWebRemixOrigin,
              'Referer': '$_kWebRemixOrigin/',
              'X-Youtube-Client-Name': '67',
              'X-Youtube-Client-Version': _kWebRemixClientVersion,
              'User-Agent':
                  'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36',
            },
            body: jsonEncode(<String, dynamic>{
              'context': const <String, dynamic>{
                'client': <String, dynamic>{
                  'clientName': 'WEB_REMIX',
                  'clientVersion': _kWebRemixClientVersion,
                  'platform': 'DESKTOP',
                  'hl': 'es',
                  'gl': 'ES',
                },
              },
              'query': query,
              if (params != null && params.isNotEmpty) 'params': params,
            }),
          )
          .timeout(const Duration(seconds: 4));
      if (resp.statusCode != 200) return null;
      final decoded = jsonDecode(resp.body);
      return decoded is Map<String, dynamic>
          ? decoded
          : (decoded is Map ? decoded.cast<String, dynamic>() : null);
    } catch (_) {
      return null;
    }
  }

  String _construirConsulta(Track track) {
    final titulo = cleanTrackTitle(track.name);
    final artista = track.artists.trim();
    if (titulo.isEmpty) return artista;
    if (artista.isEmpty) return titulo;
    return '$artista $titulo';
  }

  /// Limpia sufijos editoriales de Spotify (`(Remastered 2011)`, `- Deluxe`)
  /// sin mutilar versiones reales como `Live` o `Acoustic`.
  static String cleanTrackTitle(String raw) {
    var t = raw.trim();
    t = t.replaceAll(
      RegExp(
        r'\s*[\(\[]\s*(?:\d{4}\s+)?(?:remaster(?:ed)?|deluxe|expanded|bonus\s+track|anniversary|mono|stereo)[^\)\]]*[\)\]]',
        caseSensitive: false,
      ),
      '',
    );
    t = t.replaceAll(
      RegExp(
        r'\s+-\s+(?:\d{4}\s+)?(?:remaster(?:ed)?|deluxe\s+edition|single\s+version|radio\s+edit).*$',
        caseSensitive: false,
      ),
      '',
    );
    return t.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String normalizeText(String input) {
    final sb = StringBuffer();
    for (final rune in input.toLowerCase().runes) {
      final ch = String.fromCharCode(rune);
      final mapped = _diacriticos[ch];
      if (mapped != null) {
        sb.write(mapped);
      } else if (RegExp(r'[a-z0-9\s]').hasMatch(ch)) {
        sb.write(ch);
      } else {
        sb.write(' ');
      }
    }
    return sb.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static int? parseDurationMs(String? raw) {
    if (raw == null) return null;
    final clean = raw.trim();
    final match = RegExp(r'^(\d{1,2}:)?(\d{1,2}):(\d{2})$').firstMatch(clean);
    if (match == null) return null;
    final h = match.group(1) != null
        ? int.parse(match.group(1)!.replaceAll(':', ''))
        : 0;
    final m = int.parse(match.group(2)!);
    final s = int.parse(match.group(3)!);
    if (m >= 60 || s >= 60) return null;
    return Duration(hours: h, minutes: m, seconds: s).inMilliseconds;
  }

  /// Puntua un candidato frente a la pista de Spotify.
  ///
  /// Devuelve `null` si la diferencia de duracion supera los 15 segundos
  /// (filtro duro para evitar versiones extendidas, previews o mixes largos).
  static int? scoreCandidate(Track track, InnertubeTrackCandidate candidate) {
    if (track.durationMs > 0 &&
        candidate.durationMs != null &&
        candidate.durationMs! > 0) {
      final diffSec = (track.durationMs - candidate.durationMs!).abs() / 1000.0;
      if (diffSec > 15.0) return null;
    }

    var score = 0;

    // 1. Duracion (+/-15s ya garantizado arriba).
    if (track.durationMs > 0 &&
        candidate.durationMs != null &&
        candidate.durationMs! > 0) {
      final diffSec = (track.durationMs - candidate.durationMs!).abs() / 1000.0;
      if (diffSec <= 3.0) {
        score += 40;
      } else if (diffSec <= 5.0) {
        score += 25;
      } else if (diffSec <= 10.0) {
        score += 5;
      }
    } else {
      // Sin duracion comparable en la fila, neutral pero prudente.
      score += 10;
    }

    // 2. Autoridad de tipo cancion o canal Art Track `- Topic`.
    final channelLower = candidate.channel.toLowerCase();
    final subtitleLower = candidate.subtitle.toLowerCase();
    if (candidate.isSong ||
        channelLower.endsWith('- topic') ||
        subtitleLower.startsWith('canción') ||
        subtitleLower.startsWith('cancion') ||
        subtitleLower.startsWith('song')) {
      score += 30;
    } else if (candidate.isOfficialVideo) {
      score += 15;
    }

    // 3. Similitud de titulo.
    final spTitulo = normalizeText(cleanTrackTitle(track.name));
    final ytTitulo = normalizeText(cleanTrackTitle(candidate.title));
    if (spTitulo.isNotEmpty && ytTitulo.isNotEmpty) {
      if (spTitulo == ytTitulo) {
        score += 30;
      } else {
        final overlap = _tokenOverlap(spTitulo, ytTitulo);
        if (overlap >= 0.8) {
          score += 22;
        } else if (overlap >= 0.5) {
          score += 12;
        } else if (ytTitulo.contains(spTitulo) || spTitulo.contains(ytTitulo)) {
          score += 10;
        }
      }
    }

    // 4. Coincidencia de artista principal.
    final spArtists = track.listaDeArtistas.isNotEmpty
        ? track.listaDeArtistas.map((a) => normalizeText(a.name))
        : track.artists.split(',').map(normalizeText);
    final ytArtistsTexto = normalizeText(
      '${candidate.artists.join(' ')} ${candidate.channel} ${candidate.subtitle}',
    );
    var artistaCoincide = false;
    for (final art in spArtists) {
      if (art.isEmpty) continue;
      if (ytArtistsTexto.contains(art)) {
        artistaCoincide = true;
        break;
      }
    }
    if (artistaCoincide) score += 25;

    // 5. Coincidencia de album.
    final spAlbum = normalizeText(track.album);
    final ytAlbum = normalizeText('${candidate.album} ${candidate.subtitle}');
    if (spAlbum.isNotEmpty && ytAlbum.contains(spAlbum)) {
      score += 15;
    }

    // 6. Penalizacion contextual por palabras prohibidas si el original de
    // Spotify NO las contiene.
    final contextoOriginal = normalizeText(
      '${track.name} ${track.album}',
    );
    final contextoCandidato = normalizeText(
      '${candidate.title} ${candidate.subtitle}',
    );
    for (final palabra in _palabrasProhibidas) {
      if (contextoOriginal.contains(palabra)) continue;
      final patron = RegExp('\\b${RegExp.escape(palabra)}\\b');
      if (patron.hasMatch(contextoCandidato)) {
        score -= 60;
        break;
      }
    }

    return score;
  }

  static double _tokenOverlap(String a, String b) {
    final ta = a.split(' ').where((w) => w.isNotEmpty).toSet();
    final tb = b.split(' ').where((w) => w.isNotEmpty).toSet();
    if (ta.isEmpty || tb.isEmpty) return 0.0;
    final comunes = ta.intersection(tb).length;
    return comunes / ta.length;
  }

  /// Extrae candidatos `musicResponsiveListItemRenderer` y `musicCardShelfRenderer`
  /// de una respuesta JSON `WEB_REMIX`.
  static List<InnertubeTrackCandidate> parseSearchCandidates(
    Map<String, dynamic> json,
  ) {
    final sl = _sectionList(json);
    if (sl == null) return const <InnertubeTrackCandidate>[];
    final contents = sl['contents'];
    if (contents is! List) return const <InnertubeTrackCandidate>[];

    final salida = <InnertubeTrackCandidate>[];
    for (final c in contents) {
      if (c is! Map) continue;
      final m = c.cast<String, dynamic>();
      if (m['musicCardShelfRenderer'] is Map) {
        final card = (m['musicCardShelfRenderer'] as Map).cast<String, dynamic>();
        final top = _parsearCardShelfTop(card);
        if (top != null) salida.add(top);
        final inner = card['contents'];
        if (inner is List) {
          for (final item in inner) {
            final parsed = _parsearResponsiveRow(item);
            if (parsed != null) salida.add(parsed);
          }
        }
      } else if (m['musicShelfRenderer'] is Map) {
        final shelf = (m['musicShelfRenderer'] as Map).cast<String, dynamic>();
        final rows = shelf['contents'];
        if (rows is List) {
          for (final row in rows) {
            final parsed = _parsearResponsiveRow(row);
            if (parsed != null) salida.add(parsed);
          }
        }
      } else if (m['itemSectionRenderer'] is Map) {
        final rows = (m['itemSectionRenderer'] as Map)['contents'];
        if (rows is List) {
          for (final sub in rows) {
            if (sub is Map && sub['musicShelfRenderer'] is Map) {
              final shelfRows = (sub['musicShelfRenderer'] as Map)['contents'];
              if (shelfRows is List) {
                for (final row in shelfRows) {
                  final parsed = _parsearResponsiveRow(row);
                  if (parsed != null) salida.add(parsed);
                }
              }
            }
          }
        }
      }
    }
    return salida;
  }

  static Map<String, dynamic>? _sectionList(Map<String, dynamic> json) {
    final contents = json['contents'];
    if (contents is! Map) return null;
    if (contents['sectionListRenderer'] is Map) {
      return (contents['sectionListRenderer'] as Map).cast<String, dynamic>();
    }
    final tabbed = contents['tabbedSearchResultsRenderer'];
    if (tabbed is Map && tabbed['tabs'] is List) {
      final tabs = tabbed['tabs'] as List;
      for (final t in tabs) {
        final tr = t is Map ? t['tabRenderer'] : null;
        if (tr is Map && (tr['selected'] == true || tabs.length == 1)) {
          final content = tr['content'];
          if (content is Map && content['sectionListRenderer'] is Map) {
            return (content['sectionListRenderer'] as Map)
                .cast<String, dynamic>();
          }
        }
      }
    }
    return null;
  }

  static InnertubeTrackCandidate? _parsearCardShelfTop(
    Map<String, dynamic> card,
  ) {
    final title = _textoRuns(card['title']);
    if (title.isEmpty) return null;

    String? videoId;
    String? videoType;
    final onTap = card['onTap'];
    if (onTap is Map && onTap['watchEndpoint'] is Map) {
      final w = onTap['watchEndpoint'] as Map;
      videoId = w['videoId']?.toString();
      videoType = w['watchEndpointMusicSupportedConfigs']
              ?['watchEndpointMusicConfig']?['musicVideoType']
          ?.toString();
    }
    if ((videoId == null || videoId.isEmpty) && card['buttons'] is List) {
      for (final b in card['buttons'] as List) {
        final br = b is Map ? b['buttonRenderer'] : null;
        final cmd = br is Map ? br['command'] : null;
        final w = cmd is Map ? cmd['watchEndpoint'] : null;
        if (w is Map && w['videoId'] != null) {
          videoId = w['videoId'].toString();
          videoType ??= w['watchEndpointMusicSupportedConfigs']
                  ?['watchEndpointMusicConfig']?['musicVideoType']
              ?.toString();
          break;
        }
      }
    }
    if (videoId == null || videoId.isEmpty) return null;

    final subtitle = _textoRuns(card['subtitle']);
    final duracionMs = _extraerDuracionDeTexto(subtitle);
    return InnertubeTrackCandidate(
      videoId: videoId,
      title: title,
      channel: '',
      durationMs: duracionMs,
      isSong: videoType == 'MUSIC_VIDEO_TYPE_ATV',
      isOfficialVideo: videoType == 'MUSIC_VIDEO_TYPE_OMV',
      subtitle: subtitle,
    );
  }

  static InnertubeTrackCandidate? _parsearResponsiveRow(dynamic raw) {
    if (raw is! Map) return null;
    final m = raw['musicResponsiveListItemRenderer'] is Map
        ? (raw['musicResponsiveListItemRenderer'] as Map)
            .cast<String, dynamic>()
        : raw.cast<String, dynamic>();
    final flexCols = m['flexColumns'];
    if (flexCols is! List || flexCols.isEmpty) return null;

    String? videoId = m['playlistItemData']?['videoId']?.toString();
    String? videoType;
    void revisarWatch(dynamic watch) {
      if (watch is! Map) return;
      final vid = watch['videoId']?.toString().trim();
      if (vid != null && vid.isNotEmpty) videoId ??= vid;
      final vt = watch['watchEndpointMusicSupportedConfigs']
              ?['watchEndpointMusicConfig']?['musicVideoType']
          ?.toString();
      if (vt != null && vt.isNotEmpty) videoType ??= vt;
    }

    final navRaiz = m['navigationEndpoint'];
    if (navRaiz is Map) revisarWatch(navRaiz['watchEndpoint']);
    final overlay = m['overlay']?['musicItemThumbnailOverlayRenderer']
        ?['content']?['musicPlayButtonRenderer']?['playNavigationEndpoint'];
    if (overlay is Map) revisarWatch(overlay['watchEndpoint']);

    var titulo = '';
    final partesSub = <String>[];
    final artistas = <String>[];
    var album = '';

    for (var i = 0; i < flexCols.length; i++) {
      final col = flexCols[i] is Map
          ? (flexCols[i] as Map)['musicResponsiveListItemFlexColumnRenderer']
          : null;
      if (col is! Map) continue;
      final textNode = col['text'];
      if (textNode is! Map) continue;
      final runs = textNode['runs'];
      final buf = StringBuffer();
      if (runs is List) {
        for (final r in runs) {
          if (r is! Map) continue;
          final txt = r['text']?.toString() ?? '';
          buf.write(txt);
          final nav = r['navigationEndpoint'];
          if (nav is! Map) continue;
          revisarWatch(nav['watchEndpoint']);
          final browse = nav['browseEndpoint'];
          if (browse is Map) {
            final bid = browse['browseId']?.toString() ?? '';
            final pageType = browse['browseEndpointContextSupportedConfigs']
                    ?['browseEndpointContextMusicConfig']?['pageType']
                ?.toString();
            final limpio = txt.trim();
            if (limpio.isEmpty) continue;
            if (pageType == 'MUSIC_PAGE_TYPE_ARTIST' || bid.startsWith('UC')) {
              artistas.add(limpio);
            } else if (pageType == 'MUSIC_PAGE_TYPE_ALBUM' ||
                bid.startsWith('MPREb_')) {
              if (album.isEmpty) album = limpio;
            }
          }
        }
      }
      final colTxt = buf.toString().trim();
      if (i == 0) {
        titulo = colTxt.isNotEmpty ? colTxt : _textoRuns(textNode);
      } else if (colTxt.isNotEmpty) {
        partesSub.add(colTxt);
      }
    }

    if (videoId == null || videoId!.isEmpty || titulo.isEmpty) return null;

    int? duracionMs;
    final fixedCols = m['fixedColumns'];
    if (fixedCols is List) {
      for (final fc in fixedCols) {
        final fcr = fc is Map
            ? fc['musicResponsiveListItemFixedColumnRenderer']
            : null;
        final txt = _textoRuns(fcr is Map ? fcr['text'] : null);
        duracionMs = parseDurationMs(txt);
        if (duracionMs != null) break;
      }
    }

    final subtitle = partesSub.join(' • ');
    duracionMs ??= _extraerDuracionDeTexto(subtitle);

    final channel = artistas.isNotEmpty ? artistas.first : '';
    final isSong = videoType == 'MUSIC_VIDEO_TYPE_ATV' ||
        (videoType == null && artistas.isNotEmpty && album.isNotEmpty);

    return InnertubeTrackCandidate(
      videoId: videoId!,
      title: titulo,
      channel: channel,
      artists: List<String>.unmodifiable(artistas),
      album: album,
      durationMs: duracionMs,
      isSong: isSong,
      isOfficialVideo: videoType == 'MUSIC_VIDEO_TYPE_OMV',
      subtitle: subtitle,
    );
  }

  static int? _extraerDuracionDeTexto(String text) {
    final matches = RegExp(r'\b(\d{1,2}:\d{2}(?::\d{2})?)\b').allMatches(text);
    for (final m in matches.toList().reversed) {
      final parsed = parseDurationMs(m.group(1));
      if (parsed != null) return parsed;
    }
    return null;
  }

  static String _textoRuns(dynamic node) {
    if (node is! Map) return '';
    final simple = node['simpleText']?.toString().trim();
    if (simple != null && simple.isNotEmpty) return simple;
    final runs = node['runs'];
    if (runs is! List) return '';
    final sb = StringBuffer();
    for (final r in runs) {
      if (r is Map && r['text'] != null) sb.write(r['text'].toString());
    }
    return sb.toString().trim();
  }
}
