import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/version_antigua.dart';

// Aparte de las pruebas de pantallas: allí Flutter corta la red de verdad.
void main() {
  late Directory temporal;
  setUp(() => temporal = Directory.systemTemp.createTempSync('neofy-antigua'));
  tearDown(() => temporal.deleteSync(recursive: true));

  test('cambia la dirección del ejecutable, también de un puerto a otro', () async {
    final f = File('${temporal.path}/app.so');
    final original = [0, 255, ...utf8.encode('xx${kDireccionSpotify}yy'), 200];
    f.writeAsBytesSync(original);

    for (final puerto in [53341, 61000]) {
      expect(await ponerDireccion(f, direccionPrestada(puerto)), isTrue);
      final texto = latin1.decode(f.readAsBytesSync());
      expect(texto, contains('xx${direccionPrestada(puerto)}yy'));
      expect(texto.length, original.length);
    }
    expect(await ponerDireccion(f, kDireccionSpotify), isTrue);
    expect(f.readAsBytesSync(), original);

    f.writeAsStringSync('nada');
    expect(await ponerDireccion(f, kDireccionSpotify), isFalse);
  });

  test('se pueden prestar dos sesiones a la vez: no hay puerto fijo', () async {
    final una = await SesionPrestada.abrir(() async => 'a');
    addTearDown(una.cerrar);
    final otra = await SesionPrestada.abrir(() async => 'b');
    addTearDown(otra.cerrar);
    expect(otra.puerto, isNot(una.puerto));
    expect(direccionPrestada(una.puerto).length, kDireccionSpotify.length);
  });

  test('la sesión solo se presta a quien tiene la clave', () async {
    var conSesion = true;
    final sesion = await SesionPrestada.abrir(
      () async => conSesion ? 'token-real' : throw 'sin sesión',
    );
    addTearDown(sesion.cerrar);
    Future<(int, String)> pedir(String clave) async {
      final cliente = HttpClient();
      final req = await cliente.postUrl(
        Uri.parse('http://127.0.0.1:${sesion.puerto}/neofy/api/token'),
      );
      req.headers.contentType = ContentType(
        'application', 'x-www-form-urlencoded',
      );
      req.write('grant_type=refresh_token&refresh_token=$clave');
      final res = await req.close();
      final cuerpo = await utf8.decodeStream(res);
      cliente.close();
      return (res.statusCode, cuerpo);
    }

    final (bien, cuerpo) = await pedir(sesion.clave);
    expect(bien, 200);
    expect(jsonDecode(cuerpo)['access_token'], 'token-real');

    final (mal, nada) = await pedir('otra');
    expect(mal, 403);
    expect(nada, isNot(contains('token-real')));

    // Un 400 haría que la versión antigua volviera al login.
    conSesion = false;
    expect((await pedir(sesion.clave)).$1, 503);
  });
}
