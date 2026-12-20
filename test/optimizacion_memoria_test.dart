import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/artistas_favoritos_store.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/letras_service.dart';
import 'package:neofy/core/liked_store.dart';
import 'package:neofy/core/metadata_sidecar.dart';
import 'package:neofy/core/models.dart';
import 'package:neofy/core/player_state.dart';
import 'package:neofy/core/spotify_api.dart';
import 'package:neofy/core/tema_store.dart';
import 'package:neofy/core/temporizador_apagado.dart';
import 'package:neofy/ui/right_sidebar.dart';
import 'package:path/path.dart' as p;

class _ApiDePrueba extends SpotifyApi {
  _ApiDePrueba() : super(SpotifyAuth(AppConfig()));

  Future<Playback?> Function()? alConsultarPlayback;
  int llamadasCola = 0;
  int llamadasArtista = 0;

  @override
  Future<Playback?> playbackState() async {
    final cb = alConsultarPlayback;
    if (cb != null) return cb();
    return null;
  }

  @override
  Future<List<Track>> queue() async {
    llamadasCola++;
    return const [];
  }

  @override
  Future<Artist> artist(String id) async {
    llamadasArtista++;
    return Artist(id: id, uri: 'spotify:artist:$id', name: 'Artista', art: null);
  }
}

class _SidecarEspia extends MetadataSidecar {
  _SidecarEspia() : super(puedeArrancar: () => true);

  int llamadasCreditos = 0;
  int llamadasCanvas = 0;
  int llamadasInsights = 0;
  int llamadasDetenerInactivo = 0;

  @override
  Future<CreditosDePista?> creditosDePista(String trackId) async {
    llamadasCreditos++;
    return null;
  }

  @override
  Future<CanvasDePista?> canvasDePista(String trackId) async {
    llamadasCanvas++;
    return null;
  }

  @override
  Future<InfoArtistaExtendida?> infoArtistaExtendida(String artistId) async {
    llamadasInsights++;
    return null;
  }

  @override
  Future<void> detenerSiInactivo({bool inmediato = false}) async {
    llamadasDetenerInactivo++;
  }
}

class _LetrasEspia extends LetrasService {
  int llamadasLetra = 0;

  @override
  Future<ResultadoLetra?> obtener(Track track, {bool forzar = false}) async {
    llamadasLetra++;
    return null;
  }
}

Track _pista(int i) => Track(
      id: 'id_$i',
      uri: 'spotify:track:id_$i',
      name: 'Canción número $i con título de prueba para superar umbral',
      artists: 'Artista $i',
      album: 'Álbum $i',
      artSmall: 'https://i.scdn.co/image/small_$i',
      artMedium: 'https://i.scdn.co/image/medium_$i',
      durationMs: 180000 + i,
      isLocal: false,
    );

