import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:neofy_core/models.dart';
import 'package:neofy_core/podcast_matcher.dart';
import 'package:neofy_core/podcasts.dart';
import 'package:neofy_core/track_matcher.dart';

/// Respuestas reales de YouTube Music guardadas el 1 de enero de 2027. Las
/// pruebas nunca salen a la red: preguntarle muchas veces acaba en bloqueo.
final _datos =
    jsonDecode(
          utf8.decode(
            gzip.decode(
              File('test/datos/podcasts_youtube.json.gz').readAsBytesSync(),
            ),
          ),
        )
        as Map<String, dynamic>;

final _ahora = DateTime(2027, 1, 1, 17, 30);

String _clave(String ruta, Map<String, dynamic> cuerpo, String idioma) =>
    '$ruta|${jsonEncode(cuerpo)}|$idioma';

FichaEpisodio _ficha(Map<String, dynamic> d, int i) {
  final e = (d['episodios'] as List)[i] as Map<String, dynamic>;
  final nombre = d['nombre'] as String;
  return FichaEpisodio(
    track: Track(
      id: '${d['id']}$i',
      uri: 'spotify:episode:${d['id']}$i',
      name: e['titulo'] as String,
      artists: nombre,
      album: nombre,
      artSmall: null,
      artMedium: null,
      durationMs: e['ms'] as int,
      isLocal: false,
    ),
    programa: Podcast(
      id: d['id'] as String,
      name: nombre,
      publisher: d['editor'] as String,
      description: d['descripcion'] as String,
      art: null,
    ),
    fecha: DateTime.parse(e['fecha'] as String),
  );
}

