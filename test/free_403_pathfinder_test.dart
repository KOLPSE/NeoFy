import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neofy/core/acceso_youtube.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/artistas_favoritos_store.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/carpetas_store.dart';
import 'package:neofy/core/followed_playlists_store.dart';
import 'package:neofy/core/home_store.dart';
import 'package:neofy/core/librespot.dart';
import 'package:neofy/core/liked_store.dart';
import 'package:neofy/core/metadata_sidecar.dart';
import 'package:neofy/core/models.dart';
import 'package:neofy/core/playback_backend.dart';
import 'package:neofy/core/player_state.dart';
import 'package:neofy/core/resource_monitor.dart';
import 'package:neofy/core/settings.dart';
import 'package:neofy/core/spotify_api.dart';
import 'package:neofy/core/spotify_pathfinder.dart';
import 'package:neofy/core/spotify_web_auth.dart';
import 'package:neofy/core/tema_store.dart';
import 'package:neofy/core/updater.dart';
import 'package:neofy/ui/home_screen.dart';
import 'package:neofy/ui/liked_screen.dart';
import 'package:neofy/ui/now_playing_bar.dart';
import 'package:neofy/ui/playlist_screen.dart';
import 'package:neofy/ui/shell.dart';
import 'package:path/path.dart' as p;

class _ConfigTest extends AppConfig {
  _ConfigTest({super.tema = 'spotify'}) : super(clientId: 'cid_test_123');
}

class _FakeSidecarPlaylist extends MetadataSidecar {
  var llamadasPlaylist = 0;

  @override
  bool get puedeUsarse => true;

  @override
  Future<bool> asegurarListo() async => true;

  @override
  Future<ApiPage<Track>> playlistItems(
    String id, {
    int offset = 0,
    int limit = 50,
  }) async {
    llamadasPlaylist++;
    return const ApiPage(
      items: [
        Track(
          id: 'sc_1',
          uri: 'spotify:track:sc_1',
          name: 'Pista desde Sidecar',
          artists: 'Artista Sidecar',
          album: 'Album Sidecar',
          artSmall: null,
          artMedium: null,
          durationMs: 180000,
          isLocal: false,
        ),
      ],
      hasMore: false,
      rawCount: 1,
      total: 1,
    );
  }
}

Map<String, dynamic> _pathfinderTrack(String id, String name, String artist) => {
      'uri': 'spotify:track:$id',
      'name': name,
      'artists': {
        'items': [
          {
            'uri': 'spotify:artist:ar_$id',
            'profile': {'name': artist},
          },
        ],
      },
      'albumOfTrack': {
        'uri': 'spotify:album:al_$id',
        'name': 'Album $name',
        'coverArt': {
          'sources': [
            {'url': 'https://img.test/$id-64.jpg', 'width': 64, 'height': 64},
            {'url': 'https://img.test/$id-300.jpg', 'width': 300, 'height': 300},
          ],
        },
      },
      'duration': {'totalMilliseconds': 210000},
    };

Map<String, dynamic> _pathfinderPlaylist(String id, String name) => {
      '__typename': 'Playlist',
      'uri': 'spotify:playlist:$id',
      'name': name,
      'ownerV2': {
        'data': {
          'name': 'Usuario Free',
          'username': 'free_user',
          'uri': 'spotify:user:free_user',
        },
      },
      'images': {
        'items': [
          {
            'sources': [
              {'url': 'https://img.test/pl_$id.jpg', 'width': 300, 'height': 300},
            ],
          },
        ],
      },
    };

Map<String, dynamic> _pathfinderAlbum(String id, String name, String artist) => {
      '__typename': 'Album',
      'uri': 'spotify:album:$id',
      'name': name,
      'type': 'ALBUM',
      'artists': {
        'items': [
          {
            'uri': 'spotify:artist:ar_$id',
            'profile': {'name': artist},
          },
        ],
      },
      'coverArt': {
        'sources': [
          {'url': 'https://img.test/al_$id.jpg', 'width': 300, 'height': 300},
        ],
      },
      'date': {'isoString': '2026-01-15T00:00:00Z'},
    };

Map<String, dynamic> _pathfinderArtist(String id, String name) => {
      '__typename': 'Artist',
      'uri': 'spotify:artist:$id',
      'profile': {'name': name},
      'visuals': {
        'avatarImage': {
          'sources': [
            {'url': 'https://img.test/ar_$id.jpg', 'width': 300, 'height': 300},
          ],
        },
      },
      'stats': {'followers': 4200},
    };

