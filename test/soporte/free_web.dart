import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/spotify_api.dart';
import 'package:neofy/core/spotify_pathfinder.dart';
import 'package:neofy/core/spotify_web_auth.dart';

class ConfigFreeTest extends AppConfig {
  ConfigFreeTest() : super(clientId: 'cid_test_123');
}

/// Respuesta de Pathfinder para una operación (`data` ya envuelto).
typedef RespuestaPathfinder = Map<String, dynamic> Function(
  String op,
  Map<String, dynamic> variables,
);

/// Sesión web Free simulada: `/v1/*` devuelve 403 y Pathfinder lo resuelve
/// la función [pathfinder]. Registra cada operación en [operaciones].
class EntornoFree {
  EntornoFree._(this.auth, this.api, this.operaciones, this.otras);

  final SpotifyAuth auth;
  final SpotifyApi api;
  final List<String> operaciones;
  final List<String> otras;

  static Future<EntornoFree> crear(
    Directory dir,
    RespuestaPathfinder pathfinder, {
    http.Response? Function(http.Request)? extra,
  }) async {
    final operaciones = <String>[];
    final otras = <String>[];
    final mock = MockClient((req) async {
      final manual = extra?.call(req);
      if (manual != null) return manual;
      if (req.url.host == 'api.spotify.com') {
        otras.add('${req.method} ${req.url.path}');
        return http.Response('{"error":{"status":403,"message":"Forbidden"}}', 403);
      }
      if (req.url.host == 'clienttoken.spotify.com') {
        return http.Response(
          jsonEncode({
            'granted_token': {'token': 'ct_test', 'refresh_after_seconds': 3600},
          }),
          200,
        );
      }
      if (req.url.host == 'api-partner.spotify.com') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        final op = body['operationName'] as String;
        operaciones.add(op);
        return http.Response(
          jsonEncode(
            pathfinder(op, (body['variables'] as Map).cast<String, dynamic>()),
          ),
          200,
        );
      }
      otras.add('${req.method} ${req.url}');
      return http.Response('{}', 404);
    });
    final auth = SpotifyAuth(
      ConfigFreeTest(),
      cliente: mock,
      directorio: dir,
      webMetadata: SpotifyWebMetadata(disableRemoteRefresh: true),
    );
    await auth.loginWithWeb(
      capturarWeb: () async => SpotifyWebSession(
        accessToken: 'tok_web',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        clientId: SpotifyWebMetadata.defaultClientId,
        spDc: 'sp_dc_test',
      ),
    );
    return EntornoFree._(auth, SpotifyApi(auth, cliente: mock), operaciones, otras);
  }
}

Map<String, dynamic> pfTrack(
  String id,
  String name,
  String artist, {
  int? duracionMs = 210000,
  String? album = 'Album',
}) => {
  'uri': 'spotify:track:$id',
  'name': name,
  'artists': {
    'items': [
      {
        'uri': 'spotify:artist:ar_$id',
        'profile': {'name': artist},
      },
    ],
  },
  'albumOfTrack': {
    'uri': 'spotify:album:al_$id',
    'name': ?album,
    'coverArt': {
      'sources': [
        {'url': 'https://img.test/$id.jpg', 'width': 300, 'height': 300},
      ],
    },
  },
  if (duracionMs != null) 'duration': {'totalMilliseconds': duracionMs},
};

Map<String, dynamic> pfPlaylist(String id, String name, {int? total}) => {
  '__typename': 'Playlist',
  'uri': 'spotify:playlist:$id',
  'name': name,
  'ownerV2': {
    'data': {'name': 'Dueña', 'username': 'duena', 'uri': 'spotify:user:duena'},
  },
  if (total != null) 'content': {'totalCount': total},
};
