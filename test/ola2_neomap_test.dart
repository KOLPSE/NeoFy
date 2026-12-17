import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/artistas_favoritos_store.dart';
import 'package:neofy/core/audio_stream_resolver.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/followed_playlists_store.dart';
import 'package:neofy/core/liked_store.dart';
import 'package:neofy/core/metadata_sidecar.dart';
import 'package:neofy/core/models.dart';
import 'package:neofy/core/player_state.dart';
import 'package:neofy/core/spotify_api.dart';
import 'package:neofy/core/temas.dart';
import 'package:neofy/core/temas_incluidos.dart';
import 'package:neofy/ui/menu_contextual.dart';
import 'package:neofy/ui/queue_screen.dart';
import 'package:neofy/ui/search_screen.dart';
import 'package:neofy/ui/track_tile.dart';

class _ConfigMemoria extends AppConfig {
  _ConfigMemoria() : super();

  @override
  Future<void> save() async {}
}

class _ApiColaStub extends SpotifyApi {
  _ApiColaStub(super.auth, {this.cola = const []});

  final List<Track> cola;

  @override
  Future<List<Track>> queue() async => cola;

  @override
  Future<bool> addToQueue(String uri, {String? deviceId}) async => true;

  @override
  Future<Playback?> playbackState() async => null;
}

Map<String, dynamic> _respuestaAndroid(String url) => <String, dynamic>{
  'playabilityStatus': <String, dynamic>{'status': 'OK'},
  'streamingData': <String, dynamic>{
    'expiresInSeconds': '21600',
    'adaptiveFormats': <Map<String, dynamic>>[
      <String, dynamic>{
        'url': url,
        'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
        'averageBitrate': 128000,
        'approxDurationMs': '180000',
      },
    ],
  },
};

const _pistaPrueba = Track(
  id: 'tr1',
  uri: 'spotify:track:tr1',
  name: 'Blinding Lights',
  artists: 'The Weeknd',
  album: 'After Hours',
  artSmall: null,
  artMedium: null,
  durationMs: 200000,
  isLocal: false,
);

const _pistaCola1 = Track(
  id: 'q1',
  uri: 'spotify:track:q1',
  name: 'Pista Manual',
  artists: 'Artista A',
  album: 'Disco A',
  artSmall: null,
  artMedium: null,
  durationMs: 180000,
  isLocal: false,
);

const _pistaCola2 = Track(
  id: 'q2',
  uri: 'spotify:track:q2',
  name: 'Pista Contexto',
  artists: 'Artista B',
  album: 'Disco B',
  artSmall: null,
  artMedium: null,
  durationMs: 190000,
  isLocal: false,
);

