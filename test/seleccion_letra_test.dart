import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/letras_service.dart';
import 'package:neofy/core/models.dart';
import 'package:neofy/core/player_state.dart';
import 'package:neofy/core/reloj_posicion.dart';
import 'package:neofy/core/seleccion_letra.dart';
import 'package:neofy/core/spotify_api.dart';
import 'package:neofy/ui/letra_sincronizada.dart';

Track _pista({int durationMs = 200000, String album = 'Álbum'}) => Track(
  id: 'x',
  uri: 'spotify:track:x',
  name: 'Título',
  artists: 'Artista',
  album: album,
  artSmall: null,
  artMedium: null,
  durationMs: durationMs,
  isLocal: false,
);

Map<String, dynamic> _letra({
  Object? duracion,
  String? sincronizada = '[00:01.00] hola\n[00:05.00] adiós',
  String plana = 'hola\nadiós',
  String album = 'Álbum',
  bool palabras = false,
  bool instrumental = false,
}) => {
  'trackName': 'Título',
  'artistName': 'Artista',
  'albumName': album,
  'duration': duracion,
  'syncedLyrics': sincronizada,
  'plainLyrics': plana,
  'instrumental': instrumental,
  'hasWordSync': palabras,
};

bool _mismoAlbum(Map<String, dynamic> d) => d['albumName'] == 'Álbum';

SeleccionLetra _elegir(
  List<Map<String, dynamic>> candidatos, {
  int durationMs = 200000,
}) => seleccionarLetra(
  candidatos,
  duracionMs: durationMs,
  mismoAlbum: _mismoAlbum,
);

