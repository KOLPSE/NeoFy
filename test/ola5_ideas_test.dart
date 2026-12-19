import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/librespot.dart';
import 'package:neofy/core/settings.dart';
import 'package:neofy/core/temas.dart';
import 'package:neofy/core/temas_incluidos.dart';
import 'package:neofy/ui/settings_dialog.dart';

class _ConfigEnMemoria extends AppConfig {
  @override
  Future<void> save() async {}
}

Widget _app(Widget hijo) => MaterialApp(
  theme: construirThemeData(temaNeoFyNocturno),
  home: Scaffold(body: Center(child: SizedBox(width: 480, child: hijo))),
);

void main() {
  group('Caché de audio configurable', () {
    test('el límite se pasa a librespot en G o en M', () {
      expect(argumentoLimiteCache(512), '512M');
      expect(argumentoLimiteCache(1024), '1G');
      expect(argumentoLimiteCache(2048), '2G');
      expect(argumentoLimiteCache(10240), '10G');
    });

    test('un valor guardado que no está en la lista vuelve al de serie', () {
      expect(cacheAudioValida(2048), 2048);
      expect(cacheAudioValida(999), kCacheAudioPorDefectoMb);
      expect(cacheAudioValida('1G'), kCacheAudioPorDefectoMb);
      expect(cacheAudioValida(null), kCacheAudioPorDefectoMb);
    });

    test('mide y vacía la carpeta sin borrarla', () async {
      final dir = await Directory.systemTemp.createTemp('neofy-cache-');
      addTearDown(() => dir.delete(recursive: true));
      await File('${dir.path}/a').writeAsBytes(List.filled(1000, 1));
      await Directory('${dir.path}/files').create();
      await File('${dir.path}/files/b').writeAsBytes(List.filled(24, 1));

      expect(await tamanoDeCarpeta(dir), 1024);
      await borrarContenidoDeCarpeta(dir);
      expect(await dir.exists(), isTrue);
      expect(await tamanoDeCarpeta(dir), 0);
      expect(
        await tamanoDeCarpeta(Directory('${dir.path}/no-existe')),
        0,
      );
    });

    test('los tamaños se leen como datos', () {
      expect(formatearTamanoCache(0), '0 MB');
      expect(formatearTamanoCache(850 * 1024 * 1024), '850 MB');
      expect(formatearTamanoCache(1536 * 1024 * 1024), '1,5 GB');
      expect(etiquetaLimiteCache(512), '512 MB');
      expect(etiquetaLimiteCache(5120), '5 GB');
    });

    testWidgets('cambiar el límite lo guarda y reabre el audio', (t) async {
      final settings = Settings(_ConfigEnMemoria());
      var reinicios = 0;
      await t.pumpWidget(
        _app(
          CacheDeAudio(
            settings: settings,
            onReiniciar: () async => reinicios++,
            onVaciar: () async {},
            medir: () async => 300 * 1024 * 1024,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('300 MB'), findsOneWidget);
      expect(find.text('1 GB'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('selector-cache-audio')));
      await t.pumpAndSettle();
      await t.tap(find.text('5 GB').last);
      await t.pumpAndSettle();

      expect(settings.cacheAudioMb, 5120);
      expect(reinicios, 1);
    });

    testWidgets('vaciar pide confirmación y vuelve a medir', (t) async {
      final settings = Settings(_ConfigEnMemoria());
      var ocupado = 700 * 1024 * 1024;
      var vaciados = 0;
      await t.pumpWidget(
        _app(
          CacheDeAudio(
            settings: settings,
            onReiniciar: () async {},
            onVaciar: () async {
              vaciados++;
              ocupado = 0;
            },
            medir: () async => ocupado,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('700 MB'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('vaciar-cache-audio')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('panel-confirmar-neofy')), findsOne);
      await t.tap(find.text('Vaciar').last);
      await t.pumpAndSettle();

      expect(vaciados, 1);
      expect(find.text('0 MB'), findsOneWidget);
    });
  });
}
