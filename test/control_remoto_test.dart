import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/models.dart';
import 'package:neofy/core/player_state.dart';
import 'package:neofy/core/spotify_api.dart';

class _Config extends AppConfig {
  @override
  Future<void> save() async {}
}

class _Api extends SpotifyApi {
  _Api() : super(SpotifyAuth(AppConfig()));
  final ordenes = <String>[];

  @override
  Future<void> play({
    String? deviceId,
    String? contextUri,
    List<String>? uris,
    int? offsetPosition,
    String? offsetUri,
    int? positionMs,
  }) async => ordenes.add('play $deviceId');

  @override
  Future<void> pause() async => ordenes.add('pausa');
  @override
  Future<void> next() async => ordenes.add('siguiente');
  @override
  Future<void> setVolume(int percent, {String? deviceId}) async =>
      ordenes.add('volumen $deviceId');
}

const _pista = Track(
  id: 't',
  uri: 'spotify:track:t',
  name: 'Marea',
  artists: 'Nora',
  album: 'Costa',
  artSmall: null,
  artMedium: null,
  durationMs: 200000,
  isLocal: false,
);

/// La música está en el móvil y se maneja desde el PC.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  (PlayerController, _Api) montar({required bool suena, String? en = 'movil'}) {
    final api = _Api();
    final p = PlayerController(api, _Config())
      ..premiumChecked = true
      ..isPremium = true
      ..ourDeviceId = 'pc'
      ..state = Playback(
        isPlaying: suena,
        progressMs: 0,
        track: _pista,
        deviceId: en,
        deviceName: en,
        contextUri: null,
        volumePercent: 50,
        shuffle: false,
        repeat: 'off',
      );
    addTearDown(p.dispose);
    return (p, api);
  }

  test('reanudar y saltar actúan en el móvil, sin traer la música al PC', () async {
    final (p, api) = montar(suena: false);
    await p.togglePlay();
    expect(api.ordenes, ['play movil']);
    api.ordenes.clear();
    final (q, api2) = montar(suena: false);
    await q.next();
    expect(api2.ordenes, ['siguiente', 'play movil']);
  });

  test('una canción nueva sigue donde suena', () async {
    final (p, api) = montar(suena: true);
    await p.playTrack('spotify:track:x');
    expect(api.ordenes, ['play movil']);
  });

  test('con el móvil en pausa, una canción nueva suena en el PC', () async {
    final (p, api) = montar(suena: false);
    await p.playTrack('spotify:track:x');
    expect(api.ordenes, ['play pc']);
  });

  test('sin otro dispositivo, todo va a este equipo', () async {
    final (p, api) = montar(suena: false, en: null);
    await p.togglePlay();
    expect(api.ordenes, ['play pc']);
  });
}
