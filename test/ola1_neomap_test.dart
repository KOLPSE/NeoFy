import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/detector_voz.dart';
import 'package:neofy/core/letras_service.dart';
import 'package:neofy/core/models.dart';
import 'package:neofy/core/player_state.dart';
import 'package:neofy/core/sincronizacion_voz.dart';
import 'package:neofy/core/spotify_api.dart';
import 'package:neofy/core/temas.dart';
import 'package:neofy/core/temas_incluidos.dart';
import 'package:neofy/ui/letra_sincronizada.dart';
import 'package:neofy/ui/linea_de_artistas.dart';
import 'package:neofy/ui/lyrics_view.dart';
import 'package:neofy/ui/track_tile.dart';

class _ConfigMemoria extends AppConfig {
  _ConfigMemoria() : super();

  int guardados = 0;

  @override
  Future<void> save() async {
    guardados++;
  }
}

class _ApiStub extends SpotifyApi {
  _ApiStub(super.auth);
}

class _JugadorControlado extends PlayerController {
  _JugadorControlado(super.api, super.config);

  bool fallbackForzado = false;
  int diferenciaForzadaMs = 0;

  @override
  bool get enModoFallback => fallbackForzado;

  @override
  int get diferenciaDuracionFallbackMs =>
      fallbackForzado ? diferenciaForzadaMs : 0;

  @override
  bool get audioFallbackDifiereDeSpotify =>
      fallbackForzado && diferenciaForzadaMs.abs() > 2000;

  void avisar() => notifyListeners();
}

class _FuenteVozStub implements FuenteDeteccionVoz {
  @override
  bool get disponible => true;

  @override
  final ValueNotifier<EstadoVoz> estado = ValueNotifier(
    const EstadoVoz(disponible: true, hayVoz: false),
  );

  bool iniciada = false;

  @override
  Future<void> iniciar() async {
    iniciada = true;
  }

  @override
  Future<void> detener() async {
    iniciada = false;
  }

  @override
  void dispose() {
    estado.dispose();
  }
}

class _LetrasControladas extends LetrasService {
  final pedidas = <int>[];
  Completer<ResultadoLetra?>? siguienteCompleter;

  @override
  Future<ResultadoLetra?> obtener(Track track, {bool forzar = false}) async {
    pedidas.add(track.durationMs);
    final comp = siguienteCompleter;
    if (comp != null) {
      siguienteCompleter = null;
      return comp.future;
    }
    return ResultadoLetra(
      LineaDeLetra.leer({
        'syncedLyrics': '[00:01.00] Primer verso\n[00:05.00] Segundo verso',
      }, track.durationMs),
      'Primer verso\nSegundo verso',
    );
  }
}

Track _pista(int durationMs) => Track(
  id: 't1',
  uri: 'spotify:track:t1',
  name: 'Canción de prueba',
  artists: 'Artista Uno',
  album: 'Álbum',
  artSmall: null,
  artMedium: null,
  durationMs: durationMs,
  isLocal: false,
);

