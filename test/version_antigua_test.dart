import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/version_antigua.dart';

// Aparte de las pruebas de pantallas: allí Flutter corta la red de verdad.
void main() {
  late Directory temporal;
  setUp(() => temporal = Directory.systemTemp.createTempSync('neofy-antigua'));
  tearDown(() => temporal.deleteSync(recursive: true));

  test('cambia un texto del ejecutable y lo deja como estaba', () async {
    final f = File('${temporal.path}/app.so');
    final original = [0, 255, ...utf8.encode('xxhttps://unoyy'), 200];
    f.writeAsBytesSync(original);

    expect(
      await cambiarTexto(f, de: 'https://uno', a: 'http://dos.'),
      isTrue,
    );
    expect(f.lengthSync(), original.length);
    // Ya estaba cambiado.
    expect(
      await cambiarTexto(f, de: 'https://uno', a: 'http://dos.'),
      isTrue,
    );
    await cambiarTexto(f, de: 'http://dos.', a: 'https://uno');
    expect(f.readAsBytesSync(), original);
    expect(await cambiarTexto(f, de: 'nada', a: 'algo'), isFalse);
  });

  test('la sesión solo se presta a quien tiene la clave', () async {
    var conSesion = true;
    final sesion = await SesionPrestada.abrir(
      () async => conSesion ? 'token-real' : throw 'sin sesión',
      puerto: 0,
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
