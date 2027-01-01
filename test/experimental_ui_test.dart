import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/artistas_favoritos_store.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/carpetas_store.dart';
import 'package:neofy/core/followed_playlists_store.dart';
import 'package:neofy/core/home_store.dart';
import 'package:neofy/core/letras_service.dart';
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
import 'package:neofy/ui/art_image.dart';
import 'package:neofy/ui/atajos.dart';
import 'package:neofy/ui/botones_transporte.dart';
import 'package:neofy/ui/cabecera_coleccion.dart';
import 'package:neofy/ui/fila_biblioteca_spotify.dart';
import 'package:neofy/ui/home_screen.dart';
import 'package:neofy/ui/inicio_reducido.dart';
import 'package:neofy/ui/right_sidebar.dart';
import 'package:neofy/ui/letra_sincronizada.dart';
import 'package:neofy/ui/lyrics_view.dart';
import 'package:neofy/ui/now_playing_bar.dart';
import 'package:neofy/ui/pantalla_completa.dart';
import 'package:neofy/ui/shell.dart';
import 'package:neofy/ui/tira_horizontal.dart';
import 'package:neofy/ui/track_tile.dart';

class _ConfigFalsa extends AppConfig {
  _ConfigFalsa() : super(tema: kIdTemaExperimental);

  @override
  Future<void> save() async {}
}

class _ApiFalsa extends SpotifyApi {
  _ApiFalsa(super.auth, {this.pistasPlaylistPersonalizadas});

  final List<Track>? pistasPlaylistPersonalizadas;
  final List<String> llamadasPlayContext = [];
  final List<String> transferencias = [];
  List<Track> colaPersonalizada = const [];
  final List<String> colaAgregadas = [];
  int? ultimoSeekMs;
  int siguienteCont = 0;
  int anteriorCont = 0;
  int ultimoVolumen = -1;
  int? ultimoOffset;
  String? ultimoOffsetUri;
  final List<({String playlistId, List<String> uris})> agregadasAPlaylist = [];
  final List<String> guardadasLike = [];

  @override
  Future<void> addToPlaylist(String id, List<String> uris) async {
    agregadasAPlaylist.add((playlistId: id, uris: List.of(uris)));
  }

  @override
  Future<void> saveTracks(List<String> uris) async {
    guardadasLike.addAll(uris);
  }

  @override
  Future<ApiPage<Track>> playlistItems(
    String id, {
    int limit = 50,
    int offset = 0,
  }) async {
    if (pistasPlaylistPersonalizadas != null) {
      return ApiPage(
        items: pistasPlaylistPersonalizadas!,
        hasMore: false,
        rawCount: pistasPlaylistPersonalizadas!.length,
      );
    }
    return const ApiPage(
    items: [
      Track(
        id: 'a1',
        uri: 'spotify:track:a1',
        name: 'Alpha Song',
        artists: 'Zebra Artist',
        listaDeArtistas: [
          ArtistaDePista(
            id: 'art_z',
            uri: 'spotify:artist:art_z',
            name: 'Zebra Artist',
          ),
        ],
        album: 'Album Z',
        artSmall: null,
        artMedium: null,
        durationMs: 120000,
        isLocal: false,
      ),
      Track(
        id: 'b2',
        uri: 'spotify:track:b2',
        name: 'Beta Song',
        artists: 'Primer Artista',
        listaDeArtistas: [
          ArtistaDePista(
            id: 'art_1',
            uri: 'spotify:artist:art_1',
            name: 'Primer Artista',
          ),
        ],
        album: 'Album A',
        artSmall: null,
        artMedium: null,
        durationMs: 240000,
        isLocal: false,
      ),
    ],
    hasMore: false,
    rawCount: 2,
  );
  }

  @override
  Future<void> next() async => ++siguienteCont;

  @override
  Future<void> previous() async => ++anteriorCont;

  @override
  Future<void> seek(int positionMs) async => ultimoSeekMs = positionMs;

  @override
  Future<void> setVolume(int percent, {String? deviceId}) async =>
      ultimoVolumen = percent;

  @override
  Future<void> setShuffle(bool on) async {}

  @override
  Future<void> setRepeat(String mode) async {}

  @override
  Future<({String album, String pista})?> contextoDePista(String uri) async =>
      (album: 'spotify:album:alb1', pista: uri);

  @override
  Future<List<Track>> albumTracks(String id) async => const [
    Track(
      id: 'trk1',
      uri: 'spotify:track:trk1',
      name: 'Canción Activa',
      artists: 'Artista Prueba',
      album: 'Álbum Prueba',
      artSmall: null,
      artMedium: null,
      durationMs: 185000,
      isLocal: false,
    ),
  ];

  @override
  Future<List<Device>> devices() async => const [
    Device(
      id: 'dev1',
      name: 'NeoFy',
      isActive: true,
      volumePercent: 60,
    ),
    Device(
      id: 'dev2',
      name: 'Altavoz Salón',
      isActive: false,
      volumePercent: 45,
    ),
  ];

  @override
  Future<void> transfer(String deviceId, {bool play = false}) async {
    transferencias.add(deviceId);
  }

  @override
  Future<ApiPage<Playlist>> myPlaylists({
    int limit = 50,
    int offset = 0,
  }) async => const ApiPage(
    items: [
      Playlist(
        id: 'pl1',
        uri: 'spotify:playlist:pl1',
        name: 'Lista Experimental',
        owner: 'Yo',
        ownerId: 'u1',
        art: null,
        trackCount: 14,
      ),
    ],
    hasMore: false,
    rawCount: 1,
  );

  @override
  Future<ApiPage<Album>> myAlbums({int limit = 50, int offset = 0}) async =>
      const ApiPage(
        items: [
          Album(
            id: 'alb_bib',
            uri: 'spotify:album:alb_bib',
            name: 'Disco Guardado',
            artists: 'Banda Bib',
            art: null,
          ),
        ],
        hasMore: false,
        rawCount: 1,
        total: 1,
      );

  @override
  Future<Artist> artist(String id) async => const Artist(
    id: 'art_perfil',
    uri: 'spotify:artist:art_perfil',
    name: 'Banda Perfil',
    art: null,
    followers: 42000,
    genres: ['rock', 'indie'],
  );

  @override
  Future<List<Track>> artistTopTracks(
    String id, {
    int discosDeRespaldo = 6,
  }) async => [
    for (var i = 1; i <= 8; i++)
      Track(
        id: 'pop_$i',
        uri: 'spotify:track:pop_$i',
        name: 'Popular $i',
        artists: 'Banda Perfil',
        album: 'LP Uno',
        artSmall: null,
        artMedium: null,
        durationMs: 180000,
        isLocal: false,
      ),
  ];

  @override
  Future<List<Album>> artistAlbums(
    String id, {
    String includeGroups = 'album',
    int max = 20,
  }) async {
    if (includeGroups == 'album') {
      return const [
        Album(
          id: 'alb_lp',
          uri: 'spotify:album:alb_lp',
          name: 'LP Uno',
          artists: 'Banda Perfil',
          art: null,
          releaseDate: '2025-05-01',
          albumGroup: 'album',
        ),
      ];
    }
    if (includeGroups == 'single') {
      return const [
        Album(
          id: 'alb_sg',
          uri: 'spotify:album:alb_sg',
          name: 'Sencillo Dos',
          artists: 'Banda Perfil',
          art: null,
          releaseDate: '2024-02-01',
          albumGroup: 'single',
        ),
      ];
    }
    return const [];
  }

  @override
  Future<List<Artist>> relatedArtists(String id) async => const [];

  @override
  Future<SearchResults> search(
    String query, {
    List<String> types = const ['track', 'playlist'],
    int limit = 10,
    int offset = 0,
  }) async {
    return const SearchResults(
      artists: ApiPage(
        items: [
          Artist(
            id: 'art_src',
            uri: 'spotify:artist:art_src',
            name: 'Artista Hallado',
            art: null,
          ),
        ],
        hasMore: false,
        rawCount: 1,
      ),
      albums: ApiPage(
        items: [
          Album(
            id: 'alb_src',
            uri: 'spotify:album:alb_src',
            name: 'Disco Buscado',
            artists: 'Artista Hallado',
            art: null,
          ),
        ],
        hasMore: false,
        rawCount: 1,
      ),
      tracks: ApiPage(
        items: [
          Track(
            id: 't_src1',
            uri: 'spotify:track:t_src1',
            name: 'Tema Top 1',
            artists: 'Artista Hallado',
            album: 'Disco Buscado',
            artSmall: null,
            artMedium: null,
            durationMs: 180000,
            isLocal: false,
          ),
        ],
        hasMore: false,
        rawCount: 1,
      ),
    );
  }

  @override
  Future<List<Track>> queue() async => colaPersonalizada;

  @override
  Future<void> addToQueue(String uri) async {
    colaAgregadas.add(uri);
  }

