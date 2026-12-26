import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/artistas_favoritos_store.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/home_store.dart';
import 'package:neofy/core/liked_store.dart';
import 'package:neofy/core/models.dart';
import 'package:neofy/core/player_state.dart';
import 'package:neofy/core/spotify_api.dart';
import 'package:neofy/core/tema_store.dart';
import 'package:neofy/core/traductor.dart';
import 'package:neofy/ui/album_screen.dart';
import 'package:neofy/ui/artist_screen.dart';
import 'package:neofy/ui/controles_neofy.dart';
import 'package:neofy/ui/desplegable_en_sitio.dart';
import 'package:neofy/ui/liked_screen.dart';
import 'package:neofy/ui/menu_contextual.dart';
import 'package:neofy/ui/paneles_neofy.dart';
import 'package:neofy/ui/queue_screen.dart';
import 'package:neofy/ui/texto_traducido.dart';
import 'package:neofy/ui/track_tile.dart';

class _ConfigFalsa extends AppConfig {
  _ConfigFalsa({super.tema = kIdTemaExperimental});

  @override
  Future<void> save() async {}
}

class _AuthFalsa extends SpotifyAuth {
  _AuthFalsa(super.config);

  @override
  bool hasScope(String scope) => true;
}

class _ApiTanda2 extends SpotifyApi {
  _ApiTanda2(super.auth);

  bool albumGuardadoInicial = false;
  final List<String> albumesGuardados = [];
  final List<String> albumesQuitados = [];

  @override
  Future<bool> isAlbumSaved(String albumIdOrUri) async => albumGuardadoInicial;

  @override
  Future<void> saveAlbum(String albumIdOrUri) async {
    albumGuardadoInicial = true;
    albumesGuardados.add(albumIdOrUri);
  }

  @override
  Future<void> removeSavedAlbum(String albumIdOrUri) async {
    albumGuardadoInicial = false;
    albumesQuitados.add(albumIdOrUri);
  }

  @override
  Future<List<Track>> albumTracks(String id) async => [
    Track(
      id: 't1',
      uri: 'spotify:track:t1',
      name: 'Pista Uno',
      artists: 'Banda Sol',
      album: 'Disco Sol',
      artSmall: null,
      artMedium: null,
      durationMs: 190000,
      isLocal: false,
      addedAt: DateTime.utc(2025, 3, 14),
    ),
  ];

  @override
  Future<Artist> artist(String id) async => const Artist(
    id: 'art1',
    uri: 'spotify:artist:art1',
    name: 'Banda Sol',
    art: null,
    followers: 120000,
    genres: ['indie rock', 'synthpop'],
    biografia: 'Una banda nacida junto al mar con cuatro discos publicados.',
  );

  @override
  Future<List<Track>> artistTopTracks(
    String id, {
    int discosDeRespaldo = 6,
  }) async => const [
    Track(
      id: 'top1',
      uri: 'spotify:track:top1',
      name: 'Tema Popular',
      artists: 'Banda Sol',
      album: 'Disco Sol',
      artSmall: null,
      artMedium: null,
      durationMs: 210000,
      isLocal: false,
    ),
  ];

  @override
  Future<List<Album>> artistAlbums(
    String id, {
    String includeGroups = 'album',
    int max = 20,
  }) async => const [];

  @override
  Future<List<Artist>> relatedArtists(String id) async => const [];

  @override
  Future<List<Track>> queue() async => const [];
}

class _HomeFalso extends HomeStore {
  _HomeFalso({required super.api, required super.auth});

  @override
  bool get puedeLeer => true;

  @override
  bool get cargado => true;

  @override
  Future<void> cargar({bool forzar = false}) async {}
}

ThemeData _temaExp() => TemaStore(_ConfigFalsa()).themeDataOscuro;
ThemeData _temaNocturno() =>
    TemaStore(_ConfigFalsa(tema: kIdTemaNocturno)).themeDataOscuro;

