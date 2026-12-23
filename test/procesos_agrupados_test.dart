import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/ambito_linux.dart';
import 'package:neofy/core/procesos.dart';
import 'package:neofy/core/volumen_local.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ámbito de systemd en Linux', () {
    test('reconoce el que crea NeoFy y el que crea el escritorio', () {
      const base = '0::/user.slice/user-1000.slice/user@1000.service/app.slice';
      expect(yaTieneAmbito('$base/app-xyz.neogex.neofy-42.scope\n'), isTrue);
      expect(
        yaTieneAmbito('$base/app-gnome-xyz.neogex.neofy-42.scope\n'),
        isTrue,
      );
    });

    test('una terminal u otra app no cuentan como ámbito propio', () {
      const base = '0::/user.slice/user-1000.slice/user@1000.service/app.slice';
      expect(yaTieneAmbito('$base/app-org.kde.konsole-7.scope\n'), isFalse);
      expect(yaTieneAmbito('0::/user.slice/session-3.scope\n'), isFalse);
      expect(yaTieneAmbito(''), isFalse);
    });
  });

  group('auxiliares de Windows', () {
    test('solo las DLL se ejecutan dentro de neofy.exe', () {
      expect(esBiblioteca(File('neofy_reproductor.dll')), isTrue);
      expect(esBiblioteca(File('neofy_reproductor.DLL')), isTrue);
      expect(esBiblioteca(File('librespot.exe')), isFalse);
      expect(esBiblioteca(File('librespot')), isFalse);
    });

    test('runner, scripts y Dart usan los mismos nombres', () {
      const nombres = [
        'neofy_reproductor',
        'neofy_metadatos',
        'neofy_respaldo',
      ];
      for (final ruta in [
        'windows/runner/proceso_auxiliar.cpp',
        'windows/CMakeLists.txt',
        'tool/build_librespot.ps1',
        'tool/build_installer.ps1',
      ]) {
        final texto = File(ruta).readAsStringSync();
        for (final n in nombres) {
          expect(texto, contains(n), reason: '$ruta no menciona $n');
        }
      }
    });

    test('el volumen se pide para el pid del reproductor', () async {
      const canal = MethodChannel('neofy/volumen_sesion');
      final llamadas = <MethodCall>[];
      final mensajero =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      mensajero.setMockMethodCallHandler(canal, (c) async {
        llamadas.add(c);
        return true;
      });
      addTearDown(() => mensajero.setMockMethodCallHandler(canal, null));

      expect(await VolumenLocal(pidReproductor: () => null).aplicar(40), isFalse);
      expect(llamadas, isEmpty);
      expect(await VolumenLocal(pidReproductor: () => 77).aplicar(140), isTrue);
      expect(llamadas.single.arguments, {'pid': 77, 'percent': 100});
    }, skip: !Platform.isWindows);
  });

  test('Android sigue en un solo proceso', () {
    final manifiesto = File(
      'apps/neofy_android/android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    expect(manifiesto, isNot(contains('android:process')));
    expect(manifiesto, isNot(contains('isolatedProcess')));
  });
}