Playback _playback(Track track) => Playback(
  track: track,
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
  group('crd_7fc17e8009fcfec3 · EncabezadoPistas en modo compacto', () {
    testWidgets('oculta el icono de duración bajo 420 px en Experimental', (
      t,
    ) async {
      await t.pumpWidget(
        MaterialApp(
          theme: construirThemeData(temaNeoFyExperimental),
          home: const Scaffold(
            body: SizedBox(
              width: 380,
              height: 40,
              child: EncabezadoPistas(margenExterno: 0),
            ),
          ),
        ),
      );
      expect(find.byIcon(Icons.schedule), findsNothing);
    });

    testWidgets('muestra el icono de duración con ancho >= 420 px', (t) async {
      await t.pumpWidget(
        MaterialApp(
          theme: construirThemeData(temaNeoFyExperimental),
          home: const Scaffold(
            body: SizedBox(
              width: 600,
              height: 40,
              child: EncabezadoPistas(margenExterno: 0),
            ),
          ),
        ),
      );
      expect(find.byIcon(Icons.schedule), findsOneWidget);
    });
  });

  group('crd_882f0752d9ff0cf7 · Elipsis en lista larga de artistas', () {
    testWidgets('trunca con puntos suspensivos cuando no cabe en el ancho', (
      t,
    ) async {
      const texto = 'Artista Muy Largo, Colaborador Dos, Invitado Especial';
      await t.pumpWidget(
        MaterialApp(
          theme: construirThemeData(temaNeoFyNocturno),
          home: const Scaffold(
            body: SizedBox(
              width: 120,
              child: LineaDeArtistas(
                artistas: [
                  ArtistaDePista(
                    id: 'a1',
                    uri: 'spotify:artist:a1',
                    name: 'Artista Muy Largo',
                  ),
                  ArtistaDePista(
                    id: 'a2',
                    uri: 'spotify:artist:a2',
                    name: 'Colaborador Dos',
                  ),
                  ArtistaDePista(
                    id: 'a3',
                    uri: 'spotify:artist:a3',
                    name: 'Invitado Especial',
                  ),
                ],
                texto: texto,
              ),
            ),
          ),
        ),
      );

      final textWidget = t.widget<Text>(find.text(texto));
      expect(textWidget.overflow, TextOverflow.ellipsis);
      expect(textWidget.maxLines, 1);
    });
  });

  group('crd_3bb6f7b64538b904 · Compensación de audio Free en LyricsView', () {
    testWidgets(
      'ignora variaciones <=2 s, recalcula sin parpadeo >2 s y ofrece voz',
      (t) async {
        final config = _ConfigMemoria();
        final player = _JugadorControlado(_ApiStub(SpotifyAuth(config)), config)
          ..fallbackForzado = true
          ..state = _playback(_pista(200000));
        addTearDown(player.dispose);
        final letras = _LetrasControladas();
        addTearDown(letras.dispose);
        final fuente = _FuenteVozStub();
        addTearDown(fuente.dispose);

        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: LyricsView(
                track: _pista(200000),
                player: player,
                letrasService: letras,
                fuenteVoz: fuente,
                onClose: () {},
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(letras.pedidas, [200000]);
        expect(
          find.byKey(const ValueKey('ofrecer-sincronizacion-voz')),
          findsNothing,
        );

        // Variación de 1,8 s (<= 2 s): no relanza petición.
        player.state = _playback(_pista(201800));
        player.diferenciaForzadaMs = 1800;
        player.avisar();
        await t.pump();
        expect(letras.pedidas, [200000]);

        // Variación de 5 s (> 2 s): recalcula sin mostrar spinner y ofrece voz.
        final pendiente = Completer<ResultadoLetra?>();
        letras.siguienteCompleter = pendiente;
        player.state = _playback(_pista(205000));
        player.diferenciaForzadaMs = 5000;
        player.avisar();
        await t.pump();

        expect(letras.pedidas, [200000, 205000]);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.text('Primer verso'), findsOneWidget);

        pendiente.complete(
          ResultadoLetra(
            LineaDeLetra.leer({
              'syncedLyrics': '[00:01.00] Versión larga\n[00:05.00] Fin',
            }, 205000),
            'Versión larga\nFin',
          ),
        );
        await t.pumpAndSettle();

        expect(find.text('Versión larga'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('ofrecer-sincronizacion-voz')),
          findsOneWidget,
        );

        await t.tap(find.text('Activar sincronización por voz'));
        await t.pumpAndSettle();
        expect(config.sincronizacionPorVoz, isTrue);
        expect(fuente.iniciada, isTrue);
        expect(
          find.byKey(const ValueKey('ofrecer-sincronizacion-voz')),
          findsNothing,
        );
      },
    );
  });

  group('crd_b936fd067fe16fea · Ajuste fino ±0,5 s por canción y motor', () {
    test('AppConfig guarda Premium y Free por separado con compatibilidad', () {
      final config = _ConfigMemoria();
      // Clave legada sin sufijo se respeta en Premium, no en Free.
      config.desfasesLetraMs['spotify:track:legacy'] = 300;
      expect(
        config.desfaseLetraPara('spotify:track:legacy', esFallback: false),
        300,
      );
      expect(
        config.desfaseLetraPara('spotify:track:legacy', esFallback: true),
        0,
      );

      config.fijarDesfaseLetra('spotify:track:x', 500, esFallback: false);
      config.fijarDesfaseLetra('spotify:track:x', -1000, esFallback: true);
      expect(config.desfaseLetraPara('spotify:track:x', esFallback: false), 500);
      expect(
        config.desfaseLetraPara('spotify:track:x', esFallback: true),
        -1000,
      );
    });

    testWidgets('botones ±0,5 s ajustan y guardan por motor activo', (t) async {
      final config = _ConfigMemoria();
      final player = _JugadorControlado(_ApiStub(SpotifyAuth(config)), config)
        ..fallbackForzado = true
        ..state = _playback(_pista(200000));
      addTearDown(player.dispose);
      final letras = _LetrasControladas();
      addTearDown(letras.dispose);
      final fuente = _FuenteVozStub();
      addTearDown(fuente.dispose);

      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LyricsView(
              track: _pista(200000),
              player: player,
              letrasService: letras,
              fuenteVoz: fuente,
              onClose: () {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      await t.tap(find.byTooltip('Ajustar sincronización'));
      await t.pumpAndSettle();

      await t.tap(find.byKey(const ValueKey('desfase-mas-500')));
      await t.pump();
      expect(find.text('+500 ms'), findsOneWidget);

      await t.tap(find.text('Guardar'));
      await t.pumpAndSettle();

      expect(
        config.desfaseLetraPara('spotify:track:t1', esFallback: true),
        500,
      );
      expect(
        config.desfaseLetraPara('spotify:track:t1', esFallback: false),
        0,
      );
    });
  });

  group('crd_4d97babbbb8a3a6e · Límite de saltos en sincronización por voz', () {
    test('no adelanta la letra cuando la siguiente línea está a 4 s', () {
      final lineas = LineaDeLetra.leer({
        'syncedLyrics': '[00:05.00] Verso lejano',
      }, 10000);
      final ctrl = ControladorSincronizacionPorVoz();

      ctrl.actualizar(
        posicionBaseMs: 1000,
        reproduciendo: true,
        hayVoz: true,
        lineas: lineas,
        modo: ModoVisualizacionLetra.letras,
      );
      final resultado = ctrl.actualizar(
        posicionBaseMs: 1200,
        reproduciendo: true,
        hayVoz: true,
        lineas: lineas,
        modo: ModoVisualizacionLetra.letras,
      );

      expect(resultado, 1200);
      expect(ctrl.desfaseAdaptativoMs, 0);
    });

    test('acota la retención máxima por silencio al límite adaptativo', () {
      final lineas = LineaDeLetra.leer({
        'syncedLyrics': '[00:01.00]<00:01.00>Hola <00:02.00>mundo<00:03.00>',
      }, 10000);
      final ctrl = ControladorSincronizacionPorVoz(
        margenEsperaVozMs: 100,
        maxDesfaseAdaptativoMs: 1200,
      );

      ctrl.actualizar(
        posicionBaseMs: 1000,
        reproduciendo: true,
        hayVoz: true,
        lineas: lineas,
        modo: ModoVisualizacionLetra.palabras,
      );
      // Silencio prolongado de 4 s: nunca puede retener más de 1200 ms.
      for (var t = 1500; t <= 5500; t += 200) {
        final efectivo = ctrl.actualizar(
          posicionBaseMs: t,
          reproduciendo: true,
          hayVoz: false,
          lineas: lineas,
          modo: ModoVisualizacionLetra.palabras,
        );
        expect(ctrl.desfaseAdaptativoMs, greaterThanOrEqualTo(-1200));
        expect(t - efectivo, lessThanOrEqualTo(1200));
      }
    });
  });
}