void main() {
  final respuestas = _datos['respuestas'] as Map<String, dynamic>;

  for (final d in (_datos['programas'] as List).cast<Map<String, dynamic>>()) {
    test('${d['nombre']}: el episodio exacto o ninguno', () async {
      final fichas = <String, FichaEpisodio>{};
      final matcher = PodcastMatcher(
        pausa: Duration.zero,
        ahora: () => _ahora,
        ficha: (t) async => fichas[t.uri],
        pedirPropio: (ruta, cuerpo, idioma) async =>
            respuestas[_clave(ruta, cuerpo, idioma)] as Map<String, dynamic>?,
      );
      for (var i = 0; i < (d['episodios'] as List).length; i++) {
        final ficha = _ficha(d, i);
        fichas[ficha.track.uri] = ficha;
        final r = await matcher.buscar(ficha.track);
        final esperado = (d['episodios'] as List)[i]['video'] as String?;
        expect(r.entrada?.videoId, esperado, reason: ficha.track.name);
        expect(r.estado == EstadoEpisodio.encontrado, esperado != null);
      }
    });
  }

  group('comparación', () {
    const programa = Podcast(
      id: 'p',
      name: 'La Charla',
      publisher: 'La Charla',
      description: '',
      art: null,
    );

    Future<BusquedaEpisodio> buscar(
      String titulo,
      List<({String id, String titulo, String dura, String cuando})> youtube, {
      int minutos = 60,
    }) {
      final track = Track(
        id: 'e',
        uri: 'spotify:episode:e',
        name: titulo,
        artists: 'La Charla',
        album: 'La Charla',
        artSmall: null,
        artMedium: null,
        durationMs: minutos * 60000,
        isLocal: false,
      );
      Map<String, dynamic> texto(String t, [String? id]) => {
        'runs': [
          {
            'text': t,
            if (id != null)
              'navigationEndpoint': {
                'browseEndpoint': {'browseId': id},
              },
          },
        ],
      };
      return PodcastMatcher(
        pausa: Duration.zero,
        ahora: () => _ahora,
        ficha: (_) async => FichaEpisodio(
          track: track,
          programa: programa,
          fecha: DateTime(2026, 12, 20),
        ),
        pedirPropio: (ruta, cuerpo, _) async => ruta == 'search'
            ? cuerpo['query'] != 'La Charla'
                  ? {}
                  : {
                      'musicResponsiveListItemRenderer': {
                        'navigationEndpoint': {
                          'browseEndpoint': {'browseId': 'MPSPPL1'},
                        },
                        'flexColumns': [
                          for (final t in [
                            texto('La Charla'),
                            texto('La Charla', 'UC1'),
                          ])
                            {
                              'musicResponsiveListItemFlexColumnRenderer': {
                                'text': t,
                              },
                            },
                        ],
                      },
                    }
            : {
                'items': [
                  for (final e in youtube)
                    {
                      'musicMultiRowListItemRenderer': {
                        'title': texto(e.titulo),
                        'subtitle': texto('3 K visualizaciones • ${e.cuando}'),
                        'onTap': {
                          'watchEndpoint': {'videoId': e.id},
                        },
                        'playbackProgress': {
                          'musicPlaybackProgressRenderer': {
                            'durationText': texto(' • ${e.dura}'),
                          },
                        },
                      },
                    },
                ],
              },
      ).buscar(track);
    }

    test('con número distinto no vale aunque el título se parezca', () async {
      final r = await buscar('La Charla #12 | Con Ana García', [
        (id: 'a', titulo: '#11 Con Ana García', dura: '1 h', cuando: '20 dic 2026'),
      ]);
      expect(r.estado, EstadoEpisodio.noEsta);
    });

    test('un fragmento con el mismo título no vale', () async {
      final r = await buscar('El origen del universo', [
        (id: 'a', titulo: 'El origen del universo', dura: '9 min', cuando: '20 dic 2026'),
      ]);
      expect(r.estado, EstadoEpisodio.noEsta);
    });

    test('mismo título con otra duración queda en duda', () async {
      final r = await buscar('El origen del universo conocido', [
        (id: 'a', titulo: 'El origen del universo conocido', dura: '1 h 40 min', cuando: '20 dic 2026'),
      ]);
      expect(r.estado, EstadoEpisodio.dudoso);
      expect(r.opciones.first.videoId, 'a');
    });

    test('no confunde las dos partes de un episodio', () async {
      final r = await buscar('El caso Alcàsser. Parte 2', [
        (id: 'uno', titulo: 'El caso Alcàsser. Parte 1', dura: '1 h', cuando: '19 dic 2026'),
        (id: 'dos', titulo: 'El caso Alcàsser. Parte 2', dura: '1 h 1 min', cuando: '20 dic 2026'),
      ]);
      expect(r.entrada?.videoId, 'dos');
    });

    test('un estreno programado todavía no se puede oír', () async {
      final r = await buscar('El origen del universo', [
        (id: 'a', titulo: 'El origen del universo', dura: '1 h', cuando: 'Programado para el 2 ene, 4:00'),
      ]);
      expect(r.estado, EstadoEpisodio.noEsta);
    });
  });

  test('sin respuesta de YouTube no dice que no está', () async {
    final d = (_datos['programas'] as List).first as Map<String, dynamic>;
    final ficha = _ficha(d, 0);
    final matcher = PodcastMatcher(
      pausa: Duration.zero,
      ficha: (_) async => ficha,
      pedirPropio: (_, _, _) async => null,
    );
    await expectLater(
      matcher.buscar(ficha.track),
      throwsA(isA<YouTubeNoResponde>()),
    );
  });

  test('canales que valen y canales que no', () {
    Podcast d(String nombre, [String editor = '', String descripcion = '']) =>
        Podcast(
          id: nombre,
          name: nombre,
          publisher: editor,
          description: descripcion,
          art: null,
        );
    RelacionCanal con(Podcast p, String canal) =>
        PodcastMatcher.relacionConCanal(p, canal);

    expect(con(d('The Wild Project'), 'The Wild Project'), RelacionCanal.propio);
    expect(
      con(d('The Daily', 'The New York Times'), 'New York Times Podcasts'),
      RelacionCanal.editor,
    );
    expect(con(d('The Daily'), 'The Daily Show'), RelacionCanal.ninguna);
    expect(
      con(d('The Joe Rogan Experience'), 'PowerfulJRE'),
      RelacionCanal.autor,
    );
    expect(
      con(d('Huberman Lab', '', 'Con el Dr. Andrew Huberman.'), 'Andrew Huberman'),
      RelacionCanal.autor,
    );
    expect(con(d('Nadie Sabe Nada', 'SER'), 'Podimo España'), RelacionCanal.ninguna);
  });

  test('números, temporadas, fechas y duraciones', () {
    TituloEpisodio t(String s) =>
        PodcastMatcher.analizar(s, const ['La Ruina', 'Entiende Tu Mente']);
    expect(t('Nadie | 14x17 | Tú y yo').temporada, 14);
    expect(t('Nadie | 14x17 | Tú y yo').numero, 17);
    expect(t('341. La Ruina (con Eva Hache)').numero, 341);
    expect(t('Perseguir el reconocimiento | 457').numero, 457);
    expect(t('¿Cómo ser líder? - Podcast 93').numero, 93);
    expect(t('Lo mejor de | 2026').numero, isNull);
    expect(t('S02E05 El final').temporada, 2);

    expect(PodcastMatcher.duracionDe(' • 1 h 4 min'), 64 * 60000);
    expect(PodcastMatcher.duracionDe('1 hr 55 min'), 115 * 60000);
    expect(PodcastMatcher.duracionDe('1 min 55 s'), 115000);

    expect(PodcastMatcher.fechaDe('19 dic 2026', _ahora), DateTime(2026, 12, 19));
    expect(PodcastMatcher.fechaDe('Dec 19, 2026', _ahora), DateTime(2026, 12, 19));
    expect(PodcastMatcher.fechaDe('1 sept 2026', _ahora), DateTime(2026, 9, 1));
    expect(
      PodcastMatcher.fechaDe('hace 6 d', _ahora),
      _ahora.subtract(const Duration(days: 6)),
    );
    expect(
      PodcastMatcher.fechaDe('3w ago', _ahora),
      _ahora.subtract(const Duration(days: 21)),
    );
  });

  test('un episodio resuelto se guarda y no se vuelve a buscar', () async {
    final d = (_datos['programas'] as List).first as Map<String, dynamic>;
    final ficha = _ficha(d, 0);
    var peticiones = 0;
    final matcher = TrackMatcher(
      podcasts: PodcastMatcher(
        pausa: Duration.zero,
        ahora: () => _ahora,
        ficha: (_) async => ficha,
        pedirPropio: (ruta, cuerpo, idioma) async {
          peticiones++;
          return respuestas[_clave(ruta, cuerpo, idioma)]
              as Map<String, dynamic>?;
        },
      ),
    );
    final uno = await matcher.resolveTrack(ficha.track);
    expect(uno?.videoId, (d['episodios'] as List).first['video']);
    final van = peticiones;
    final dos = await matcher.resolveTrack(ficha.track);
    expect(dos?.videoId, uno?.videoId);
    expect(peticiones, van);
  });
}