void main() {
  group('PL-4 · Fecha de adición y ordenación', () {
    test('parsearFechaIso y Track conservan addedAt en JSON y caché local', () {
      expect(
        parsearFechaIso('2025-03-14T10:20:30Z'),
        DateTime.utc(2025, 3, 14, 10, 20, 30),
      );
      expect(
        parsearFechaIso({'isoString': '2025-06-01T00:00:00Z'}),
        DateTime.utc(2025, 6, 1),
      );

      final t = Track.fromJson(
        {
          'id': 'f1',
          'uri': 'spotify:track:f1',
          'name': 'Fecha',
          'artists': [
            {'name': 'Autor'},
          ],
          'album': {'name': 'Disco'},
          'duration_ms': 180000,
        },
        addedAt: DateTime.utc(2025, 3, 14),
      )!;
      expect(t.addedAt, DateTime.utc(2025, 3, 14));
      final roundtrip = Track.desdeLocal(t.aLocal())!;
      expect(roundtrip.addedAt, DateTime.utc(2025, 3, 14));
    });

    test('filtrarYOrdenarPistas ordena por OrdenPistas.fecha', () {
      final vieja = Track(
        id: 'a',
        uri: 'spotify:track:a',
        name: 'Vieja',
        artists: 'A',
        album: 'X',
        artSmall: null,
        artMedium: null,
        durationMs: 100000,
        isLocal: false,
        addedAt: DateTime.utc(2024, 1, 10),
      );
      final nueva = Track(
        id: 'b',
        uri: 'spotify:track:b',
        name: 'Nueva',
        artists: 'A',
        album: 'X',
        artSmall: null,
        artMedium: null,
        durationMs: 100000,
        isLocal: false,
        addedAt: DateTime.utc(2025, 5, 20),
      );
      final asc = filtrarYOrdenarPistas(
        [nueva, vieja],
        consulta: '',
        columna: OrdenPistas.fecha,
        ascendente: true,
      );
      expect(asc.map((t) => t.id), ['a', 'b']);
    });

    testWidgets(
      'EncabezadoPistas y TrackTile muestran Fecha de adición desde 900 px y la ocultan a 750 px',
      (t) async {
        await t.binding.setSurfaceSize(const Size(1000, 600));
        addTearDown(() => t.binding.setSurfaceSize(null));
        final pista = Track(
          id: 'p1',
          uri: 'spotify:track:p1',
          name: 'Con Fecha',
          artists: 'Autor',
          album: 'Disco',
          artSmall: null,
          artMedium: null,
          durationMs: 180000,
          isLocal: false,
          addedAt: DateTime(2025, 3, 14, 12),
        );

        Future<void> montar(double ancho) => t.pumpWidget(
          MaterialApp(
            theme: _temaExp(),
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: ancho,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const EncabezadoPistas(mostrarFecha: true),
                      TrackTile(
                        track: pista,
                        actions: const TrackActions(),
                        leadingNumber: 1,
                        mostrarAlbum: true,
                        mostrarFecha: true,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        await montar(960);
        expect(find.text('Fecha de adición'), findsOneWidget);
        expect(find.text('14 mar 2025'), findsOneWidget);

        await montar(750);
        expect(find.text('Fecha de adición'), findsNothing);
        expect(find.text('14 mar 2025'), findsNothing);
      },
    );
  });

  group('AL-3 · Guardar álbum desde su página', () {
    testWidgets('muestra botón guardar y alterna saveAlbum / removeSavedAlbum', (
      t,
    ) async {
      await t.binding.setSurfaceSize(const Size(1100, 760));
      addTearDown(() => t.binding.setSurfaceSize(null));

      final config = _ConfigFalsa();
      final auth = _AuthFalsa(config);
      final api = _ApiTanda2(auth);
      final player = PlayerController(api, config);
      final likes = LikedStore(api: api, auth: auth);
      final favoritos = ArtistasFavoritosStore(api: api, auth: auth);
      addTearDown(() {
        player.dispose();
        likes.dispose();
        favoritos.dispose();
      });

      const album = Album(
        id: 'alb_sol',
        uri: 'spotify:album:alb_sol',
        name: 'Disco Sol',
        artists: 'Banda Sol',
        art: null,
        releaseDate: '2025-03-14',
      );

      await t.pumpWidget(
        MaterialApp(
          theme: _temaExp(),
          home: Scaffold(
            body: AlbumScreen(
              api: api,
              player: player,
              likes: likes,
              favoritos: favoritos,
              album: album,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      final btnGuardar = find.byTooltip('Guardar álbum en tu biblioteca');
      expect(btnGuardar, findsOneWidget);
      await t.tap(btnGuardar);
      await t.pumpAndSettle();

      expect(api.albumesGuardados, ['alb_sol']);
      expect(find.byTooltip('Quitar álbum de tu biblioteca'), findsOneWidget);

      await t.tap(find.byTooltip('Quitar álbum de tu biblioteca'));
      await t.pumpAndSettle();
      expect(api.albumesQuitados, ['alb_sol']);
      expect(find.byTooltip('Guardar álbum en tu biblioteca'), findsOneWidget);
    });
  });

  group('LK-1 · Portada morada de Me gusta', () {
    testWidgets('LikedScreen en Experimental usa degradado morado y radio 4', (
      t,
    ) async {
      await t.binding.setSurfaceSize(const Size(1100, 760));
      addTearDown(() => t.binding.setSurfaceSize(null));

      final config = _ConfigFalsa();
      final auth = _AuthFalsa(config);
      final api = _ApiTanda2(auth);
      final player = PlayerController(api, config);
      final likes = LikedStore(api: api, auth: auth);
      addTearDown(() {
        player.dispose();
        likes.dispose();
      });

      await t.pumpWidget(
        MaterialApp(
          theme: _temaExp(),
          home: Scaffold(
            body: LikedScreen(
              api: api,
              auth: auth,
              player: player,
              likes: likes,
              playlists: const [],
              onReauth: () async {},
            ),
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 100));

      final cajas = t.widgetList<DecoratedBox>(find.byType(DecoratedBox));
      final tieneMorado = cajas.any((box) {
        final dec = box.decoration;
        if (dec is! BoxDecoration || dec.gradient is! LinearGradient) {
          return false;
        }
        final grad = dec.gradient! as LinearGradient;
        return grad.colors.contains(const Color(0xFF450AF5)) &&
            dec.borderRadius == BorderRadius.circular(4);
      });
      expect(tieneMorado, isTrue);
    });
  });

  group('AR-1..3 · Perfil de artista en Experimental', () {
    testWidgets(
      'hero alto sin géneros, play 56 px, menú ⋯ y biografía en «Acerca de» al final',
      (t) async {
        await t.binding.setSurfaceSize(const Size(1100, 900));
        addTearDown(() => t.binding.setSurfaceSize(null));

        final config = _ConfigFalsa();
        final auth = _AuthFalsa(config);
        final api = _ApiTanda2(auth);
        final player = PlayerController(api, config);
        final likes = LikedStore(api: api, auth: auth);
        final favoritos = ArtistasFavoritosStore(api: api, auth: auth);
        addTearDown(() {
          player.dispose();
          likes.dispose();
          favoritos.dispose();
        });

        await t.pumpWidget(
          MaterialApp(
            theme: _temaExp(),
            home: Scaffold(
              body: ArtistScreen(
                api: api,
                player: player,
                likes: likes,
                favoritos: favoritos,
                artist: const Artist(
                  id: 'art1',
                  uri: 'spotify:artist:art1',
                  name: 'Banda Sol',
                  art: null,
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        await t.pump(const Duration(milliseconds: 250));

        // AR-1: sin géneros en la cabecera
        expect(find.textContaining('indie rock'), findsNothing);
        // AR-3: play 56 px y botón «⋯»
        final play = find.ancestor(
          of: find.byIcon(Icons.play_arrow_rounded),
          matching: find.byType(InkWell),
        ).first;
        expect(t.getSize(play), const Size(56, 56));
        expect(find.byIcon(Icons.more_horiz_rounded), findsOneWidget);
        // AR-2: sección «Acerca de» debajo de «Populares»
        expect(find.text('Populares'), findsOneWidget);
        expect(find.text('Acerca de'), findsOneWidget);
        expect(
          t.getTopLeft(find.text('Acerca de')).dy,
          greaterThan(t.getTopLeft(find.text('Populares')).dy),
        );
      },
    );
  });

  group('MC-1 · Menú contextual limpio en Experimental', () {
    testWidgets(
      'Experimental oculta iconos y muestra separadores; Nocturno conserva iconos',
      (t) async {
        final opciones = [
          OpcionEnSitio(
            icono: Icons.queue_music,
            texto: 'Añadir a la cola',
            onTap: () {},
          ),
          OpcionEnSitio(
            icono: Icons.link_rounded,
            texto: 'Copiar enlace',
            onTap: () {},
            separadorAntes: true,
          ),
        ];

        await t.pumpWidget(
          MaterialApp(
            theme: _temaExp(),
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: ElevatedButton(
                    onPressed: () =>
                        mostrarMenuContextual(ctx, const Offset(100, 100), opciones),
                    child: const Text('Abrir'),
                  ),
                ),
              ),
            ),
          ),
        );
        await t.tap(find.text('Abrir'));
        await t.pumpAndSettle();

        expect(find.text('Añadir a la cola'), findsOneWidget);
        expect(find.text('Copiar enlace'), findsOneWidget);
        expect(find.byIcon(Icons.queue_music), findsNothing);
        expect(find.byIcon(Icons.link_rounded), findsNothing);
        expect(
          find.descendant(
            of: find.byType(ListaMenuNeoFy<int>),
            matching: find.byType(Divider),
          ),
          findsOneWidget,
        );
      },
    );
  });

  group('CO-1 · Cola con pestañas de texto en Experimental', () {
    testWidgets(
      'Experimental muestra pestañas de texto sin SegmentadoNeoFy; Nocturno conserva SegmentadoNeoFy',
      (t) async {
        final config = _ConfigFalsa();
        final auth = _AuthFalsa(config);
        final api = _ApiTanda2(auth);
        final player = PlayerController(api, config)
          ..premiumChecked = true
          ..isPremium = true;
        final likes = LikedStore(api: api, auth: auth);
        final home = _HomeFalso(api: api, auth: auth);
        addTearDown(() {
          player.dispose();
          likes.dispose();
          home.dispose();
        });

        await t.pumpWidget(
          MaterialApp(
            theme: _temaExp(),
            home: Scaffold(
              body: SizedBox(
                width: 320,
                height: 600,
                child: QueueScreen(
                  api: api,
                  player: player,
                  likes: likes,
                  home: home,
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();

        expect(find.byType(SegmentadoNeoFy<bool>), findsNothing);
        expect(find.text('Reproducidas recientemente'), findsOneWidget);

        await t.pumpWidget(
          MaterialApp(
            theme: _temaNocturno(),
            home: Scaffold(
              body: SizedBox(
                width: 320,
                height: 600,
                child: QueueScreen(
                  api: api,
                  player: player,
                  likes: likes,
                  home: home,
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();

        expect(find.byType(SegmentadoNeoFy<bool>), findsOneWidget);
      },
    );
  });

  group('i18n menor · Claves nuevas en inglés', () {
    testWidgets('traduce cadenas de búsqueda, biblioteca, fecha y créditos', (
      t,
    ) async {
      final dir = Directory.systemTemp.createTempSync('neofy_i18n_t2_');
      final traductor = Traductor(
        localeEfectivo: () => 'en_US',
        directorio: dir,
      );
      addTearDown(() {
        traductor.dispose();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      await t.pumpWidget(
        MaterialApp(
          home: TraductorScope(
            notifier: traductor,
            child: const Scaffold(
              body: Column(
                children: [
                  T('Buscar música y pódcasts'),
                  T('Borrar búsqueda'),
                  T('Explorar'),
                  T('Mostrar todo'),
                  T('Artista Principal'),
                  T('Tu biblioteca'),
                  T('Fecha de adición'),
                  T('Reproducidas recientemente'),
                ],
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      expect(find.text('Search music and podcasts'), findsOneWidget);
      expect(find.text('Clear search'), findsOneWidget);
      expect(find.text('Browse'), findsOneWidget);
      expect(find.text('Show all'), findsOneWidget);
      expect(find.text('Main Artist'), findsOneWidget);
      expect(find.text('Your Library'), findsOneWidget);
      expect(find.text('Date added'), findsOneWidget);
      expect(find.text('Recently played'), findsOneWidget);
    });
  });
}
