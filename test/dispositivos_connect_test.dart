import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/librespot.dart';
import 'package:neofy/core/models.dart';
import 'package:neofy/core/player_state.dart';
import 'package:neofy/core/spotify_api.dart';
import 'package:neofy/core/temas.dart';
import 'package:neofy/core/temas_incluidos.dart';
import 'package:neofy/ui/now_playing_bar.dart';

const _movil = Device(
  id: 'movil',
  name: 'NeoFy (Pixel)',
  isActive: true,
  volumePercent: 100,
);
const _equipo = Device(
  id: 'pc',
  name: kDeviceName,
  isActive: false,
  volumePercent: 100,
);

class _Config extends AppConfig {
  @override
  Future<void> save() async {}
}

class _Api extends SpotifyApi {
  _Api() : super(SpotifyAuth(AppConfig()));

  List<Device> lista = const [_movil];
  bool falla = false;
  final transferencias = <String>[];

  @override
  Future<List<Device>> devices() async => lista;

  @override
  Future<void> transfer(String deviceId, {bool play = false}) async {
    transferencias.add(deviceId);
    if (falla) throw Exception('Device not found');
  }
}

void main() {
  Future<int Function()> montar(WidgetTester t, _Api api, List<Device> trasReiniciar) async {
    await t.binding.setSurfaceSize(const Size(1280, 700));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final config = _Config();
    final player = PlayerController(api, config)
      ..premiumChecked = true
      ..isPremium = true;
    addTearDown(player.dispose);
    var reinicios = 0;
    await t.pumpWidget(
      MaterialApp(
        theme: construirThemeData(temaNeoFyExperimental),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: NowPlayingBar(
              player: player,
              librespot: LibrespotManager(config),
              onRecuperarEquipo: () async {
                reinicios++;
                api.lista = trasReiniciar;
              },
            ),
          ),
        ),
      ),
    );
    await t.tap(find.byTooltip('Conectar a un dispositivo'));
    await t.pumpAndSettle();
    return () => reinicios;
  }

  testWidgets('este equipo se puede elegir aunque Spotify no lo liste', (t) async {
    final api = _Api();
    final reinicios = await montar(t, api, const [
      Device(id: 'pc', name: kDeviceName, isActive: true, volumePercent: 100),
    ]);
    expect(find.text('NeoFy (Pixel)'), findsOneWidget);
    await t.tap(find.text('Este equipo'));
    await t.pumpAndSettle();
    expect(reinicios(), 1);
    expect(find.text('Este equipo'), findsOneWidget);
    expect(find.text('Activo'), findsOneWidget);
  });

  testWidgets('si sigue sin conectar se avisa y se puede repetir', (t) async {
    final reinicios = await montar(t, _Api(), const [_movil]);
    await t.tap(find.text('Este equipo'));
    await t.pumpAndSettle();
    expect(find.textContaining('No se pudo conectar este equipo'), findsOneWidget);
    await t.tap(find.text('Este equipo'));
    await t.pumpAndSettle();
    expect(reinicios(), 2);
  });

  testWidgets('listado y vivo se transfiere; listado y muerto se recupera', (t) async {
    final api = _Api()..lista = const [_movil, _equipo];
    final reinicios = await montar(t, api, const [_equipo]);
    await t.tap(find.text('Este equipo'));
    await t.pumpAndSettle();
    expect(api.transferencias, ['pc']);
    expect(reinicios(), 0);

    api.falla = true;
    await t.tap(find.byTooltip('Conectar a un dispositivo'));
    await t.pumpAndSettle();
    await t.tap(find.text('Este equipo'));
    await t.pumpAndSettle();
    expect(reinicios(), 1);
  });
}
