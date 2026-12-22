import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neofy_android/core/portadas.dart';

void main() {
  testWidgets('una portada se baja una sola vez, aunque se vacie la memoria', (t) async {
    await t.runAsync(() async {
      final g = ui.PictureRecorder();
      Canvas(g).drawRect(const Rect.fromLTWH(0, 0, 4, 4), Paint());
      final png = (await (await g.endRecording().toImage(4, 4)).toByteData(format: ui.ImageByteFormat.png))!;
      final dir = Directory.systemTemp.createTempSync('portadas');
      var bajadas = 0;
      var estado = 503;
      Portadas.abrir(
        dir,
        cliente: MockClient((_) async {
          bajadas++;
          return http.Response.bytes(png.buffer.asUint8List(), estado);
        }),
      );
      Future<bool> ver() {
        final listo = Completer<bool>();
        final flujo = Portadas.de('https://i.scdn.co/image/x').resolve(ImageConfiguration.empty);
        flujo.addListener(
          ImageStreamListener((_, _) => listo.complete(true), onError: (_, _) => listo.complete(false)),
        );
        return listo.future.timeout(const Duration(seconds: 5));
      }

      void vaciar() => PaintingBinding.instance.imageCache
        ..clear()
        ..clearLiveImages();

      // Un fallo no se queda guardado como si fuera la portada.
      expect(await ver(), isFalse);
      vaciar();
      estado = 200;
      expect(await ver(), isTrue);
      vaciar();
      expect(await ver(), isTrue);
      expect(bajadas, 2);
      Portadas.cerrar();
      dir.deleteSync(recursive: true);
    });
  });
}