void main() {
  group('crd_41f01f9419f9da0e · Rotación y cooldown ante HTTP 403 en Free', () {
    test('excluye ANDROID tras 403 y rota a yt-dlp; cooldown evita bucle', () async {
      var ahora = DateTime(2026, 12, 17, 15, 0);
      final llamadasCliente = <String>[];
      var llamadasYtDlp = 0;

      final resolver = AudioStreamResolver(
        clock: () => ahora,
        playerPostFn: (videoId, clientName, body, headers, timeout) async {
          llamadasCliente.add(clientName);
          if (clientName == 'ANDROID') {
            return _respuestaAndroid('https://rr1.googlevideo.com/android/$videoId');
          }
          return <String, dynamic>{
            'playabilityStatus': <String, dynamic>{'status': 'LOGIN_REQUIRED'},
          };
        },
        ytDlpResolverFn: (videoId) async {
          llamadasYtDlp++;
          return ResolvedAudioStream(
            videoId: videoId,
            url: 'https://rr2.googlevideo.com/ytdlp/$videoId',
            mimeType: 'audio/mp4',
            bitrate: 128000,
            expiresAt: ahora.add(const Duration(minutes: 45)),
            userAgent: 'yt-dlp-ua/1.0',
            clientName: 'YTDLP',
          );
        },
      );
      addTearDown(resolver.dispose);

      // 1. Primera resolución cae a ANDROID.
      final primero = await resolver.resolve('vid1');
      expect(primero?.clientName, 'ANDROID');

      // 2. El sidecar devuelve 403: se excluye ANDROID y el reintento pasa a YTDLP.
      resolver.reportarErrorHttp403('ANDROID', videoId: 'vid1');
      final reintento = await resolver.resolve(
        'vid1',
        forceRefresh: true,
        excluirClientes: const {'ANDROID'},
      );
      expect(reintento?.clientName, 'YTDLP');
      expect(llamadasYtDlp, 1);

      // 3. Un segundo 403 sobre ANDROID activa el cooldown de sesión.
      resolver.reportarErrorHttp403('ANDROID', videoId: 'vid2');
      expect(resolver.estaEnCooldown('ANDROID'), isTrue);

      llamadasCliente.clear();
      final siguiente = await resolver.resolve('vid3');
      expect(siguiente?.clientName, 'YTDLP');
      expect(llamadasCliente.contains('ANDROID'), isFalse);

      // 4. Pasado el cooldown, ANDROID vuelve a estar disponible.
      ahora = ahora.add(AudioStreamResolver.kCooldownCliente403 + const Duration(seconds: 1));
      expect(resolver.estaEnCooldown('ANDROID'), isFalse);
    });
  });

  group('crd_8422d55b26ec4c6b · Rejilla Explorar todo en Buscar Experimental', () {
    testWidgets('muestra rejilla de tarjetas de color y lanza búsqueda al pulsar', (t) async {
      final config = _ConfigMemoria();
      final auth = SpotifyAuth(config);
      final api = SpotifyApi(auth);
      final player = PlayerController(api, config)..isPremium = false;
      addTearDown(player.dispose);
      final likes = LikedStore(api: api, auth: auth, onReauth: () async {});
      final followed = FollowedPlaylistsStore(
        api: api,
        auth: auth,
        onReauth: () async {},
        obtenerUserId: () => 'u1',
      );
      final favoritos = ArtistasFavoritosStore(api: api, auth: auth);
      final sidecar = MetadataSidecar(
        localeEfectivo: () => 'es_ES',
        puedeArrancar: () => false,
      );
      addTearDown(sidecar.dispose);
      final busquedaCtrl = TextEditingController();
      addTearDown(busquedaCtrl.dispose);

      await t.pumpWidget(
        MaterialApp(
          theme: construirThemeData(temaNeoFyExperimental),
          home: Scaffold(
            body: SearchScreen(
              api: api,
              player: player,
              likes: likes,
              followed: followed,
              favoritos: favoritos,
              sidecar: sidecar,
              localeEfectivo: 'es_ES',
              playlists: const [],
              busquedaGlobal: busquedaCtrl,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      expect(find.byKey(const ValueKey('rejilla-explorar-todo')), findsOneWidget);
      expect(find.text('Explorar todo'), findsOneWidget);

      await t.tap(find.text('Rock'));
      await t.pump();
      expect(busquedaCtrl.text, 'Rock');
    });
  });

  group('crd_841126a4e87b9eaa · Créditos, buscar playlist y Compartir', () {
    testWidgets('accionesContextualesDePista en Experimental incluye créditos y compartir', (t) async {
      late List<dynamic> opciones;
      await t.pumpWidget(
        MaterialApp(
          theme: construirThemeData(temaNeoFyExperimental),
          home: Scaffold(
            body: Builder(
              builder: (ctx) {
                opciones = accionesContextualesDePista(
                  ctx,
                  pista: _pistaPrueba,
                  actions: const TrackActions(),
                );
                return TextButton(
                  onPressed: () => mostrarCreditosDePista(ctx, _pistaPrueba),
                  child: const Text('Créditos'),
                );
              },
            ),
          ),
        ),
      );

      final textos = opciones.map((o) => (o as dynamic).texto as String).toList();
      expect(textos, contains('Mostrar créditos'));
      expect(textos, contains('Compartir'));

      await t.tap(find.text('Créditos'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('dialogo-creditos-pista')), findsOneWidget);
      expect(find.text('After Hours'), findsOneWidget);
    });

    testWidgets('pickPlaylist en Experimental filtra playlists con campo de búsqueda', (t) async {
      const listas = [
        Playlist(id: '1', uri: 'spotify:playlist:1', name: 'Rock Clásico', art: null, owner: 'yo', ownerId: 'u1', trackCount: 10),
        Playlist(id: '2', uri: 'spotify:playlist:2', name: 'Jazz Nocturno', art: null, owner: 'yo', ownerId: 'u1', trackCount: 8),
      ];
      await t.pumpWidget(
        MaterialApp(
          theme: construirThemeData(temaNeoFyExperimental),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => pickPlaylist(ctx, listas),
                child: const Text('Abrir picker'),
              ),
            ),
          ),
        ),
      );

      await t.tap(find.text('Abrir picker'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('buscar-playlist-picker')), findsOneWidget);
      expect(find.text('Rock Clásico'), findsOneWidget);
      expect(find.text('Jazz Nocturno'), findsOneWidget);

      await t.enterText(find.byKey(const ValueKey('buscar-playlist-picker')), 'jazz');
      await t.pump();
      expect(find.text('Rock Clásico'), findsNothing);
      expect(find.text('Jazz Nocturno'), findsOneWidget);
    });
  });

  group('crd_cff2a25d54757fef · Secciones de cola 16 px negrita y Borrar cola', () {
    testWidgets('muestra botón Borrar cola y enlace al origen en Experimental', (t) async {
      final config = _ConfigMemoria();
      final auth = SpotifyAuth(config);
      final api = _ApiColaStub(auth, cola: const [_pistaCola1, _pistaCola2]);
      final player = PlayerController(api, config)
        ..ourDeviceId = 'dev1'
        ..state = const Playback(
          track: _pistaPrueba,
          isPlaying: true,
          progressMs: 1000,
          deviceId: 'dev1',
          deviceName: 'NeoFy',
          volumePercent: 60,
          shuffle: false,
          repeat: 'off',
          contextUri: 'spotify:playlist:pl1',
        );
      addTearDown(player.dispose);
      await player.addToQueue(_pistaCola1.uri);
      final likes = LikedStore(api: api, auth: auth, onReauth: () async {});
      var origenAbierto = false;

      await t.pumpWidget(
        MaterialApp(
          theme: construirThemeData(temaNeoFyExperimental),
          home: Scaffold(
            body: QueueScreen(
              api: api,
              player: player,
              likes: likes,
              contextoTitulo: 'Favoritas 2026',
              onAbrirContexto: () => origenAbierto = true,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      expect(find.text('Sonando ahora'), findsOneWidget);
      expect(find.byKey(const ValueKey('boton-borrar-cola')), findsOneWidget);
      expect(find.byKey(const ValueKey('enlace-origen-cola')), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('enlace-origen-cola')));
      expect(origenAbierto, isTrue);

      await t.tap(find.byKey(const ValueKey('boton-borrar-cola')));
      await t.pumpAndSettle();
      expect(player.colaManual, isEmpty);
      expect(find.byKey(const ValueKey('boton-borrar-cola')), findsNothing);

      await t.pumpWidget(const SizedBox.shrink());
      likes.dispose();
      player.dispose();
      await t.pump(const Duration(seconds: 2));
    });
  });
}
