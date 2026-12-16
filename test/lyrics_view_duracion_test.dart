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
import 'package:neofy/core/temporizador_apagado.dart';
import 'package:neofy/ui/letra_sincronizada.dart';
import 'package:neofy/ui/lyrics_view.dart';
import 'package:neofy/ui/right_sidebar.dart';

class _Config extends AppConfig {
  _Config() : super();

  @override
  Future<void> save() async {}
}

class _Api extends SpotifyApi {
  _Api(super.auth);
}

class _Jugador extends PlayerController {
  _Jugador(super.api, super.config);

  int? posicionForzadaMs;

  @override
  int get posicionActualMs => posicionForzadaMs ?? super.posicionActualMs;

  void avisar() => notifyListeners();
}

/// Devuelve una letra distinta según la duración de la pista, como haría
/// LRCLIB con dos versiones de la misma canción.
class _LetrasPorDuracion extends LetrasService {
  final pedidas = <int>[];

  @override
  Future<ResultadoLetra?> obtener(Track track, {bool forzar = false}) async {
    pedidas.add(track.durationMs);
    if (track.durationMs >= 230000) {
      return const ResultadoLetra(
        [],
        'solo texto de la versión larga',
        sincronizacionDescartada: true,
      );
    }
    return ResultadoLetra(
      LineaDeLetra.leer({
        'syncedLyrics': '[00:01.00] Verso corto\n[00:04.00] Otro verso',
      }, track.durationMs),
      'Verso corto\nOtro verso',
    );
  }
}

Track _pista(int durationMs) => Track(
  id: 'lyr',
  uri: 'spotify:track:lyr',
  name: 'Verso Libre',
  artists: 'Autor Test',
  album: 'Disco Test',
  artSmall: null,
  artMedium: null,
  durationMs: durationMs,
  isLocal: false,
);