Map<String, dynamic> _resolverPathfinderMock(String op, Map<String, dynamic> vars) {
  switch (op) {
    case 'profileAttributes':
      return {
        'data': {
          'me': {
            'profile': {
              'uri': 'spotify:user:free_user',
              'username': 'free_user',
              'name': 'Usuario Free',
              'avatar': {
                'sources': [
                  {'url': 'https://img.test/avatar.jpg', 'width': 300},
                ],
              },
            },
          },
        },
      };
    case 'libraryV3':
      final filters = (vars['filters'] as List?) ?? const [];
      if (filters.contains('Playlists')) {
        return {
          'data': {
            'me': {
              'libraryV3': {
                'totalCount': 2,
                'items': [
                  {
                    'item': {
                      '__typename': 'PlaylistResponseWrapper',
                      'data': _pathfinderPlaylist('pl_free_1', 'Lista Free 1'),
                    },
                  },
                  {
                    'item': {
                      '__typename': 'PlaylistResponseWrapper',
                      'data': _pathfinderPlaylist('pl_free_2', 'Lista Free 2'),
                    },
                  },
                ],
              },
            },
          },
        };
      }
      if (filters.contains('Albums')) {
        return {
          'data': {
            'me': {
              'libraryV3': {
                'totalCount': 1,
                'items': [
                  {
                    'item': {
                      '__typename': 'AlbumResponseWrapper',
                      'data': _pathfinderAlbum('al_fav_1', 'Disco Favorito', 'Daft'),
                    },
                  },
                ],
              },
            },
          },
        };
      }
      if (filters.contains('Artists')) {
        return {
          'data': {
            'me': {
              'libraryV3': {
                'totalCount': 1,
                'items': [
                  {
                    'item': {
                      '__typename': 'ArtistResponseWrapper',
                      '_uri': 'spotify:artist:ar_seg_1',
                      'data': _pathfinderArtist('ar_seg_1', 'Artista Seguido'),
                    },
                  },
                ],
              },
            },
          },
        };
      }
      return {'data': {}};
    case 'fetchLibraryTracks':
      return {
        'data': {
          'me': {
            'library': {
              'tracks': {
                'totalCount': 1,
                'pagingInfo': {'offset': 0, 'limit': 50},
                'items': [
                  {
                    'track': {
                      '_uri': 'spotify:track:like_free_1',
                      'data': _pathfinderTrack(
                        'like_free_1',
                        'Cancion Guardada Free',
                        'Artista Free',
                      ),
                    },
                  },
                ],
              },
            },
          },
        },
      };
    case 'home':
      return {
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
                            'data': _pathfinderTrack(
                              'home_tr_1',
                              'Pista Inicio',
                              'Artista Inicio',
                            ),
                          },
                        },
                        {
                          'content': {
                            '__typename': 'AlbumResponseWrapper',
                            'data': _pathfinderAlbum(
                              'home_al_1',
                              'Novedad Inicio',
                              'Banda Nueva',
                            ),
                          },
                        },
                        {
                          'content': {
                            '__typename': 'ArtistResponseWrapper',
                            'data': _pathfinderArtist(
                              'home_ar_1',
                              'Artista Inicio',
                            ),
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
    case 'fetchPlaylist':
      return {
        'data': {
          'playlistV2': {
            ..._pathfinderPlaylist('pl_free_1', 'Lista Free 1'),
            'content': {
              'totalCount': 1,
              'items': [
                {
                  'uid': 'uid_1',
                  'itemV2': {
                    '__typename': 'TrackResponseWrapper',
                    'data': _pathfinderTrack(
                      'pl_tr_1',
                      'Tema de Lista Free',
                      'Grupo X',
                    ),
                  },
                },
              ],
            },
          },
        },
      };
    case 'searchDesktop':
      return {
        'data': {
          'searchV2': {
            'tracksV2': {
              'totalCount': 1,
              'items': [
                {
                  'item': {
                    '__typename': 'TrackResponseWrapper',
                    'data': _pathfinderTrack(
                      'srch_tr_1',
                      'Resultado Busqueda',
                      'Artista Busqueda',
                    ),
                  },
                },
              ],
            },
            'playlists': {
              'totalCount': 1,
              'items': [
                {
                  'data': _pathfinderPlaylist('srch_pl_1', 'Playlist Buscada'),
                },
              ],
            },
            'artists': {
              'totalCount': 1,
              'items': [
                {
                  'data': _pathfinderArtist('srch_ar_1', 'Artista Buscado'),
                },
              ],
            },
            'albumsV2': {
              'totalCount': 1,
              'items': [
                {
                  'data': _pathfinderAlbum('srch_al_1', 'Album Buscado', 'Autor'),
                },
              ],
            },
            'podcasts': {'totalCount': 0, 'items': []},
          },
        },
      };
    default:
      return {'data': {}};
  }
}

void main() {
  group('Protocolo Web Player 2026 y TOTP', () {
    test('extrae appServerConfig, secreto TOTP, hashes y refresca sp_dc via /api/token',
        () async {
      final cfgB64 = base64Encode(
        utf8.encode(jsonEncode({'clientVersion': '1.3.15.9999.gtest'})),
      );
      final html =
          '<html><script id="appServerConfig">$cfgB64</script>'
          '<script src="https://open.spotifycdn.com/cdn/build/web-player/web-player.abc12345.js"></script>'
          '</html>';
      expect(
        SpotifyWebMetadata.extractClientVersionFromHtml(html),
        '1.3.15.9999.gtest',
      );

      final hashFake = 'a' * 64;
      final jsBundle =
          "let eB=[{secret:',7/*F(\"rLJ2oxaKL^f+E1xvP@N',version:61}];"
          'let a=new P.l("libraryV3","query","$hashFake");'
          'var chunks={4406:"xpui-routes-search"};'
          'function u(){return 4406:"deadbeef";}';
      final totp = SpotifyWebMetadata.extractTotpFromBundleJs(jsBundle);
      expect(totp, isNotNull);
      expect(totp!.version, 61);
      expect(totp.secret, r',7/*F("rLJ2oxaKL^f+E1xvP@N');
      expect(
        SpotifyWebMetadata.extractHashesFromBundleJs(jsBundle)['libraryV3'],
        'a' * 64,
      );
      expect(
        SpotifyWebMetadata.extractSearchChunkUrl(jsBundle),
        'https://open.spotifycdn.com/cdn/build/web-player/xpui-routes-search.deadbeef.js',
      );

      final code = SpotifyWebMetadata.generateTotp(
        SpotifyWebMetadata.defaultTotpRawSecret,
        1797346994,
      );
      expect(code.length, 6);
      expect(int.tryParse(code), isNotNull);

      final meta = SpotifyWebMetadata(disableRemoteRefresh: true);
      Uri? seenTokenUri;
      final client = MockClient((req) async {
        seenTokenUri = req.url;
        expect(req.headers['Cookie'], 'sp_dc=sp_dc_2026');
        return http.Response(
          jsonEncode({
            'accessToken': 'tok_2026_web',
            'clientId': 'd8a5ed958d274c2e8ee717e6a4b0971d',
            'accessTokenExpirationTimestampMs': DateTime.now()
                .add(const Duration(hours: 1))
                .millisecondsSinceEpoch,
            'isAnonymous': false,
          }),
          200,
        );
      });

      final session = await SpotifyWebAuth.refreshWithSpDc(
        client,
        'sp_dc_2026',
        metadata: meta,
      );
      expect(session, isNotNull);
      expect(session!.accessToken, 'tok_2026_web');
      expect(seenTokenUri?.path, '/api/token');
      expect(seenTokenUri?.queryParameters['totpVer'], '61');
      expect(seenTokenUri?.queryParameters['totp']?.length, 6);
    });

    test('actualiza hashes automaticamente ante PersistedQueryNotFound', () async {
      final nuevoHash = 'f' * 64;
      final jsBundle =
          'new x.l("profileAttributes","query","$nuevoHash");';
      final cfgB64 = base64Encode(
        utf8.encode(jsonEncode({'clientVersion': '1.3.16.0.gnew'})),
      );
      final meta = SpotifyWebMetadata();
      var pathfinderAttempts = 0;

      final mock = MockClient((req) async {
        if (req.url.host == 'open.spotify.com' && req.url.path == '/') {
          return http.Response(
            '<script id="appServerConfig">$cfgB64</script>'
            '<script src="https://open.spotifycdn.com/cdn/build/web-player/web-player.1234abcd.js"></script>',
            200,
          );
        }
        if (req.url.host == 'open.spotifycdn.com') {
          return http.Response(jsBundle, 200);
        }
        if (req.url.host == 'api-partner.spotify.com') {
          pathfinderAttempts++;
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final hash = ((body['extensions'] as Map)['persistedQuery']
              as Map)['sha256Hash'];
          if (pathfinderAttempts == 1) {
            return http.Response(
              jsonEncode({
                'errors': [
                  {'message': 'PersistedQueryNotFound'},
                ],
              }),
              200,
            );
          }
          expect(hash, nuevoHash);
          return http.Response(
            jsonEncode(_resolverPathfinderMock('profileAttributes', const {})),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final pf = SpotifyPathfinderClient(
        client: mock,
        getUserWebToken: ({bool forceRefresh = false}) async => 'tok_web',
        getClientToken: () => 'ct_ok',
        getClientTokenExpiresAt: () =>
            DateTime.now().add(const Duration(hours: 2)),
        saveClientToken: (_, _) {},
        metadata: meta,
      );
      final me = await pf.meProfile();
      expect(me['display_name'], 'Usuario Free');
      expect(pathfinderAttempts, 2);
    });

    test('trata HTTP 412 «Invalid query hash» como hash caducado y lo actualiza', () async {
      final nuevoHash = 'f' * 64;
      final jsBundle =
          'new x.l("profileAttributes","query","$nuevoHash");';
      final cfgB64 = base64Encode(
        utf8.encode(jsonEncode({'clientVersion': '1.3.16.0.gnew'})),
      );
      final meta = SpotifyWebMetadata();
      var pathfinderAttempts = 0;

      final mock = MockClient((req) async {
        if (req.url.host == 'open.spotify.com' && req.url.path == '/') {
          return http.Response(
            '<script id="appServerConfig">$cfgB64</script>'
            '<script src="https://open.spotifycdn.com/cdn/build/web-player/web-player.1234abcd.js"></script>',
            200,
          );
        }
        if (req.url.host == 'open.spotifycdn.com') {
          return http.Response(jsBundle, 200);
        }
        if (req.url.host == 'api-partner.spotify.com') {
          pathfinderAttempts++;
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final hash = ((body['extensions'] as Map)['persistedQuery']
              as Map)['sha256Hash'];
          if (pathfinderAttempts == 1) {
            return http.Response('{"message":"Invalid query hash"}', 412);
          }
          expect(hash, nuevoHash);
          return http.Response(
            jsonEncode(_resolverPathfinderMock('profileAttributes', const {})),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final pf = SpotifyPathfinderClient(
        client: mock,
        getUserWebToken: ({bool forceRefresh = false}) async => 'tok_web',
        getClientToken: () => 'ct_ok',
        getClientTokenExpiresAt: () =>
            DateTime.now().add(const Duration(hours: 2)),
        saveClientToken: (_, _) {},
        metadata: meta,
      );
      final me = await pf.meProfile();
      expect(me['display_name'], 'Usuario Free');
      expect(pathfinderAttempts, 2);
    });
  });

  group('Camino B: Sesion Web Free sin Client ID usa Pathfinder sin 403', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('neofy_camino_b_');
    });

    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('carga perfil, playlists, Me gusta, albumes, artistas, Inicio y busqueda aunque /v1/* devuelva 403',
        () async {
      var clientTokenRequests = 0;
      var pathfinderCalls = 0;

      final mock = MockClient((req) async {
        if (req.url.host == 'api.spotify.com') {
          return http.Response('{"error":{"status":403,"message":"Forbidden"}}', 403);
        }
        if (req.url.host == 'clienttoken.spotify.com') {
          clientTokenRequests++;
          return http.Response(
            jsonEncode({
              'granted_token': {
                'token': 'ct_camino_b',
                'refresh_after_seconds': 3600,
              },
            }),
            200,
          );
        }
        if (req.url.host == 'api-partner.spotify.com') {
          pathfinderCalls++;
          expect(req.headers['client-token'], 'ct_camino_b');
          expect(req.headers['app-platform'], 'WebPlayer');
          expect(req.headers['Authorization'], 'Bearer tok_web_b');
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode(
              _resolverPathfinderMock(
                body['operationName'] as String,
                (body['variables'] as Map).cast<String, dynamic>(),
              ),
            ),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final auth = SpotifyAuth(
        _ConfigTest(),
        cliente: mock,
        directorio: tempDir,
        webMetadata: SpotifyWebMetadata(disableRemoteRefresh: true),
      );
      await auth.loginWithWeb(
        capturarWeb: () async => SpotifyWebSession(
          accessToken: 'tok_web_b',
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
          clientId: SpotifyWebMetadata.defaultClientId,
          spDc: 'sp_dc_b',
        ),
      );
      final api = SpotifyApi(auth, cliente: mock);

      final me = await api.me();
      expect(me['display_name'], 'Usuario Free');
      // El plan ya no se inventa: sin dato de Spotify no hay `product` y el
      // arranque (main.dart) trata la sesión web como Free.
      expect(me.containsKey('product'), isFalse);

      final playlists = await api.myPlaylists();
      expect(playlists.items.map((p) => p.name), ['Lista Free 1', 'Lista Free 2']);

      final albums = await api.myAlbums();
      expect(albums.items.map((a) => a.name), ['Disco Favorito']);

      final plTracks = await api.playlistItems('pl_free_1');
      expect(plTracks.items.map((t) => t.name), ['Tema de Lista Free']);

      final searchRes = await api.search('algo', types: const ['track', 'playlist', 'artist', 'album']);
      expect(searchRes.tracks.items.first.name, 'Resultado Busqueda');
      expect(searchRes.playlists.items.first.name, 'Playlist Buscada');

      final likesDir = Directory(p.join(tempDir.path, 'likes'))..createSync();
      final likes = LikedStore(
        api: api,
        auth: auth,
        directorio: likesDir,
      );
      await likes.cargarBiblioteca(forzar: true);
      expect(likes.errorBiblioteca, isNull);
      expect(likes.biblioteca.map((t) => t.name), ['Cancion Guardada Free']);

      final favs = ArtistasFavoritosStore(api: api, auth: auth);
      await favs.cargar(forzar: true);
      expect(favs.error, isNull);
      expect(favs.artistas.map((a) => a.name), ['Artista Seguido']);

      final home = HomeStore(api: api, auth: auth);
      await home.cargar(forzar: true);
      expect(home.error, isNull);
      expect(home.recientes.map((t) => t.name), ['Pista Inicio']);
      expect(home.artistas.map((a) => a.name), ['Artista Inicio']);
      expect(home.novedades.map((a) => a.name), ['Novedad Inicio']);

      expect(clientTokenRequests, 1);
      expect(pathfinderCalls, greaterThanOrEqualTo(7));
    });
  });

  group('Camino A: Sesion PKCE con 403 (Dev Mode / Free) + recuperacion Web y flujo Premium intacto', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('neofy_camino_a_');
    });

    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    Future<SpotifyAuth> crearPkceAuth(MockClient mock) async {
      await File(p.join(tempDir.path, 'tokens.json')).writeAsString(
        jsonEncode({
          'mode': 'pkce',
          'refresh_token': 'rt_pkce_user',
          'scope': kScopes.join(' '),
        }),
      );
      final auth = SpotifyAuth(
        _ConfigTest(),
        cliente: mock,
        directorio: tempDir,
        webMetadata: SpotifyWebMetadata(disableRemoteRefresh: true),
      );
      await auth.loadStored();
      return auth;
    }

    test('Free elegido se conserva con PKCE hasta salir y respeta Premium confirmado',
        () async {
      final mock = MockClient((_) async => fail('No se necesita red'));
      final auth = await crearPkceAuth(mock);
      final player = PlayerController(
        SpotifyApi(auth, cliente: mock),
        auth.config,
        fallbackBackend: _DummyFallbackBackend(),
      )..lastError = 'HTTP 403';
      addTearDown(player.dispose);
      expect(player.iniciarEnModoFree, isFalse);
      await player.elegirModoFree();
      expect(player.enModoFallback, isTrue);
      expect(player.state.isPlaying, isFalse);
      expect(player.lastError, isNull);

      final restaurada = SpotifyAuth(auth.config, directorio: tempDir, cliente: mock);
      await restaurada.loadStored();
      expect(restaurada.isLoggedIn, isTrue);
      expect(restaurada.isWebSession, isFalse);
      final nueva = PlayerController(
        SpotifyApi(restaurada, cliente: mock),
        auth.config,
        fallbackBackend: _DummyFallbackBackend(),
      )..aplicarPerfilSpotify(const {});
      addTearDown(nueva.dispose);
      expect(nueva.iniciarEnModoFree, isTrue);
      nueva.aplicarPerfilSpotify(const {'product': 'premium'});
      expect(nueva.iniciarEnModoFree, isFalse);
      expect(nueva.puedeElegirModoFree, isFalse);
      await restaurada.logout();
      expect(restaurada.modoFreeElegido, isFalse);
    });

    test('El perfil de reproducción usa el token PKCE aunque haya catálogo web',
        () async {
      final mock = MockClient((req) async {
        if (req.url.host == 'accounts.spotify.com') {
          return http.Response(
            jsonEncode({
              'access_token': 'pkce',
              'expires_in': 3600,
              'scope': kScopes.join(' '),
            }),
            200,
          );
        }
        expect(req.url.path, '/v1/me');
        expect(req.headers['Authorization'], 'Bearer pkce');
        return http.Response('{"error":{"message":"Forbidden"}}', 403);
      });
      final auth = await crearPkceAuth(mock);
      await auth.vincularSesionWebCatalogo(
        capturarWeb: () async => SpotifyWebSession(
          accessToken: 'catalogo',
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
          clientId: SpotifyWebMetadata.defaultClientId,
          clientToken: 'ct_catalogo',
          spDc: 'sp_dc_catalogo',
        ),
      );
      expect(auth.hasWebCatalog, isTrue);
      final api = SpotifyApi(auth, cliente: mock);
      await expectLater(api.perfilReproduccion(), throwsA(isA<ApiException>()));
      expect(auth.isWebSession, isFalse);
      expect(await auth.accessToken(), 'pkce');
    });

    test('marca webCatalogRequired ante 403 con /v1/me 200 y al vincular web carga todo sin romper PKCE',
        () async {
      final mock = MockClient((req) async {
        if (req.url.host == 'accounts.spotify.com') {
          return http.Response(
            jsonEncode({
              'access_token': 'pkce_access_ok',
              'expires_in': 3600,
              'token_type': 'Bearer',
              'scope': kScopes.join(' '),
            }),
            200,
          );
        }
        if (req.url.host == 'api.spotify.com') {
          if (req.url.path == '/v1/me') {
            return http.Response(
              jsonEncode({
                'id': 'free_user',
                'display_name': 'Cuenta Free Conectada',
                'product': 'free',
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'error': {
                'status': 403,
                'message': 'Active premium subscription required for the owner of the app',
              },
            }),
            403,
          );
        }
        if (req.url.host == 'open.spotify.com' && req.url.path == '/api/token') {
          return http.Response(
            jsonEncode({
              'accessToken': 'anon_public_tok',
              'clientId': SpotifyWebMetadata.defaultClientId,
              'accessTokenExpirationTimestampMs': DateTime.now()
                  .add(const Duration(hours: 1))
                  .millisecondsSinceEpoch,
              'isAnonymous': true,
            }),
            200,
          );
        }
        if (req.url.host == 'clienttoken.spotify.com') {
          return http.Response(
            jsonEncode({
              'granted_token': {
                'token': 'ct_camino_a',
                'refresh_after_seconds': 3600,
              },
            }),
            200,
          );
        }
        if (req.url.host == 'api-partner.spotify.com') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode(
              _resolverPathfinderMock(
                body['operationName'] as String,
                (body['variables'] as Map).cast<String, dynamic>(),
              ),
            ),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final auth = await crearPkceAuth(mock);
      final api = SpotifyApi(auth, cliente: mock);

      // 1. Perfil conectado normalmente.
      final me = await api.me();
      expect(me['display_name'], 'Cuenta Free Conectada');
      expect(auth.webCatalogRequired.value, isFalse);

      // 2. Playlists y likes fallan con 403 antes de vincular web -> activa aviso.
      await expectLater(() => api.myPlaylists(), throwsA(isA<ApiException>()));
      expect(auth.webCatalogRequired.value, isTrue);

      final likes = LikedStore(api: api, auth: auth, directorio: tempDir);
      await likes.cargarBiblioteca(forzar: true);
      expect(likes.errorBiblioteca, isNotNull);
      expect(auth.webCatalogRequired.value, isTrue);

      // 3. Vincular sesion web conservando el modo PKCE.
      await auth.vincularSesionWebCatalogo(
        capturarWeb: () async => SpotifyWebSession(
          accessToken: 'tok_web_puente',
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
          clientId: SpotifyWebMetadata.defaultClientId,
          clientToken: 'ct_camino_a',
          spDc: 'sp_dc_puente',
        ),
      );
      expect(auth.isWebSession, isFalse);
      expect(auth.hasWebCatalog, isTrue);
      expect(auth.webCatalogRequired.value, isFalse);

      // 4. Recarga completa sin error 403 usando Pathfinder puenteado.
      final playlists = await api.myPlaylists();
      expect(playlists.items.map((p) => p.name), ['Lista Free 1', 'Lista Free 2']);

      final albums = await api.myAlbums();
      expect(albums.items.map((a) => a.name), ['Disco Favorito']);

      await likes.cargarBiblioteca(forzar: true);
      expect(likes.errorBiblioteca, isNull);
      expect(likes.biblioteca.map((t) => t.name), ['Cancion Guardada Free']);

      final home = HomeStore(api: api, auth: auth);
      await home.cargar(forzar: true);
      expect(home.error, isNull);
      expect(home.recientes.map((t) => t.name), ['Pista Inicio']);

      // 5. Persistencia en tokens.json tras reiniciar auth.
      final authReloaded = SpotifyAuth(
        _ConfigTest(),
        cliente: mock,
        directorio: tempDir,
        webMetadata: SpotifyWebMetadata(disableRemoteRefresh: true),
      );
      await authReloaded.loadStored();
      expect(authReloaded.isLoggedIn, isTrue);
      expect(authReloaded.isWebSession, isFalse);
      expect(authReloaded.hasWebCatalog, isTrue);
      expect(await authReloaded.webCatalogAccessToken(), 'tok_web_puente');
    });

    testWidgets('HomeScreen y LikedScreen muestran accion Conectar sesion web ante 403 Free',
        (tester) async {
      final mock = MockClient((req) async {
        if (req.url.host == 'accounts.spotify.com') {
          return http.Response(
            jsonEncode({
              'access_token': 'pkce_tok',
              'expires_in': 3600,
              'scope': kScopes.join(' '),
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({'error': {'status': 403, 'message': 'Forbidden'}}),
          403,
        );
      });

      late final SpotifyAuth auth;
      late final SpotifyApi api;
      late final PlayerController player;
      late final HomeStore home;
      late final LikedStore likes;
      await tester.runAsync(() async {
        auth = await crearPkceAuth(mock);
        api = SpotifyApi(auth, cliente: mock);
        player = PlayerController(api, _ConfigTest());
        home = HomeStore(api: api, auth: auth);
        likes = LikedStore(api: api, auth: auth, directorio: tempDir);
        await home.cargar(forzar: true);
        await likes.cargarBiblioteca(forzar: true);
      });
      addTearDown(() {
        player.dispose();
        home.dispose();
        likes.dispose();
      });
      var conectado = false;
      expect(auth.webCatalogRequired.value, isTrue);

      Future<void> conectarWeb() async {
        conectado = true;
      }

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomeScreen(
              home: home,
              player: player,
              likes: likes,
              onReauth: () async {},
              onConectarWebCatalogo: conectarWeb,
              onAbrirArtista: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Conectar sesión web'), findsOneWidget);

      await tester.tap(find.text('Conectar sesión web'));
      await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      expect(conectado, isTrue);

      conectado = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LikedScreen(
              api: api,
              auth: auth,
              player: player,
              playlists: const <Playlist>[],
              likes: likes,
              onReauth: () async {},
              onConectarWebCatalogo: conectarWeb,
            ),
          ),
        ),
      );
      await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      expect(find.text('Conectar sesión web'), findsOneWidget);
      await tester.tap(find.text('Conectar sesión web'));
      await tester.pump();
      expect(conectado, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 250));
    });

    test('Usuario Premium PKCE conserva el flujo oficial sin llamar a Pathfinder',
        () async {
      var llamadasPathfinder = 0;
      var llamadasRest = 0;

      final mock = MockClient((req) async {
        if (req.url.host == 'accounts.spotify.com') {
          return http.Response(
            jsonEncode({
              'access_token': 'pkce_premium_tok',
              'expires_in': 3600,
              'scope': kScopes.join(' '),
            }),
            200,
          );
        }
        if (req.url.host == 'api-partner.spotify.com' ||
            req.url.host == 'clienttoken.spotify.com') {
          llamadasPathfinder++;
        }
        if (req.url.host == 'api.spotify.com') {
          llamadasRest++;
          if (req.url.path == '/v1/me') {
            return http.Response(
              jsonEncode({'id': 'prem', 'display_name': 'Pro', 'product': 'premium'}),
              200,
            );
          }
          if (req.url.path == '/v1/me/playlists') {
            return http.Response(
              jsonEncode({
                'items': [
                  {
                    'id': 'pl_prem',
                    'uri': 'spotify:playlist:pl_prem',
                    'name': 'Lista Premium',
                    'owner': {'id': 'prem', 'display_name': 'Pro'},
                    'images': [],
                    'tracks': {'total': 5},
                  },
                ],
                'next': null,
              }),
              200,
            );
          }
        }
        return http.Response('{}', 404);
      });

      final auth = await crearPkceAuth(mock);
      final api = SpotifyApi(auth, cliente: mock);

      final me = await api.me();
      final pls = await api.myPlaylists();
      expect(me['product'], 'premium');
      expect(pls.items.single.name, 'Lista Premium');
      expect(llamadasRest, 2);
      expect(llamadasPathfinder, 0);
      expect(auth.webCatalogRequired.value, isFalse);
    });
  });

  group('Auditoría QA v1.7.3.107: regresiones críticas/altas', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('neofy_audit_403_');
    });

    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    testWidgets(
        'playlistItems Premium PKCE restringida no activa webCatalogRequired y cae a Sidecar en PlaylistScreen',
        (tester) async {
      File(p.join(tempDir.path, 'tokens.json')).writeAsStringSync(
        jsonEncode({
          'mode': 'pkce',
          'refresh_token': 'rt_prem',
          'scope': kScopes.join(' '),
        }),
      );
      final mock = MockClient((req) async {
        if (req.url.host == 'accounts.spotify.com') {
          return http.Response(
            jsonEncode({
              'access_token': 'tok_prem',
              'expires_in': 3600,
              'scope': kScopes.join(' '),
            }),
            200,
          );
        }
        return http.Response('{"error":{"status":403,"message":"Forbidden"}}', 403);
      });

      late final SpotifyAuth auth;
      late final SpotifyApi api;
      await tester.runAsync(() async {
        auth = SpotifyAuth(
          _ConfigTest(),
          cliente: mock,
          directorio: tempDir,
          webMetadata: SpotifyWebMetadata(disableRemoteRefresh: true),
        );
        await auth.loadStored();
        api = SpotifyApi(auth, cliente: mock);
        await expectLater(
          () => api.playlistItems('pl_ajena'),
          throwsA(isA<ApiException>().having((e) => e.isForbidden, '403', isTrue)),
        );
      });
      expect(auth.webCatalogRequired.value, isFalse);

      final player = PlayerController(api, _ConfigTest());
      final likes = LikedStore(api: api, auth: auth, directorio: tempDir);
      final followed = FollowedPlaylistsStore(
        api: api,
        auth: auth,
        obtenerUserId: () => 'prem_user',
      );
      final sidecar = _FakeSidecarPlaylist();
      addTearDown(() {
        player.dispose();
        likes.dispose();
        followed.dispose();
        sidecar.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlaylistScreen(
              api: api,
              player: player,
              sidecar: sidecar,
              playlist: const Playlist(
                id: 'pl_ajena',
                uri: 'spotify:playlist:pl_ajena',
                name: 'Editorial',
                owner: 'Spotify',
                ownerId: 'spotify',
                art: null,
                trackCount: 1,
              ),
              likes: likes,
              followed: followed,
              onCambioSeguimiento: (_, _) {},
              onAbrirArtista: (_) {},
            ),
          ),
        ),
      );
      await tester.runAsync(
        () async => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      expect(sidecar.llamadasPlaylist, 1);
      expect(find.text('Pista desde Sidecar'), findsOneWidget);
      expect(auth.webCatalogRequired.value, isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 250));
    });

    test('Pathfinder lanza SpotifyPathfinderException ante GraphQL errors parciales o data.me null',
        () async {
      var modoError = 'partial_null_me';
      final mock = MockClient((req) async {
        if (modoError == 'partial_null_me') {
          return http.Response(
            jsonEncode({
              'errors': [
                {
                  'message': 'User not authenticated',
                  'extensions': {'code': 'UNAUTHENTICATED'},
                },
              ],
              'data': {'me': null},
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'data': {
              'me': {'libraryV3': null, 'profile': null, 'library': {'tracks': null}},
            },
          }),
          200,
        );
      });

      final pf = SpotifyPathfinderClient(
        client: mock,
        getUserWebToken: ({bool forceRefresh = false}) async => 'tok_web',
        getClientToken: () => 'ct_ok',
        getClientTokenExpiresAt: () =>
            DateTime.now().add(const Duration(hours: 1)),
        saveClientToken: (_, _) {},
        metadata: SpotifyWebMetadata(disableRemoteRefresh: true),
      );

      for (final fn in [
        () => pf.meProfile(),
        () => pf.myPlaylists(),
        () => pf.myAlbums(),
        () => pf.followedArtists(),
        () => pf.savedTracks(),
      ]) {
        modoError = 'partial_null_me';
        await expectLater(
          fn,
          throwsA(
            isA<SpotifyPathfinderException>()
                .having((e) => e.requiereLoginWeb, 'requiereLoginWeb', isTrue),
          ),
        );
        modoError = 'null_nodes';
        await expectLater(
          fn,
          throwsA(
            isA<SpotifyPathfinderException>()
                .having((e) => e.requiereLoginWeb, 'requiereLoginWeb', isTrue),
          ),
        );
      }
    });

    testWidgets(
        'AppShell Experimental ante 503 no muestra banner de modo Free y evita doble carga al conectar web',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      File(p.join(tempDir.path, 'tokens.json')).writeAsStringSync(
        jsonEncode({
          'mode': 'pkce',
          'refresh_token': 'rt_shell',
          'scope': kScopes.join(' '),
        }),
      );

      var statusPlaylists = 503;
      var llamadasPlaylists = 0;
      var pathfinderPlaylists = 0;
      var capturarCalls = 0;

      final mock = MockClient((req) async {
        if (req.url.host == 'accounts.spotify.com') {
          return http.Response(
            jsonEncode({
              'access_token': 'pkce_tok',
              'expires_in': 3600,
              'scope': kScopes.join(' '),
            }),
            200,
          );
        }
        if (req.url.host == 'api.spotify.com') {
          if (req.url.path == '/v1/me/playlists') {
            llamadasPlaylists++;
            if (statusPlaylists == 200) {
              return http.Response(
                jsonEncode({'items': [], 'next': null}),
                200,
              );
            }
            return http.Response(
              jsonEncode({
                'error': {'status': statusPlaylists, 'message': 'HTTP $statusPlaylists'},
              }),
              statusPlaylists,
            );
          }
          if (req.url.path == '/v1/me/albums' ||
              req.url.path == '/v1/me/tracks' ||
              req.url.path == '/v1/me/following') {
            return http.Response(
              jsonEncode({'error': {'status': statusPlaylists, 'message': 'Err'}}),
              statusPlaylists,
            );
          }
          if (req.url.path == '/v1/me/player/recently-played' ||
              req.url.path == '/v1/me/top/tracks') {
            return http.Response(
              jsonEncode({
                'items': [
                  {
                    'track': {
                      'id': 'h1',
                      'uri': 'spotify:track:h1',
                      'name': 'Pista Ok',
                      'duration_ms': 180000,
                      'artists': [
                        {'id': 'a1', 'name': 'Artista Ok'},
                      ],
                      'album': {'id': 'al1', 'name': 'Alb Ok', 'images': []},
                    },
                  },
                ],
              }),
              200,
            );
          }
          if (req.url.path == '/v1/me/top/artists') {
            return http.Response(jsonEncode({'items': []}), 200);
          }
          if (req.url.path == '/v1/browse/new-releases') {
            return http.Response(jsonEncode({'albums': {'items': []}}), 200);
          }
        }
        if (req.url.host == 'api-partner.spotify.com') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final op = body['operationName'] as String;
          final vars = (body['variables'] as Map).cast<String, dynamic>();
          final filters = (vars['filters'] as List?) ?? const [];
          if (op == 'libraryV3' && filters.contains('Playlists')) {
            pathfinderPlaylists++;
          }
          return http.Response(
            jsonEncode(_resolverPathfinderMock(op, vars)),
            200,
          );
        }
        if (req.url.host == 'clienttoken.spotify.com') {
          return http.Response(
            jsonEncode({'granted_token': {'token': 'ct_s', 'refresh_after_seconds': 3600}}),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final config = _ConfigTest(tema: kIdTemaExperimental);
      late final SpotifyAuth auth;
      await tester.runAsync(() async {
        auth = SpotifyAuth(
          config,
          cliente: mock,
          directorio: tempDir,
          webMetadata: SpotifyWebMetadata(disableRemoteRefresh: true),
        );
        await auth.loadStored();
      });

      // Verificar ademas lock contra doble WebView concurrente en SpotifyAuth.
      await tester.runAsync(() async {
        final captureCompleter = Completer<SpotifyWebSession>();
        Future<SpotifyWebSession> capturarUnaVez() {
          capturarCalls++;
          return captureCompleter.future;
        }
        final f1 = auth.vincularSesionWebCatalogo(capturarWeb: capturarUnaVez);
        final f2 = auth.vincularSesionWebCatalogo(capturarWeb: capturarUnaVez);
        expect(capturarCalls, 1);
        captureCompleter.complete(
          SpotifyWebSession(
            accessToken: 'web_concurrent_ok',
            expiresAt: DateTime.now().add(const Duration(hours: 1)),
            clientId: SpotifyWebMetadata.defaultClientId,
            clientToken: 'ct_s',
            spDc: 'sp_dc_conc',
          ),
        );
        await Future.wait([f1, f2]);
        expect(capturarCalls, 1);
      });

      // Reiniciar auth sin sesion web para probar AppShell ante 503 vs 403.
      await tester.runAsync(() async {
        await File(p.join(tempDir.path, 'tokens.json')).writeAsString(
          jsonEncode({
            'mode': 'pkce',
            'refresh_token': 'rt_shell',
            'scope': kScopes.join(' '),
          }),
        );
      });
      late final SpotifyAuth authShell;
      await tester.runAsync(() async {
        authShell = SpotifyAuth(
          config,
          cliente: mock,
          directorio: tempDir,
          webMetadata: SpotifyWebMetadata(disableRemoteRefresh: true),
        );
        await authShell.loadStored();
        await authShell.accessToken();
      });
      final api = SpotifyApi(
        authShell,
        cliente: mock,
        esperar: (_) async {},
      );
      final player = PlayerController(api, config)
        ..premiumChecked = true
        ..isPremium = true
        ..ourDeviceId = 'dev1';
      final temas = TemaStore(config);
      final settings = Settings(config);
      final likes = LikedStore(api: api, auth: authShell, directorio: tempDir);
      final followed = FollowedPlaylistsStore(
        api: api,
        auth: authShell,
        obtenerUserId: () => 'u1',
      );
      final favoritos = ArtistasFavoritosStore(api: api, auth: authShell);
      final carpetas = CarpetasStore(directorio: tempDir);
      final home = HomeStore(api: api, auth: authShell);
      final sidecar = MetadataSidecar();
      final librespot = LibrespotManager(config);
      final ram = ResourceMonitor(pidsDeSidecars: () => const []);
      final updater = Updater();

      var playerDisposed = false;
      addTearDown(() {
        temas.dispose();
        settings.dispose();
        if (!playerDisposed) player.dispose();
        likes.dispose();
        followed.dispose();
        favoritos.dispose();
        carpetas.dispose();
        home.dispose();
        sidecar.dispose();
        librespot.dispose();
        ram.dispose();
        updater.dispose();
      });

      var invocarConexion = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: temas.themeDataOscuro,
          home: AppShell(
            api: api,
            auth: authShell,
            player: player,
            librespot: librespot,
            sidecar: sidecar,
            likes: likes,
            followed: followed,
            favoritos: favoritos,
            home: home,
            carpetas: carpetas,
            ram: ram,
            settings: settings,
            temas: temas,
            updater: updater,
            onSalirParaActualizar: () async {},
            onReiniciarAudio: () async {},
            onLogout: () async {},
            onReauth: () async {},
            onConectarWebCatalogo: () async {
              invocarConexion++;
              await authShell.vincularSesionWebCatalogo(
                capturarWeb: () async => SpotifyWebSession(
                  accessToken: 'tok_web_s',
                  expiresAt: DateTime.now().add(const Duration(hours: 1)),
                  clientToken: 'ct_s',
                  spDc: 'sp_dc_s',
                ),
              );
            },
          ),
        ),
      );
      Future<void> avanzar() async {
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 60));
        }
      }

      await avanzar();

      // Ante 503 NO debe aparecer el aviso ni el boton de modo Free.
      expect(find.text('Conectar sesión web'), findsNothing);
      expect(find.text('Conecta la sesión web para tu biblioteca Free'), findsNothing);

      // Ahora simular 403 real en /me/playlists al reintentar.
      statusPlaylists = 403;
      await tester.tap(find.text('Reintentar'));
      await avanzar();

      expect(find.text('Conectar sesión web'), findsWidgets);
      final llamadasAntesDeConectar = llamadasPlaylists;
      await tester.tap(find.text('Conectar sesión web').first);
      for (var i = 0;
          i < 10 &&
              (pathfinderPlaylists == 0 ||
                  find.text('Lista Free 1').evaluate().isEmpty);
          i++) {
        await tester.runAsync(
          () async => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      await avanzar();

      expect(invocarConexion, 1);
      // Una sola recarga de playlists (no doble por listener + llamada directa).
      expect(llamadasPlaylists - llamadasAntesDeConectar, 1);
      expect(pathfinderPlaylists, 1);
      expect(find.text('Lista Free 1'), findsWidgets);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 250));
      playerDisposed = true;
      player.dispose();
    });

    testWidgets('LikedScreen deshabilita el boton mientras conecta sesion web',
        (tester) async {
      File(p.join(tempDir.path, 'tokens.json')).writeAsStringSync(
        jsonEncode({
          'mode': 'pkce',
          'refresh_token': 'rt_l',
          'scope': kScopes.join(' '),
        }),
      );
      final mock = MockClient((req) async {
        if (req.url.host == 'accounts.spotify.com') {
          return http.Response(
            jsonEncode({'access_token': 'pk_l', 'expires_in': 3600, 'scope': kScopes.join(' ')}),
            200,
          );
        }
        return http.Response('{"error":{"status":403,"message":"Forbidden"}}', 403);
      });

      late final SpotifyAuth auth;
      late final SpotifyApi api;
      late final LikedStore likes;
      await tester.runAsync(() async {
        auth = SpotifyAuth(
          _ConfigTest(),
          cliente: mock,
          directorio: tempDir,
          webMetadata: SpotifyWebMetadata(disableRemoteRefresh: true),
        );
        await auth.loadStored();
        api = SpotifyApi(auth, cliente: mock);
        likes = LikedStore(api: api, auth: auth, directorio: tempDir);
        await likes.cargarBiblioteca(forzar: true);
      });
      final player = PlayerController(api, _ConfigTest());
      addTearDown(() {
        likes.dispose();
        player.dispose();
      });

      var clicks = 0;
      final gate = Completer<void>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LikedScreen(
              api: api,
              auth: auth,
              player: player,
              playlists: const <Playlist>[],
              likes: likes,
              onReauth: () async {},
              onConectarWebCatalogo: () {
                clicks++;
                return gate.future;
              },
            ),
          ),
        ),
      );
      await tester.runAsync(
        () async => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();

      await tester.tap(find.text('Conectar sesión web'));
      await tester.pump();
      expect(find.text('Conectando…'), findsOneWidget);
      await tester.tap(find.text('Conectando…'));
      await tester.pump();
      expect(clicks, 1);

      gate.complete();
      await tester.runAsync(
        () async => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 250));
    });
  });

  group('Regresion v1.7.3.107 Windows WebView2 y librespot Free', () {
    test('extraerSpDc tolera crash de expires en getAllCookies usando canal crudo',
        () async {
      final webview = _FakeWebviewRegresion(
        onGetCookies: () async =>
            throw UnsupportedError('Unsupported operation: Infinity or NaN'),
      );

      final spDc = await SpotifyWebAuth.extraerSpDc(
        webview,
        rawCookieReader: (_) async => [
          {
            'name': '_ga',
            'value': 'extremo',
            'domain': '.other.com',
            'expires': double.infinity,
          },
          {
            'name': 'sp_dc',
            'value': 'spdc_crudo_win11',
            'domain': '.spotify.com',
            'httpOnly': true,
            'expires': 253402300799.0,
          },
        ],
      );

      expect(spDc, 'spdc_crudo_win11');
    });

    test(
        'capturarSesion no queda en Conectando aunque fallen hook inicial y getAllCookies',
        () async {
      final webview = _FakeWebviewRegresion(
        onGetCookies: () async =>
            throw UnsupportedError('Unsupported operation: Infinity or NaN'),
      );
      final peticiones = <String>[];
      final httpMock = MockClient((req) async {
        peticiones.add('${req.url.host}${req.url.path}');
        if (req.url.host == 'clienttoken.spotify.com') {
          return http.Response(
            jsonEncode({
              'response_type': 'RESPONSE_GRANTED_TOKEN_RESPONSE',
              'granted_token': {
                'token': 'ct_activo_win',
                'refresh_after_seconds': 3600,
              },
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final sesion = await SpotifyWebAuth().capturarSesion(
        timeout: const Duration(seconds: 5),
        httpClient: httpMock,
        metadata: SpotifyWebMetadata(disableRemoteRefresh: true),
        webviewFactory: (_) async => webview,
        rawCookieReader: (_) async => const [],
        pollInterval: const Duration(milliseconds: 15),
        activeFetchCooldown: const Duration(milliseconds: 10),
      );

      expect(sesion.accessToken, 'tok_inpage_webview2_ok');
      expect(sesion.clientToken, 'ct_activo_win');
      expect(webview.cerrada, isTrue);
      expect(webview.activeFetchCalls, greaterThanOrEqualTo(1));
      expect(peticiones, contains('clienttoken.spotify.com/v1/clienttoken'));
    });

    test(
        'capturarSesion descarta sesion anonima y refresca TOTP tras HTTP 400 hasta autenticar',
        () async {
      final webview = _FakeWebviewRegresion(
        onGetCookies: () async => const <Never>[],
        secuenciaActiveFetch: [
          (
            status: 400,
            body: jsonEncode({'error': 'totpVerExpired', 'totpVerExpired': 60}),
          ),
          (
            status: 200,
            body: jsonEncode({
              'accessToken': 'tok_anonimo_descartado',
              'accessTokenExpirationTimestampMs': DateTime.now()
                  .add(const Duration(hours: 1))
                  .millisecondsSinceEpoch,
              'isAnonymous': true,
            }),
          ),
          (
            status: 200,
            body: jsonEncode({
              'accessToken': 'tok_real_tras_400_y_anon',
              'accessTokenExpirationTimestampMs': DateTime.now()
                  .add(const Duration(hours: 1))
                  .millisecondsSinceEpoch,
              'clientId': 'cid_tras_refresh',
              'isAnonymous': false,
            }),
          ),
        ],
      );
      var pidioServerTime = false;
      final httpMock = MockClient((req) async {
        if (req.url.path == '/api/server-time') {
          pidioServerTime = true;
          return http.Response(
            jsonEncode({'serverTime': 1760000000}),
            200,
          );
        }
        if (req.url.host == 'clienttoken.spotify.com') {
          return http.Response(
            jsonEncode({
              'granted_token': {
                'token': 'ct_tras_400',
                'refresh_after_seconds': 3600,
              },
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      });

      final sesion = await SpotifyWebAuth().capturarSesion(
        timeout: const Duration(seconds: 5),
        httpClient: httpMock,
        metadata: SpotifyWebMetadata(disableRemoteRefresh: true),
        webviewFactory: (_) async => webview,
        rawCookieReader: (_) async => const [],
        pollInterval: const Duration(milliseconds: 12),
        activeFetchCooldown: const Duration(milliseconds: 12),
      );

      expect(pidioServerTime, isTrue);
      expect(webview.activeFetchCalls, 3);
      expect(sesion.accessToken, 'tok_real_tras_400_y_anon');
      expect(sesion.clientId, 'cid_tras_refresh');
      expect(sesion.clientToken, 'ct_tras_400');
      expect(webview.cerrada, isTrue);
    });

    test('capturarSesion acepta headerBearer validado cuando sp_dc es null',
        () async {
      final webview = _FakeWebviewRegresion(
        onGetCookies: () async => const <Never>[],
        simularSoloHeaderBearer: true,
        bearerFalso: 'tok_bearer_sin_spdc',
      );
      final httpMock = MockClient((req) async {
        if (req.url.host == 'clienttoken.spotify.com') {
          return http.Response(
            jsonEncode({
              'granted_token': {'token': 'ct_ok', 'refresh_after_seconds': 3600},
            }),
            200,
          );
        }
        if (req.url.host == 'api-partner.spotify.com') {
          expect(req.headers['Authorization'], 'Bearer tok_bearer_sin_spdc');
          return http.Response(
            jsonEncode({
              'data': {
                'me': {
                  'profile': {
                    'uri': 'spotify:user:win_free_user',
                    'username': 'win_free_user',
                    'name': 'Usuario Win Free',
                  },
                },
              },
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final sesion = await SpotifyWebAuth().capturarSesion(
        timeout: const Duration(seconds: 5),
        httpClient: httpMock,
        metadata: SpotifyWebMetadata(disableRemoteRefresh: true),
        webviewFactory: (_) async => webview,
        rawCookieReader: (_) async => const [],
        pollInterval: const Duration(milliseconds: 15),
        activeFetchCooldown: const Duration(seconds: 30),
      );

      expect(sesion.accessToken, 'tok_bearer_sin_spdc');
      expect(sesion.clientToken, 'ct_ok');
      expect(webview.cerrada, isTrue);
    });

    for (final (mensaje, requiereFree) in [
      ('Active premium subscription required for the owner of the app', false),
      ('Forbidden', false),
      ('Player command failed: Premium required', true),
    ]) {
      test('Connect sin product y con 403: $mensaje', () async {
        expect(ApiException(403, mensaje).isPremiumRequired, requiereFree);

        final tmpDir = await Directory.systemTemp.createTemp('neofy_free_poll_');
        addTearDown(() => _borrarDirTempSinFallo(tmpDir));
        File(p.join(tmpDir.path, 'tokens.json')).writeAsStringSync(
          jsonEncode({
            'mode': 'pkce',
            'refresh_token': 'rt_free',
            'scope': kScopes.join(' '),
          }),
        );
        final mock = MockClient((req) async {
          if (req.url.host == 'accounts.spotify.com') {
            return http.Response(
              jsonEncode({
                'access_token': 'tok_free',
                'expires_in': 3600,
                'scope': kScopes.join(' '),
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'error': {
                'status': 403,
                'message': mensaje,
              },
            }),
            403,
          );
        });
        final auth = SpotifyAuth(
          _ConfigTest(),
          cliente: mock,
          directorio: tmpDir,
          webMetadata: SpotifyWebMetadata(disableRemoteRefresh: true),
        );
        await auth.loadStored();
        final api = SpotifyApi(auth, cliente: mock);
        var librespotDetenido = 0;
        final player = PlayerController(api, _ConfigTest());
        addTearDown(player.dispose);
        player.conectarFallbackBackend(
          _DummyFallbackBackend(),
          onEntrarModoFallback: () => librespotDetenido++,
        );

        // La petición del catálogo web no debe forzar el modo Free.
        auth.markWebCatalogRequired(true);
        player.aplicarPerfilSpotify(const {'id': 'u_free', 'display_name': 'A'});
        expect(player.premiumChecked, isFalse);
        player.start();
        await Future<void>.delayed(const Duration(milliseconds: 350));

        expect(player.isPremium, !requiereFree);
        expect(player.enModoFallback, requiereFree);
        expect(librespotDetenido, requiereFree ? 1 : 0);
        if (!requiereFree) expect(player.lastError, mensaje);
      });
    }

    testWidgets('Connect sin plan ofrece Free sin cambiar hasta pulsar',
        (tester) async {
      final config = _ConfigTest();
      final api = _ConnectPendiente(SpotifyAuth(config));
      var paradas = 0;
      final player = PlayerController(
        api,
        config,
        fallbackBackend: _DummyFallbackBackend(),
        onEntrarModoFallback: () => paradas++,
      )..lastError = 'HTTP 403';
      addTearDown(player.dispose);
      final librespot = _SinSesionConnect(config);
      addTearDown(librespot.dispose);
      await librespot.start();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          bottomNavigationBar: NowPlayingBar(player: player, librespot: librespot),
        ),
      ));
      final boton = find.text('Usar modo Free');
      expect(boton, findsOneWidget);
      expect(player.enModoFallback, isFalse);
      expect(paradas, 0);
      player.aplicarPerfilSpotify(const {'product': 'premium'});
      await tester.pump();
      expect(boton, findsNothing);
      player.aplicarPerfilSpotify(const {});
      await tester.pump();
      final pendiente = player.resolveDevice();
      await tester.tap(boton);
      api.respuesta.completeError(ApiException(403, 'HTTP 403'));
      await tester.pump();
      expect(await pendiente, isFalse);
      expect(player.lastError, isNull);
      expect(player.enModoFallback, isTrue);
      expect(paradas, 1);
      expect(boton, findsNothing);
      expect(find.textContaining('HTTP 403'), findsNothing);
    });

    testWidgets('YouTube abre el acceso externo solo bajo petición', (tester) async {
      await tester.binding.setSurfaceSize(const Size(820, 560));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final config = _ConfigTest();
      final api = SpotifyApi(SpotifyAuth(config));
      final backend = _DummyFallbackBackend()
        ..accesoYouTube = AccesoYouTube.inicioSesion;
      final player = PlayerController(api, config, fallbackBackend: backend)
        ..aplicarPerfilSpotify(const {'product': 'free'})
        ..avisoModoFallback = 'Cambio a Free'
        ..aplicarEstadoFallback(
          track: const Track(
            id: 'id-privado',
            uri: 'spotify:track:id-privado',
            name: 'Luz & mar #1',
            artists: 'Índigo + Sol',
            album: 'Disco',
            artSmall: '',
            artMedium: '',
            durationMs: 180000,
            isLocal: false,
          ),
          isPlaying: false,
        );
      addTearDown(player.dispose);
      final librespot = LibrespotManager(config);
      addTearDown(librespot.dispose);

      const canal = MethodChannel('plugins.flutter.io/url_launcher');
      final mensajero = tester.binding.defaultBinaryMessenger;
      final aperturas = <Uri>[];
      mensajero.setMockMethodCallHandler(canal, (llamada) async {
        expect(llamada.method, 'launch');
        final args = llamada.arguments as Map;
        expect(args['useWebView'], isFalse);
        aperturas.add(Uri.parse(args['url'] as String));
        return aperturas.length == 1;
      });
      addTearDown(() => mensajero.setMockMethodCallHandler(canal, null));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          bottomNavigationBar: NowPlayingBar(player: player, librespot: librespot),
        ),
      ));

      expect(tester.takeException(), isNull);
      expect(find.textContaining('solo se usa en el navegador'), findsOneWidget);
      expect(find.textContaining('bot'), findsNothing);
      expect(aperturas, isEmpty);
      final boton = find.text('Iniciar sesión en YouTube');
      await tester.tap(boton);
      await tester.pump();
      final enlace = aperturas.single;
      expect(enlace.origin, 'https://www.youtube.com');
      expect(enlace.path, '/signin');
      final destino = Uri.parse(enlace.queryParameters['next']!);
      expect(destino.path, '/results');
      expect(destino.queryParameters, {'search_query': 'Luz & mar #1 Índigo + Sol'});
      expect(enlace.toString(), isNot(contains('id-privado')));
      expect(player.state.isPlaying, isFalse);

      await tester.tap(boton);
      await tester.pump();
      expect(find.textContaining('No se pudo abrir el navegador'), findsOneWidget);

      // Con la ventana de NeoFy disponible, el acceso no sale de la app.
      backend.youtubeEnLaApp = true;
      player.aplicarEstadoFallback(isPlaying: false);
      await tester.pump();
      await tester.tap(boton);
      await tester.pump();
      expect(backend.aperturasYouTube, 1);
      expect(aperturas, hasLength(2));
      expect(find.textContaining('navegador'), findsOneWidget);

      backend.accesoYouTube = null;
      player.aplicarEstadoFallback(isPlaying: false);
      await tester.pump();
      expect(boton, findsNothing);
      expect(find.text('Cambio a Free'), findsOneWidget);
    });

    testWidgets(
        'NowPlayingBar oculta error rojo de librespot en cuentas Free aunque librespot haya fallado antes',
        (tester) async {
      final config = _ConfigTest();
      final mock = MockClient((_) async => http.Response('', 204));
      final auth = SpotifyAuth(
        config,
        cliente: mock,
        webMetadata: SpotifyWebMetadata(disableRemoteRefresh: true),
      );
      final api = SpotifyApi(auth, cliente: mock);
      final player = PlayerController(api, config);
      addTearDown(player.dispose);
      player.aplicarPerfilSpotify(const {'product': 'free'});
      final librespot = LibrespotManager(config);
      addTearDown(librespot.dispose);
      final likes = LikedStore(api: api, auth: auth, onReauth: () async {});
      addTearDown(likes.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NowPlayingBar(
              player: player,
              likes: likes,
              librespot: librespot,
              onAbrirArtista: (_) {},
              onAbrirAlbumDePista: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.textContaining('librespot no arranca'), findsNothing);
      expect(find.textContaining('Buscando el reproductor local'), findsNothing);
    });
  });
}

class _ConnectPendiente extends SpotifyApi {
  _ConnectPendiente(super.auth);

  final respuesta = Completer<List<Device>>();

  @override
  Future<List<Device>> devices() => respuesta.future;
}

class _SinSesionConnect extends LibrespotManager {
  _SinSesionConnect(super.config);

  @override
  bool get hasCredentials => false;
}

class _DummyFallbackBackend implements PlaybackBackend {
  @override
  AccesoYouTube? accesoYouTube;

  @override
  bool youtubeEnLaApp = false;

  int aperturasYouTube = 0;

  @override
  Future<void> olvidarSesionYouTube() async {}

  @override
  Future<bool> abrirYouTube({bool iniciarSesion = false}) async {
    aperturasYouTube++;
    return true;
  }

  @override
  PlaybackMode get modo => PlaybackMode.fallback;

  @override
  List<Track> get upNextTracks => const [];

  @override
  int get diferenciaDuracionMs => 0;

  @override
  void limpiarColaManual() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _FakeWebviewRegresion implements Webview {
  _FakeWebviewRegresion({
    required this.onGetCookies,
    this.simularSoloHeaderBearer = false,
    this.bearerFalso = '',
    this.secuenciaActiveFetch = const [],
  });

  final Future<List<Never>> Function() onGetCookies;
  final bool simularSoloHeaderBearer;
  final String bearerFalso;
  final List<({int status, String body})> secuenciaActiveFetch;

  final _closeCompleter = Completer<void>();
  bool cerrada = false;
  int activeFetchCalls = 0;
  int? _activeStatus;
  String _activeBody = '';

  @override
  Future<void> get onClose => _closeCompleter.future;

  @override
  ValueListenable<bool> get isNavigating => ValueNotifier<bool>(false);

  @override
  void addScriptToExecuteOnDocumentCreated(String javaScript) {}

  @override
  void launch(String url, {bool triggerOnUrlRequestEvent = true}) {}

  @override
  void close() {
    if (cerrada) return;
    cerrada = true;
    if (!_closeCompleter.isCompleted) {
      _closeCompleter.complete();
    }
  }

  @override
  Future<List<Never>> getAllCookies() => onGetCookies();

  @override
  Future<String?> evaluateJavaScript(String javaScript) async {
    if (javaScript.contains('__neofyFetchToken(')) {
      activeFetchCalls++;
      if (secuenciaActiveFetch.isNotEmpty) {
        final idx = (activeFetchCalls - 1).clamp(0, secuenciaActiveFetch.length - 1);
        final item = secuenciaActiveFetch[idx];
        _activeStatus = item.status;
        _activeBody = item.body;
      } else if (!simularSoloHeaderBearer) {
        _activeStatus = 200;
        _activeBody = jsonEncode({
          'accessToken': 'tok_inpage_webview2_ok',
          'accessTokenExpirationTimestampMs': DateTime.now()
              .add(const Duration(hours: 1))
              .millisecondsSinceEpoch,
          'clientId': SpotifyWebMetadata.defaultClientId,
          'isAnonymous': false,
        });
      }
      return 'null';
    }
    if (javaScript.contains('activeTokStatus')) {
      return jsonEncode(
        jsonEncode({
          'host': 'open.spotify.com',
          'href': 'https://open.spotify.com/',
          'session': '',
          'appServerConfig': '',
          'fetched': '',
          'clientToken': '',
          'headerBearer': simularSoloHeaderBearer ? bearerFalso : '',
          'headerAppVersion': '',
          'activeTokPending': false,
          'activeTokStatus': _activeStatus,
          'activeTokBody': _activeBody,
        }),
      );
    }
    return 'null';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Future<void> _borrarDirTempSinFallo(Directory d) async {
  for (var i = 0; i < 4; i++) {
    if (!await d.exists()) return;
    try {
      await d.delete(recursive: true);
      return;
    } on FileSystemException {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }
}
