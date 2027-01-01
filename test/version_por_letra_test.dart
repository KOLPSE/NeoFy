import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neofy/core/models.dart';
import 'package:neofy/core/track_matcher.dart';
import 'package:neofy_core/letra_youtube.dart';

const _buena =
    'Camino por la orilla del puerto cuando cae la tarde y nadie me espera en '
    'casa con la luz encendida, guardo tus cartas en un cajón de madera que '
    'huele a sal y a tormenta de verano';
const _otra =
    'Sube el volumen que la noche empieza ahora, bailamos encima de la mesa '
    'hasta que salga el sol y mañana ya veremos quién recoge los vasos rotos '
    'del suelo de la cocina';

Map<String, dynamic> _fila(
  String id,
  String titulo,
  String artista, {
  String duracion = '3:20',
  bool explicita = false,
  bool cancion = false,
}) =>
    {
      'musicResponsiveListItemRenderer': {
        if (cancion)
          'navigationEndpoint': {
            'watchEndpoint': {
              'videoId': id,
              'watchEndpointMusicSupportedConfigs': {
                'watchEndpointMusicConfig': {
                  'musicVideoType': 'MUSIC_VIDEO_TYPE_ATV',
                },
              },
            },
          },
        'playlistItemData': {'videoId': id},
        if (explicita)
          'badges': [
            {
              'musicInlineBadgeRenderer': {
                'icon': {'iconType': 'MUSIC_EXPLICIT_BADGE'},
              },
            },
          ],
        'flexColumns': [
          for (final t in [titulo, artista])
            {
              'musicResponsiveListItemFlexColumnRenderer': {
                'text': {
                  'runs': [
                    {
                      'text': t,
                      if (t == artista)
                        'navigationEndpoint': {
                          'browseEndpoint': {'browseId': 'UCx'},
                        },
                    },
                  ],
                },
              },
            },
        ],
        'fixedColumns': [
          {
            'musicResponsiveListItemFixedColumnRenderer': {
              'text': {
                'runs': [
                  {'text': duracion},
                ],
              },
            },
          },
        ],
      },
    };

Map<String, dynamic> _respuesta(List<Map<String, dynamic>> filas) => {
      'contents': {
        'sectionListRenderer': {
          'contents': [
            {
              'musicShelfRenderer': {'contents': filas},
            },
          ],
        },
      },
    };

const _pista = Track(
  id: 'pista',
  uri: 'spotify:track:pista',
  name: 'Puerto',
  artists: 'Marea Alta',
  album: 'Cartas',
  artSmall: null,
  artMedium: null,
  durationMs: 200000,
  isLocal: false,
);

