import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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
import 'package:neofy/core/player_state.dart';
import 'package:neofy/core/resource_monitor.dart';
import 'package:neofy/core/settings.dart';
import 'package:neofy/core/spotify_api.dart';
import 'package:neofy/core/tema_store.dart';
import 'package:neofy/core/updater.dart';
import 'package:neofy/ui/home_screen.dart';
import 'package:neofy/ui/shell.dart';
import 'package:path/path.dart' as p;

class _ConfigPrueba extends AppConfig {
  _ConfigPrueba({super.tema = kIdTemaExperimental})
      : super(clientId: '0123456789abcdef0123456789abcdef');

  @override
  Future<void> save() async {}
}

class _AuthConPermiso extends SpotifyAuth {
  _AuthConPermiso(super.config);

  @override
  bool hasScope(String scope) => true;

  @override
  Future<String> accessToken() async => 'token-valido';
}

const _pista = Track(
  id: 't1',
  uri: 'spotify:track:t1',
  name: 'Pista de arranque',
  artists: 'Artista Prueba',
  album: 'Álbum Prueba',
  artSmall: null,
  artMedium: null,
  durationMs: 180000,
  isLocal: false,
);

const _artista = Artist(
  id: 'a1',
  uri: 'spotify:artist:a1',
  name: 'Artista Prueba',
  art: null,
);

class _ApiHomeControlada extends SpotifyApi {
  _ApiHomeControlada(super.auth);

  bool fallarTodo = false;
  bool fallarTopTracks = false;
  int llamadasRecientes = 0;
  int llamadasTopTracks = 0;

  @override
  Future<ApiPage<Playlist>> myPlaylists({
    int limit = 50,
    int offset = 0,
  }) async =>
      const ApiPage.empty();

  @override
  Future<ApiPage<Album>> myAlbums({
    int limit = 50,
    int offset = 0,
  }) async =>
      const ApiPage.empty();

  @override
  Future<List<Track>> queue() async => const [];

  @override
  Future<List<Track>> recentlyPlayed({int limit = 20}) async {
    llamadasRecientes++;
    if (fallarTodo) {
      throw ApiException(
        503,
        'Spotify no está disponible temporalmente (HTTP 503)',
      );
    }
    return const [_pista];
  }

  @override
  Future<List<Track>> topTracks({
    String timeRange = 'short_term',
    int limit = 20,
  }) async {
    llamadasTopTracks++;
    if (fallarTodo || fallarTopTracks) {
      throw ApiException(
        503,
        'Spotify no está disponible temporalmente (HTTP 503)',
      );
    }
    return const [_pista];
  }

  @override
  Future<List<Artist>> topArtists({
    String timeRange = 'short_term',
    int limit = 20,
  }) async {
    if (fallarTodo) {
      throw ApiException(
        503,
        'Spotify no está disponible temporalmente (HTTP 503)',
      );
    }
    return const [_artista];
  }

  @override
  Future<List<Album>> newReleases({int limit = 20}) async => const [];

  @override
  Future<List<Track>> artistTopTracks(
    String id, {
    int discosDeRespaldo = 6,
  }) async =>
      const [];
}

Future<void> _noop() async {}

Future<SpotifyAuth> _crearAuthConSesion(
  Directory dir, {
  required http.Client cliente,
  List<Duration>? esperas,
}) async {
  await File(p.join(dir.path, 'tokens.json')).writeAsString(
    jsonEncode({
      'refresh_token': 'refresh-inicial',
      'scope': kScopes.join(' '),
    }),
  );
  final auth = SpotifyAuth(
    _ConfigPrueba(),
    directorio: dir,
    cliente: cliente,
    esperar: (d) async => esperas?.add(d),
  );
  await auth.loadStored();
  return auth;
}