Playback _estado(Track pista) => Playback(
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

void main() {
  testWidgets(
    'LyricsView vuelve a elegir la letra si la misma pista cambia de duración',
    (t) async {
      final config = _Config();
      final player = _Jugador(_Api(SpotifyAuth(config)), config)
        ..state = _estado(_pista(200000));
      addTearDown(player.dispose);
      final letras = _LetrasPorDuracion();
      addTearDown(letras.dispose);

      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LyricsView(
              track: _pista(200000),
              player: player,
              letrasService: letras,
              onClose: () {},
            ),
          ),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(letras.pedidas, [200000]);
      expect(find.text('Verso corto'), findsOneWidget);
      expect(find.byKey(const ValueKey('letra-sin-sincronizar')), findsNothing);

      // Una variación de pocos milisegundos no es otra versión.
      player.state = _estado(_pista(200300));
      player.avisar();
      await t.pump(const Duration(milliseconds: 100));
      expect(letras.pedidas, [200000]);

      // El respaldo Free descubre que el audio dura 4 s más.
      player.state = _estado(_pista(240000));
      player.avisar();
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(letras.pedidas, [200000, 240000]);
      expect(find.text('Verso corto'), findsNothing);
      expect(find.text('solo texto de la versión larga'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('letra-sin-sincronizar')),
        findsOneWidget,
      );

      // Sin avisos nuevos no vuelve a pedir.
      player.avisar();
      await t.pump(const Duration(milliseconds: 100));
      expect(letras.pedidas.length, 2);

      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'RightSidebar actualiza la línea activa con posicionActualMs sin esperar al tick de 500 ms',
    (t) async {
      final config = _Config();
      final auth = SpotifyAuth(config);
      final api = _Api(auth);
      final track = _pista(200000);
      final player = _Jugador(api, config)
        ..posicionForzadaMs = 1000
        ..progressMs.value = 1000
        ..state = Playback(
          track: track,
          isPlaying: true,
          progressMs: 1000,
          deviceId: 'dev1',
          deviceName: 'NeoFy',
          volumePercent: 50,
          shuffle: false,
          repeat: 'off',
          contextUri: null,
        );
      addTearDown(player.dispose);

      final likes = LikedStore(api: api, auth: auth);
      addTearDown(likes.dispose);
      final favoritos = ArtistasFavoritosStore(api: api, auth: auth);
      addTearDown(favoritos.dispose);
      final sidecar = MetadataSidecar();
      addTearDown(sidecar.dispose);
      final temporizador = TemporizadorApagado(player);
      addTearDown(temporizador.dispose);
      final letras = _LetrasDePruebaConSaltos();
      addTearDown(letras.dispose);

      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 340,
              height: 800,
              child: RightSidebar(
                api: api,
                player: player,
                likes: likes,
                favoritos: favoritos,
                sidecar: sidecar,
                letras: letras,
                temporizador: temporizador,
                playlists: const [],
                plegado: false,
                expandido: false,
                mostrarCola: false,
                contextoTitulo: 'Prueba',
                onTogglePlegado: () {},
                onToggleExpandido: () {},
                onAbrirCola: () {},
                onCerrarCola: () {},
                onAbrirLetraCompleta: () {},
                onAbrirArtista: (_) {},
                onAbrirAlbum: (_) {},
              ),
            ),
          ),
        ),
      );

      await t.pump();
      await t.pump(const Duration(milliseconds: 50));

      // En t=1000 ms (progressMs=1000), el primer verso está activo (blanco).
      Text textoDe(String linea) => t.widget<Text>(find.text(linea));
      expect(textoDe('Primer verso').style?.color, Colors.white);
      expect(
        textoDe('Segundo verso exacto').style?.color,
        isNot(Colors.white),
      );

      // Avanzamos posicionActualMs a 1220 ms (sin mover progressMs, que sigue
      // en 1000 ms) y dejamos pasar 220 ms para que salte el temporizador exacto
      // del siguiente verso (inicioMs = 1200).
      player.posicionForzadaMs = 1220;
      await t.pump(const Duration(milliseconds: 220));

      expect(player.progressMs.value, 1000);
      expect(textoDe('Segundo verso exacto').style?.color, Colors.white);

      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'RightSidebar muestra el aviso cuando la sincronización fue descartada',
    (t) async {
      final config = _Config();
      final auth = SpotifyAuth(config);
      final api = _Api(auth);
      final track = _pista(240000);
      final player = _Jugador(api, config)
        ..posicionForzadaMs = 1000
        ..progressMs.value = 1000
        ..state = _estado(track);
      addTearDown(player.dispose);

      final likes = LikedStore(api: api, auth: auth);
      addTearDown(likes.dispose);
      final favoritos = ArtistasFavoritosStore(api: api, auth: auth);
      addTearDown(favoritos.dispose);
      final sidecar = MetadataSidecar();
      addTearDown(sidecar.dispose);
      final temporizador = TemporizadorApagado(player);
      addTearDown(temporizador.dispose);
      final letras = _LetrasPorDuracion();
      addTearDown(letras.dispose);

      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 340,
              height: 800,
              child: RightSidebar(
                api: api,
                player: player,
                likes: likes,
                favoritos: favoritos,
                sidecar: sidecar,
                letras: letras,
                temporizador: temporizador,
                playlists: const [],
                plegado: false,
                expandido: false,
                mostrarCola: false,
                contextoTitulo: 'Prueba',
                onTogglePlegado: () {},
                onToggleExpandido: () {},
                onAbrirCola: () {},
                onCerrarCola: () {},
                onAbrirLetraCompleta: () {},
                onAbrirArtista: (_) {},
                onAbrirAlbum: (_) {},
              ),
            ),
          ),
        ),
      );

      await t.pump();
      await t.pump(const Duration(milliseconds: 250));

      expect(
        find.byKey(const ValueKey('sidebar-letra-sin-sincronizar')),
        findsOneWidget,
      );
      expect(
        find.text('La letra sincronizada es de otra versión y no se usa.'),
        findsOneWidget,
      );
      expect(find.text('solo texto de la versión larga'), findsOneWidget);

      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      expect(t.takeException(), isNull);
    },
  );
}

class _LetrasDePruebaConSaltos extends LetrasService {
  @override
  Future<ResultadoLetra?> obtener(Track track, {bool forzar = false}) async {
    return ResultadoLetra(
      LineaDeLetra.leer({
        'syncedLyrics':
            '[00:01.00] Primer verso\n[00:01.20] Segundo verso exacto\n[00:05.00] Tercer verso',
      }, track.durationMs),
      'Primer verso\nSegundo verso exacto\nTercer verso',
    );
  }
}
