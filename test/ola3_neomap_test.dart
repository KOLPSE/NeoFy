import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/artistas_favoritos_store.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/followed_playlists_store.dart';
import 'package:neofy/core/liked_store.dart';
import 'package:neofy/core/metadata_sidecar.dart';
import 'package:neofy/core/models.dart';
import 'package:neofy/core/player_state.dart';
import 'package:neofy/core/spotify_api.dart';
import 'package:neofy/core/temas.dart';
import 'package:neofy/core/temas_incluidos.dart';
import 'package:neofy/core/traducciones_ui.dart';
import 'package:neofy/ui/album_screen.dart';
import 'package:neofy/ui/cabecera_coleccion.dart';
import 'package:neofy/ui/playlist_screen.dart';
import 'package:neofy/ui/podcast_screen.dart';
import 'package:neofy/ui/track_tile.dart';

class _ConfigMemoria extends AppConfig {
  _ConfigMemoria() : super();

  @override
  Future<void> save() async {}
}

class _ApiOla3Stub extends SpotifyApi {
  _ApiOla3Stub(super.auth);

  @override
  Future<ApiPage<PodcastEpisode>> podcastEpisodes(
    String id, {
    int offset = 0,
    int limit = 30,
  }) async => const ApiPage<PodcastEpisode>(
    items: [
      PodcastEpisode(
        track: Track(
          id: 'ep1',
          uri: 'spotify:episode:ep1',
          name: 'Episodio piloto',
          artists: 'Mi Pódcast',
          album: 'Mi Pódcast',
          artSmall: null,
          artMedium: null,
          durationMs: 1800000,
          isLocal: false,
        ),
        description: 'Descripción de prueba del episodio.',
        releaseDate: '2026-12-01',
        playable: true,
      ),
    ],
    hasMore: false,
    rawCount: 1,
  );

  @override
  Future<Podcast?> podcast(String id) async => null;

  @override
  Future<ApiPage<Track>> playlistItems(
    String id, {
    int offset = 0,
    int limit = 100,
  }) async => const ApiPage<Track>(
    items: [_pistaExplicita],
    hasMore: false,
    rawCount: 1,
  );

  @override
  Future<List<Track>> albumTracks(String id) async => const [_pistaExplicita];

  @override
  Future<bool> isAlbumSaved(String id) async => false;
}

const _pistaExplicita = Track(
  id: 'tr_exp',
  uri: 'spotify:track:tr_exp',
  name: 'Pista Explícita',
  artists: 'Artista Test',
  album: 'Disco Test',
  artSmall: null,
  artMedium: null,
  durationMs: 210000,
  isLocal: false,
  explicit: true,
);

const _pistaLimpia = Track(
  id: 'tr_clean',
  uri: 'spotify:track:tr_clean',
  name: 'Pista Limpia',
  artists: 'Artista Test',
  album: 'Disco Test',
  artSmall: null,
  artMedium: null,
  durationMs: 200000,
  isLocal: false,
  explicit: false,
);