void main() {
  group('diferenciaDuracionLetraMs', () {
    test('un entero de LRCLIB descuenta hasta medio segundo de redondeo', () {
      // 200 s frente a 200,4 s: el redondeo lo explica, no es otra versión.
      expect(diferenciaDuracionLetraMs(200, 200400), 0);
      expect(diferenciaDuracionLetraMs(200, 199600), 0);
      expect(diferenciaDuracionLetraMs(202, 200000), 1500);
    });

    test('un decimal se compara tal cual', () {
      expect(diferenciaDuracionLetraMs(200.4, 200000), 400);
      expect(diferenciaDuracionLetraMs(203.2, 200000), 3200);
    });

    test('sin duración conocida no hay nada que comparar', () {
      expect(diferenciaDuracionLetraMs(null, 200000), isNull);
      expect(diferenciaDuracionLetraMs(0, 200000), isNull);
      expect(diferenciaDuracionLetraMs('200', 200000), isNull);
      expect(diferenciaDuracionLetraMs(200, 0), isNull);
    });
  });

  group('duracionDeLetraEncaja', () {
    test('acepta dentro de la tolerancia de 3 s y rechaza fuera', () {
      expect(duracionDeLetraEncaja({'duration': 203}, 200000), isTrue);
      expect(duracionDeLetraEncaja({'duration': 203.4}, 200000), isFalse);
      // Un entero descuenta medio segundo de redondeo: 4 s de diferencia
      // real quedan en 3,5 s y ya no encajan.
      expect(duracionDeLetraEncaja({'duration': 204}, 200000), isFalse);
      expect(duracionDeLetraEncaja({'duration': 196}, 200000), isFalse);
      expect(duracionDeLetraEncaja({'duration': 197}, 200000), isTrue);
    });

    test('sin duración de la pista o de la letra se acepta', () {
      expect(duracionDeLetraEncaja({'duration': 90}, 0), isTrue);
      expect(duracionDeLetraEncaja(const {}, 200000), isTrue);
    });
  });

  group('seleccionarLetra', () {
    test('descarta la letra de otra versión y elige la que encaja', () {
      final larga = _letra(duracion: 231, album: 'Otro');
      final buena = _letra(duracion: 201);
      final r = _elegir([larga, buena]);
      expect(r.elegida, same(buena));
      expect(r.lineas, isNotEmpty);
      expect(r.sincronizacionDescartada, isFalse);
    });

    test('prefiere la duración más cercana al mismo álbum', () {
      final mismoAlbumLejos = _letra(duracion: 202);
      final otroAlbumCerca = _letra(duracion: 200, album: 'Recopilatorio');
      final r = _elegir([mismoAlbumLejos, otroAlbumCerca]);
      expect(r.elegida, same(otroAlbumCerca));
    });

    test('entre duraciones equivalentes prefiere palabras y luego álbum', () {
      final sinPalabras = _letra(duracion: 200);
      final conPalabras = _letra(duracion: 200, palabras: true);
      expect(_elegir([sinPalabras, conPalabras]).elegida, same(conPalabras));

      final otroAlbum = _letra(duracion: 200, album: 'Otro');
      final delAlbum = _letra(duracion: 200);
      expect(_elegir([otroAlbum, delAlbum]).elegida, same(delAlbum));
    });

    test('una letra con tiempos gana a una solo con texto aunque sea igual', () {
      final soloTexto = _letra(duracion: 200, sincronizada: null);
      final conTiempos = _letra(duracion: 200);
      expect(_elegir([soloTexto, conTiempos]).elegida, same(conTiempos));
    });

    test('si ninguna encaja descarta los tiempos y deja el texto más cercano', () {
      final lejos = _letra(duracion: 260);
      final menosLejos = _letra(duracion: 215, plana: 'texto cercano');
      final r = _elegir([lejos, menosLejos]);
      expect(r.elegida, isNull);
      expect(r.lineas, isEmpty);
      expect(r.sincronizacionDescartada, isTrue);
      expect(r.textoAlternativo, same(menosLejos));
    });

    test('una última marca posterior al final de la pista descarta la letra', () {
      final rebasa = _letra(
        duracion: 200,
        sincronizada: '[00:01.00] hola\n[03:45.00] fuera',
      );
      final r = _elegir([rebasa]);
      expect(r.elegida, isNull);
      expect(r.sincronizacionDescartada, isTrue);
    });

    test('sin duración de la pista no se verifica nada', () {
      final cualquiera = _letra(duracion: 999);
      final r = _elegir([cualquiera], durationMs: 0);
      expect(r.elegida, same(cualquiera));
    });

    test('una letra que no declara su duración se acepta', () {
      final sinDuracion = _letra(duracion: null);
      expect(_elegir([sinDuracion]).elegida, same(sinDuracion));
    });

    test('un instrumental de duración distinta no marca la pista como instrumental', () {
      final instrumental = _letra(
        duracion: 120,
        sincronizada: null,
        plana: '',
        instrumental: true,
      );
      final r = _elegir([instrumental]);
      expect(r.elegida, isNull);
    });

    test('sin candidatos no hay selección ni descarte', () {
      final r = _elegir(const []);
      expect(r.elegida, isNull);
      expect(r.textoAlternativo, isNull);
      expect(r.sincronizacionDescartada, isFalse);
    });
  });

  group('LetrasService elige por duración', () {
    late List<Uri> peticiones;

    LetrasService servicio({
      Map<String, dynamic>? cached,
      List<Map<String, dynamic>> busqueda = const [],
      int estadoBusqueda = 200,
    }) {
      peticiones = [];
      return LetrasService(
        cliente: MockClient((req) async {
          peticiones.add(req.url);
          if (req.url.path == '/api/get-cached') {
            if (cached == null) return http.Response('{}', 404);
            return http.Response.bytes(
              utf8.encode(jsonEncode(cached)),
              200,
              headers: const {'content-type': 'application/json'},
            );
          }
          if (estadoBusqueda != 200) {
            return http.Response('{}', estadoBusqueda);
          }
          return http.Response.bytes(
            utf8.encode(jsonEncode(busqueda)),
            200,
            headers: const {'content-type': 'application/json'},
          );
        }),
      );
    }

    test('si get-cached es de otra duración se busca la versión correcta', () async {
      final s = servicio(
        cached: _letra(duracion: 231, sincronizada: '[00:01.00] larga'),
        busqueda: [
          _letra(duracion: 231, sincronizada: '[00:01.00] larga'),
          _letra(duracion: 200, sincronizada: '[00:01.00] justa'),
        ],
      );
      addTearDown(s.dispose);
      final r = await s.obtener(_pista());
      expect(r, isNotNull);
      expect(r!.lineas.single.texto, 'justa');
      expect(r.sincronizacionDescartada, isFalse);
      expect(peticiones.map((u) => u.path), contains('/api/search'));
    });

    test('aunque get-cached encaje en duración, contrasta con /api/search y aplica consenso por primer verso', () async {
      final malaDirecta = {
        ..._letra(
          duracion: 200,
          sincronizada: '[00:00.28] verso adelantado\n[00:03.00] segundo',
        ),
        'id': 99,
      };
      final s = servicio(
        cached: malaDirecta,
        busqueda: [
          // Mismo id repetido en /api/search: se deduplica y no vota doble.
          malaDirecta,
          {
            ..._letra(
              duracion: 200,
              album: 'Recopilatorio 1',
              sincronizada: '[00:14.35] verso correcto\n[00:17.50] segundo',
            ),
            'id': 101,
          },
          {
            ..._letra(
              duracion: 200,
              album: 'Recopilatorio 2',
              sincronizada: '[00:14.40] verso correcto\n[00:17.55] segundo',
            ),
            'id': 102,
          },
        ],
      );
      addTearDown(s.dispose);
      final r = await s.obtener(_pista());
      expect(r, isNotNull);
      expect(peticiones.map((u) => u.path), contains('/api/search'));
      expect(primerVersoMs(r!.lineas), closeTo(14350, 100));
    });

    test('si get-cached solo tiene letra plana, /api/search aporta la sincronizada', () async {
      final s = servicio(
        cached: _letra(duracion: 200, sincronizada: null, plana: 'solo plana'),
        busqueda: [
          _letra(
            duracion: 200,
            sincronizada: '[00:05.00] sincronizada real',
            plana: 'sincronizada real',
          ),
        ],
      );
      addTearDown(s.dispose);
      final r = await s.obtener(_pista());
      expect(r, isNotNull);
      expect(r!.lineas.single.texto, 'sincronizada real');
      expect(peticiones.map((u) => u.path), contains('/api/search'));
    });

    test('si /api/search falla pero get-cached respondió, aprovecha get-cached', () async {
      final s = servicio(
        cached: _letra(duracion: 201, sincronizada: '[00:01.00] directa'),
        estadoBusqueda: 500,
      );
      addTearDown(s.dispose);
      final r = await s.obtener(_pista());
      expect(r, isNotNull);
      expect(r!.lineas.single.texto, 'directa');
    });

    test('si todas son de otra versión deja el texto sin tiempos', () async {
      final s = servicio(
        cached: _letra(duracion: 231, plana: 'plana larga'),
        busqueda: [_letra(duracion: 231, plana: 'plana larga')],
      );
      addTearDown(s.dispose);
      final r = await s.obtener(_pista());
      expect(r, isNotNull);
      expect(r!.lineas, isEmpty);
      expect(r.textoPlano, 'plana larga');
      expect(r.sincronizacionDescartada, isTrue);
    });

    test('la duración forma parte de la caché: otra versión vuelve a pedirse', () async {
      final s = servicio(
        cached: _letra(duracion: 200, sincronizada: '[00:01.00] a'),
      );
      addTearDown(s.dispose);
      await s.obtener(_pista(durationMs: 200000));
      final tras1 = peticiones.length;
      await s.obtener(_pista(durationMs: 200000));
      expect(peticiones.length, tras1, reason: 'misma duración: caché');
      await s.obtener(_pista(durationMs: 231000));
      expect(peticiones.length, greaterThan(tras1));
    });

    test('con duración 0 no manda duration y acepta la mejor letra', () async {
      final s = servicio(
        busqueda: [_letra(duracion: 231, sincronizada: '[00:01.00] sola')],
      );
      addTearDown(s.dispose);
      final r = await s.obtener(_pista(durationMs: 0));
      expect(r!.lineas.single.texto, 'sola');
      expect(
        peticiones.any((u) => u.queryParameters['duration'] == '0'),
        isFalse,
      );
    });
  });

  group('interpolarPosicionMs', () {
    test('suma el tiempo transcurrido a la última posición confirmada', () {
      expect(
        interpolarPosicionMs(
          anclaMs: 10000,
          transcurridoMs: 1500,
          duracionMs: 200000,
        ),
        11500,
      );
    });

    test('nunca pasa del final de la pista', () {
      expect(
        interpolarPosicionMs(
          anclaMs: 199000,
          transcurridoMs: 5000,
          duracionMs: 200000,
        ),
        200000,
      );
    });

    test('sin duración conocida no queda clavada en 0', () {
      expect(
        interpolarPosicionMs(anclaMs: 4000, transcurridoMs: 1000),
        5000,
      );
      expect(
        interpolarPosicionMs(
          anclaMs: 4000,
          transcurridoMs: 1000,
          duracionMs: -1,
        ),
        5000,
      );
    });

    test('un reloj que retrocede no hace retroceder la posición', () {
      expect(
        interpolarPosicionMs(
          anclaMs: 10000,
          transcurridoMs: -300,
          duracionMs: 200000,
        ),
        10000,
      );
    });

    test('un ancla negativa se queda en 0', () {
      expect(
        interpolarPosicionMs(anclaMs: -500, transcurridoMs: 100),
        0,
      );
    });
  });

  group('primerVersoMs', () {
    test('ignora marcas iniciales vacías o solo simbólicas', () {
      final lineas = LineaDeLetra.leer({
        'syncedLyrics': '[00:00.00] ♪\n[00:02.10] \n[00:14.35] White shirt',
      }, 194000);
      expect(primerVersoMs(lineas), 14350);
    });

    test('si ninguna línea tiene texto devuelve la primera marca', () {
      final lineas = LineaDeLetra.leer({
        'syncedLyrics': '[00:01.20] ♪\n[00:05.00] ♫',
      }, 60000);
      expect(primerVersoMs(lineas), 1200);
    });
  });

  group('consenso por primer verso (pistas reales de LRCLIB)', () {
    test('Billie Eilish «bad guy»: descarta subidas erróneas a 0,28 s con igual duración', () {
      final mala1 = _letra(
        duracion: 194,
        album: 'Drumless (From YouTube)',
        sincronizada:
            "[00:00.28] White shirt now red, my bloody nose\n[00:00.29] Sleepin', you're on your tippy toes",
      );
      final mala2 = _letra(
        duracion: 194,
        album: 'Playlist for Gamers',
        sincronizada:
            "[00:00.28] White shirt now red, my bloody nose\n[00:00.29] Sleepin', you're on your tippy toes",
      );
      final buena1 = _letra(
        duracion: 194,
        album: 'The Official UK Top 40 Singles Chart 03.05.2019',
        sincronizada:
            "[00:14.35] White shirt now red, my bloody nose\n[00:17.53] Sleepin', you're on your tippy toes",
      );
      final buena2 = _letra(
        duracion: 194,
        album: 'WHEN WE ALL FALL ASLEEP, WHERE DO WE GO? (Re-Pack)',
        sincronizada:
            "[00:14.31] White shirt now red, my bloody nose\n[00:17.55] Sleepin', you're on your tippy toes",
      );
      final buena3 = _letra(
        duracion: 194,
        album: "Now That's What I Call Music! 103 - CD 1",
        sincronizada:
            "[00:14.71] White shirt now red, my bloody nose\n[00:17.50] Sleepin', you're on your tippy toes",
      );

      final r = _elegir([mala1, mala2, buena1, buena2, buena3], durationMs: 194100);
      expect(r.elegida, isNot(same(mala1)));
      expect(r.elegida, isNot(same(mala2)));
      expect(primerVersoMs(r.lineas), closeTo(14350, 400));
    });

    test('AC/DC «Back In Black»: 2 buenas a 26,95 s ganan a 1 adelantada a 16,26 s', () {
      final mala = _letra(
        duracion: 255,
        album: 'Warning! High Voltage (Disc 1)',
        sincronizada: '[00:16.26] Back in black, I hit the sack\n[00:27.30] ',
      );
      final buena1 = _letra(
        duracion: 255,
        album: '100 Greatest Guitar Songs Of All Time',
        sincronizada:
            "[00:26.95] Back in black, I hit the sack\n[00:29.80] I've been too long, I'm glad to be back",
      );
      final buena2 = _letra(
        duracion: 255,
        album: 'Fly on Tour',
        sincronizada:
            "[00:26.95] Back in black, I hit the sack\n[00:29.80] I've been too long, I'm glad to be back",
      );

      final r = _elegir([mala, buena1, buena2], durationMs: 256000);
      expect(primerVersoMs(r.lineas), 26950);
    });

    test('Calvin Harris «Summer»: consenso en 6,47 s gana a subidas en 2,24–3,86 s', () {
      final mala1 = _letra(
        duracion: 223,
        album: 'E',
        sincronizada:
            "[00:02.24] When I met you in the summer\n[00:06.16] To my heartbeat's sound",
      );
      final mala2 = _letra(
        duracion: 223,
        album: 'Kontor: Summer Jam 2014',
        sincronizada:
            "[00:03.03] When I met you in the summer\n[00:06.69] To my heartbeat's sound",
      );
      final mala3 = _letra(
        duracion: 223,
        album: 'Kontor Top of the Clubs',
        sincronizada:
            "[00:03.86] When I met you in the summer\n[00:06.86] To my heartbeat's sound",
      );
      final buena1 = _letra(
        duracion: 223,
        album: 'De Complete Top 40 2014',
        sincronizada:
            "[00:06.47] When I met you in the summer\n[00:10.40] To my heartbeat's sound",
      );
      final buena2 = _letra(
        duracion: 221,
        album: "Now That's What I Call Music Vol. 88",
        sincronizada:
            "[00:06.47] When I met you in the summer\n[00:10.40] To my heartbeat's sound",
      );
      final buena3 = _letra(
        duracion: 223,
        album: 'Fun Summer Dance 2014',
        sincronizada:
            "[00:06.49] When I met you in the summer\n[00:10.46] To my heartbeat's sound",
      );
      final buena4 = _letra(
        duracion: 223,
        album: 'Fun Radio: Le Son Dancefloor 2015',
        sincronizada:
            "[00:06.49] When I met you in the summer\n[00:10.46] To my heartbeat's sound",
      );

      final r = _elegir(
        [mala1, mala2, mala3, buena1, buena2, buena3, buena4],
        durationMs: 222500,
      );
      expect(primerVersoMs(r.lineas), closeTo(6470, 50));
    });

    test('Michael Jackson «Thriller»: consenso en 59,44 s gana a la adelantada en 57,06 s', () {
      final mala = _letra(
        duracion: 357,
        album: 'HIStory Volume I',
        sincronizada:
            "[00:57.06] It's close to midnight\n[01:01.10] Something evil's lurkin' in the dark",
      );
      final buena1 = _letra(
        duracion: 357,
        album: 'The Ultimate Collection',
        sincronizada:
            "[00:59.44] It's close to midnight\n[01:01.96] Something evil's lurkin' in the dark",
      );
      final buena2 = _letra(
        duracion: 357,
        album: 'Thriller [2022 Special Edition]',
        sincronizada:
            "[00:59.44] It's close to midnight\n[01:01.91] Something evil's lurkin' in the dark",
      );

      final r = _elegir([mala, buena1, buena2], durationMs: 358800);
      expect(primerVersoMs(r.lineas), 59440);
    });

    test('Dua Lipa «Levitating»: consenso en 9,44–9,53 s gana a versión 201 s del mismo álbum a 7,46 s', () {
      final mala = _letra(
        duracion: 201,
        album: 'Future Nostalgia',
        sincronizada:
            '[00:07.46] If you wanna run away with me, I know a galaxy\n[00:09.80] And I can take you for a ride',
      );
      final buena1 = _letra(
        duracion: 204,
        album: 'German Top 100 Single Charts',
        sincronizada:
            '[00:09.44] If you wanna run away with me, I know a galaxy\n[00:11.81] And I can take you for a ride',
      );
      final buena2 = _letra(
        duracion: 204,
        album: 'Future Nostalgia – The Moonlight Edition',
        sincronizada:
            '[00:09.53] If you wanna run away with me, I know a galaxy\n[00:11.83] And I can take you for a ride',
      );

      final r = seleccionarLetra(
        [mala, buena1, buena2],
        duracionMs: 203800,
        mismoAlbum: (d) => d['albumName'] == 'Future Nostalgia',
      );
      expect(primerVersoMs(r.lineas), closeTo(9480, 100));
    });

    test("Queen «Don't Stop Me Now»: con ±3 s entran las de 213 s y el consenso en 1,40 s vence a la de 7,15 s", () {
      final mala = _letra(
        duracion: 216,
        album: 'Jazz',
        sincronizada:
            "[00:07.15] Tonight I'm gonna have myself a real good time\n[00:12.54] I feel alive",
      );
      final soundtrack = _letra(
        duracion: 218,
        album: 'Bohemian Rhapsody [Soundtrack]',
        sincronizada:
            "[00:00.45] Tonight I'm gonna have myself a real good time\n[00:07.63] I feel alive",
      );
      final buenas213 = [
        for (final album in [
          'Queen Songs',
          'Drumless (From YouTube)',
          'Queen Videos',
          'Drumless',
        ])
          _letra(
            duracion: 213,
            album: album,
            sincronizada:
                "[00:01.40] Tonight I'm gonna have myself a real good time\n[00:08.01] I feel alive",
          ),
      ];

      final r = _elegir([mala, soundtrack, ...buenas213], durationMs: 215600);
      expect(r.elegida, isNot(same(mala)));
      expect(primerVersoMs(r.lineas), closeTo(1400, 100));
    });

    test('Mecano «Hijo de la Luna»: con ±3 s el consenso en ~8,5 s vence al bloque de ~9,9 s', () {
      final bloque99 = [
        for (final ms in ['09.96', '09.96', '09.96', '09.79', '09.99'])
          _letra(
            duracion: 259,
            album: 'Grandes Exitos',
            sincronizada: '[00:$ms] Tonto el que no entienda\n[00:13.99] Cuenta una leyenda',
          ),
      ];
      final bloque85 = [
        for (final entry in [
          (259, '08.59'),
          (259, '08.51'),
          (259, '08.54'),
          (259, '08.54'),
          (262, '08.52'),
          (262, '08.52'),
          (262, '08.40'),
        ])
          _letra(
            duracion: entry.$1,
            album: 'Descanso Dominical',
            sincronizada:
                '[00:${entry.$2}] Tonto el que no entienda\n[00:12.63] Cuenta una leyenda',
          ),
      ];

      final r = _elegir([...bloque99, ...bloque85], durationMs: 259100);
      expect(primerVersoMs(r.lineas), closeTo(8540, 150));
    });

    test('Pink Floyd «Wish You Were Here»: 335 s encaja con pista de 338,5 s dentro de ±3 s', () {
      final cand = _letra(
        duracion: 335,
        album: 'Wish You Were Here [2016]',
        sincronizada:
            "[00:05.39] And disciplinary remains mercifully\n[00:07.81] Yes and um, I'm with you Derek",
      );

      final r = _elegir([cand], durationMs: 338500);
      expect(r.elegida, same(cand));
      expect(r.sincronizacionDescartada, isFalse);
      expect(primerVersoMs(r.lineas), 5390);
    });

    test('Radiohead «Creep»: 256 s encaja con pista de 258,6 s dentro de ±3 s', () {
      final cand = _letra(
        duracion: 256,
        album: 'Creep',
        sincronizada:
            "[00:18.91] When you were here before\n[00:24.25] Couldn't look you in the eye",
      );

      final r = _elegir([cand], durationMs: 258600);
      expect(r.elegida, same(cand));
      expect(r.sincronizacionDescartada, isFalse);
      expect(primerVersoMs(r.lineas), 18910);
    });

    test('evita valores periféricos a ~750 ms del núcleo cuando empatan en votos', () {
      // Como Amaral «Sin ti no soy nada»: 1 candidata a 10,26 s y 4 a 9,52 s.
      // Todas quedan dentro de ±1 s (5 votos), pero el núcleo está en 9,52 s.
      final periferica = _letra(
        duracion: 266,
        sincronizada: '[00:10.26] Sin ti no soy nada\n[00:14.00] Una gota de lluvia',
      );
      final nucleo = [
        for (var i = 0; i < 4; i++)
          _letra(
            duracion: 266,
            sincronizada: '[00:09.52] Sin ti no soy nada\n[00:13.26] Una gota de lluvia',
          ),
      ];

      final r = _elegir([periferica, ...nucleo], durationMs: 266000);
      expect(primerVersoMs(r.lineas), 9520);
    });

    test('ante empate de votos respeta duración, palabras sincronizadas y álbum', () {
      final sinPalabras = _letra(
        duracion: 200,
        sincronizada: '[00:10.00] verso\n[00:15.00] fin',
      );
      final conPalabras = _letra(
        duracion: 200,
        palabras: true,
        sincronizada: '[00:10.05] verso\n[00:15.05] fin',
      );
      expect(_elegir([sinPalabras, conPalabras]).elegida, same(conPalabras));
    });
  });

  group('reconciliarPosicionSondeoMs', () {
    test('un sondeo retrasado en reproducción continua no retrocede más de 50 ms', () {
      final pos = reconciliarPosicionSondeoMs(
        localMs: 45600,
        servidorMs: 45000,
        mismaPista: true,
        estabaSonando: true,
        estaSonando: true,
        duracionMs: 200000,
      );
      expect(pos, 45550);
    });

    test('una deriva pequeña hacia delante se corrige en pasos de ≤50 ms', () {
      final pos = reconciliarPosicionSondeoMs(
        localMs: 45000,
        servidorMs: 45400,
        mismaPista: true,
        estabaSonando: true,
        estaSonando: true,
        duracionMs: 200000,
      );
      expect(pos, 45050);
    });

    test('si el servidor difiere más de 1,5 s resincroniza directamente', () {
      final pos = reconciliarPosicionSondeoMs(
        localMs: 45000,
        servidorMs: 48200,
        mismaPista: true,
        estabaSonando: true,
        estaSonando: true,
        duracionMs: 200000,
      );
      expect(pos, 48200);
    });

    test('resincroniza directamente tras pausa, reanudación, cambio de pista o salto', () {
      expect(
        reconciliarPosicionSondeoMs(
          localMs: 45600,
          servidorMs: 45000,
          mismaPista: false,
          estabaSonando: true,
          estaSonando: true,
          duracionMs: 200000,
        ),
        45000,
      );
      expect(
        reconciliarPosicionSondeoMs(
          localMs: 45600,
          servidorMs: 45000,
          mismaPista: true,
          estabaSonando: true,
          estaSonando: false,
          duracionMs: 200000,
        ),
        45000,
      );
      expect(
        reconciliarPosicionSondeoMs(
          localMs: 45600,
          servidorMs: 45000,
          mismaPista: true,
          estabaSonando: true,
          estaSonando: true,
          cambioExplicito: true,
          duracionMs: 200000,
        ),
        45000,
      );
    });
  });

  group('PlayerController reloj Premium y congelación optimista', () {
    test('sondeos retrasados de /me/player no provocan retrocesos >100 ms', () async {
      final api = _ApiRelojFalsa();
      final player = PlayerController(api, _ConfigSinDisco());
      addTearDown(player.dispose);

      var llamada = 0;
      var hecho = Completer<void>();
      api.alConsultarPlayback = () async {
        llamada++;
        try {
          if (llamada == 1) {
            return _pb(_pista(), isPlaying: true, progressMs: 30000);
          }
          // Simula API retrasada 600 ms respecto al reloj monotónico local.
          return _pb(_pista(), isPlaying: true, progressMs: 29450);
        } finally {
          Future<void>.microtask(() {
            if (!hecho.isCompleted) hecho.complete();
          });
        }
      };

      player.start();
      await hecho.future;
      final antesDelSegundo = player.posicionActualMs;

      hecho = Completer<void>();
      player.setWindowVisible(false);
      player.setWindowVisible(true);
      await hecho.future;

      final trasSegundo = player.posicionActualMs;
      expect(
        antesDelSegundo - trasSegundo,
        lessThanOrEqualTo(100),
        reason: 'El sondeo retrasado no debe provocar diente de sierra',
      );
      expect(trasSegundo, greaterThanOrEqualTo(29950));
    });

    test('reanudar congela posicionActualMs hasta que el servidor confirma avance', () async {
      final api = _ApiRelojFalsa();
      final player = PlayerController(api, _ConfigSinDisco());
      addTearDown(player.dispose);

      var fase = 0;
      var pollHecho = Completer<void>();
      api.alConsultarPlayback = () async {
        fase++;
        try {
          if (fase == 1) {
            // Estado inicial en pausa en 20 s.
            return _pb(_pista(), isPlaying: false, progressMs: 20000);
          }
          if (fase == 2) {
            // Primer sondeo de ráfaga: Spotify aún no ha movido el audio.
            return _pb(_pista(), isPlaying: true, progressMs: 20000);
          }
          // Segundo sondeo de ráfaga: el audio ya avanza.
          return _pb(_pista(), isPlaying: true, progressMs: 20450);
        } finally {
          Future<void>.microtask(() {
            if (!pollHecho.isCompleted) pollHecho.complete();
          });
        }
      };

      player.start();
      await pollHecho.future;
      expect(player.state.isPlaying, isFalse);

      // Reanudar: entra en congelación hasta ver avance real.
      pollHecho = Completer<void>();
      await player.togglePlay();
      expect(player.state.isPlaying, isTrue);
      expect(player.esperandoConfirmacionAudio, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(
        player.posicionActualMs,
        20000,
        reason: 'Mientras no se confirma avance, el reloj no debe adelantarse',
      );

      // Primer sondeo de ráfaga (300 ms): sigue en 20000, sigue congelado.
      await pollHecho.future;
      expect(player.esperandoConfirmacionAudio, isTrue);
      expect(player.posicionActualMs, 20000);

      // Segundo sondeo de ráfaga (500 ms después): avanza a 20450 -> descongela.
      pollHecho = Completer<void>();
      await pollHecho.future;
      expect(player.esperandoConfirmacionAudio, isFalse);
      expect(player.posicionActualMs, greaterThanOrEqualTo(20450));
    });

    test('seek en reproducción congela y acepta posición real tras buffering', () async {
      final api = _ApiRelojFalsa();
      final player = PlayerController(api, _ConfigSinDisco());
      addTearDown(player.dispose);

      var fase = 0;
      var pollHecho = Completer<void>();
      api.alConsultarPlayback = () async {
        fase++;
        try {
          if (fase == 1) {
            return _pb(_pista(), isPlaying: true, progressMs: 10000);
          }
          // Tras un seek a 60000 con buffering, Spotify confirma 60120 ms.
          return _pb(_pista(), isPlaying: true, progressMs: 60120);
        } finally {
          Future<void>.microtask(() {
            if (!pollHecho.isCompleted) pollHecho.complete();
          });
        }
      };

      player.start();
      await pollHecho.future;

      pollHecho = Completer<void>();
      await player.seek(60000);
      expect(player.esperandoConfirmacionAudio, isTrue);
      expect(player.posicionActualMs, 60000);

      await pollHecho.future;
      expect(player.esperandoConfirmacionAudio, isFalse);
      expect(player.posicionActualMs, greaterThanOrEqualTo(60120));
    });

    test('next() congela en 0 e ignora sondeo atrasado de la pista anterior', () async {
      final api = _ApiRelojFalsa();
      final player = PlayerController(api, _ConfigSinDisco());
      addTearDown(player.dispose);

      final pista1 = _pista();
      const pista2 = Track(
        id: 'y',
        uri: 'spotify:track:y',
        name: 'Siguiente',
        artists: 'Artista',
        album: 'Álbum',
        artSmall: null,
        artMedium: null,
        durationMs: 180000,
        isLocal: false,
      );

      var fase = 0;
      var pollHecho = Completer<void>();
      api.alConsultarPlayback = () async {
        fase++;
        try {
          if (fase == 1) {
            return _pb(pista1, isPlaying: true, progressMs: 50000);
          }
          if (fase == 2) {
            // Sondeo atrasado que todavía reporta la pista anterior.
            return _pb(pista1, isPlaying: true, progressMs: 50400);
          }
          return _pb(pista2, isPlaying: true, progressMs: 320);
        } finally {
          Future<void>.microtask(() {
            if (!pollHecho.isCompleted) pollHecho.complete();
          });
        }
      };

      player.start();
      await pollHecho.future;

      pollHecho = Completer<void>();
      await player.next();
      expect(player.esperandoConfirmacionAudio, isTrue);
      expect(player.posicionActualMs, 0);

      // Llega sondeo obsoleto de pista1: no debe pisar la posición ni descongelar.
      await pollHecho.future;
      expect(player.esperandoConfirmacionAudio, isTrue);
      expect(player.posicionActualMs, 0);

      // Llega pista2 avanzando: confirma y descongela.
      pollHecho = Completer<void>();
      await pollHecho.future;
      expect(player.esperandoConfirmacionAudio, isFalse);
      expect(player.state.track?.uri, pista2.uri);
      expect(player.posicionActualMs, greaterThanOrEqualTo(320));
    });
  });
}

class _ConfigSinDisco extends AppConfig {
  _ConfigSinDisco() : super();

  @override
  Future<void> save() async {}
}

class _ApiRelojFalsa extends SpotifyApi {
  _ApiRelojFalsa() : super(SpotifyAuth(_ConfigSinDisco()));

  Future<Playback?> Function()? alConsultarPlayback;

  @override
  Future<Playback?> playbackState() async =>
      alConsultarPlayback != null ? alConsultarPlayback!() : null;

  @override
  Future<void> play({
    String? deviceId,
    String? contextUri,
    List<String>? uris,
    int? offsetPosition,
    String? offsetUri,
    int? positionMs,
  }) async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> seek(int ms) async {}

  @override
  Future<void> next() async {}

  @override
  Future<void> previous() async {}
}

Playback _pb(Track track, {required bool isPlaying, required int progressMs}) =>
    Playback(
      track: track,
      isPlaying: isPlaying,
      progressMs: progressMs,
      deviceId: 'dev1',
      deviceName: 'NeoFy',
      volumePercent: 70,
      shuffle: false,
      repeat: 'off',
      contextUri: null,
    );