  @override
  Future<void> play({
    String? deviceId,
    String? contextUri,
    List<String>? uris,
    int? offsetPosition,
    String? offsetUri,
    int? positionMs,
  }) async {
    if (contextUri != null) llamadasPlayContext.add(contextUri);
    ultimoOffset = offsetPosition;
    ultimoOffsetUri = offsetUri;
  }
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

Future<void> _noop() async {}

void main() {
  for (final reducido in [false, true]) {
  testWidgets(
    reducido ? 'Reducido muestra el historial sin panel lateral y conserva la cola'
    : 'NeoFy Experimental muestra botón Crear en cabecera, Liked con contador y Play al hover',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1280, 760));
      addTearDown(() => t.binding.setSurfaceSize(null));

      final config = _ConfigFalsa();
      if (reducido) {
        config.presetInterfaz = PresetDeInterfaz.reducido;
        config.densidadCompacta = true;
        config.panelesSeparados = false;
      }
      final auth = _AuthConPermiso(config);
      final api = _ApiFalsa(auth);
      final player = PlayerController(api, config)
        ..premiumChecked = true
        ..isPremium = true
        ..ourDeviceId = 'dev1';
      final temas = TemaStore(config);
      final settings = Settings(config);
      final dir = Directory.systemTemp;
      final likes = LikedStore(api: api, auth: auth, directorio: dir)
        ..totalBiblioteca = 42;
      final followed = FollowedPlaylistsStore(
        api: api,
        auth: auth,
        obtenerUserId: () => 'u1',
      );
      final favoritos = ArtistasFavoritosStore(api: api, auth: auth);
      final carpetas = CarpetasStore(directorio: dir);
      final home = _HomeFalso(api: api, auth: auth);
      if (reducido) home.recientes = (await api.playlistItems('1')).items;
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

      if (reducido) {
        expect(find.byType(InicioReducido), findsOneWidget);
        expect(find.byType(RightSidebar), findsNothing);
        expect(find.byType(HomeScreen), findsNothing);
        expect(find.text('Alpha Song'), findsOneWidget);
        expect(find.byType(TrackTile), findsNWidgets(2));
        expect(find.descendant(of: find.byType(TrackTile), matching: find.byType(ArtImage)), findsNothing);
        expect(find.text('Lista Experimental'), findsOneWidget);
        await t.tap(find.byTooltip('Cola'));
        await t.pumpAndSettle();
        expect(find.byType(InicioReducido), findsNothing);
        expect(find.byType(RightSidebar), findsNothing);
        await t.tap(find.byTooltip('Cola'));
        await t.pumpAndSettle();
        expect(find.byType(InicioReducido), findsOneWidget);
        await t.pumpWidget(const SizedBox.shrink());
        return;
      }
      expect(find.text('Tu biblioteca'), findsOneWidget);
      expect(find.byTooltip('Crear playlist o carpeta'), findsOneWidget);
      expect(find.byTooltip('Expandir biblioteca'), findsOneWidget);
      expect(find.text('Canciones que te gustan'), findsOneWidget);
      expect(find.text('Playlist • 42 canciones'), findsOneWidget);
      expect(find.text('Lista Experimental'), findsOneWidget);

      final gesture = await t.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await gesture.moveTo(t.getCenter(find.text('Lista Experimental')));
      await t.pumpAndSettle();

      final playIcon = find.byIcon(Icons.play_arrow_rounded).first;
      expect(playIcon, findsOneWidget);
    },
  );
  }

  testWidgets(
    'NeoFy Experimental muestra selector de dispositivos Connect y botón Reproducción actual sin desbordar a 820 px',
    (t) async {
      await t.binding.setSurfaceSize(const Size(820, 560));
      addTearDown(() => t.binding.setSurfaceSize(null));

      final config = _ConfigFalsa();
      final auth = _AuthConPermiso(config);
      final api = _ApiFalsa(auth);
      final player = PlayerController(api, config)
        ..premiumChecked = true
        ..isPremium = true
        ..ourDeviceId = 'dev1';
      final temas = TemaStore(config);
      final settings = Settings(config);
      final dir = Directory.systemTemp;
      final likes = LikedStore(api: api, auth: auth, directorio: dir);
      final followed = FollowedPlaylistsStore(
        api: api,
        auth: auth,
        obtenerUserId: () => 'u1',
      );
      final favoritos = ArtistasFavoritosStore(api: api, auth: auth);
      final carpetas = CarpetasStore(directorio: dir);
      final home = _HomeFalso(api: api, auth: auth);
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
      expect(t.takeException(), isNull);

      final playCentroX = t.getCenter(find.byType(BotonPlayExpresivo)).dx;
      expect((playCentroX - 410.0).abs(), lessThanOrEqualTo(4.0));

      final btnPanel = find.byTooltip('Vista de reproducción actual');
      expect(btnPanel, findsOneWidget);
      await t.tap(btnPanel);
      await t.pumpAndSettle();
      expect(find.byTooltip('Ocultar panel'), findsOneWidget);

      final btnConnect = find.byTooltip('Conectar a un dispositivo');
      expect(btnConnect, findsOneWidget);
      await t.tap(btnConnect);
      await t.pumpAndSettle();

      expect(find.text('Altavoz Salón'), findsOneWidget);
      await t.tap(find.text('Altavoz Salón'));
      await t.pumpAndSettle();
      expect(api.transferencias, ['dev2']);
    },
  );

  testWidgets(
    'NeoFy Experimental soporta microinteracciones en barra inferior (título a álbum, tiempo restante, rueda volumen)',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1280, 760));
      addTearDown(() => t.binding.setSurfaceSize(null));

      final config = _ConfigFalsa();
      final auth = _AuthConPermiso(config);
      final api = _ApiFalsa(auth);
      const pista = Track(
        id: 'trk1',
        uri: 'spotify:track:trk1',
        name: 'Canción Activa',
        artists: 'Artista Prueba',
        album: 'Álbum Prueba',
        artSmall: null,
        artMedium: null,
        durationMs: 185000,
        isLocal: false,
      );
      final player = PlayerController(api, config)
        ..premiumChecked = true
        ..isPremium = true
        ..ourDeviceId = 'dev1'
        ..state = const Playback(
          track: pista,
          isPlaying: false,
          progressMs: 15000,
          deviceId: 'dev1',
          deviceName: 'NeoFy',
          volumePercent: 50,
          shuffle: false,
          repeat: 'off',
          contextUri: null,
        );
      player.progressMs.value = 15000;
      player.currentUri.value = pista.uri;
      final temas = TemaStore(config);
      final settings = Settings(config);
      final dir = Directory.systemTemp;
      final likes = LikedStore(api: api, auth: auth, directorio: dir);
      final followed = FollowedPlaylistsStore(
        api: api,
        auth: auth,
        obtenerUserId: () => 'u1',
      );
      final favoritos = ArtistasFavoritosStore(api: api, auth: auth);
      final carpetas = CarpetasStore(directorio: dir);
      final home = _HomeFalso(api: api, auth: auth);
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

      // Alternar duración -> tiempo restante (-2:50)
      expect(find.text('3:05'), findsOneWidget);
      await t.tap(find.text('3:05'));
      await t.pumpAndSettle();
      expect(find.text('-2:50'), findsOneWidget);

      // Rueda del ratón sobre el deslizador de volumen
      final slider = find.byType(Slider).last;
      final puntero = TestPointer(1, PointerDeviceKind.mouse);
      await t.sendEventToBinding(puntero.hover(t.getCenter(slider)));
      await t.sendEventToBinding(puntero.scroll(const Offset(0, -120)));
      await t.pump(const Duration(milliseconds: 200));
      expect(player.volumeShown, 55);

      // Clic en título de la canción en la barra inferior abre su álbum
      await t.tap(
        find.descendant(
          of: find.byType(NowPlayingBar),
          matching: find.text('Canción Activa'),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Álbum Prueba'), findsOneWidget);

      // Hover en carátula muestra chevron y al pulsar oculta el panel derecho
      final caratula = find
          .descendant(
            of: find.byType(NowPlayingBar),
            matching: find.byType(ArtImage),
          )
          .first;
      await t.sendEventToBinding(puntero.hover(t.getCenter(caratula)));
      await t.pumpAndSettle();
      expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsOneWidget);
      await t.tap(caratula);
      await t.pumpAndSettle();
      expect(
        find.byTooltip('Vista de reproducción actual'),
        findsOneWidget,
      );
      await t.pumpWidget(const SizedBox.shrink());
      playerDisposed = true;
      player.dispose();
    },
  );

  testWidgets(
    'NeoFy Experimental soporta atajos de teclado de escritorio y modal Ctrl+/',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1280, 760));
      addTearDown(() => t.binding.setSurfaceSize(null));

      final config = _ConfigFalsa();
      final auth = _AuthConPermiso(config);
      final api = _ApiFalsa(auth);
      const pista = Track(
        id: 'trk1',
        uri: 'spotify:track:trk1',
        name: 'Canción Activa',
        artists: 'Artista Prueba',
        album: 'Álbum Prueba',
        artSmall: null,
        artMedium: null,
        durationMs: 185000,
        isLocal: false,
      );
      final player = PlayerController(api, config)
        ..premiumChecked = true
        ..isPremium = true
        ..ourDeviceId = 'dev1'
        ..state = const Playback(
          track: pista,
          isPlaying: false,
          progressMs: 15000,
          deviceId: 'dev1',
          deviceName: 'NeoFy',
          volumePercent: 50,
          shuffle: false,
          repeat: 'off',
          contextUri: null,
        );
      player.progressMs.value = 15000;
      player.currentUri.value = pista.uri;
      final temas = TemaStore(config);
      final settings = Settings(config);
      final dir = Directory.systemTemp;
      final likes = LikedStore(api: api, auth: auth, directorio: dir);
      final followed = FollowedPlaylistsStore(
        api: api,
        auth: auth,
        obtenerUserId: () => 'u1',
      );
      final favoritos = ArtistasFavoritosStore(api: api, auth: auth);
      final carpetas = CarpetasStore(directorio: dir);
      final home = _HomeFalso(api: api, auth: auth);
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

      Future<void> pulsarConCtrl(LogicalKeyboardKey tecla, {bool shift = false}) async {
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await t.sendKeyDownEvent(tecla);
        await t.sendKeyUpEvent(tecla);
        if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await t.pump();
      }

      // Ctrl+S (aleatorio) y Ctrl+R (repetir)
      await pulsarConCtrl(LogicalKeyboardKey.keyS);
      expect(player.state.shuffle, isTrue);
      await pulsarConCtrl(LogicalKeyboardKey.keyR);
      expect(player.state.repeat, 'context');

      // Ctrl+Up / Ctrl+Down / Ctrl+Shift+Down (volumen y silencio)
      await pulsarConCtrl(LogicalKeyboardKey.arrowUp);
      expect(player.volumeShown, 55);
      await pulsarConCtrl(LogicalKeyboardKey.arrowDown);
      expect(player.volumeShown, 50);
      await pulsarConCtrl(LogicalKeyboardKey.arrowDown, shift: true);
      expect(player.muteado, isTrue);

      // Shift+Right (adelantar 10s)
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await t.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.pump();
      expect(api.ultimoSeekMs, 25000);

      // Ctrl+K enfoca barra de búsqueda sin activar Espacio al escribir
      await pulsarConCtrl(LogicalKeyboardKey.keyK);
      await t.pumpAndSettle();
      expect(AtajosDeReproduccion.escribiendo, isTrue);

      // Ctrl+/ abre modal de atajos
      await pulsarConCtrl(LogicalKeyboardKey.slash);
      await t.pumpAndSettle();
      expect(find.text('Atajos de teclado'), findsOneWidget);
      expect(find.text('Reproducir o pausar'), findsOneWidget);
      expect(find.text('Mostrar atajos'), findsOneWidget);

      await t.tap(find.byTooltip('Cerrar'));
      await t.pumpAndSettle();
      expect(find.text('Atajos de teclado'), findsNothing);

      // Menú Cuenta incluye "Atajos de teclado" solo en experimental
      await t.tap(find.byTooltip('Cuenta de Spotify'));
      await t.pumpAndSettle();
      expect(find.text('Atajos de teclado'), findsOneWidget);

      await t.pumpWidget(const SizedBox.shrink());
      playerDisposed = true;
      player.dispose();
    },
  );

  testWidgets(
    'NeoFy Experimental abre menú contextual con clic derecho en listas y reproductor',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1280, 760));
      addTearDown(() => t.binding.setSurfaceSize(null));

      final config = _ConfigFalsa();
      final auth = _AuthConPermiso(config);
      final api = _ApiFalsa(auth);
      const pista = Track(
        id: 'trk1',
        uri: 'spotify:track:trk1',
        name: 'Canción Activa',
        artists: 'Artista Prueba',
        album: 'Álbum Prueba',
        artSmall: null,
        artMedium: null,
        durationMs: 185000,
        isLocal: false,
      );
      final player = PlayerController(api, config)
        ..premiumChecked = true
        ..isPremium = true
        ..ourDeviceId = 'dev1'
        ..state = const Playback(
          track: pista,
          isPlaying: false,
          progressMs: 15000,
          deviceId: 'dev1',
          deviceName: 'NeoFy',
          volumePercent: 50,
          shuffle: false,
          repeat: 'off',
          contextUri: null,
        );
      player.progressMs.value = 15000;
      player.currentUri.value = pista.uri;
      final temas = TemaStore(config);
      final settings = Settings(config);
      final dir = Directory.systemTemp;
      final likes = LikedStore(api: api, auth: auth, directorio: dir);
      final followed = FollowedPlaylistsStore(
        api: api,
        auth: auth,
        obtenerUserId: () => 'u1',
      );
      final favoritos = ArtistasFavoritosStore(api: api, auth: auth);
      final carpetas = CarpetasStore(directorio: dir);
      final home = _HomeFalso(api: api, auth: auth);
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

      // Clic derecho sobre la playlist de biblioteca
      await t.tap(
        find.text('Lista Experimental'),
        buttons: kSecondaryMouseButton,
      );
      await t.pumpAndSettle();
      expect(find.text('Abrir playlist'), findsOneWidget);
      expect(find.text('Copiar enlace'), findsOneWidget);

      await t.tapAt(const Offset(10, 10));
      await t.pumpAndSettle();

      // Clic derecho sobre pista en barra inferior e ir a su álbum
      await t.tap(
        find.descendant(
          of: find.byType(NowPlayingBar),
          matching: find.text('Canción Activa'),
        ),
        buttons: kSecondaryMouseButton,
      );
      await t.pumpAndSettle();
      expect(find.text('Añadir a la cola'), findsOneWidget);
      expect(find.text('Ir al álbum'), findsOneWidget);
      await t.tap(find.text('Ir al álbum'));
      await t.pumpAndSettle();
      expect(find.text('Álbum Prueba'), findsOneWidget);

      await t.pumpWidget(const SizedBox.shrink());
      playerDisposed = true;
      player.dispose();
    },
  );

  testWidgets(
    'NeoFy Experimental soporta filas interactivas con hover, filtro y ordenación en playlists',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1280, 760));
      addTearDown(() => t.binding.setSurfaceSize(null));

      final config = _ConfigFalsa();
      final auth = _AuthConPermiso(config);
      final api = _ApiFalsa(auth);
      final player = PlayerController(api, config)
        ..premiumChecked = true
        ..isPremium = true
        ..ourDeviceId = 'dev1'
        ..state = const Playback(
          track: Track(
            id: 'a1',
            uri: 'spotify:track:a1',
            name: 'Alpha Song',
            artists: 'Zebra Artist',
            album: 'Album Z',
            artSmall: null,
            artMedium: null,
            durationMs: 120000,
            isLocal: false,
          ),
          isPlaying: true,
          progressMs: 5000,
          deviceId: 'dev1',
          deviceName: 'NeoFy',
          volumePercent: 50,
          shuffle: false,
          repeat: 'off',
          contextUri: null,
        );
      player.currentUri.value = 'spotify:track:a1';
      final temas = TemaStore(config);
      final settings = Settings(config);
      final dir = Directory.systemTemp;
      final likes = LikedStore(api: api, auth: auth, directorio: dir);
      final followed = FollowedPlaylistsStore(
        api: api,
        auth: auth,
        obtenerUserId: () => 'u1',
      );
      final favoritos = ArtistasFavoritosStore(api: api, auth: auth);
      final carpetas = CarpetasStore(directorio: dir);
      final home = _HomeFalso(api: api, auth: auth);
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

      await t.pumpWidget(
        MaterialApp(
          theme: temas.themeDataOscuro,
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: AppShell(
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
        ),
      );
      await t.pumpAndSettle();

      // Abrir playlist Lista Experimental
      await t.tap(find.text('Lista Experimental'));
      await t.pumpAndSettle();
      expect(find.text('Beta Song'), findsOneWidget);

      // Filas de 56 px, como en el cliente de Spotify
      final filas = find.byType(TrackTile);
      expect(filas, findsNWidgets(2));
      expect(t.getSize(filas.first).height, MedidasTablaPistas.altoFila);

      // Hover sobre fila activa sonando muestra botón Pausar en el slot de número
      final puntero = TestPointer(2, PointerDeviceKind.mouse);
      await t.sendEventToBinding(puntero.hover(t.getCenter(filas.first)));
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: filas.first,
          matching: find.byTooltip('Pausar'),
        ),
        findsOneWidget,
      );

      // Filtrar por "Beta" oculta Alpha Song de la lista y al reproducir envía índice real 1
      await t.enterText(
        find.widgetWithText(TextField, 'Buscar en esta lista'),
        'Beta',
      );
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(TrackTile),
          matching: find.text('Alpha Song'),
        ),
        findsNothing,
      );
      expect(find.byType(TrackTile), findsOneWidget);
      expect(find.text('Beta Song'), findsOneWidget);
      expect(find.text('1 de 2 canciones'), findsOneWidget);

      await t.tap(find.text('Beta Song'));
      await t.pumpAndSettle();
      expect(api.ultimoOffsetUri, 'spotify:track:b2');

      // Limpiar filtro y ordenar descendente por Duración (Beta 4:00 primero)
      await t.tap(find.byTooltip('Borrar filtro'));
      await t.pumpAndSettle();
      await t.tap(find.text('Últimas primero'));
      await t.pumpAndSettle();
      expect(t.widget<TrackTile>(find.byType(TrackTile).first).track.name, 'Beta Song');
      await t.tap(find.text('Últimas primero'));
      await t.pumpAndSettle();
      expect(t.widget<TrackTile>(find.byType(TrackTile).first).track.name, 'Alpha Song');
      await t.tap(find.byTooltip('Duración'));
      await t.pumpAndSettle();
      // Primer clic ascendente -> Alpha (120s) primero
      final tilesAsc = t.widgetList<TrackTile>(find.byType(TrackTile)).toList();
      expect(tilesAsc.first.track.name, 'Alpha Song');
      // Segundo clic descendente -> Beta (240s) primero
      await t.tap(find.byTooltip('Duración'));
      await t.pumpAndSettle();
      final tilesDesc = t.widgetList<TrackTile>(find.byType(TrackTile)).toList();
      expect(tilesDesc.first.track.name, 'Beta Song');
      expect(find.text('Restablecer orden'), findsOneWidget);

      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(milliseconds: 200));
      playerDisposed = true;
      player.dispose();
    },
  );

  testWidgets(
    'NeoFy Experimental colapsa cabecera unificada con título pegajoso en Playlist y Álbum',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1280, 760));
      addTearDown(() => t.binding.setSurfaceSize(null));

      final pistasLargas = [
        for (var i = 1; i <= 24; i++)
          Track(
            id: 'trk_$i',
            uri: 'spotify:track:trk_$i',
            name: 'Pista Larga $i',
            artists: 'Artista Prueba',
            album: 'Álbum Prueba',
            artSmall: null,
            artMedium: null,
            durationMs: 180000,
            isLocal: false,
          ),
      ];
      final config = _ConfigFalsa();
      final auth = SpotifyAuth(config);
      final api = _ApiFalsa(auth, pistasPlaylistPersonalizadas: pistasLargas);
      final player = PlayerController(api, config)
        ..premiumChecked = true
        ..isPremium = true
        ..ourDeviceId = 'dev1'
        ..state = Playback(
          track: pistasLargas.first,
          isPlaying: false,
          progressMs: 0,
          deviceId: 'dev1',
          deviceName: 'NeoFy',
          volumePercent: 50,
          shuffle: false,
          repeat: 'off',
          contextUri: null,
        );
      player.currentUri.value = pistasLargas.first.uri;
      final temas = TemaStore(config);
      final settings = Settings(config);
      final dir = Directory.systemTemp;
      final likes = LikedStore(api: api, auth: auth, directorio: dir);
      final followed = FollowedPlaylistsStore(
        api: api,
        auth: auth,
        obtenerUserId: () => 'u1',
      );
      final favoritos = ArtistasFavoritosStore(api: api, auth: auth);
      final carpetas = CarpetasStore(directorio: dir);
      final home = _HomeFalso(api: api, auth: auth);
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

      // Abrir playlist y verificar cabecera unificada
      await t.tap(find.text('Lista Experimental'));
      await t.pumpAndSettle();
      expect(find.byType(CabeceraColeccion), findsOneWidget);
      expect(find.byType(BarraAccionesColeccionSticky), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BarraAccionesColeccionSticky),
          matching: find.text('Lista Experimental'),
        ),
        findsNothing,
      );

      // Al hacer scroll hacia abajo, la barra fija muestra el título compacto
      await t.drag(find.byType(CustomScrollView), const Offset(0, -320));
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(BarraAccionesColeccionSticky),
          matching: find.text('Lista Experimental'),
        ),
        findsOneWidget,
      );

      // Abrir álbum desde título inferior y comprobar CabeceraColeccion en Álbum
      await t.tap(
        find.descendant(
          of: find.byType(NowPlayingBar),
          matching: find.text('Pista Larga 1'),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(CabeceraColeccion), findsOneWidget);
      expect(find.byType(BarraAccionesColeccionSticky), findsOneWidget);

      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(milliseconds: 200));
      playerDisposed = true;
      player.dispose();
    },
  );

  testWidgets(
    'NeoFy Experimental unifica biblioteca con filtros, búsqueda, orden, vistas y fijados',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1280, 760));
      addTearDown(() => t.binding.setSurfaceSize(null));

      final config = _ConfigFalsa();
      final auth = _AuthConPermiso(config);
      final api = _ApiFalsa(auth);
      final player = PlayerController(api, config)
        ..premiumChecked = true
        ..isPremium = true
        ..ourDeviceId = 'dev1';
      final temas = TemaStore(config);
      final settings = Settings(config);
      final dir = Directory.systemTemp;
      final likes = LikedStore(api: api, auth: auth, directorio: dir);
      final followed = FollowedPlaylistsStore(
        api: api,
        auth: auth,
        obtenerUserId: () => 'u1',
      );
      final favoritos = ArtistasFavoritosStore(api: api, auth: auth)
        ..artistas.add(
          const Artist(
            id: 'art_fav',
            uri: 'spotify:artist:art_fav',
            name: 'Artista Favorito',
            art: null,
          ),
        );
      final carpetas = CarpetasStore(directorio: dir);
      final home = _HomeFalso(api: api, auth: auth);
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

      // Vista unificada muestra Me gusta, playlists y artistas seguidos
      expect(find.text('Canciones que te gustan'), findsOneWidget);
      expect(find.text('Lista Experimental'), findsOneWidget);
      expect(find.text('Artista Favorito'), findsOneWidget);

      // Los 3 chips de filtro van siempre en una sola fila horizontal (sin salto a 2 líneas)
      final yPlaylists = t.getCenter(find.text('Playlists')).dy;
      final yArtistas = t.getCenter(find.text('Artistas')).dy;
      final yAlbumes = t.getCenter(find.text('Álbumes')).dy;
      expect((yPlaylists - yArtistas).abs(), lessThanOrEqualTo(1.0));
      expect((yPlaylists - yAlbumes).abs(), lessThanOrEqualTo(1.0));

      // Filtrar por Álbumes carga myAlbums y muestra Disco Guardado
      await t.ensureVisible(find.text('Álbumes'));
      await t.tap(find.text('Álbumes'));
      await t.pumpAndSettle();
      expect(find.text('Disco Guardado'), findsOneWidget);
      expect(find.text('Lista Experimental'), findsNothing);

      // Botón reset × vuelve a mostrar todo
      await t.ensureVisible(find.byTooltip('Mostrar todo'));
      await t.tap(find.byTooltip('Mostrar todo'));
      await t.pumpAndSettle();
      expect(find.text('Lista Experimental'), findsOneWidget);
      expect(find.text('Disco Guardado'), findsOneWidget);

      // Búsqueda en Tu Biblioteca filtra y limpiar restaura
      await t.tap(find.byTooltip('Buscar en Tu Biblioteca'));
      await t.pumpAndSettle();
      await t.enterText(
        find.widgetWithText(TextField, 'Buscar en Tu Biblioteca'),
        'Favorito',
      );
      await t.pumpAndSettle();
      expect(find.text('Artista Favorito'), findsOneWidget);
      expect(find.text('Lista Experimental'), findsNothing);

      await t.tap(find.byTooltip('Cerrar búsqueda de biblioteca'));
      await t.pumpAndSettle();
      expect(find.text('Lista Experimental'), findsOneWidget);

      // Fijar playlist mediante clic derecho
      await t.tap(
        find.text('Lista Experimental'),
        buttons: kSecondaryMouseButton,
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Fijar en Biblioteca'));
      await t.pumpAndSettle();
      expect(settings.estaFijadoEnBiblioteca('playlist:pl1'), isTrue);

      // Cambiar vista a Compacta y a Cuadrícula
      await t.tap(find.byTooltip('Orden y vista'));
      await t.pumpAndSettle();
      await t.tap(find.text('Compacta'));
      await t.pumpAndSettle();
      expect(settings.bibliotecaVista, 'compacta');

      await t.tap(find.byTooltip('Orden y vista'));
      await t.pumpAndSettle();
      await t.tap(find.text('Cuadrícula'));
      await t.pumpAndSettle();
      expect(settings.bibliotecaVista, 'cuadricula');
      expect(find.byType(GridView), findsOneWidget);

      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(milliseconds: 200));
      playerDisposed = true;
      player.dispose();
    },
  );

  testWidgets(
    'NeoFy Experimental renueva Inicio con chips, cuadrícula 2x4, Play flotante y álbum a vista',
    (t) async {
      podcastsDePrueba = true;
      addTearDown(() => podcastsDePrueba = null);
      await t.binding.setSurfaceSize(const Size(1280, 760));
      addTearDown(() => t.binding.setSurfaceSize(null));

      final config = _ConfigFalsa();
      final auth = _AuthConPermiso(config);
      final api = _ApiFalsa(auth);
      final player = PlayerController(api, config)
        ..premiumChecked = true
        ..isPremium = true
        ..ourDeviceId = 'dev1';
      final temas = TemaStore(config);
      final settings = Settings(config);
      final dir = Directory.systemTemp;
      final likes = LikedStore(api: api, auth: auth, directorio: dir);
      final followed = FollowedPlaylistsStore(
        api: api,
        auth: auth,
        obtenerUserId: () => 'u1',
      );
      final favoritos = ArtistasFavoritosStore(api: api, auth: auth);
      final carpetas = CarpetasStore(directorio: dir);
      final home = _HomeFalso(api: api, auth: auth)
        ..recientes = [
          for (var i = 1; i <= 8; i++)
            Track(
              id: 'rec_$i',
              uri: 'spotify:track:rec_$i',
              name: 'Acceso Rápido $i',
              artists: 'Artista $i',
              album: 'Álbum $i',
              artSmall: null,
              artMedium: null,
              durationMs: 180000,
              isLocal: false,
            ),
        ]
        ..novedades = const [
          Album(
            id: 'alb_nov',
            uri: 'spotify:album:alb_nov',
            name: 'Novedad Disco',
            artists: 'Banda Nova',
            art: null,
          ),
        ];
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

      // En la versión estable no hay pódcasts; en Preview, sí.
      podcastsDePrueba = false;
      await t.tap(find.text('Música'));
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(HomeScreen),
          matching: find.text('Pódcasts'),
        ),
        findsNothing,
      );
      podcastsDePrueba = true;
      await t.tap(find.text('Todo'));
      await t.pumpAndSettle();

      // Chips de filtro y cuadrícula 2x4 (8 accesos rápidos visibles sin "Última escucha")
      final chipPodcastsInicio = find.descendant(
        of: find.byType(HomeScreen),
        matching: find.text('Pódcasts'),
      );
      expect(find.text('Todo'), findsOneWidget);
      expect(find.text('Música'), findsOneWidget);
      expect(chipPodcastsInicio, findsOneWidget);
      expect(find.text('Acceso Rápido 8'), findsOneWidget);
      expect(find.text('Última escucha'), findsNothing);

      // Cambiar a chip Pódcasts filtra a sección de pódcasts y permite volver a Todo
      await t.tap(chipPodcastsInicio);
      await t.pumpAndSettle();
      expect(find.text('Acceso Rápido 8'), findsNothing);
      expect(find.text('Explorar pódcasts'), findsOneWidget);

      await t.tap(find.text('Todo'));
      await t.pumpAndSettle();
      expect(find.text('Novedad Disco'), findsOneWidget);

      // Hover sobre tarjeta Novedades y clic en tarjeta abre AlbumScreen
      final puntero = TestPointer(3, PointerDeviceKind.mouse);
      await t.sendEventToBinding(puntero.hover(t.getCenter(find.text('Novedad Disco'))));
      await t.pumpAndSettle();
      await t.tap(find.text('Novedad Disco'));
      await t.pumpAndSettle();
      expect(find.byType(CabeceraColeccion), findsOneWidget);
      expect(find.text('Banda Nova'), findsOneWidget);

      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(milliseconds: 200));
      playerDisposed = true;
      player.dispose();
    },
  );

  testWidgets(
    'NeoFy Experimental mejora Búsqueda con Resultado principal, álbumes e historial reciente',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1280, 760));
      addTearDown(() => t.binding.setSurfaceSize(null));

      final config = _ConfigFalsa();
      final auth = _AuthConPermiso(config);
      final api = _ApiFalsa(auth);
      final player = PlayerController(api, config)
        ..premiumChecked = true
        ..isPremium = true
        ..ourDeviceId = 'dev1';
      final temas = TemaStore(config);
      final settings = Settings(config);
      final dir = Directory.systemTemp;
      final likes = LikedStore(api: api, auth: auth, directorio: dir);
      final followed = FollowedPlaylistsStore(
        api: api,
        auth: auth,
        obtenerUserId: () => 'u1',
      );
      final favoritos = ArtistasFavoritosStore(api: api, auth: auth);
      final carpetas = CarpetasStore(directorio: dir);
      final home = _HomeFalso(api: api, auth: auth);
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

      // Abrir búsqueda y escribir consulta
      await t.tap(find.byType(TextField).first);
      await t.pumpAndSettle();
      expect(find.widgetWithText(ChoiceChip, 'Álbumes'), findsOneWidget);

      await t.enterText(find.byType(TextField).first, 'Artista');
      await t.pump(const Duration(milliseconds: 450));
      await t.pumpAndSettle();

      // Vista 2 columnas Resultado principal + Canciones y estantería Álbumes
      expect(find.text('Resultado principal'), findsOneWidget);
      expect(find.text('Tema Top 1'), findsOneWidget);
      await t.drag(find.byType(ListView).last, const Offset(0, -280));
      await t.pumpAndSettle();
      expect(find.text('Disco Buscado'), findsOneWidget);
      expect(settings.busquedasRecientes, contains('Artista'));

      // Pestaña Álbumes lista el álbum encontrado
      await t.tap(find.widgetWithText(ChoiceChip, 'Álbumes'));
      await t.pumpAndSettle();
      expect(find.text('Disco Buscado'), findsOneWidget);

      // Al limpiar búsqueda se muestran búsquedas recientes y se pueden borrar
      await t.tap(find.byTooltip('Borrar búsqueda'));
      await t.pumpAndSettle();
      expect(find.text('Búsquedas recientes'), findsOneWidget);
      expect(find.widgetWithText(InputChip, 'Artista'), findsOneWidget);

      await t.tap(find.text('Borrar todo'));
      await t.pumpAndSettle();
      expect(settings.busquedasRecientes, isEmpty);

      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(milliseconds: 200));
      playerDisposed = true;
      player.dispose();
    },
  );

  testWidgets(
    'NeoFy Experimental renueva Perfil de Artista con hero, Ver más y filtros de discografía',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1280, 760));
      addTearDown(() => t.binding.setSurfaceSize(null));

      final config = _ConfigFalsa();
      final auth = _AuthConPermiso(config);
      final api = _ApiFalsa(auth);
      final player = PlayerController(api, config)
        ..premiumChecked = true
        ..isPremium = true
        ..ourDeviceId = 'dev1';
      final temas = TemaStore(config);
      final settings = Settings(config);
      final dir = Directory.systemTemp;
      final likes = LikedStore(api: api, auth: auth, directorio: dir);
      final followed = FollowedPlaylistsStore(
        api: api,
        auth: auth,
        obtenerUserId: () => 'u1',
      );
      final favoritos = ArtistasFavoritosStore(api: api, auth: auth)
        ..artistas.add(
          const Artist(
            id: 'art_perfil',
            uri: 'spotify:artist:art_perfil',
            name: 'Banda Perfil',
            art: null,
          ),
        );
      final carpetas = CarpetasStore(directorio: dir);
      final home = _HomeFalso(api: api, auth: auth);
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

      // Abrir artista desde Tu Biblioteca
      await t.tap(find.text('Banda Perfil'));
      await t.pumpAndSettle();

      expect(find.text('Populares'), findsOneWidget);
      expect(find.text('Popular 5'), findsOneWidget);
      expect(find.text('Popular 8'), findsNothing);

      // Ver más muestra hasta 10 y Mostrar menos vuelve a 5
      await t.drag(find.byType(CustomScrollView).last, const Offset(0, -280));
      await t.pumpAndSettle();
      await t.tap(find.text('Ver más'));
      await t.pumpAndSettle();
      expect(find.text('Popular 8'), findsOneWidget);
      expect(find.text('Mostrar menos'), findsOneWidget);

      await t.tap(find.text('Mostrar menos'));
      await t.pumpAndSettle();
      expect(find.text('Popular 8'), findsNothing);

      // Discografía con chips Lanzamientos populares, Álbumes y Singles y EPs (altura 32 px sin estirar)
      await t.drag(find.byType(CustomScrollView).last, const Offset(0, -340));
      await t.pumpAndSettle();
      expect(find.text('Discografía'), findsOneWidget);
      final chipSinglesMaterial = find
          .ancestor(
            of: find.text('Singles y EPs'),
            matching: find.byType(Material),
          )
          .first;
      expect(t.getSize(chipSinglesMaterial).height, 32.0);
      expect(find.text('LP Uno'), findsOneWidget);
      expect(find.text('Sencillo Dos'), findsOneWidget);

      await t.tap(find.text('Singles y EPs'));
      await t.pumpAndSettle();
      expect(find.text('Sencillo Dos'), findsOneWidget);
      expect(find.text('LP Uno'), findsNothing);

      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(milliseconds: 200));
      playerDisposed = true;
      player.dispose();
    },
  );

  testWidgets(
    'NeoFy Experimental añade botón Explorar y enriquece la Cola con acciones completas',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1280, 760));
      addTearDown(() => t.binding.setSurfaceSize(null));

      final config = _ConfigFalsa();
      final auth = SpotifyAuth(config);
      final api = _ApiFalsa(auth)
        ..colaPersonalizada = const [
          Track(
            id: 'q1',
            uri: 'spotify:track:q1',
            name: 'Manual Cola 1',
            artists: 'Artista Q1',
            album: 'Álbum Q1',
            artSmall: null,
            artMedium: null,
            durationMs: 170000,
            isLocal: false,
          ),
          Track(
            id: 'q2',
            uri: 'spotify:track:q2',
            name: 'Contexto Cola 2',
            artists: 'Artista Q2',
            album: 'Álbum Q2',
            artSmall: null,
            artMedium: null,
            durationMs: 190000,
            isLocal: false,
          ),
        ];
      final player = PlayerController(api, config)
        ..premiumChecked = true
        ..isPremium = true
        ..ourDeviceId = 'dev1'
        ..state = const Playback(
          track: Track(
            id: 'q0',
            uri: 'spotify:track:q0',
            name: 'Pista Actual Cola',
            artists: 'Artista Q0',
            album: 'Álbum Q0',
            artSmall: null,
            artMedium: null,
            durationMs: 200000,
            isLocal: false,
          ),
          isPlaying: false,
          progressMs: 0,
          deviceId: 'dev1',
          deviceName: 'NeoFy',
          volumePercent: 50,
          shuffle: false,
          repeat: 'off',
          contextUri: 'spotify:playlist:pl1',
        );
      await player.addToQueue('spotify:track:q1');
      final temas = TemaStore(config);
      final settings = Settings(config);
      final dir = Directory.systemTemp;
      final likes = LikedStore(api: api, auth: auth, directorio: dir);
      final followed = FollowedPlaylistsStore(
        api: api,
        auth: auth,
        obtenerUserId: () => 'u1',
      );
      final favoritos = ArtistasFavoritosStore(api: api, auth: auth);
      final carpetas = CarpetasStore(directorio: dir);
      final home = _HomeFalso(api: api, auth: auth);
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

      // Botón Explorar en barra superior abre categorías rápidas de búsqueda
      final btnExplorar = find.byTooltip('Explorar');
      expect(btnExplorar, findsOneWidget);
      await t.tap(btnExplorar);
      await t.pumpAndSettle();
      expect(find.text('Explorar todo'), findsOneWidget);
      expect(find.text('Electrónica'), findsOneWidget);

      // Botón Cola abre Cola dividida en Siguiente en la cola y Siguiente de contexto
      await t.tap(find.byTooltip('Cola'));
      await t.pumpAndSettle();
      expect(find.text('Siguiente en la cola'), findsOneWidget);
      expect(find.text('Siguiente de: Lista Experimental'), findsOneWidget);
      expect(find.text('Manual Cola 1'), findsOneWidget);
      expect(find.text('Contexto Cola 2'), findsOneWidget);

      // Clic derecho sobre fila de cola ofrece acciones completas (Ir al álbum, Añadir a una playlist)
      await t.tap(
        find.text('Contexto Cola 2'),
        buttons: kSecondaryMouseButton,
      );
      await t.pumpAndSettle();
      expect(find.text('Añadir a una playlist'), findsOneWidget);
      expect(find.text('Ir al álbum'), findsOneWidget);

      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(milliseconds: 200));
      playerDisposed = true;
      player.dispose();
    },
  );

  testWidgets(
    'NeoFy Experimental abre Modo Pantalla Completa, alterna letra y sale con Esc',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1280, 760));
      addTearDown(() => t.binding.setSurfaceSize(null));

      final config = _ConfigFalsa();
      final auth = _AuthConPermiso(config);
      final api = _ApiFalsa(auth);
      final player = PlayerController(api, config)
        ..premiumChecked = true
        ..isPremium = true
        ..ourDeviceId = 'dev1'
        ..state = const Playback(
          track: Track(
            id: 'fs1',
            uri: 'spotify:track:fs1',
            name: 'Noche Inmersiva',
            artists: 'Artista Solista',
            album: 'Álbum Nocturno',
            artSmall: null,
            artMedium: null,
            durationMs: 210000,
            isLocal: false,
          ),
          isPlaying: false,
          progressMs: 30000,
          deviceId: 'dev1',
          deviceName: 'NeoFy',
          volumePercent: 60,
          shuffle: false,
          repeat: 'off',
          contextUri: 'spotify:playlist:pl1',
        );
      player.progressMs.value = 30000;
      player.currentUri.value = 'spotify:track:fs1';
      final temas = TemaStore(config);
      final settings = Settings(config);
      final dir = Directory.systemTemp;
      final likes = LikedStore(api: api, auth: auth, directorio: dir);
      final followed = FollowedPlaylistsStore(
        api: api,
        auth: auth,
        obtenerUserId: () => 'u1',
      );
      final favoritos = ArtistasFavoritosStore(api: api, auth: auth);
      final carpetas = CarpetasStore(directorio: dir);
      final home = _HomeFalso(api: api, auth: auth);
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

      // Abrir pantalla completa desde el botón de la barra inferior
      final btnFullscreen = find.byTooltip('Pantalla completa (F11)');
      expect(btnFullscreen, findsOneWidget);
      await t.tap(btnFullscreen);
      await t.pumpAndSettle();

      expect(find.byType(PantallaCompletaNowPlaying), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(PantallaCompletaNowPlaying),
          matching: find.text('Noche Inmersiva'),
        ),
        findsOneWidget,
      );
      final btnSalir = find.byTooltip('Salir de pantalla completa');
      expect(btnSalir, findsOneWidget);
      expect(t.getTopRight(btnSalir).dx, greaterThan(1220.0));
      final playFs = find.descendant(
        of: find.byType(PantallaCompletaNowPlaying),
        matching: find.byType(BotonPlayExpresivo),
      );
      expect((t.getCenter(playFs).dx - 640.0).abs(), lessThanOrEqualTo(4.0));
      expect(t.widget<BotonPlayExpresivo>(playFs).estiloSpotify, isTrue);

      // Mostrar y ocultar letra sincronizada en el modo inmersivo
      await t.tap(find.byTooltip('Mostrar letra'));
      await t.pump(const Duration(milliseconds: 50));
      expect(find.byType(LyricsView), findsOneWidget);

      await t.tap(find.byTooltip('Ocultar letra'));
      await t.pump(const Duration(milliseconds: 50));
      expect(find.byType(LyricsView), findsNothing);

      // Salir de pantalla completa con Esc
      await t.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await t.sendKeyUpEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byType(PantallaCompletaNowPlaying), findsNothing);

      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(milliseconds: 200));
      playerDisposed = true;
      player.dispose();
    },
  );

  testWidgets(
    'NeoFy Experimental permite arrastrar canciones a playlists/Me gusta y playlists a carpetas',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1280, 760));
      addTearDown(() => t.binding.setSurfaceSize(null));

      final config = _ConfigFalsa();
      final auth = _AuthConPermiso(config);
      final api = _ApiFalsa(auth);
      final player = PlayerController(api, config)
        ..premiumChecked = true
        ..isPremium = true
        ..ourDeviceId = 'dev1';
      final temas = TemaStore(config);
      final settings = Settings(config);
      final dir = Directory.systemTemp;
      final likes = LikedStore(api: api, auth: auth, directorio: dir);
      final followed = FollowedPlaylistsStore(
        api: api,
        auth: auth,
        obtenerUserId: () => 'u1',
      );
      final favoritos = ArtistasFavoritosStore(api: api, auth: auth);
      final carpetas = _CarpetasFalsas();
      await carpetas.crearCarpeta('Carpeta Rock');
      final home = _HomeFalso(api: api, auth: auth);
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

      // Abrir Lista Experimental para mostrar filas arrastrables (Draggable<Track>)
      final plTile = find.text('Lista Experimental');
      expect(plTile, findsOneWidget);
      await t.tap(plTile);
      await t.pumpAndSettle();

      final trackFinder = find.text('Alpha Song');
      expect(trackFinder, findsOneWidget);

      Future<void> arrastrarHasta(Finder origen, Finder destino) async {
        final inicio = t.getCenter(origen);
        final fin = t.getCenter(destino);
        final gesto = await t.startGesture(inicio);
        await t.pump(const Duration(milliseconds: 20));
        await gesto.moveBy(const Offset(24, 0));
        await t.pump(const Duration(milliseconds: 20));
        await gesto.moveTo(fin);
        await t.pump(const Duration(milliseconds: 20));
        await gesto.up();
        await t.pump(const Duration(milliseconds: 200));
      }

      // 1. Arrastrar canción a la playlist en la barra lateral
      final plEnSidebar = find.text('Lista Experimental').first;
      await arrastrarHasta(trackFinder, plEnSidebar);
      expect(api.agregadasAPlaylist.length, 1);
      expect(api.agregadasAPlaylist.first.playlistId, 'pl1');
      expect(api.agregadasAPlaylist.first.uris, ['spotify:track:a1']);

      // 2. Arrastrar canción a Canciones que te gustan en la barra lateral
      await arrastrarHasta(
        find.text('Beta Song'),
        find.text('Canciones que te gustan').first,
      );
      expect(likes.isSaved('spotify:track:b2'), isTrue);

      // 3. Arrastrar playlist a carpeta en la barra lateral
      final carpetaFinder = find.text('Carpeta Rock');
      expect(carpetaFinder, findsOneWidget);
      // En Experimental la carpeta usa la misma fila de 64 px sin botón «⋯» fijo.
      final filaCarpeta = find.ancestor(
        of: carpetaFinder,
        matching: find.byType(FilaBibliotecaSpotify),
      );
      expect(filaCarpeta, findsOneWidget);
      expect(t.getSize(filaCarpeta).height, 64);
      expect(
        find.descendant(of: filaCarpeta, matching: find.byIcon(Icons.more_horiz)),
        findsNothing,
      );
      await arrastrarHasta(plEnSidebar, carpetaFinder);
      expect(carpetas.carpetas.first.playlistIds, contains('pl1'));

      // 4. Arrastrar playlist desde la carpeta a la cabecera "Tu biblioteca" para sacarla
      await arrastrarHasta(plEnSidebar, find.text('Tu biblioteca'));
      expect(carpetas.carpetas.first.playlistIds, isEmpty);

      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(milliseconds: 200));
      playerDisposed = true;
      player.dispose();
    },
  );

  testWidgets(
    'LyricsView se desmonta sin crear Ticker en dispose con y sin letra activa',
    (t) async {
      final config = _ConfigFalsa();
      final auth = SpotifyAuth(config);
      final api = _ApiFalsa(auth);
      const pista = Track(
        id: 'lyr1',
        uri: 'spotify:track:lyr1',
        name: 'Verso Libre',
        artists: 'Autor Test',
        album: 'Disco Test',
        artSmall: null,
        artMedium: null,
        durationMs: 120000,
        isLocal: false,
      );
      final player = PlayerController(api, config)
        ..state = const Playback(
          track: pista,
          isPlaying: false,
          progressMs: 0,
          deviceId: 'dev1',
          deviceName: 'NeoFy',
          volumePercent: 50,
          shuffle: false,
          repeat: 'off',
          contextUri: null,
        );
      addTearDown(player.dispose);

      final letrasVacias = _LetrasFalsas(null);
      addTearDown(letrasVacias.dispose);

      // 1. Montar sin letra disponible ni reproducción y desmontar directo.
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LyricsView(
              track: pista,
              player: player,
              letrasService: letrasVacias,
              onClose: _noop,
            ),
          ),
        ),
      );
      await t.pump();
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      expect(t.takeException(), isNull);

      // 2. Montar con letra sincronizada reproduciéndose y desmontar tras iniciar latido.
      final letrasConLineas = _LetrasFalsas(
        ResultadoLetra(
          LineaDeLetra.leer({
            'syncedLyrics': '[00:01.00] Primera línea\n[00:04.00] Segunda línea',
          }, 120000),
          'Primera línea\nSegunda línea',
        ),
      );
      addTearDown(letrasConLineas.dispose);
      player.state = player.state.copyWith(isPlaying: true);

      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LyricsView(
              track: pista,
              player: player,
              letrasService: letrasConLineas,
              onClose: _noop,
            ),
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 50));
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Home Experimental usa chips sticky blanco/negro sin título Inicio, enriquece accesos y abre Mostrar todo',
    (t) async {
      podcastsDePrueba = true;
      addTearDown(() => podcastsDePrueba = null);
      await t.binding.setSurfaceSize(const Size(1280, 820));
      addTearDown(() => t.binding.setSurfaceSize(null));
      addTearDown(() => modoRendimiento.value = false);

      final config = _ConfigFalsa();
      final auth = _AuthConPermiso(config);
      final api = _ApiFalsa(auth);
      final player = PlayerController(api, config)
        ..premiumChecked = true
        ..isPremium = true
        ..ourDeviceId = 'dev1';
      final temas = TemaStore(config);
      final likes = LikedStore(api: api, auth: auth, directorio: Directory.systemTemp)
        ..seedSaved(const ['spotify:track:like1']);
      final home = _HomeFalso(api: api, auth: auth)
        ..recientes = [
          for (var i = 1; i <= 12; i++)
            Track(
              id: 'rec_$i',
              uri: 'spotify:track:rec_$i',
              name: 'Escucha $i',
              artists: 'Artista $i',
              album: 'Álbum Único $i',
              artSmall: null,
              artMedium: null,
              durationMs: 180000,
              isLocal: false,
            ),
        ]
        ..artistas = [
          for (var i = 1; i <= 7; i++)
            Artist(
              id: 'art_$i',
              uri: 'spotify:artist:art_$i',
              name: 'Artista Home $i',
              art: null,
            ),
        ]
        ..novedades = [
          for (var i = 1; i <= 7; i++)
            Album(
              id: 'alb_$i',
              uri: 'spotify:album:alb_$i',
              name: 'Álbum Home $i',
              artists: 'Banda $i',
              art: null,
            ),
        ]
        ..masEscuchadas = [
          for (var i = 1; i <= 6; i++)
            Track(
              id: 'top_$i',
              uri: 'spotify:track:top_$i',
              name: 'Top Pista $i',
              artists: 'Top Artista $i',
              album: 'Top Disco $i',
              artSmall: null,
              artMedium: null,
              durationMs: 190000,
              isLocal: false,
            ),
        ];

      addTearDown(() {
        temas.dispose();
        player.dispose();
        likes.dispose();
        home.dispose();
      });

      await t.pumpWidget(
        MaterialApp(
          theme: temas.themeDataOscuro,
          home: Scaffold(
            body: HomeScreen(
              home: home,
              player: player,
              likes: likes,
              playlists: const [
                Playlist(
                  id: 'pl_home',
                  uri: 'spotify:playlist:pl_home',
                  name: 'Lista Rica',
                  owner: 'Yo',
                  ownerId: 'u1',
                  art: null,
                  trackCount: 10,
                ),
              ],
              albumesBiblioteca: const [
                Album(
                  id: 'alb_bib_home',
                  uri: 'spotify:album:alb_bib_home',
                  name: 'Disco Rico',
                  artists: 'Grupo Rico',
                  art: null,
                ),
              ],
              onReauth: _noop,
              onAbrirArtista: (_) {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);

      // Sin título redundante "Inicio"
      expect(find.text('Inicio'), findsNothing);

      // Chips sticky con contraste blanco/negro
      final chipTodoContainer = t.widget<AnimatedContainer>(
        find
            .ancestor(
              of: find.text('Todo'),
              matching: find.byType(AnimatedContainer),
            )
            .first,
      );
      final chipTodoDeco = chipTodoContainer.decoration as ShapeDecoration;
      expect(chipTodoDeco.color, Colors.white);
      expect(t.widget<Text>(find.text('Todo')).style?.color, Colors.black);

      final chipMusicaContainer = t.widget<AnimatedContainer>(
        find
            .ancestor(
              of: find.text('Música'),
              matching: find.byType(AnimatedContainer),
            )
            .first,
      );
      final chipMusicaDeco = chipMusicaContainer.decoration as ShapeDecoration;
      expect(chipMusicaDeco.color, Colors.white.withValues(alpha: 0.10));
      expect(t.widget<Text>(find.text('Música')).style?.color, Colors.white);

      final yChipsInicial = t.getTopLeft(find.text('Todo')).dy;
      expect(yChipsInicial, lessThan(52));

      // Altura exacta de 32 px y centrado vertical en la cabecera de 52 px (sin estirarse)
      for (final etiqueta in const ['Todo', 'Música', 'Pódcasts']) {
        final textFinder = find.text(etiqueta);
        final chipBox = find
            .ancestor(
              of: textFinder,
              matching: find.byType(AnimatedContainer),
            )
            .first;
        final size = t.getSize(chipBox);
        final esperadoAncho = t.getSize(textFinder).width + 24.0;
        expect(size.height, 32.0, reason: 'El chip $etiqueta debe medir 32 px de alto');
        expect(
          (size.width - esperadoAncho).abs(),
          lessThanOrEqualTo(1.5),
          reason: 'El chip $etiqueta no debe estirarse a lo ancho',
        );
        expect((t.getTopLeft(chipBox).dy - 10.0).abs(), lessThanOrEqualTo(0.5));
      }

      // Enriquecimiento con contextos reales cargados
      expect(find.text('Canciones que te gustan'), findsOneWidget);
      expect(find.text('Lista Rica'), findsOneWidget);
      expect(find.text('Disco Rico'), findsOneWidget);

      // Lo que más escuchas se muestra como carrusel horizontal, no lista TrackTile
      expect(find.byType(TrackTile), findsNothing);
      expect(find.byType(TiraDeCanciones), findsWidgets);

      // Cambiar chip a Música actualiza contraste blanco/negro
      await t.tap(find.text('Música'));
      await t.pumpAndSettle();
      expect(t.widget<Text>(find.text('Música')).style?.color, Colors.black);
      expect(t.widget<Text>(find.text('Todo')).style?.color, Colors.white);
      await t.tap(find.text('Todo'));
      await t.pumpAndSettle();

      // Hover en acceso rápido actualiza gradiente ambiental y muestra botón Play #1ED760
      final gradienteFinder = find.byType(AnimatedContainer).first;
      final decoAntes =
          (t.widget<AnimatedContainer>(gradienteFinder).decoration
                  as BoxDecoration)
              .gradient
              as LinearGradient;
      final puntero = TestPointer(10, PointerDeviceKind.mouse);
      await t.sendEventToBinding(puntero.hover(t.getCenter(find.text('Lista Rica'))));
      await t.pumpAndSettle();
      final decoDespues =
          (t.widget<AnimatedContainer>(gradienteFinder).decoration
                  as BoxDecoration)
              .gradient
              as LinearGradient;
      expect(decoDespues.colors.first, isNot(equals(decoAntes.colors.first)));

      // Al hacer scroll, los chips permanecen fijados arriba (sticky)
      await t.drag(find.byType(CustomScrollView), const Offset(0, -320));
      await t.pumpAndSettle();
      expect((t.getTopLeft(find.text('Todo')).dy - yChipsInicial).abs(), lessThan(1.0));

      // Mostrar todo abre cuadrícula completa con botón Volver
      final mostrarTodoFinder = find.text('Mostrar todo').first;
      await t.ensureVisible(mostrarTodoFinder);
      await t.pumpAndSettle();
      await t.tap(mostrarTodoFinder);
      await t.pumpAndSettle();
      expect(find.byTooltip('Volver'), findsOneWidget);
      expect(find.byType(Wrap), findsOneWidget);
      await t.tap(find.byTooltip('Volver'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Volver'), findsNothing);

      // Modo rendimiento deja gradiente sin errores
      modoRendimiento.value = true;
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Home Experimental escala rejilla responsive, alinea artistas a la izquierda, muestra flechas al hover y no desborda a 1024x768 y 1440x900',
    (t) async {
      addTearDown(() => t.binding.setSurfaceSize(null));

      final config = _ConfigFalsa();
      final auth = _AuthConPermiso(config);
      final api = _ApiFalsa(auth);
      final player = PlayerController(api, config)
        ..premiumChecked = true
        ..isPremium = true
        ..ourDeviceId = 'dev1';
      final temas = TemaStore(config);
      final settings = Settings(config);
      final dir = Directory.systemTemp;
      final likes = LikedStore(api: api, auth: auth, directorio: dir);
      final followed = FollowedPlaylistsStore(
        api: api,
        auth: auth,
        obtenerUserId: () => 'u1',
      );
      final favoritos = ArtistasFavoritosStore(api: api, auth: auth);
      final carpetas = CarpetasStore(directorio: dir);
      final home = _HomeFalso(api: api, auth: auth)
        ..recientes = [
          for (var i = 1; i <= 8; i++)
            Track(
              id: 'r_$i',
              uri: 'spotify:track:r_$i',
              name: 'Rápida $i',
              artists: 'Artista $i',
              album: 'Álbum $i',
              artSmall: null,
              artMedium: null,
              durationMs: 180000,
              isLocal: false,
            ),
        ]
        ..artistas = [
          for (var i = 1; i <= 8; i++)
            Artist(
              id: 'ar_$i',
              uri: 'spotify:artist:ar_$i',
              name: 'Artista Cir $i',
              art: null,
            ),
        ]
        ..novedades = [
          for (var i = 1; i <= 8; i++)
            Album(
              id: 'al_$i',
              uri: 'spotify:album:al_$i',
              name: 'Novedad $i',
              artists: 'Subtítulo muy largo de prueba para dos líneas $i',
              art: null,
            ),
        ]
        ..masEscuchadas = [
          for (var i = 1; i <= 6; i++)
            Track(
              id: 'm_$i',
              uri: 'spotify:track:m_$i',
              name: 'Más Escuchada $i',
              artists: 'Intérprete $i',
              album: 'LP $i',
              artSmall: null,
              artMedium: null,
              durationMs: 180000,
              isLocal: false,
            ),
        ];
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

      // 1. Validar AppShell completo a 1024x768 sin desbordes
      await t.binding.setSurfaceSize(const Size(1024, 768));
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
      expect(t.takeException(), isNull);

      // En 1024x768 el panel tiene <820px -> 2 columnas y 48px de alto
      expect(t.getTopLeft(find.text('Rápida 3')).dy, greaterThan(t.getTopLeft(find.text('Rápida 1')).dy));
      final cardRapida1 = find
          .ancestor(
            of: find.text('Rápida 1'),
            matching: find.byType(SizedBox),
          )
          .first;
      expect(t.getSize(cardRapida1).height, 48.0);

      // Artistas circulares del mismo tamaño que álbumes y alineados a la izquierda
      await t.ensureVisible(find.byType(TiraDeArtistas));
      await t.pumpAndSettle();
      final artArtista = find
          .descendant(
            of: find.byType(TiraDeArtistas),
            matching: find.byType(ArtImage),
          )
          .first;
      final sizeArtista = t.getSize(artArtista);
      expect(sizeArtista.width, greaterThanOrEqualTo(154.0));
      final leftAvatar = t.getTopLeft(artArtista).dx;
      final leftNombreArtista = t.getTopLeft(find.text('Artista Cir 1')).dx;
      expect((leftNombreArtista - leftAvatar).abs(), lessThanOrEqualTo(1.0));
      expect(t.widget<Text>(find.text('Artista Cir 1')).textAlign, TextAlign.start);
      expect(find.text('Artista'), findsWidgets);

      // Flechas de carrusel ocultas por defecto y visibles solo al hacer hover en estantería
      final tiraArtistas = find.byType(TiraHorizontal).first;
      expect(
        find.descendant(of: tiraArtistas, matching: find.byIcon(Icons.chevron_right)),
        findsNothing,
      );
      final puntero = TestPointer(11, PointerDeviceKind.mouse);
      await t.sendEventToBinding(puntero.hover(t.getCenter(tiraArtistas)));
      await t.pumpAndSettle();
      expect(
        find.descendant(of: tiraArtistas, matching: find.byIcon(Icons.chevron_right)),
        findsOneWidget,
      );

      // Hover sobre tarjeta de artista muestra fondo #1F1F1F y Play flotante de 48px
      await t.sendEventToBinding(puntero.hover(t.getCenter(find.text('Artista Cir 1'))));
      await t.pumpAndSettle();
      final cardArtistaContainer = t.widget<AnimatedContainer>(
        find
            .ancestor(
              of: find.text('Artista Cir 1'),
              matching: find.byType(AnimatedContainer),
            )
            .first,
      );
      expect((cardArtistaContainer.decoration as BoxDecoration).color, const Color(0xFF1F1F1F));
      final playFlotante = find
          .descendant(
            of: find.byType(TiraDeArtistas),
            matching: find.byIcon(Icons.play_arrow_rounded),
          )
          .first;
      final playBox = find
          .ancestor(of: playFlotante, matching: find.byType(SizedBox))
          .first;
      expect(t.getSize(playBox), const Size(48, 48));

      await t.ensureVisible(find.byType(TiraDeAlbumes));
      await t.pumpAndSettle();
      final artAlbum = find
          .descendant(
            of: find.byType(TiraDeAlbumes),
            matching: find.byType(ArtImage),
          )
          .first;
      expect(sizeArtista, equals(t.getSize(artAlbum)));

      // 2. Validar AppShell completo a 1440x900 sin desbordes y rejilla 2x4
      await t.binding.setSurfaceSize(const Size(1440, 900));
      await t.pumpAndSettle();
      await t.drag(
        find.descendant(
          of: find.byType(HomeScreen),
          matching: find.byType(CustomScrollView),
        ),
        const Offset(0, 600),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(
        t.getTopLeft(find.text('Rápida 4')).dy,
        equals(t.getTopLeft(find.text('Rápida 1')).dy),
      );

      // 3. Validar panel ancho (>= 1141 px) escalando accesos rápidos a 64px de alto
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
      expect(t.takeException(), isNull);
      final cardAncha = find
          .ancestor(
            of: find.text('Rápida 1'),
            matching: find.byType(SizedBox),
          )
          .first;
      expect(t.getSize(cardAncha).height, 64.0);

      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(milliseconds: 200));
      playerDisposed = true;
      player.dispose();
    },
  );

  testWidgets(
    'Pantalla completa anima el cambio de pista, respeta modoRendimiento y ubica letras en dos columnas equilibradas',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1280, 760));
      addTearDown(() => t.binding.setSurfaceSize(null));
      addTearDown(() => modoRendimiento.value = false);

      final config = _ConfigFalsa();
      final auth = _AuthConPermiso(config);
      final api = _ApiFalsa(auth);
      const pista1 = Track(
        id: 'trk_fs1',
        uri: 'spotify:track:trk_fs1',
        name: 'Pista Uno',
        artists: 'Artista Uno',
        album: 'Álbum Uno',
        artSmall: null,
        artMedium: null,
        durationMs: 200000,
        isLocal: false,
      );
      const pista2 = Track(
        id: 'trk_fs2',
        uri: 'spotify:track:trk_fs2',
        name: 'Pista Dos',
        artists: 'Artista Dos',
        album: 'Álbum Dos',
        artSmall: null,
        artMedium: null,
        durationMs: 215000,
        isLocal: false,
      );
      const pista3 = Track(
        id: 'trk_fs3',
        uri: 'spotify:track:trk_fs3',
        name: 'Pista Tres',
        artists: 'Artista Tres',
        album: 'Álbum Tres',
        artSmall: null,
        artMedium: null,
        durationMs: 185000,
        isLocal: false,
      );

      Playback estadoCon(Track t) => Playback(
            track: t,
            isPlaying: false,
            progressMs: 15000,
            deviceId: 'dev1',
            deviceName: 'NeoFy',
            volumePercent: 60,
            shuffle: false,
            repeat: 'off',
            contextUri: 'spotify:playlist:pl1',
          );

      final player = PlayerController(api, config)
        ..premiumChecked = true
        ..isPremium = true
        ..ourDeviceId = 'dev1'
        ..state = estadoCon(pista1);
      player.progressMs.value = 15000;
      player.currentUri.value = pista1.uri;

      final temas = TemaStore(config);
      final likes = LikedStore(api: api, auth: auth, directorio: Directory.systemTemp);
      final home = _HomeFalso(api: api, auth: auth);
      final letras = _LetrasFalsas(
        ResultadoLetra(
          LineaDeLetra.leer({
            'syncedLyrics': '[00:05.00] Verso inicial\n[00:10.00] Segundo verso',
          }, 215000),
          'Verso inicial\nSegundo verso',
        ),
      );

      addTearDown(() {
        temas.dispose();
        player.dispose();
        likes.dispose();
        home.dispose();
        letras.dispose();
      });

      await t.pumpWidget(
        MaterialApp(
          theme: temas.themeDataOscuro,
          home: PantallaCompletaNowPlaying(
            player: player,
            likes: likes,
            home: home,
            letrasService: letras,
            contextoTitulo: 'Lista Inmersiva',
            onCerrar: _noop,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Pista Uno'), findsOneWidget);

      final fondoFinder = find.descendant(
        of: find.byType(PantallaCompletaNowPlaying),
        matching: find.byType(AnimatedContainer),
      );
      final gradAntes =
          (t.widget<AnimatedContainer>(fondoFinder.first).decoration
                  as BoxDecoration)
              .gradient
              as LinearGradient;

      // Cambiar de pista debe cruzar suavemente título/carátula y cambiar el fondo ambiental
      player.state = estadoCon(pista2);
      player.currentUri.value = pista2.uri;
      player.notificar();
      await t.pump();
      await t.pump(const Duration(milliseconds: 120));
      expect(find.text('Pista Uno'), findsOneWidget);
      expect(find.text('Pista Dos'), findsOneWidget);

      await t.pumpAndSettle();
      expect(find.text('Pista Uno'), findsNothing);
      expect(find.text('Pista Dos'), findsOneWidget);

      final gradDespues =
          (t.widget<AnimatedContainer>(fondoFinder.first).decoration
                  as BoxDecoration)
              .gradient
              as LinearGradient;
      expect(gradDespues.colors.first, isNot(equals(gradAntes.colors.first)));

      // Abrir letras coloca portada+info en columna izquierda y letras limpias en derecha sin duplicar X
      await t.tap(find.byTooltip('Mostrar letra'));
      await t.pumpAndSettle();

      final lyricsFinder = find.byType(LyricsView);
      expect(lyricsFinder, findsOneWidget);
      expect(t.widget<LyricsView>(lyricsFinder).inmersivo, isTrue);
      expect(find.byTooltip('Cerrar letra'), findsNothing);

      final tituloLeft = t.getCenter(find.text('Pista Dos')).dx;
      final lyricsLeft = t.getTopLeft(lyricsFinder).dx;
      final lyricsCenter = t.getCenter(lyricsFinder).dx;
      expect(tituloLeft, lessThan(640.0));
      expect(lyricsLeft, greaterThan(560.0));
      expect(lyricsCenter, greaterThan(640.0));

      final btnSalir = find.byTooltip('Salir de pantalla completa');
      expect(t.getTopRight(btnSalir).dx, greaterThan(1220.0));
      expect(
        (t.getCenter(find.byType(BotonPlayExpresivo)).dx - 640.0).abs(),
        lessThanOrEqualTo(4.0),
      );

      // En modoRendimiento, el cambio de pista ocurre sin animaciones ni degradado extra
      modoRendimiento.value = true;
      await t.pumpAndSettle();
      player.state = estadoCon(pista3);
      player.currentUri.value = pista3.uri;
      player.notificar();
      await t.pump();
      expect(find.text('Pista Dos'), findsNothing);
      expect(find.text('Pista Tres'), findsOneWidget);
      expect(t.widget<AnimatedContainer>(fondoFinder.first).duration, Duration.zero);
      expect(t.takeException(), isNull);

      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(milliseconds: 200));
    },
  );

  testWidgets(
    'NeoFy Experimental mantiene chips de biblioteca en una sola fila a 1440×900 y oculta columna Álbum en AlbumScreen',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => t.binding.setSurfaceSize(null));

      final config = _ConfigFalsa();
      final auth = _AuthConPermiso(config);
      final api = _ApiFalsa(auth);
      const pista = Track(
        id: 'trk1',
        uri: 'spotify:track:trk1',
        name: 'Canción Activa',
        artists: 'Artista Prueba',
        album: 'Álbum Prueba',
        artSmall: null,
        artMedium: null,
        durationMs: 185000,
        isLocal: false,
      );
      final player = PlayerController(api, config)
        ..premiumChecked = true
        ..isPremium = true
        ..ourDeviceId = 'dev1'
        ..state = const Playback(
          track: pista,
          isPlaying: false,
          progressMs: 15000,
          deviceId: 'dev1',
          deviceName: 'NeoFy',
          volumePercent: 50,
          shuffle: false,
          repeat: 'off',
          contextUri: null,
        );
      player.progressMs.value = 15000;
      player.currentUri.value = pista.uri;
      final temas = TemaStore(config);
      final settings = Settings(config);
      final dir = Directory.systemTemp;
      final likes = LikedStore(api: api, auth: auth, directorio: dir);
      final followed = FollowedPlaylistsStore(
        api: api,
        auth: auth,
        obtenerUserId: () => 'u1',
      );
      final favoritos = ArtistasFavoritosStore(api: api, auth: auth);
      final carpetas = CarpetasStore(directorio: dir);
      final home = _HomeFalso(api: api, auth: auth);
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

      // EXP-3: los 3 chips de filtro en Biblioteca quedan alineados en 1 sola fila.
      final yPlaylists = t.getCenter(find.text('Playlists').first).dy;
      final yArtistas = t.getCenter(find.text('Artistas').first).dy;
      final yAlbumes = t.getCenter(find.text('Álbumes').first).dy;
      expect((yPlaylists - yArtistas).abs(), lessThanOrEqualTo(1.0));
      expect((yPlaylists - yAlbumes).abs(), lessThanOrEqualTo(1.0));

      // EXP-2: al abrir un álbum en Experimental, EncabezadoPistas no muestra «Álbum».
      await t.tap(
        find.descendant(
          of: find.byType(NowPlayingBar),
          matching: find.text('Canción Activa'),
        ),
      );
      await t.pumpAndSettle();

      final cabecera = find.byType(EncabezadoPistas);
      expect(cabecera, findsOneWidget);
      expect(
        find.descendant(of: cabecera, matching: find.text('Título')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: cabecera, matching: find.text('Álbum')),
        findsNothing,
      );
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
      playerDisposed = true;
      player.dispose();
    },
  );
}

class _LetrasFalsas extends LetrasService {
  _LetrasFalsas(this.resultado);

  final ResultadoLetra? resultado;

  @override
  Future<ResultadoLetra?> obtener(Track track, {bool forzar = false}) async =>
      resultado;
}

class _AuthConPermiso extends SpotifyAuth {
  _AuthConPermiso(super.config);

  @override
  bool hasScope(String scope) => scope == kScopeLibraryModify;
}

class _CarpetasFalsas extends CarpetasStore {
  _CarpetasFalsas() : super(directorio: Directory.systemTemp);

  @override
  Future<void> crearCarpeta(String nombre) async {
    carpetas.add(Carpeta(id: 'carpeta-${carpetas.length + 1}', nombre: nombre));
    notifyListeners();
  }

  @override
  Future<void> moverPlaylist(String playlistId, String? carpetaId) async {
    for (final c in carpetas) {
      c.playlistIds.remove(playlistId);
    }
    if (carpetaId != null) {
      for (final c in carpetas) {
        if (c.id == carpetaId) {
          c.playlistIds.add(playlistId);
          break;
        }
      }
    }
    notifyListeners();
  }
}