void main() {
  late List<String> letrasPedidas;
  setUp(() => letrasPedidas = []);

  TrackMatcher matcher({
    required List<Map<String, dynamic>> canciones,
    required List<Map<String, dynamic>> general,
    Map<String, String> letras = const {},
    String? original = _buena,
  }) =>
      TrackMatcher(
        searchFn: (_, {params}) async =>
            _respuesta(params == null ? general : canciones),
        letraOriginal: (_) async => original,
        letraDeVideo: (id) async {
          letrasPedidas.add(id);
          final texto = letras[id];
          return texto == null ? null : (texto: texto, subtitulos: false);
        },
      );

  test('entre dos parecidas elige la que lleva la misma letra', () async {
    final m = matcher(
      canciones: [_fila('mala', 'Puerto', 'Marea Alta', duracion: '3:23')],
      general: [
        _fila('mala', 'Puerto', 'Marea Alta', duracion: '3:23'),
        _fila('buena', 'Puerto', 'Marea Alta', duracion: '3:28'),
      ],
      letras: {'mala': _otra, 'buena': _buena},
    );
    // Sin comprobar se queda con la de duración más parecida.
    expect((await m.resolveTrack(_pista))!.videoId, 'mala');
    expect(letrasPedidas, isEmpty);

    final elegida = await m.resolveTrack(_pista, verificar: true);
    expect(elegida!.videoId, 'buena');
    expect(elegida.revisada, isTrue);
    expect(m.esDudosa(elegida), isFalse);

    // Ya contrastada: no se vuelve a preguntar.
    letrasPedidas.clear();
    expect((await m.resolveTrack(_pista, verificar: true))!.videoId, 'buena');
    expect(letrasPedidas, isEmpty);
  });

  test('sin letra pesa más la primera que enseña YouTube', () async {
    final m = matcher(
      canciones: [
        _fila('otra', 'Puerto', 'Marea Alta', duracion: '3:16'),
        _fila('primera', 'Puerto', 'Marea Alta', duracion: '3:24'),
      ],
      general: [_fila('primera', 'Puerto', 'Marea Alta', duracion: '3:24')],
      original: null,
    );
    expect((await m.resolveTrack(_pista, verificar: true))!.videoId, 'primera');
    expect(letrasPedidas, isEmpty);
  });

  test('reconoce por la letra un vídeo titulado de otra forma', () async {
    final m = matcher(
      canciones: const [],
      general: [
        _fila('ajena', 'Mix de verano', 'Canal', duracion: '3:21'),
        _fila('letra', 'marea alta puerto letra', 'Fan', duracion: '3:21'),
        _fila('directo', 'Puerto en directo', 'Fan', duracion: '3:21'),
      ],
      letras: {'ajena': _otra, 'letra': _buena, 'directo': _buena},
    );
    final elegida = await m.resolveTrack(_pista, verificar: true);
    expect(elegida!.videoId, 'letra');
    expect(TrackMatcher.compatible(_pista, elegida), isTrue);
    final guardada = MatchEntry.fromJson(
      'pista',
      jsonDecode(jsonEncode(elegida.toJson())) as Map<String, dynamic>,
    );
    expect(TrackMatcher.compatible(_pista, guardada!), isTrue);
  });

  test('si la letra no encaja con ninguna, no deja la canción muda', () async {
    final m = matcher(
      canciones: [_fila('unica', 'Puerto', 'Marea Alta', duracion: '3:28')],
      general: const [],
      letras: {'unica': _otra},
    );
    expect((await m.resolveTrack(_pista, verificar: true))!.videoId, 'unica');
  });

  test('conserva la versión descargada si no hay red', () async {
    final m = TrackMatcher(
      searchFn: (_, {params}) async => null,
      letraOriginal: (_) async => _buena,
      letraDeVideo: (_) async => null,
    );
    const previa = MatchEntry(
      spotifyTrackId: 'pista',
      videoId: 'descargada',
      title: 'Puerto',
      channel: 'Marea Alta',
      confidence: 60,
      verifiedAtMs: 1,
    );
    final r = await m.resolveTrack(_pista, verificar: true, anterior: previa);
    expect(r!.videoId, 'descargada');
  });

  test('prefiere la explícita cuando la de Spotify lo es', () async {
    final m = matcher(
      canciones: [
        _fila('censurada', 'Puerto', 'Marea Alta', cancion: true),
        _fila('explicita', 'Puerto', 'Marea Alta',
            cancion: true, explicita: true),
      ],
      general: const [],
      original: null,
    );
    expect(
      (await m.resolveTrack(_pista.copyWith(explicit: true)))!.videoId,
      'explicita',
    );
  });

  test('mide el parecido sin dejarse engañar por textos cortos', () {
    expect(parecidoDeLetras(_buena, '[Estribillo]\n${_buena.toUpperCase()}'), 1);
    expect(parecidoDeLetras(_buena, _otra), lessThan(0.1));
    expect(parecidoDeLetras(_buena, 'solo un verso'), isNull);
  });

  test('lee la letra de YouTube Music y, si falta, los subtítulos', () async {
    var conLetra = true;
    final cliente = MockClient((r) async {
      Object cuerpo = const <String, dynamic>{};
      if (r.url.path.endsWith('/next') && conLetra) {
        cuerpo = {
          'tabs': [
            {
              'endpoint': {'browseId': 'MPLYt_1'},
            },
          ],
        };
      } else if (r.url.path.endsWith('/browse')) {
        cuerpo = {
          'contents': [
            {
              'musicDescriptionShelfRenderer': {
                'description': {
                  'runs': [
                    {'text': _buena},
                  ],
                },
              },
            },
          ],
        };
      } else if (r.url.path.endsWith('/player')) {
        cuerpo = {
          'captions': {
            'playerCaptionsTracklistRenderer': {
              'captionTracks': [
                {'baseUrl': 'https://www.youtube.com/api/timedtext?l=en'},
                {
                  'baseUrl': 'https://www.youtube.com/api/timedtext?l=es',
                  'kind': 'asr',
                },
              ],
            },
          },
        };
      } else if (r.url.path.endsWith('/timedtext')) {
        expect(r.url.queryParameters, {'l': 'es', 'fmt': 'json3'});
        cuerpo = {
          'events': [
            {'tStartMs': 0},
            {
              'segs': [
                {'utf8': 'hola '},
                {'utf8': 'mundo'},
              ],
            },
          ],
        };
      }
      return http.Response.bytes(utf8.encode(jsonEncode(cuerpo)), 200);
    });
    final letra = await LetraYouTube(cliente).de('v');
    expect(letra, (texto: _buena, subtitulos: false));
    conLetra = false;
    expect(
      await LetraYouTube(cliente).de('v'),
      (texto: 'hola mundo', subtitulos: true),
    );
  });
}
