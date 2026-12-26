import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neofy/core/comprobar_client_id.dart';

const _id = '0123456789abcdef0123456789abcdef';

void main() {
  Future<ResultadoClientId> con(http.Response Function(http.Request) f) =>
      comprobarClientIdEnSpotify(_id, cliente: MockClient((r) async => f(r)));

  test('solo los 32 hexadecimales son un formato válido', () {
    expect(esClientIdValido(_id), isTrue);
    expect(esClientIdValido(_id.toUpperCase()), isTrue);
    expect(esClientIdValido('${_id}0'), isFalse);
    expect(esClientIdValido(_id.substring(1)), isFalse);
    expect(esClientIdValido('g${_id.substring(1)}'), isFalse);
  });

  test('invalid_client: Spotify no conoce la app', () async {
    final res = await con((_) => http.Response(
          jsonEncode({'error': 'invalid_client', 'error_description': 'x'}),
          400,
          headers: {'content-type': 'application/json'},
        ));
    expect(res, ResultadoClientId.desconocido);
  });

  test('invalid_grant: la app existe y rechaza el código de prueba', () async {
    final res = await con((_) => http.Response(
          jsonEncode({'error': 'invalid_grant'}),
          400,
          headers: {'content-type': 'application/json'},
        ));
    expect(res, ResultadoClientId.reconocido);
  });

  test('envía el Client ID y nunca un secreto', () async {
    late http.Request visto;
    await con((r) {
      visto = r;
      return http.Response(jsonEncode({'error': 'invalid_grant'}), 400);
    });
    expect(visto.url.toString(), 'https://accounts.spotify.com/api/token');
    expect(visto.bodyFields['client_id'], _id);
    expect(visto.bodyFields.containsKey('client_secret'), isFalse);
  });

  test('errores de servidor o de red no se toman por un Client ID malo',
      () async {
    expect(await con((_) => http.Response('', 503)), ResultadoClientId.sinConexion);
    expect(await con((_) => http.Response('{}', 429)), ResultadoClientId.sinConexion);
    expect(
      await comprobarClientIdEnSpotify(
        _id,
        cliente: MockClient((_) async => throw http.ClientException('sin red')),
      ),
      ResultadoClientId.sinConexion,
    );
  });
}