void main() {
  group('crd_17b00ced30802803 · Tipografía Figtree en Experimental', () {
    test('Experimental usa Figtree; Nocturno y Claro no la alteran', () {
      expect(temaNeoFyExperimental.tipografia.familia, 'Figtree');
      final temaExp = construirThemeData(temaNeoFyExperimental);
      expect(temaExp.textTheme.bodyMedium?.fontFamily, 'Figtree');

      final temaNoc = construirThemeData(temaNeoFyNocturno);
      final temaCla = construirThemeData(temaNeoFyClaro);
      expect(temaNoc.textTheme.bodyMedium?.fontFamily, isNot('Figtree'));
      expect(temaCla.textTheme.bodyMedium?.fontFamily, isNot('Figtree'));
    });
  });

  group('crd_5dacabd55f1cbaf4 · Anillo de foco teclado 2 px blanco', () {
    testWidgets('muestra borde blanco 2 px solo en foco por teclado', (t) async {
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );

      final temaExp = construirThemeData(temaNeoFyExperimental);
      final bordeFoco = temaExp.filledButtonTheme.style?.side?.resolve({
        WidgetState.focused,
      });
      expect(bordeFoco, const BorderSide(color: Colors.white, width: 2));

      final sinFoco = temaExp.filledButtonTheme.style?.side?.resolve({});
      expect(sinFoco, isNull);

      final temaNoc = construirThemeData(temaNeoFyNocturno);
      expect(
        temaNoc.filledButtonTheme.style?.side?.resolve({WidgetState.focused}),
        isNull,
      );
    });
  });

  group('crd_05d10b57c3f76ce5 · Pódcast con cabecera grande y play circular', () {
    testWidgets('reutiliza CabeceraColeccion y muestra play circular por episodio', (t) async {
      final config = _ConfigMemoria();
      final auth = SpotifyAuth(config);
      final api = _ApiOla3Stub(auth);
      final player = PlayerController(api, config);
      addTearDown(player.dispose);

      await t.pumpWidget(
        MaterialApp(
          theme: construirThemeData(temaNeoFyExperimental),
          home: Scaffold(
            body: PodcastScreen(
              podcast: const Podcast(
                id: 'pod1',
                name: 'Charlas Tech',
                publisher: 'Neo Studio',
                description: 'Episodios semanales.',
                art: null,
              ),
              api: api,
              player: player,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      expect(find.byType(CabeceraColeccion), findsOneWidget);
      expect(
        find.byKey(const ValueKey('play-episodio-spotify:episode:ep1')),
        findsOneWidget,
      );
    });
  });

  group('crd_a5e3306f3acb4549 · Fila activa sin fondo verde y menú … en playlist', () {
    testWidgets('TrackTile activo no pinta fondo verde en Experimental', (t) async {
      await t.pumpWidget(
        MaterialApp(
          theme: construirThemeData(temaNeoFyExperimental),
          home: Scaffold(
            body: SizedBox(
              width: 800,
              child: TrackTile(
                track: _pistaLimpia,
                leadingNumber: 1,
                isCurrent: true,
                isPlaying: true,
                actions: const TrackActions(),
              ),
            ),
          ),
        ),
      );
      await t.pump();

      final material = t.widget<Material>(
        find
            .ancestor(
              of: find.text('Pista Limpia'),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(material.color, Colors.transparent);
      final titulo = t.widget<Text>(find.text('Pista Limpia'));
      expect(
        titulo.style?.color,
        construirThemeData(temaNeoFyExperimental).colorScheme.primary,
      );
    });

    testWidgets('PlaylistScreen incluye menú … en la cabecera Experimental', (t) async {
      final config = _ConfigMemoria();
      final auth = SpotifyAuth(config);
      final api = _ApiOla3Stub(auth);
      final player = PlayerController(api, config);
      final likes = LikedStore(api: api, auth: auth, onReauth: () async {});
      final followed = FollowedPlaylistsStore(
        api: api,
        auth: auth,
        onReauth: () async {},
        obtenerUserId: () => 'u1',
      );
      final sidecar = MetadataSidecar(
        localeEfectivo: () => 'es_ES',
        puedeArrancar: () => false,
      );
      addTearDown(sidecar.dispose);

      await t.pumpWidget(
        MaterialApp(
          theme: construirThemeData(temaNeoFyExperimental),
          home: Scaffold(
            body: PlaylistScreen(
              api: api,
              player: player,
              sidecar: sidecar,
              likes: likes,
              followed: followed,
              playlist: const Playlist(
                id: 'pl1',
                uri: 'spotify:playlist:pl1',
                name: 'Lista Test',
                art: null,
                owner: 'Yo',
                ownerId: 'u1',
                trackCount: 1,
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      expect(find.byKey(const ValueKey('menu-cabecera-playlist')), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      likes.dispose();
      player.dispose();
      await t.pump(const Duration(seconds: 2));
    });
  });

  group('crd_4d8ffb9253381483 · Insignia E, pie de álbum y tooltip inglés', () {
    testWidgets('TrackTile muestra insignia E solo en pistas explícitas', (t) async {
      await t.pumpWidget(
        MaterialApp(
          theme: construirThemeData(temaNeoFyExperimental),
          home: Scaffold(
            body: Column(
              children: const [
                TrackTile(track: _pistaExplicita, actions: TrackActions()),
                TrackTile(track: _pistaLimpia, actions: TrackActions()),
              ],
            ),
          ),
        ),
      );
      await t.pump();

      expect(find.byKey(const ValueKey('insignia-explicito')), findsOneWidget);
    });

    testWidgets('AlbumScreen muestra pie de álbum con fecha y copyright', (t) async {
      final config = _ConfigMemoria();
      final auth = SpotifyAuth(config);
      final api = _ApiOla3Stub(auth);
      final player = PlayerController(api, config);
      final likes = LikedStore(api: api, auth: auth, onReauth: () async {});
      final favoritos = ArtistasFavoritosStore(api: api, auth: auth);

      await t.pumpWidget(
        MaterialApp(
          theme: construirThemeData(temaNeoFyExperimental),
          home: Scaffold(
            body: AlbumScreen(
              album: const Album(
                id: 'alb1',
                uri: 'spotify:album:alb1',
                name: 'Disco Test',
                artists: 'Artista Test',
                art: null,
                releaseDate: '2026-11-15',
                copyrights: ['© 2026 Neo Records'],
                totalTracks: 1,
              ),
              api: api,
              player: player,
              likes: likes,
              favoritos: favoritos,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      expect(find.byKey(const ValueKey('pie-album-experimental')), findsOneWidget);
      expect(find.text('© 2026 Neo Records'), findsOneWidget);

      await t.pumpWidget(const SizedBox.shrink());
      likes.dispose();
      player.dispose();
      await t.pump(const Duration(seconds: 2));
    });

    test('tooltip Mostrar todo está traducido en inglés', () {
      expect(buscarTraduccionUiFijada('en', 'Mostrar todo'), 'Show all');
    });
  });
}
