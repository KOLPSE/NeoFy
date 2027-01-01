import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/carga_visible.dart';
import 'package:neofy/core/registro_memoria.dart';
import 'package:neofy/core/relevo_actualizacion.dart';
import 'package:neofy/core/traductor.dart';
import 'package:neofy/core/updater.dart';
import 'package:neofy/ui/actualizacion/anfitrion_actualizacion.dart';
import 'package:neofy/ui/actualizacion/logo_vivo.dart';
import 'package:path/path.dart' as p;

Updater _updater(Future<http.StreamedResponse> Function() descarga) => Updater(
  instalaSolo: true,
  versionActual: '1.8.2',
  canalInicial: CanalActualizacion.estable,
  cliente: MockClient.streaming((r, _) async {
    if (r.url.path.endsWith('.exe')) return descarga();
    return http.StreamedResponse(
      Stream.value(
        utf8.encode(
          '[{"tag_name":"v1.8.3","assets":{"links":'
          '[{"url":"https://git.neogex.xyz/a.exe"}]}}]',
        ),
      ),
      200,
    );
  }),
);

void main() {
  group('memoria de hace cinco minutos', () {
    final ahora = DateTime(2027, 1, 1, 12);

    test('va cambiando cada dos segundos con lo medido entonces', () {
      final registro = RegistroDeMemoria();
      // Diez minutos de mediciones: cada una gasta un mega más.
      for (var i = 0; i <= 300; i++) {
        registro.apuntar(
          (100 + i) << 20,
          ahora: ahora.subtract(Duration(seconds: 2 * (300 - i))),
        );
      }
      final pasada = registro.instantanea(ahora: ahora);
      expect(pasada.completa, isTrue);
      expect(pasada.en(ahora), 250);
      expect(pasada.en(ahora.add(const Duration(seconds: 1))), 250);
      expect(pasada.en(ahora.add(const Duration(seconds: 2))), 251);
      expect(pasada.en(ahora.add(const Duration(minutes: 5))), 400);
    });

    test('recién abierto empieza por la primera y no dice cinco minutos', () {
      final registro = RegistroDeMemoria();
      for (var i = 0; i < 10; i++) {
        registro.apuntar(
          (60 + i) << 20,
          ahora: ahora.subtract(Duration(seconds: 2 * (9 - i))),
        );
      }
      final pasada = registro.instantanea(ahora: ahora);
      expect(pasada.completa, isFalse);
      expect(pasada.en(ahora), 60);
    });
  });

  group('relevo', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('neofy_relevo_'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('copia el programa y pasa los datos de una ventana a otra', () async {
      final programa = Directory(p.join(tmp.path, 'NeoFy'))..createSync();
      for (final f in ['neofy.exe', 'flutter_windows.dll', 'librespot.exe']) {
        File(p.join(programa.path, f)).writeAsStringSync(f);
      }
      File(p.join(programa.path, 'data', 'flutter_assets', 'a.txt'))
        ..createSync(recursive: true)
        ..writeAsStringSync('a');
      final relevo = Relevo(Directory(p.join(tmp.path, 'copia')));
      await relevo.preparar(programa);
      bool esta(String f) =>
          File(p.join(relevo.carpeta.path, f)).existsSync();
      expect(esta('NeoFy-actualizacion.exe'), isTrue);
      expect(esta('flutter_windows.dll'), isTrue);
      expect(esta(p.join('data', 'flutter_assets', 'a.txt')), isTrue);
      expect(esta('librespot.exe'), isFalse);

      await relevo.guardar(
        DatosDeRelevo(
          version: '1.8.3',
          versionActual: '1.8.2',
          instalador: 'a.exe',
          programa: 'neofy.exe',
          ventana: const [10, 20, 1000, 680],
          maximizada: false,
          memoria: MemoriaPasada(
            desde: DateTime(2027),
            megas: const [66, 61],
            completa: true,
          ),
          mensaje: 3,
          sinPremium: true,
          logoDesde: DateTime(2027),
        ).conVentana(const [1, 2, 900, 600], maximizada: true),
      );
      final leidos = (await relevo.leer())!;
      expect(leidos.ventana, [1, 2, 900, 600]);
      expect(leidos.maximizada, isTrue);
      expect(leidos.memoria.megas, [66, 61]);
      expect(leidos.mensaje, 3);
      expect(leidos.sonaba, isFalse);

      // Lo que escribe una versión que aún no sabía seguir abierta.
      final viejo = leidos.aJson()
        ..removeWhere(
          (k, _) => const {
            'sonaba',
            'sigueAbierto',
            'minimizada',
            'enfocada',
          }.contains(k),
        );
      final deAntes = DatosDeRelevo.deJson(viejo);
      expect(deAntes.sigueAbierto, isFalse);
      expect(deAntes.enfocada, isTrue);
      final cedidos = leidos.conVentana(
        const [1, 2, 900, 600],
        maximizada: false,
        sonaba: true,
        minimizada: true,
      );
      expect(DatosDeRelevo.deJson(cedidos.aJson()).sonaba, isTrue);
      expect(DatosDeRelevo.deJson(cedidos.aJson()).minimizada, isTrue);

      expect(await relevo.leerProgreso(), isNull);
      relevo.progreso.writeAsStringSync('42');
      expect(await relevo.leerProgreso(), 42);
    });

    test('borra los instaladores antiguos y nada más', () async {
      for (final f in [
        'NeoFy-1.8.1-setup.exe',
        'NeoFy-1.8.2.3-setup.exe',
        'NeoFy-1.8.2-setup.exe.part',
        'NeoTube-1.0.0-setup.exe',
        'NeoFy-notas.txt',
      ]) {
        File(p.join(tmp.path, f)).writeAsStringSync('x');
      }
      Directory(p.join(tmp.path, 'NeoFy-actualizacion')).createSync();
      await limpiarActualizaciones(temporal: tmp);
      expect(
        tmp.listSync().map((e) => p.basename(e.path)).toSet(),
        {'NeoTube-1.0.0-setup.exe', 'NeoFy-notas.txt'},
      );
    });

    test('borra lo que apartó el instalador y no toca el programa', () async {
      final programa = Directory(p.join(tmp.path, 'NeoFy'));
      for (final f in [
        p.join('anterior-20270101183000', 'data', 'app.so'),
        p.join('anterior-mio', 'a.txt'),
        'neofy.exe',
      ]) {
        File(p.join(programa.path, f))
          ..createSync(recursive: true)
          ..writeAsStringSync('x');
      }
      await limpiarActualizaciones(temporal: tmp, programa: programa);
      expect(
        programa.listSync().map((e) => p.basename(e.path)).toSet(),
        {'anterior-mio', 'neofy.exe'},
      );
    });

    test('sin el instalador avisa de que no ha podido', () async {
      final relevo = Relevo(Directory(p.join(tmp.path, 'copia')));
      expect(
        await relevo.instalar(
          p.join(tmp.path, 'no-existe.exe'),
          sinCerrar: true,
          alAvanzar: (_) {},
        ),
        isFalse,
      );
    });
  });

  group('carga visible', () {
    test('espera a las listas y a las carátulas que traen', () async {
      final lista = Object();
      final caratula = Object();
      CargaVisible.encender();
      CargaVisible.empieza(lista);
      var listo = false;
      final espera = CargaVisible.esperar(
        calma: const Duration(milliseconds: 120),
      ).then((_) => listo = true);
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(listo, isFalse);
      CargaVisible.empieza(caratula);
      CargaVisible.termina(lista);
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(listo, isFalse);
      CargaVisible.termina(caratula);
      await espera;
      expect(CargaVisible.activa, isFalse);
    });

    test('con la red parada no se queda esperando', () async {
      CargaVisible.encender();
      CargaVisible.empieza(Object());
      await CargaVisible.esperar(limite: const Duration(milliseconds: 200));
      expect(CargaVisible.activa, isFalse);
    });
  });

  group('pantalla', () {
    Future<AnfitrionActualizacionState> montar(
      WidgetTester t, {
      bool quieto = false,
    }) async {
      await t.runAsync(cargarVinilo);
      await t.pumpWidget(
        MaterialApp(
          builder: (context, hijo) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: quieto),
            child: AnfitrionActualizacion(child: hijo!),
          ),
          home: const Scaffold(
            body: Column(children: [LogoNeoFy(), Text('Inicio')]),
          ),
        ),
      );
      return t.state(find.byType(AnfitrionActualizacion));
    }

    /// Deja avanzar lo que no es tiempo simulado: la foto y los archivos.
    Future<void> respirar(WidgetTester t) async {
      for (var i = 0; i < 4; i++) {
        await t.pump();
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
      }
      await t.pump();
    }

    PeticionActualizacion peticion(Updater updater) => PeticionActualizacion(
      updater: updater,
      traductor: Traductor(localeEfectivo: () => 'es_ES', simulado: true),
      memoria: MemoriaPasada(
        desde: DateTime.now(),
        megas: const [66],
        completa: true,
      ),
      salir: () async {},
    );

    testWidgets('se traga NeoFy, descarga sin botones y si se corta lo devuelve', (t) async {
      final anfitrion = await montar(t);
      final trozos = StreamController<List<int>>();
      final updater = _updater(
        () async =>
            http.StreamedResponse(trozos.stream, 200, contentLength: 1000),
      );
      await t.runAsync(updater.buscar);
      unawaited(anfitrion.empezar(peticion(updater)));
      await respirar(t);
      expect(anfitrion.ocupado.value, isTrue);
      expect(find.text('Inicio'), findsNothing);
      trozos.add(List.filled(500, 0));
      await respirar(t);

      for (var i = 0; i < 84; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Descargando'), findsOneWidget);
      expect(find.text('30 %'), findsOneWidget);
      expect(find.bySubtype<ButtonStyleButton>(), findsNothing);

      trozos.addError('se ha cortado');
      await respirar(t);
      expect(updater.estado, EstadoActualizacion.fallo);
      await t.tap(find.text('Volver a NeoFy'));
      await t.pump();
      expect(find.text('Inicio'), findsOneWidget);
      expect(anfitrion.ocupado.value, isFalse);
      expect(LogoNeoFy.aparte.value, isFalse);
      expect(updater.estado, EstadoActualizacion.disponible);
      unawaited(trozos.close());
    });

    testWidgets('la versión nueva no se enseña hasta tener sus carátulas', (
      t,
    ) async {
      await t.runAsync(cargarVinilo);
      final caratula = Object();
      CargaVisible.encender();
      CargaVisible.empieza(caratula);
      await t.pumpWidget(
        MaterialApp(
          builder: (context, hijo) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: AnfitrionActualizacion(
              relevo: DatosDeRelevo(
                version: '1.8.4',
                versionActual: '1.8.3',
                instalador: 'a.exe',
                programa: 'neofy.exe',
                ventana: const [0, 0, 1000, 680],
                maximizada: false,
                memoria: MemoriaPasada(
                  desde: DateTime(2027),
                  megas: const [66],
                  completa: true,
                ),
                mensaje: 0,
                sinPremium: false,
                logoDesde: DateTime(2027),
                sonaba: true,
              ),
              localeEfectivo: () => 'es_ES',
              child: hijo!,
            ),
          ),
          home: const Scaffold(body: Text('Inicio')),
        ),
      );
      final anfitrion = t.state<AnfitrionActualizacionState>(
        find.byType(AnfitrionActualizacion),
      )..interfazLista();
      for (var i = 0; i < 30; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(anfitrion.ocupado.value, isTrue);
      expect(find.text('La música vuelve enseguida.'), findsOneWidget);

      CargaVisible.termina(caratula);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(anfitrion.ocupado.value, isFalse);
      expect(find.text('La música vuelve enseguida.'), findsNothing);
      // El tope por si NeoFy no llegase a cargar.
      await t.pump(const Duration(seconds: 8));
    });

    testWidgets('se puede cerrar NeoFy sin haber actualizado', (t) async {
      await montar(t);
      await t.pumpWidget(const SizedBox());
      expect(t.takeException(), isNull);
    });

    testWidgets('sin conexión deja reintentar o volver a NeoFy', (t) async {
      final anfitrion = await montar(t, quieto: true);
      var intentos = 0;
      final updater = _updater(() async {
        intentos++;
        return http.StreamedResponse(const Stream.empty(), 503);
      });
      await t.runAsync(updater.buscar);
      unawaited(anfitrion.empezar(peticion(updater)));
      await respirar(t);
      expect(updater.estado, EstadoActualizacion.fallo);
      expect(find.textContaining('sigues en NeoFy 1.8.2'), findsOneWidget);
      await t.tap(find.text('Reintentar'));
      await respirar(t);
      expect(intentos, 2);
      await t.tap(find.text('Volver a NeoFy'));
      await t.pump();
      expect(find.text('Inicio'), findsOneWidget);
      await t.pump(const Duration(seconds: 3));
    });
  });
}
