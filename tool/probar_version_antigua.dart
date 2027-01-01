// ignore_for_file: avoid_print
// Abre versiones antiguas de verdad saltándose el login y comprueba que piden la
// sesión a quien deben y que no vuelven a la pantalla de entrada.
//
//   dart run tool/probar_version_antigua.dart C:\ci\portables\NeoFy-….zip …
import 'dart:io';

import 'package:neofy/core/version_antigua.dart';

const _segundos = 9;

Future<void> main(List<String> paquetes) async {
  final raiz = Directory.systemTemp.createTempSync('neofy-antigua-');
  final servidor = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  servidor.listen((peticion) async {
    final zip = File(paquetes[int.parse(peticion.uri.pathSegments.first)]);
    peticion.response.contentLength = zip.lengthSync();
    await peticion.response.addStream(zip.openRead());
    await peticion.response.close();
  });
  // El de NeoTube, que puede estar abierto a la vez.
  final neotube = await ServerSocket.bind(InternetAddress.loopbackIPv4, 53340);
  var fallos = 0;
  void comprobar(String que, bool bien) {
    if (!bien) fallos++;
    print('  ${bien ? 'bien ' : 'FALLO'} $que');
  }

  for (final (i, paquete) in paquetes.indexed) {
    final version = RegExp(r'NeoFy-([\d.]+)-').firstMatch(paquete)!.group(1)!;
    print('NeoFy $version');
    final antigua = VersionAntigua(version: version, raiz: raiz);
    try {
      await antigua.descargar('http://127.0.0.1:${servidor.port}/$i', (_) {});
      var pedidos = 0;
      final abierta = await antigua.abrir(
        token: () async {
          pedidos++;
          return 'token-de-prueba';
        },
        clientId: 'cliente-de-prueba',
      );
      var cerrada = false;
      abierta.fin.then((_) => cerrada = true).ignore();
      await Future<void>.delayed(const Duration(seconds: _segundos));
      comprobar('sigue abierta', !cerrada);
      comprobar('ha pedido la sesión a NeoFy ($pedidos veces)', pedidos > 0);
      comprobar(
        'no ha vuelto al login',
        File('${raiz.path}/$version/datos/neofy/tokens.json').existsSync(),
      );
      await abierta.cerrar();
      comprobar('se cierra al volver', cerrada);
    } catch (e) {
      comprobar('$e', false);
    } finally {
      antigua.cerrar();
    }
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
  final guardadas = [
    for (final e in raiz.listSync())
      if (Directory('${e.path}/programa').existsSync()) e.path,
  ];
  comprobar('solo queda el programa de la última', guardadas.length == 1);
  await servidor.close(force: true);
  await neotube.close();
  try {
    raiz.deleteSync(recursive: true);
  } on FileSystemException catch (e) {
    print('no se ha podido limpiar: ${e.path}');
  }
  exit(fallos == 0 ? 0 : 1);
}