Playback _reproduccion({
  int progressMs = 1000,
  bool isPlaying = true,
  String uri = 'spotify:track:uno',
}) =>
    Playback(
      track: Track(
        id: 'uno',
        uri: uri,
        name: 'Pista Uno',
        artists: 'Artista',
        album: 'Disco',
        artSmall: null,
        artMedium: null,
        durationMs: 200000,
        isLocal: false,
      ),
      isPlaying: isPlaying,
      progressMs: progressMs,
      deviceId: 'dev',
      deviceName: 'NeoFy',
      volumePercent: 50,
      shuffle: false,
      repeat: 'off',
      contextUri: 'spotify:playlist:test',
      canSkipNext: true,
      canSkipPrevious: true,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MetadataSidecar bajo demanda', () {
    test('por defecto no arranca ni se marca disponible', () async {
      final sidecar = MetadataSidecar();
      addTearDown(sidecar.dispose);

      expect(sidecar.ready, isFalse);
      expect(sidecar.puedeUsarse, isFalse);
      expect(await sidecar.asegurarListo(), isFalse);
      await sidecar.detenerSiInactivo(inmediato: true);
      expect(sidecar.pid, isNull);
    });

    test('respeta puedeArrancar antes de lanzar proceso', () async {
      var habilitado = false;
      final sidecar = MetadataSidecar(puedeArrancar: () => habilitado);
      addTearDown(sidecar.dispose);

      expect(sidecar.puedeUsarse, isFalse);
      expect(await sidecar.asegurarListo(), isFalse);

      habilitado = true;
      expect(sidecar.puedeUsarse, isTrue);
    });
  });

  group('PlayerController sondeo y visibilidad', () {
    test('omite notifyListeners cuando el poll solo avanza el progreso',
        () async {
      final api = _ApiDePrueba();
      final controller = PlayerController(api, AppConfig());
      addTearDown(controller.dispose);

      var notificaciones = 0;
      controller.addListener(() => notificaciones++);

      var llamada = 0;
      var pollActual = Completer<void>();
      api.alConsultarPlayback = () async {
        llamada++;
        try {
          if (llamada == 1) {
            return _reproduccion(progressMs: 1000, isPlaying: true);
          }
          if (llamada == 2) {
            return _reproduccion(progressMs: 4200, isPlaying: true);
          }
          return _reproduccion(progressMs: 4500, isPlaying: false);
        } finally {
          Future<void>.microtask(() {
            if (!pollActual.isCompleted) pollActual.complete();
          });
        }
      };

      controller.start();
      await pollActual.future;
      expect(notificaciones, 1);

      pollActual = Completer<void>();
      controller.setWindowVisible(false);
      controller.setWindowVisible(true);
      await pollActual.future;
      expect(notificaciones, 1);
      expect(controller.progressMs.value, closeTo(4200, 100));

      pollActual = Completer<void>();
      controller.setWindowVisible(false);
      controller.setWindowVisible(true);
      await pollActual.future;
      expect(notificaciones, 2);
      expect(controller.state.isPlaying, isFalse);
    });
  });

  group('LikedStore carga ligera y descarga de RAM', () {
    test('cargarUrisDesdeDisco carga URIs sin inflar la lista de pistas',
        () async {
      final dir = Directory.systemTemp.createTempSync('neofy_likes_uris_');
      addTearDown(() => dir.deleteSync(recursive: true));

      final pistas = [for (var i = 0; i < 400; i++) _pista(i)];
      final json = jsonEncode({
        'total': pistas.length,
        'pistas': [for (final t in pistas) t.aLocal()],
      });
      expect(json.length, greaterThan(64 * 1024));
      await File(p.join(dir.path, 'biblioteca.json')).writeAsString(json);

      final auth = SpotifyAuth(AppConfig());
      final store = LikedStore(
        api: SpotifyApi(auth),
        auth: auth,
        directorio: dir,
      );
      addTearDown(store.dispose);

      await store.cargarUrisDesdeDisco();

      expect(store.tieneUrisDeBiblioteca, isTrue);
      expect(store.bibliotecaCompleta, isFalse);
      expect(store.biblioteca, isEmpty);
      expect(store.totalBiblioteca, 400);
      expect(store.isSaved('spotify:track:id_0'), isTrue);
      expect(store.isSaved('spotify:track:id_399'), isTrue);
      expect(store.urisGuardadas.length, 400);
    });

    test('liberarMemoriaDeBiblioteca vacía pistas conservando los likes',
        () async {
      final dir = Directory.systemTemp.createTempSync('neofy_likes_free_');
      addTearDown(() => dir.deleteSync(recursive: true));

      final pistas = [for (var i = 0; i < 350; i++) _pista(i)];
      await File(p.join(dir.path, 'biblioteca.json')).writeAsString(jsonEncode({
        'total': pistas.length,
        'pistas': [for (final t in pistas) t.aLocal()],
      }));

      final auth = SpotifyAuth(AppConfig());
      final store = LikedStore(
        api: SpotifyApi(auth),
        auth: auth,
        directorio: dir,
      );
      addTearDown(store.dispose);

      await store.cargarDesdeDisco();
      expect(store.bibliotecaCompleta, isTrue);
      expect(store.biblioteca, hasLength(350));

      expect(store.liberarMemoriaDeBiblioteca(), isTrue);

      expect(store.biblioteca, isEmpty);
      expect(store.bibliotecaCompleta, isFalse);
      expect(store.tieneUrisDeBiblioteca, isTrue);
      expect(store.isSaved('spotify:track:id_10'), isTrue);

        await store.cargarBiblioteca();
        expect(store.biblioteca, hasLength(350));
        expect(store.bibliotecaCompleta, isTrue);
      });
  });

  group('RightSidebar plegado no despierta sidecar ni red', () {
    testWidgets(
      'no consulta sidecar, letras ni cola mientras está plegado y carga al desplegar',
      (tester) async {
        final config = AppConfig();
        final temas = TemaStore(config);
        final api = _ApiDePrueba();
        final auth = SpotifyAuth(config);
        final player = PlayerController(api, config);
        final dir = Directory.systemTemp.createTempSync('neofy_rs_test_');
        final likes = LikedStore(api: api, auth: auth, directorio: dir);
        final favoritos = ArtistasFavoritosStore(api: api, auth: auth);
        final sidecar = _SidecarEspia();
        final letras = _LetrasEspia();
        final temporizador = TemporizadorApagado(player);
        addTearDown(() {
          temporizador.dispose();
          letras.dispose();
          sidecar.dispose();
          favoritos.dispose();
          likes.dispose();
          player.dispose();
          temas.dispose();
          dir.deleteSync(recursive: true);
        });

        final pistaUno = _reproduccion(uri: 'spotify:track:uno').copyWith(
          track: const Track(
            id: 'uno',
            uri: 'spotify:track:uno',
            name: 'Pista Uno',
            artists: 'Artista',
            listaDeArtistas: [
              ArtistaDePista(
                id: 'art1',
                uri: 'spotify:artist:art1',
                name: 'Artista',
              ),
            ],
            album: 'Disco',
            artSmall: null,
            artMedium: null,
            durationMs: 200000,
            isLocal: false,
          ),
        );
        player.state = pistaUno;
        player.currentUri.value = pistaUno.track!.uri;

        Widget construir({required bool plegado}) => MaterialApp(
          theme: temas.themeDataOscuro,
          home: Scaffold(
            body: Row(
              children: [
                const Expanded(child: SizedBox()),
                RightSidebar(
                  api: api,
                  player: player,
                  likes: likes,
                  favoritos: favoritos,
                  sidecar: sidecar,
                  letras: letras,
                  temporizador: temporizador,
                  playlists: const [],
                  plegado: plegado,
                  expandido: false,
                  mostrarCola: false,
                  contextoTitulo: 'Lista',
                  onTogglePlegado: () {},
                  onToggleExpandido: () {},
                  onAbrirCola: () {},
                  onCerrarCola: () {},
                  onAbrirLetraCompleta: () {},
                  onAbrirArtista: (_) {},
                  onAbrirAlbum: (_) {},
                ),
              ],
            ),
          ),
        );

        await tester.pumpWidget(construir(plegado: true));
        await tester.pump();

        expect(sidecar.llamadasCreditos, 0);
        expect(sidecar.llamadasCanvas, 0);
        expect(sidecar.llamadasInsights, 0);
        expect(letras.llamadasLetra, 0);
        expect(api.llamadasCola, 0);

        // Cambia la pista mientras sigue plegado: tampoco debe cargar nada.
        final pistaDos = pistaUno.copyWith(
          track: pistaUno.track!.copyWith(
            id: 'dos',
            uri: 'spotify:track:dos',
            name: 'Pista Dos',
          ),
        );
        player.state = pistaDos;
        player.currentUri.value = pistaDos.track!.uri;
        player.notificar();
        await tester.pump();

        expect(sidecar.llamadasCreditos, 0);
        expect(sidecar.llamadasCanvas, 0);
        expect(sidecar.llamadasInsights, 0);
        expect(letras.llamadasLetra, 0);
        expect(api.llamadasCola, 0);

        // Al desplegarse, carga de inmediato para la pista actual.
        await tester.pumpWidget(construir(plegado: false));
        await tester.pump();

        expect(sidecar.llamadasCreditos, 1);
        expect(sidecar.llamadasCanvas, 1);
        expect(sidecar.llamadasInsights, 1);
        expect(letras.llamadasLetra, 1);
        expect(api.llamadasCola, 1);

        // Al volver a plegarse, solicita detener el sidecar si está inactivo.
        await tester.pumpWidget(construir(plegado: true));
        await tester.pump(const Duration(milliseconds: 250));
        expect(sidecar.llamadasDetenerInactivo, 1);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 250));
      },
    );
  });
}
