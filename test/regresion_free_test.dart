import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neofy/core/discord_rpc.dart';
import 'package:neofy/core/followed_playlists_store.dart';
import 'package:neofy/core/letras_service.dart';
import 'package:neofy/core/liked_store.dart';
import 'package:neofy/core/metadata_sidecar.dart';
import 'package:neofy/core/models.dart';
import 'package:neofy/core/player_state.dart';
import 'package:neofy/core/track_catalog.dart';
import 'package:neofy/core/spotify_api.dart' show ApiException, SpotifyApi;
import 'package:neofy/core/spotify_pathfinder.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/settings.dart';
import 'package:neofy/core/traducciones_ui.dart';
import 'package:neofy/ui/controles_neofy.dart';
import 'package:neofy/ui/transiciones_ajustes.dart';
import 'package:neofy/ui/playlist_screen.dart';
import 'package:neofy/ui/podcast_screen.dart';
import 'package:neofy/ui/shell.dart' show ListaArtistasFavoritos;

import 'soporte/free_web.dart';

Future<void> _borrarDirTemp(Directory dir) async {
  for (var intento = 0; intento < 5; intento++) {
    if (!await dir.exists()) return;
    try {
      await dir.delete(recursive: true);
      return;
    } on FileSystemException {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('neofy_reg_free_'));
  tearDown(() async => _borrarDirTemp(tmp));

  group('P0#1 · total de canciones de playlists', () {
    test('Pathfinder no manda total en libraryV3: no se inventa "0 canciones"', () async {
      final env = await EntornoFree.crear(tmp, (op, v) {
        if (op == 'libraryV3') {
          return {
            'data': {
              'me': {
                'libraryV3': {
                  'totalCount': 1,
                  'items': [
                    {
                      'item': {
                        '__typename': 'PlaylistResponseWrapper',
                        'data': pfPlaylist('pl1', 'Sin total'),
                      },
                    },
                  ],
                },
              },
            },
          };
        }
        return {'data': {}};
      });
      final pl = (await env.api.myPlaylists()).items.single;
      expect(pl.trackCount, 0);
      expect(pl.etiquetaConteo, isNull);
    });

    test('playlistItems devuelve el total real de fetchPlaylist', () async {
      final env = await EntornoFree.crear(tmp, (op, v) {
        expect(op, 'fetchPlaylist');
        return {
          'data': {
            'playlistV2': {
              ...pfPlaylist('pl1', 'Mi lista', total: 57),
              'content': {
                'totalCount': 57,
                'items': [
                  {
                    'uid': 'u1',
                    'itemV2': {
                      '__typename': 'TrackResponseWrapper',
                      'data': pfTrack('t1', 'Tema', 'Grupo'),
                    },
                  },
                ],
              },
            },
          },
        };
      });
      final page = await env.api.playlistItems('pl1');
      expect(page.total, 57);
      expect(page.hasMore, isTrue);
    });

    testWidgets('PlaylistScreen muestra el total real y avisa al shell', (tester) async {
      late EntornoFree env;
      await tester.runAsync(() async {
        env = await EntornoFree.crear(tmp, (op, v) {
          return {
            'data': {
              'playlistV2': {
                ...pfPlaylist('pl1', 'Mi lista'),
                'content': {
                  'totalCount': 57,
                  'items': [
                    {
                      'uid': 'u1',
                      'itemV2': {
                        '__typename': 'TrackResponseWrapper',
                        'data': pfTrack('t1', 'Tema Uno', 'Grupo'),
                      },
                    },
                  ],
                },
              },
            },
          };
        });
      });
      final player = PlayerController(env.api, ConfigFreeTest());
      final likes = LikedStore(api: env.api, auth: env.auth, directorio: tmp);
      final followed = FollowedPlaylistsStore(
        api: env.api,
        auth: env.auth,
        obtenerUserId: () => 'duena',
      );
      final sidecar = MetadataSidecar();
      addTearDown(() {
        player.dispose();
        likes.dispose();
        followed.dispose();
        sidecar.dispose();
      });
      int? avisado;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlaylistScreen(
              api: env.api,
              player: player,
              sidecar: sidecar,
              playlist: const Playlist(
                id: 'pl1',
                uri: 'spotify:playlist:pl1',
                name: 'Mi lista',
                owner: 'Dueña',
                ownerId: 'duena',
                art: null,
                trackCount: 0,
              ),
              likes: likes,
              followed: followed,
              onCambioSeguimiento: (_, _) {},
              onTotalConocido: (_, total) => avisado = total,
            ),
          ),
        ),
      );
      await tester.runAsync(
        () async => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();
      expect(find.text('Tema Uno'), findsOneWidget);
      expect(find.textContaining('Dueña · 57 canciones'), findsOneWidget);
      expect(find.textContaining('0 canciones'), findsNothing);
      expect(avisado, 57);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 250));
    });

    test('Playlist.conTotal y etiquetaConteo', () {
      const base = Playlist(
        id: 'a',
        uri: 'spotify:playlist:a',
        name: 'A',
        owner: 'Yo',
        ownerId: 'yo',
        art: null,
        trackCount: 0,
      );
      expect(base.etiquetaConteo, isNull);
      expect(base.conTotal(1).etiquetaConteo, '1 canción');
      expect(base.conTotal(50).etiquetaConteo, '50 canciones');
      expect(base.conTotal(50).name, 'A');
    });
  });

  group('P0#2 · crear, seguir y quitar playlists en Free (spclient)', () {
    final peticiones = <http.Request>[];
    var fallosRootlist = 0;

    Future<EntornoFree> entorno() => EntornoFree.crear(
      tmp,
      (op, v) {
        if (op == 'profileAttributes') {
          return {
            'data': {
              'me': {
                'profile': {
                  'uri': 'spotify:user:free_user',
                  'username': 'free_user',
                  'name': 'Usuario Free',
                },
              },
            },
          };
        }
        if (op == 'fetchPlaylist') {
          return {
            'data': {
              'playlistV2': {
                ...pfPlaylist('pl_pub', 'Publica'),
                'following': true,
                'content': {'totalCount': 3, 'items': []},
              },
            },
          };
        }
        return {'data': {}};
      },
      extra: (req) {
        if (req.url.host != 'spclient.wg.spotify.com') return null;
        peticiones.add(req);
        expect(req.headers['Authorization'], 'Bearer tok_web');
        expect(req.headers['client-token'], 'ct_test');
        if (req.url.path.endsWith('/rootlist/changes') && fallosRootlist > 0) {
          fallosRootlist--;
          return http.Response('{"error":"boom"}', 500);
        }
        if (req.url.path == '/playlist/v2/playlist') {
          return http.Response(
            jsonEncode({'uri': 'spotify:playlist:nueva123', 'revision': 'AAA='}),
            200,
          );
        }
        return http.Response('{}', 200);
      },
    );

    setUp(() {
      peticiones.clear();
      fallosRootlist = 0;
    });

    test('createPlaylist crea la lista y la añade a la biblioteca sin tocar /v1', () async {
      final env = await entorno();
      final pl = await env.api.createPlaylist('Mi mezcla');
      expect(pl.id, 'nueva123');
      expect(pl.name, 'Mi mezcla');
      expect(pl.owner, 'Usuario Free');
      expect(pl.ownerId, 'free_user');
      expect(peticiones.map((r) => r.url.path), [
        '/playlist/v2/playlist',
        '/playlist/v2/user/free_user/rootlist/changes',
      ]);
      final crear = jsonDecode(peticiones[0].body) as Map<String, dynamic>;
      final attrs = (((crear['ops'] as List).single as Map)['updateListAttributes']
          as Map)['newAttributes'] as Map;
      expect((attrs['values'] as Map)['name'], 'Mi mezcla');
      final anadir = jsonDecode(peticiones[1].body) as Map<String, dynamic>;
      final op = ((((anadir['deltas'] as List).single as Map)['ops']) as List).single as Map;
      expect(op['kind'], 'ADD');
      expect((op['add'] as Map)['addFirst'], isTrue);
      expect(((op['add'] as Map)['items'] as List).single['uri'], 'spotify:playlist:nueva123');
      expect(env.otras.where((o) => o.contains('/v1/')), isEmpty);
    });

    test('createPlaylist reintenta el alta en la biblioteca si falla una vez', () async {
      fallosRootlist = 1;
      final env = await entorno();
      final pl = await env.api.createPlaylist('Mi mezcla');
      expect(pl.id, 'nueva123');
      expect(peticiones.map((r) => r.url.path), [
        '/playlist/v2/playlist',
        '/playlist/v2/user/free_user/rootlist/changes',
        '/playlist/v2/user/free_user/rootlist/changes',
      ]);
    });

    test('followPlaylist añade a la rootlist y unfollowPlaylist la quita', () async {
      final env = await entorno();
      await env.api.followPlaylist('pl_pub');
      await env.api.unfollowPlaylist('pl_pub');
      expect(peticiones, hasLength(2));
      final ops = [
        for (final r in peticiones)
          ((((jsonDecode(r.body) as Map)['deltas'] as List).single as Map)['ops'] as List)
              .single as Map,
      ];
      expect(ops[0]['kind'], 'ADD');
      expect(ops[1]['kind'], 'REM');
      expect((ops[1]['rem'] as Map)['itemsAsKey'], isTrue);
      expect(((ops[1]['rem'] as Map)['items'] as List).single['uri'], 'spotify:playlist:pl_pub');
    });

    test('isFollowingPlaylist lee "following" de fetchPlaylist', () async {
      final env = await entorno();
      expect(await env.api.isFollowingPlaylist('pl_pub', 'free_user'), isTrue);
      expect(env.operaciones, ['fetchPlaylist']);
    });

    test('un 403 de spclient se propaga como ApiException', () async {
      final env = await EntornoFree.crear(
        tmp,
        (op, v) => {
          'data': {
            'me': {
              'profile': {'uri': 'spotify:user:u', 'username': 'u', 'name': 'U'},
            },
          },
        },
        extra: (req) => req.url.host == 'spclient.wg.spotify.com'
            ? http.Response('prohibido', 403)
            : null,
      );
      await expectLater(
        env.api.followPlaylist('x'),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 403)),
      );
    });
  });

  group('P0#3 · pistas y álbum sin Web API (Free)', () {
    test('TrackCatalog: LRU, 5000 por defecto y detección de relleno', () async {
      final c = TrackCatalog(maxEntries: 3);
      Track t(String id) => Track(
        id: id,
        uri: 'spotify:track:$id',
        name: id,
        artists: 'A',
        album: '',
        artSmall: null,
        artMedium: null,
        durationMs: 1000,
        isLocal: false,
      );
      c.registrarTodas([t('a'), t('b'), t('c')]);
      c.buscarPorUri('spotify:track:a'); // 'a' pasa a ser la más reciente
      c.registrar(t('d')); // expulsa 'b', no 'a'
      expect(c.buscarPorUri('spotify:track:a'), isNotNull);
      expect(c.buscarPorUri('spotify:track:b'), isNull);

      final grande = TrackCatalog();
      grande.registrarTodas([for (var i = 0; i < 1200; i++) t('x$i')]);
      expect(grande.length, 1200, reason: 'antes se expulsaba a partir de 500');

      final res = await TrackCatalog().resolverPorUris(['spotify:track:zz']);
      expect(TrackCatalog.esMarcador(res.single), isTrue);
      expect(TrackCatalog.esMarcador(t('a')), isFalse);
    });

    test('tracks() resuelve por getTrack cuando /v1/tracks da 403', () async {
      final env = await EntornoFree.crear(tmp, (op, v) {
        expect(op, 'getTrack');
        final id = (v['uri'] as String).split(':').last;
        return {
          'data': {'trackUnion': pfTrack(id, 'Tema $id', 'Artista')},
        };
      });
      final r = await env.api.tracks(['t1', 'spotify:track:t2']);
      expect(r.map((t) => t.id), ['t1', 't2']);
      expect(r.first.name, 'Tema t1');
      expect(r.first.durationMs, 210000);
      expect(env.operaciones, everyElement('getTrack'));
      // Quedan en el catálogo: reproducir una lista no vuelve a pedirlas.
      expect(env.api.catalog.buscarPorUri('spotify:track:t1'), isNotNull);
    });

    test('tracks(): si falla la primera getTrack el lote sigue con las demás', () async {
      var primera = true;
      final env = await EntornoFree.crear(
        tmp,
        (op, v) {
          final id = (v['uri'] as String).split(':').last;
          return {
            'data': {'trackUnion': pfTrack(id, 'Tema $id', 'Artista')},
          };
        },
        extra: (req) {
          if (req.url.host != 'api-partner.spotify.com') return null;
          if (!primera) return null;
          primera = false;
          return http.Response('{"message":"boom"}', 500);
        },
      );
      final r = await env.api.tracks(['t1', 't2', 't3']);
      expect(r.map((t) => t.id), ['t2', 't3']);
    });

    test('contextoDePista() obtiene el álbum por getTrack ("Ir al álbum")', () async {
      final env = await EntornoFree.crear(tmp, (op, v) {
        expect(op, 'getTrack');
        return {
          'data': {'trackUnion': pfTrack('t9', 'Tema', 'Artista')},
        };
      });
      final ctx = await env.api.contextoDePista('spotify:track:t9');
      expect(ctx, isNotNull);
      expect(ctx!.album, 'spotify:album:al_t9');
      expect(ctx.pista, 'spotify:track:t9');
    });

    test('trackDetails une artista principal y secundarios', () async {
      final env = await EntornoFree.crear(tmp, (op, v) {
        final base = pfTrack('t5', 'Duo', 'Uno');
        return {
          'data': {
            'trackUnion': {
              ...base,
              'artists': null,
              'firstArtist': base['artists'],
              'otherArtists': {
                'items': [
                  {
                    'uri': 'spotify:artist:dos',
                    'profile': {'name': 'Dos'},
                  },
                ],
              },
            },
          },
        };
      });
      final r = await env.api.tracks(['t5']);
      expect(r.single.artists, contains('Uno'));
      expect(r.single.artists, contains('Dos'));
    });
  });

  group('P1#4 · página de artista completa en Free', () {
    Map<String, dynamic> resumen() => {
      'data': {
        'artistUnion': {
          '__typename': 'Artist',
          'uri': 'spotify:artist:ar1',
          'profile': {
            'name': 'Grupo',
            'biography': {'text': 'Una banda <b>muy</b> larga.\n\n\n\nSegundo párrafo.'},
          },
          'stats': {'followers': 2000, 'monthlyListeners': 5000000},
          'visuals': {
            'avatarImage': {
              'sources': [
                {'url': 'https://img.test/ar1.jpg', 'width': 300, 'height': 300},
              ],
            },
          },
          'discography': {
            'topTracks': {
              'items': [
                {
                  'track': {
                    'uri': 'spotify:track:tp1',
                    'name': 'Éxito',
                    'artists': {
                      'items': [
                        {
                          'uri': 'spotify:artist:ar1',
                          'profile': {'name': 'Grupo'},
                        },
                      ],
                    },
                    'albumOfTrack': {'uri': 'spotify:album:alA'},
                    'duration': {'totalMilliseconds': 200000},
                  },
                },
              ],
            },
            'albums': {
              'items': [
                {
                  'releases': {
                    'items': [
                      {
                        'uri': 'spotify:album:alOtro',
                        'name': 'Disco Otro',
                        'type': 'ALBUM',
                        'date': {'year': 1999},
                      },
                    ],
                  },
                },
              ],
            },
            'singles': {
              'items': [
                {
                  'releases': {
                    'items': [
                      {
                        'uri': 'spotify:album:epB',
                        'name': 'EP B',
                        'type': 'EP',
                        'date': {'year': 2001},
                      },
                    ],
                  },
                },
              ],
            },
            'compilations': {'items': []},
            'popularReleasesAlbums': {
              'items': [
                {'uri': 'spotify:album:alA', 'name': 'Disco A'},
              ],
            },
          },
          'relatedContent': {
            'relatedArtists': {
              'items': [
                {
                  'uri': 'spotify:artist:ar2',
                  'profile': {'name': 'Parecido'},
                },
              ],
            },
            'appearsOn': {
              'items': [
                {
                  'releases': {
                    'items': [
                      {
                        'uri': 'spotify:album:alC',
                        'name': 'Recopilatorio',
                        'type': 'COMPILATION',
                        'date': {'year': 1990},
                      },
                    ],
                  },
                },
              ],
            },
          },
        },
      },
    };

    test('una sola consulta alimenta perfil, populares, discos, relacionados y "aparece en"', () async {
      final env = await EntornoFree.crear(tmp, (op, v) {
        expect(op, 'queryArtistOverview');
        return resumen();
      });
      final api = env.api;
      final res = await Future.wait<Object?>([
        api.artist('ar1'),
        api.artistTopTracks('ar1'),
        api.artistAlbums('ar1', includeGroups: 'album'),
        api.artistAlbums('ar1', includeGroups: 'single'),
        api.artistAlbums('ar1', includeGroups: 'appears_on'),
        api.relatedArtists('ar1'),
      ]);
      expect(env.operaciones, ['queryArtistOverview'], reason: 'antes eran 5 POST');

      final artista = res[0]! as Artist;
      expect(artista.oyentesMensuales, 5000000);
      expect(artista.followers, 2000);
      expect(artista.biografia, 'Una banda muy larga.\n\nSegundo párrafo.');

      final top = res[1]! as List<Track>;
      expect(top.single.album, 'Disco A', reason: 'el álbum sale de la discografía');

      expect((res[2]! as List<Album>).map((a) => a.id), ['alOtro']);
      expect((res[3]! as List<Album>).map((a) => a.id), ['epB'], reason: 'un EP cuenta como single');
      expect((res[4]! as List<Album>).map((a) => a.id), ['alC']);
      expect((res[5]! as List<Artist>).map((a) => a.id), ['ar2']);
    });

    test('un error no queda en caché y el siguiente intento reintenta', () async {
      var llamadas = 0;
      final env = await EntornoFree.crear(tmp, (op, v) {
        llamadas++;
        return llamadas == 1 ? {'errors': [{'message': 'boom'}]} : resumen();
      });
      await expectLater(env.api.artist('ar1'), throwsA(anything));
      final a = await env.api.artist('ar1');
      expect(a.name, 'Grupo');
      expect(llamadas, 2);
    });
  });

  group('P1#5 · Inicio en Free', () {
    Map<String, dynamic> inicio() => {
      'data': {
        'home': {
          'sectionContainer': {
            'sections': {
              'items': [
                {
                  'sectionItems': {
                    'items': [
                      {
                        'content': {
                          '__typename': 'TrackResponseWrapper',
                          // `home` no manda duración
                          'data': pfTrack('h1', 'Reciente', 'Ar', duracionMs: null),
                        },
                      },
                      {
                        'content': {
                          '__typename': 'AlbumResponseWrapper',
                          'data': {
                            'uri': 'spotify:album:nov1',
                            'name': 'Novedad',
                            'albumType': 'SINGLE',
                            'artists': {
                              'items': [
                                {'uri': 'spotify:artist:a', 'profile': {'name': 'Ar'}},
                              ],
                            },
                          },
                        },
                      },
                    ],
                  },
                },
              ],
            },
          },
        },
      },
    };

    Map<String, dynamic> respuesta(String op, Map<String, dynamic> v) {
      switch (op) {
        case 'home':
          return inicio();
        case 'getTrack':
          return {
            'data': {'trackUnion': pfTrack('h1', 'Reciente', 'Ar', duracionMs: 187000)},
          };
        case 'getAlbum':
          return {
            'data': {
              'albumUnion': {
                '__typename': 'Album',
                'uri': 'spotify:album:nov1',
                'name': 'Novedad',
                'date': {'isoString': '2026-11-20T00:00:00Z'},
                'tracksV2': {'items': []},
              },
            },
          };
        case 'fetchLibraryTracks':
          return {
            'data': {
              'me': {
                'library': {
                  'tracks': {
                    'totalCount': 1,
                    'items': [
                      {
                        'track': {'_uri': 'spotify:track:fav1', 'data': pfTrack('fav1', 'Favorita', 'Ar')},
                      },
                    ],
                  },
                },
              },
            },
          };
      }
      return {'data': {}};
    }

    test('Recientes y "Lo que más escuchas" ya no son la misma lista', () async {
      final env = await EntornoFree.crear(tmp, respuesta);
      final recientes = await env.api.recentlyPlayed();
      final top = await env.api.topTracks();
      expect(recientes.map((t) => t.id), ['h1']);
      expect(top.map((t) => t.id), ['fav1']);
    });

    test('las pistas de Inicio salen con duración real (no 0:00)', () async {
      final env = await EntornoFree.crear(tmp, respuesta);
      final recientes = await env.api.recentlyPlayed();
      expect(recientes.single.durationMs, 187000);
      expect(env.api.catalog.buscarPorUri('spotify:track:h1')!.durationMs, 187000);
    });

    test('las novedades conservan tipo (albumType) y año', () async {
      final env = await EntornoFree.crear(tmp, respuesta);
      final novedades = await env.api.newReleases();
      expect(novedades.single.albumGroup, 'single');
      expect(novedades.single.esSingle, isTrue);
      expect(novedades.single.anio, '2026');
    });

    test('Discord no manda "end" si la duración es 0', () {
      const sinDuracion = Track(
        id: 'x',
        uri: 'spotify:track:x',
        name: 'T',
        artists: 'A',
        album: '',
        artSmall: null,
        artMedium: null,
        durationMs: 0,
        isLocal: false,
      );
      final act = DiscordRpc.construirActividad(
        track: sinDuracion,
        sonando: true,
        progresoMs: 0,
      );
      final marcas = act['timestamps'] as Map<String, dynamic>;
      expect(marcas.containsKey('start'), isTrue);
      expect(marcas.containsKey('end'), isFalse);
      final conDuracion = DiscordRpc.construirActividad(
        track: sinDuracion.copyWith(durationMs: 200000),
        sonando: true,
        progresoMs: 0,
      );
      expect((conDuracion['timestamps'] as Map).containsKey('end'), isTrue);
    });

    test('LRCLIB no recibe duration=0 y encuentra la letra igualmente', () async {
      final peticiones = <Uri>[];
      final cliente = MockClient((req) async {
        peticiones.add(req.url);
        if (req.url.path == '/api/search') {
          return http.Response(
            jsonEncode([
              {
                'trackName': 'T',
                'artistName': 'A',
                'albumName': '',
                'duration': 201,
                'syncedLyrics': '[00:01.00] hola',
              },
            ]),
            200,
          );
        }
        return http.Response('{}', 404);
      });
      final servicio = LetrasService(cliente: cliente);
      final r = await servicio.obtener(
        const Track(
          id: 'x',
          uri: 'spotify:track:x',
          name: 'T',
          artists: 'A',
          album: '',
          artSmall: null,
          artMedium: null,
          durationMs: 0,
          isLocal: false,
        ),
      );
      expect(r, isNotNull);
      expect(peticiones.any((u) => u.queryParameters['duration'] == '0'), isFalse);
    });
  });

  group('P1#6 · Top 50 y «Conectar sesión web» en Free', () {
    testWidgets('artistas seguidos con 403 ofrecen «Conectar sesión web»', (tester) async {
      var conectado = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 300,
              child: ListaArtistasFavoritos(
                artistas: const [],
                puedeLeer: true,
                cargando: false,
                error: 'ApiException 403: Forbidden',
                onConectarWeb: () async => conectado++,
                seleccionado: null,
                onSelect: (_) {},
                onReautorizar: () async {},
                onReintentar: () {},
              ),
            ),
          ),
        ),
      );
      expect(find.text('Conectar sesión web'), findsOneWidget);
      await tester.tap(find.text('Conectar sesión web'));
      expect(conectado, 1);

      // Un error que no es 403 sigue ofreciendo reintentar, no conectar.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListaArtistasFavoritos(
              artistas: const [],
              puedeLeer: true,
              cargando: false,
              error: 'sin red',
              onConectarWeb: () async {},
              seleccionado: null,
              onSelect: (_) {},
              onReautorizar: () async {},
              onReintentar: () {},
            ),
          ),
        ),
      );
      expect(find.text('Conectar sesión web'), findsNothing);
      expect(find.text('Reintentar'), findsOneWidget);
    });
  });
  group('P2#7 · pódcasts en Free', () {
    Map<String, dynamic> respuesta(String op) {
      if (op == 'queryShowMetadataV2') {
        return {
          'data': {
            'podcastUnionV2': {
              '__typename': 'Podcast',
              'name': 'Radio Test',
              'description': 'Charlas semanales sobre pruebas.',
              'publisher': {'name': 'Editorial Test'},
              'coverArt': {
                'sources': [
                  {'url': 'https://i.example/a.jpg', 'width': 300, 'height': 300},
                ],
              },
            },
          },
        };
      }
      return {
        'data': {
          'podcastUnionV2': {
            'episodesV2': {
              'totalCount': 1,
              'items': [
                {
                  'entity': {
                    'data': {
                      'uri': 'spotify:episode:ep1',
                      'name': 'Episodio uno',
                      'description': 'Primero',
                      'duration': {'totalMilliseconds': 60000},
                      'releaseDate': {'isoString': '2026-01-02T00:00:00Z'},
                      'playability': {'playable': true},
                    },
                  },
                },
              ],
            },
          },
        },
      };
    }

    const sinDescripcion = Podcast(
      id: 'show1',
      name: 'Radio Test',
      publisher: 'Editorial Test',
      description: '',
      art: null,
    );

    test('api.podcast lee descripcion y editorial de queryShowMetadataV2', () async {
      final env = await EntornoFree.crear(tmp, (op, v) => respuesta(op));
      final p = await env.api.podcast('show1');
      expect(p, isNotNull);
      expect(p!.description, 'Charlas semanales sobre pruebas.');
      expect(p.publisher, 'Editorial Test');
    });

    Future<void> abrir(WidgetTester tester, PlayerController player, EntornoFree env) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PodcastScreen(podcast: sinDescripcion, api: env.api, player: player),
          ),
        ),
      );
      await tester.runAsync(
        () async => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      await tester.pump();
    }

    testWidgets('muestra la descripcion pedida aparte y no ofrece «Reproducir aquí» en Free', (
      tester,
    ) async {
      late EntornoFree env;
      await tester.runAsync(() async {
        env = await EntornoFree.crear(tmp, (op, v) => respuesta(op));
      });
      final player = _JugadorFreeFalso(env.api);
      await abrir(tester, player, env);
      expect(find.text('Charlas semanales sobre pruebas.'), findsOneWidget);
      await tester.tap(find.text('Episodio uno'));
      await tester.pumpAndSettle();
      expect(find.text('Reproducir aquí'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 250));
    });

    testWidgets('con reproduccion directa (Premium) sigue ofreciendo «Reproducir aquí»', (
      tester,
    ) async {
      late EntornoFree env;
      await tester.runAsync(() async {
        env = await EntornoFree.crear(tmp, (op, v) => respuesta(op));
      });
      final player = _JugadorDirectoFalso(env.api);
      await abrir(tester, player, env);
      await tester.tap(find.text('Episodio uno'));
      await tester.pumpAndSettle();
      expect(find.text('Reproducir aquí'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 250));
    });
  });
  group('P2#8 · sesión web: plan, borrado en listas grandes y hashes', () {
    Map<String, dynamic> perfil() => {
      'data': {
        'me': {
          'profile': {
            'uri': 'spotify:user:ana',
            'username': 'ana',
            'name': 'Ana',
            'avatar': {'sources': []},
          },
        },
      },
    };

    test('meProfile no fuerza "free": sin dato de plan no hay "product"', () async {
      final env = await EntornoFree.crear(tmp, (op, v) {
        if (op == 'profileAttributes') return perfil();
        return {'data': {}};
      });
      final me = await env.api.me();
      expect(me['display_name'], 'Ana');
      expect(me.containsKey('product'), isFalse);
    });

    test('me() lee el plan de accountAttributes (cuenta Premium por botón web)', () async {
      final env = await EntornoFree.crear(tmp, (op, v) {
        if (op == 'profileAttributes') return perfil();
        if (op == 'accountAttributes') {
          return {
            'data': {
              'me': {
                'account': {
                  'attributes': [
                    {'key': 'catalogue', 'value': 'premium'},
                  ],
                },
              },
            },
          };
        }
        return {'data': {}};
      });
      expect((await env.api.me())['product'], 'premium');
    });

    test('productoDeAtributos reconoce premium y free y descarta lo demás', () {
      expect(
        SpotifyPathfinderClient.productoDeAtributos({'a': {'catalogue': 'Premium'}}),
        'premium',
      );
      expect(SpotifyPathfinderClient.productoDeAtributos({'product': 'open'}), 'free');
      expect(SpotifyPathfinderClient.productoDeAtributos({'catalogue': 'raro'}), isNull);
      expect(SpotifyPathfinderClient.productoDeAtributos(null), isNull);
    });

    test('removeFromPlaylist recorre páginas hasta hallar la pista (lista de 600)', () async {
      final peticiones = <int>[];
      List<dynamic>? uidsBorrados;
      final env = await EntornoFree.crear(tmp, (op, v) {
        if (op == 'removeFromPlaylist') {
          uidsBorrados = v['uids'] as List<dynamic>;
          return {'data': {}};
        }
        expect(op, 'fetchPlaylist');
        final offset = v['offset'] as int;
        peticiones.add(offset);
        final fin = (offset + 250).clamp(0, 600);
        return {
          'data': {
            'playlistV2': {
              'content': {
                'totalCount': 600,
                'items': [
                  for (var i = offset; i < fin; i++)
                    {
                      'uid': 'uid$i',
                      'itemV2': {
                        'data': {'uri': 'spotify:track:t$i'},
                      },
                    },
                ],
              },
            },
          },
        };
      });
      await env.api.removeFromPlaylist('pl1', ['spotify:track:t500']);
      expect(peticiones, [0, 250, 500]);
      expect(uidsBorrados, ['uid500']);
    });

    test('removeFromPlaylist borra solo la primera aparición de un URI repetido', () async {
      List<dynamic>? uidsBorrados;
      final env = await EntornoFree.crear(tmp, (op, v) {
        if (op == 'removeFromPlaylist') {
          uidsBorrados = v['uids'] as List<dynamic>;
          return {'data': {}};
        }
        return {
          'data': {
            'playlistV2': {
              'content': {
                'totalCount': 3,
                'items': [
                  for (final (uid, uri) in [
                    ('a', 'spotify:track:x'),
                    ('b', 'spotify:track:y'),
                    ('c', 'spotify:track:x'),
                  ])
                    {
                      'uid': uid,
                      'itemV2': {
                        'data': {'uri': uri},
                      },
                    },
                ],
              },
            },
          },
        };
      });
      await env.api.removeFromPlaylist('pl1', ['spotify:track:x']);
      expect(uidsBorrados, ['a']);
    });

    test('removeFromPlaylist avisa si la pista no está (ya no falla en silencio)', () async {
      final env = await EntornoFree.crear(tmp, (op, v) {
        return {
          'data': {
            'playlistV2': {
              'content': {'totalCount': 0, 'items': <dynamic>[]},
            },
          },
        };
      });
      await expectLater(
        env.api.removeFromPlaylist('pl1', ['spotify:track:nada']),
        throwsA(isA<ApiException>()),
      );
      expect(env.operaciones, isNot(contains('removeFromPlaylist')));
    });

    test('extractChunkUrls lista todos los chunks de rutas del bundle', () {
      const js =
          'var n={4406:"xpui-routes-search",4563:"xpui-routes-show",9:"xpui-pip-mini-player"};'
          'var h={4406:"deadbeef",4563:"cafebabe12",9:"11112222"};';
      expect(SpotifyWebMetadata.extractChunkUrls(js), [
        'https://open.spotifycdn.com/cdn/build/web-player/xpui-routes-search.deadbeef.js',
        'https://open.spotifycdn.com/cdn/build/web-player/xpui-routes-show.cafebabe12.js',
      ]);
    });

    test('refreshFromWeb busca en otros chunks los hashes que faltan', () async {
      final hashShow = 'e' * 64;
      final cfg = base64Encode(utf8.encode(jsonEncode({'clientVersion': '1.3.16.0.gx'})));
      final pedidos = <String>[];
      final mock = MockClient((req) async {
        pedidos.add(req.url.toString());
        if (req.url.host == 'open.spotify.com') {
          return http.Response(
            '<script id="appServerConfig">$cfg</script>'
            '<script src="https://open.spotifycdn.com/cdn/build/web-player/web-player.1234abcd.js"></script>',
            200,
          );
        }
        if (req.url.path.contains('web-player.1234abcd')) {
          return http.Response(
            'var n={4563:"xpui-routes-show"};var h={4563:"cafebabe12"};',
            200,
          );
        }
        if (req.url.path.contains('xpui-routes-show')) {
          return http.Response('new x.l("queryShowMetadataV2","query","$hashShow");', 200);
        }
        return http.Response('', 404);
      });
      final meta = SpotifyWebMetadata();
      await meta.refreshFromWeb(mock, force: true);
      expect(meta.hashFor('queryShowMetadataV2'), hashShow);
      expect(pedidos.any((u) => u.contains('xpui-routes-show.cafebabe12')), isTrue);
    });
  });
  group('P3#9 · textos Free y AutoMix', () {
    test('los textos propios de Free tienen traducción fija en los 5 idiomas', () {
      const textos = [
        'Plan no disponible desde la API de Spotify',
        'Spotify no permite ver las canciones de este álbum (límite de Modo Desarrollo).',
        'Enlace copiado al portapapeles',
        'Restablecer orden',
      ];
      for (final idioma in const ['en', 'fr', 'de', 'pt', 'it']) {
        for (final t in textos) {
          final r = buscarTraduccionUiFijada(idioma, t);
          expect(r, isNotNull, reason: '$idioma: $t');
          expect(r, isNot(t), reason: '$idioma: $t');
        }
      }
      expect(buscarTraduccionUiFijada('en', 'Restablecer orden'), 'Reset order');
    });

    testWidgets('sin AutoMix (Free) solo se ofrece Desactivado y Crossfade', (tester) async {
      final settings = Settings(_ConfigEnMemoria());
      addTearDown(settings.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ConfiguracionDeTransiciones(settings: settings, admiteAutomix: false),
          ),
        ),
      );
      await tester.tap(find.byType(SelectorNeoFy<ModoTransicion>));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(MenuItemButton, 'Crossfade'), findsOneWidget);
      expect(find.widgetWithText(MenuItemButton, 'Desactivado'), findsOneWidget);
      expect(find.widgetWithText(MenuItemButton, 'AutoMix'), findsNothing);
    });

    testWidgets('un AutoMix guardado se muestra como Crossfade en Free', (tester) async {
      final settings = Settings(_ConfigEnMemoria());
      addTearDown(settings.dispose);
      await settings.setTransiciones(ModoTransicion.automix, 8);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ConfiguracionDeTransiciones(settings: settings, admiteAutomix: false),
          ),
        ),
      );
      expect(find.text('Duración de Crossfade'), findsOneWidget);
      expect(find.text('Duración de respaldo'), findsNothing);
    });

    testWidgets('en Premium AutoMix sigue disponible', (tester) async {
      final settings = Settings(_ConfigEnMemoria());
      addTearDown(settings.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ConfiguracionDeTransiciones(settings: settings)),
        ),
      );
      await tester.tap(find.byType(SelectorNeoFy<ModoTransicion>));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(MenuItemButton, 'AutoMix'), findsOneWidget);
    });
  });
}

/// Reproductor en modo respaldo (Free): sin audio directo de episodios.
class _JugadorFreeFalso extends PlayerController {
  _JugadorFreeFalso(SpotifyApi api) : super(api, ConfigFreeTest());
  @override
  bool get enModoFallback => true;
  @override
  bool get puedeReproducir => true;
}

/// Reproductor con reproducción directa (Premium).
class _JugadorDirectoFalso extends PlayerController {
  _JugadorDirectoFalso(SpotifyApi api) : super(api, ConfigFreeTest());
  @override
  bool get enModoFallback => false;
  @override
  bool get puedeReproducir => true;
}

class _ConfigEnMemoria extends AppConfig {
  @override
  Future<void> save() async {}
}