void main() {
  test(
    'SpotifyAuth agrupa renovaciones concurrentes al arranque y reintenta un 503 transitorio',
    () async {
      final dir = Directory.systemTemp.createTempSync('neofy_auth_503_');
      addTearDown(() => dir.deleteSync(recursive: true));

      var peticionesToken = 0;
      final esperas = <Duration>[];
      final cliente = MockClient((req) async {
        expect(req.url.toString(), 'https://accounts.spotify.com/api/token');
        peticionesToken++;
        if (peticionesToken == 1) {
          return http.Response('Service Unavailable', 503);
        }
        return http.Response(
          jsonEncode({
            'access_token': 'nuevo-token',
            'expires_in': 3600,
            'refresh_token': 'refresh-rotado',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final auth = await _crearAuthConSesion(
        dir,
        cliente: cliente,
        esperas: esperas,
      );
      addTearDown(auth.close);

      final tokens = await Future.wait([
        for (var i = 0; i < 6; i++) auth.accessToken(),
      ]);

      expect(tokens, List.filled(6, 'nuevo-token'));
      expect(peticionesToken, 2);
      expect(esperas, hasLength(1));
    },
  );

  test(
    'SpotifyAuth forceRefresh coalesce ante 401 simultáneos sin repetir peticiones',
    () async {
      final dir = Directory.systemTemp.createTempSync('neofy_auth_401_');
      addTearDown(() => dir.deleteSync(recursive: true));

      var refrescos = 0;
      final gate = Completer<void>();
      final cliente = MockClient((req) async {
        refrescos++;
        if (refrescos == 1) {
          return http.Response(
            jsonEncode({'access_token': 'token-1', 'expires_in': 3600}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        await gate.future;
        return http.Response(
          jsonEncode({'access_token': 'token-2', 'expires_in': 3600}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final auth = await _crearAuthConSesion(dir, cliente: cliente);
      addTearDown(auth.close);

      expect(await auth.accessToken(), 'token-1');

      final f1 = auth.forceRefresh(tokenFallido: 'token-1');
      final f2 = auth.forceRefresh(tokenFallido: 'token-1');
      gate.complete();
      await Future.wait([f1, f2]);
      await auth.forceRefresh(tokenFallido: 'token-1');

      expect(refrescos, 2);
      expect(await auth.accessToken(), 'token-2');
    },
  );

  test(
    'SpotifyAuth cierra sesión en 400 sin reintentar',
    () async {
      final dir = Directory.systemTemp.createTempSync('neofy_auth_400_');
      addTearDown(() => dir.deleteSync(recursive: true));

      var peticiones = 0;
      final cliente = MockClient((_) async {
        peticiones++;
        return http.Response('{"error":"invalid_grant"}', 400);
      });

      final auth = await _crearAuthConSesion(dir, cliente: cliente);
      addTearDown(auth.close);

      await expectLater(auth.accessToken(), throwsA(isA<AuthException>()));
      expect(peticiones, 1);
      expect(auth.isLoggedIn, isFalse);
    },
  );

  test(
    'SpotifyApi reintenta GET ante 503 transitorios y no reintenta POST',
    () async {
      final esperas = <Duration>[];
      var intentosGet = 0;
      var intentosPost = 0;

      final cliente = MockClient((req) async {
        if (req.method == 'GET') {
          intentosGet++;
          if (intentosGet <= 2) {
            return http.Response('<html>503</html>', 503);
          }
          return http.Response(
            jsonEncode({'items': []}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        intentosPost++;
        return http.Response('Service Unavailable', 503);
      });

      final auth = _AuthConPermiso(_ConfigPrueba());
      final api = SpotifyApi(
        auth,
        cliente: cliente,
        esperar: (d) async => esperas.add(d),
      );
      addTearDown(api.close);

      final lista = await api.recentlyPlayed(limit: 10);
      expect(lista, isEmpty);
      expect(intentosGet, 3);
      expect(esperas, hasLength(2));

      await expectLater(
        api.addToQueue('spotify:track:1'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.status, 'status', 503)
              .having((e) => e.message, 'message', contains('503')),
        ),
      );
      expect(intentosPost, 1);
    },
  );

  test(
    'HomeStore conserva contenido útil ante fallo parcial y completa al recargar',
    () async {
      final auth = _AuthConPermiso(_ConfigPrueba());
      final api = _ApiHomeControlada(auth)..fallarTopTracks = true;
      final home = HomeStore(api: api, auth: auth);
      addTearDown(home.dispose);

      await home.cargar();
      expect(home.error, isNull);
      expect(home.cargado, isTrue);
      expect(home.cargaIncompleta, isTrue);
      expect(home.recientes, hasLength(1));
      expect(home.masEscuchadas, isEmpty);

      api.fallarTopTracks = false;
      await home.cargar();
      expect(home.error, isNull);
      expect(home.cargaIncompleta, isFalse);
      expect(home.masEscuchadas, hasLength(1));
    },
  );

  testWidgets(
    'HomeScreen muestra botón Reintentar ante error total y recupera la vista',
    (t) async {
      for (final temaId in const [kIdTemaExperimental, kIdTemaNocturno]) {
        final config = _ConfigPrueba(tema: temaId);
        final auth = _AuthConPermiso(config);
        final api = _ApiHomeControlada(auth)..fallarTodo = true;
        final temas = TemaStore(config);
        final player = PlayerController(api, config);
        final dir = Directory.systemTemp.createTempSync('neofy_home_retry_');
        final likes = LikedStore(api: api, auth: auth, directorio: dir);
        final home = HomeStore(api: api, auth: auth);

        try {
          await t.pumpWidget(
            MaterialApp(
              theme: temas.themeDataOscuro,
              home: Scaffold(
                body: HomeScreen(
                  home: home,
                  player: player,
                  likes: likes,
                  onReauth: _noop,
                  onAbrirArtista: (_) {},
                ),
              ),
            ),
          );
          await t.pumpAndSettle();

          expect(find.textContaining('503'), findsOneWidget);
          expect(find.text('Reintentar'), findsOneWidget);

          api.fallarTodo = false;
          await t.tap(find.text('Reintentar'));
          await t.pumpAndSettle();

          expect(home.error, isNull);
          expect(find.text('Pista de arranque'), findsWidgets);
        } finally {
          await t.pumpWidget(const SizedBox.shrink());
          temas.dispose();
          player.dispose();
          likes.dispose();
          home.dispose();
          dir.deleteSync(recursive: true);
        }
      }
    },
  );

  testWidgets(
    'Pulsar el botón de Inicio (la casa) recarga si la portada quedó en error',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1280, 760));
      addTearDown(() => t.binding.setSurfaceSize(null));

      final config = _ConfigPrueba();
      final auth = _AuthConPermiso(config);
      final api = _ApiHomeControlada(auth)..fallarTodo = true;
      final player = PlayerController(api, config)
        ..premiumChecked = true
        ..isPremium = true
        ..ourDeviceId = 'dev1';
      final temas = TemaStore(config);
      final settings = Settings(config);
      final dir = Directory.systemTemp.createTempSync('neofy_shell_home_');
      final likes = LikedStore(api: api, auth: auth, directorio: dir);
      final followed = FollowedPlaylistsStore(
        api: api,
        auth: auth,
        obtenerUserId: () => 'u1',
      );
      final favoritos = ArtistasFavoritosStore(api: api, auth: auth);
      final carpetas = CarpetasStore(directorio: dir);
      final home = HomeStore(api: api, auth: auth);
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
        dir.deleteSync(recursive: true);
      });

      await t.pumpWidget(
        MaterialApp(
          theme: temas.themeDataOscuro,
          home: AppShell(
            api: api,
            auth: auth,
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
            onSalirParaActualizar: _noop,
            onReiniciarAudio: _noop,
            onLogout: _noop,
            onReauth: _noop,
          ),
        ),
      );
      await t.pumpAndSettle();

      expect(find.textContaining('503'), findsOneWidget);

      api.fallarTodo = false;
      await t.tap(find.byTooltip('Inicio'));
      await t.pumpAndSettle();

      expect(home.error, isNull);
      expect(find.text('Pista de arranque'), findsWidgets);

      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(milliseconds: 200));
      playerDisposed = true;
      player.dispose();
    },
  );
}
