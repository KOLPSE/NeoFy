import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/liked_store.dart';
import 'package:neofy/core/models.dart';
import 'package:neofy/core/player_state.dart';
import 'package:neofy/core/settings.dart';
import 'package:neofy/core/spotify_api.dart';
import 'package:neofy/ui/queue_screen.dart';
import 'package:neofy/ui/transiciones_ajustes.dart';

class _AuthPrueba extends SpotifyAuth {
  _AuthPrueba(super.config);

  @override
  bool hasScope(String scope) => true;
}

class _ApiFalsa extends SpotifyApi {
  _ApiFalsa(super.auth);

  @override
  Future<List<Track>> queue() async => const [];
}

class _PlayerFalso extends ChangeNotifier implements PlayerController {
  @override
  final ValueNotifier<String?> currentUri = ValueNotifier(null);

  @override
  Playback state = Playback.empty;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _LikesFalso extends ChangeNotifier implements LikedStore {
  bool isLiked(String uri) => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _AppConfigMemoria extends AppConfig {
  _AppConfigMemoria();

  int guardados = 0;

  @override
  Future<void> save() async {
    guardados++;
  }
}

void main() {
  test('AppConfig acota crossfadeSegundos y valida ModoTransicion', () {
    expect(ModoTransicion.desdeValor('crossfade'), ModoTransicion.crossfade);
    expect(ModoTransicion.desdeValor('automix'), ModoTransicion.automix);
    expect(
      ModoTransicion.desdeValor('desconocido'),
      ModoTransicion.desactivado,
    );
    expect(ModoTransicion.desdeValor(null), ModoTransicion.desactivado);

    final bajo = AppConfig(crossfadeSegundos: 0);
    expect(bajo.crossfadeSegundos, kCrossfadeMinSegundos);

    final alto = AppConfig(crossfadeSegundos: 99);
    expect(alto.crossfadeSegundos, kCrossfadeMaxSegundos);
  });

  test(
    'AppConfig persiste modoTransicion y crossfadeSegundos en config.json',
    () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'neofy_transicion_',
      );
      try {
        final archivo = File(
          '${tempDir.path}${Platform.pathSeparator}config.json',
        );
        final config = AppConfig(archivo: archivo);
        final settings = Settings(config);
        await Future.wait([
          settings.setModoTransicion(ModoTransicion.automix),
          settings.setCrossfadeSegundos(6),
          settings.setCrossfadeSegundos(9),
        ]);
        final guardada = await AppConfig.load(archivo: archivo);
        expect(guardada.modoTransicion, ModoTransicion.automix);
        expect(guardada.crossfadeSegundos, 9);
      } finally {
        await tempDir.delete(recursive: true);
      }
    },
  );

  test('Settings actualiza y notifica cambios de modo y segundos', () async {
    final config = _AppConfigMemoria();
    final settings = Settings(config);
    final cambios = <(ModoTransicion, int)>[];
    settings.onCambioTransicion = (modo, seg) => cambios.add((modo, seg));

    await settings.setModoTransicion(ModoTransicion.crossfade);
    await settings.setCrossfadeSegundos(8);
    await settings.setCrossfadeSegundos(30);
    await settings.setModoTransicion(ModoTransicion.automix);

    expect(settings.modoTransicion, ModoTransicion.automix);
    expect(settings.crossfadeSegundos, kCrossfadeMaxSegundos);
    expect(config.guardados, 4);
    expect(cambios, [
      (ModoTransicion.crossfade, kCrossfadeDefaultSegundos),
      (ModoTransicion.crossfade, 8),
      (ModoTransicion.crossfade, kCrossfadeMaxSegundos),
      (ModoTransicion.automix, kCrossfadeMaxSegundos),
    ]);
  });

  testWidgets(
    'ConfiguracionDeTransiciones cambia modo y ajusta slider en crossfade',
    (tester) async {
      final settings = Settings(_AppConfigMemoria());

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: ConfiguracionDeTransiciones(settings: settings),
            ),
          ),
        ),
      );

      expect(find.byType(Slider), findsNothing);

      await tester.tap(find.text('Crossfade'));
      await tester.pumpAndSettle();
      expect(settings.modoTransicion, ModoTransicion.crossfade);
      expect(find.byType(Slider), findsOneWidget);
      expect(find.text('5 s'), findsOneWidget);

      final slider = tester.widget<Slider>(find.byType(Slider));
      slider.onChanged!(10);
      await tester.pumpAndSettle();
      expect(settings.crossfadeSegundos, 10);
      expect(find.text('10 s'), findsOneWidget);

      await tester.tap(find.text('AutoMix'));
      await tester.pumpAndSettle();
      expect(settings.modoTransicion, ModoTransicion.automix);
      expect(find.byType(Slider), findsNothing);
    },
  );

  testWidgets(
    'QueueScreen muestra acceso rapido de transiciones en A continuacion',
    (tester) async {
      final config = _AppConfigMemoria();
      final settings = Settings(config);
      final player = _PlayerFalso();
      final likes = _LikesFalso();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 260,
              child: QueueScreen(
                api: _ApiFalsa(_AuthPrueba(config)),
                player: player,
                likes: likes,
                settings: settings,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Transiciones'), findsOneWidget);
      expect(find.text('Desactivado'), findsOneWidget);

      await tester.tap(find.text('Transiciones'));
      await tester.pumpAndSettle();

      expect(find.text('Crossfade'), findsOneWidget);
      await tester.tap(find.text('Crossfade'));
      await tester.pumpAndSettle();

      expect(settings.modoTransicion, ModoTransicion.crossfade);
      expect(find.byType(Slider), findsOneWidget);
    },
  );
}
