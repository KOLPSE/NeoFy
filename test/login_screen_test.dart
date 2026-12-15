import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/comprobar_client_id.dart';
import 'package:neofy/ui/login_screen.dart';

class _ConfigDeMentira extends AppConfig {
  _ConfigDeMentira({super.clientId});

  int guardados = 0;

  @override
  Future<void> save() async => guardados++;
}

const _idValido = '0123456789abcdef0123456789abcdef';

void main() {
  Future<_ConfigDeMentira> montar(
    WidgetTester tester, {
    String clientId = '',
    ComprobadorClientId? comprobador,
    Size tam = const Size(800, 900),
    double escalaTexto = 1,
  }) async {
    tester.view.physicalSize = tam;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final config = _ConfigDeMentira(clientId: clientId);
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: tam,
          textScaler: TextScaler.linear(escalaTexto),
        ),
        child: LoginScreen(
          auth: SpotifyAuth(config),
          config: config,
          onLoggedIn: () async {},
          comprobador: comprobador ?? (_) async => ResultadoClientId.reconocido,
        ),
      ),
    ));
    return config;
  }

  FilledButton botonGuardar(WidgetTester tester) => tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('Guardar y continuar'),
          matching: find.byType(FilledButton),
        ),
      );

  testWidgets('sin Client ID salen los pasos y aún no hay botón de entrar',
      (tester) async {
    await montar(tester);

    expect(find.text('Abrir el panel'), findsOneWidget);
    expect(find.text('http://127.0.0.1:$kRedirectPort/callback'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Iniciar sesión con Spotify'), findsNothing);
    expect(botonGuardar(tester).onPressed, isNull);
  });

  testWidgets('con Client ID guardado se puede entrar o volver a los pasos',
      (tester) async {
    await montar(tester, clientId: _idValido);

    expect(find.textContaining('Client ID guardado:'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);

    final boton = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Iniciar sesión con Spotify'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(boton.onPressed, isNotNull);

    await tester.tap(find.text('Cambiar'));
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Abrir el panel'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      _idValido,
    );
  });

  testWidgets('a medias cuenta los caracteres y no deja guardar', (tester) async {
    final config = await montar(tester);

    await tester.enterText(find.byType(TextField), 'abc123');
    await tester.pump();

    expect(find.text('6/32'), findsOneWidget);
    expect(botonGuardar(tester).onPressed, isNull);
    expect(config.guardados, 0);
    expect(config.clientId, '');
  });

  testWidgets('con caracteres que no son hexadecimales avisa del formato',
      (tester) async {
    await montar(tester);

    await tester.enterText(find.byType(TextField), 'zzzz-no-es-un-client-id');
    await tester.pump();

    expect(find.textContaining('Un Client ID son 32'), findsOneWidget);
    expect(botonGuardar(tester).onPressed, isNull);
  });

  testWidgets('mientras comprueba muestra el estado y no deja guardar',
      (tester) async {
    final espera = Completer<ResultadoClientId>();
    await montar(tester, comprobador: (_) => espera.future);

    await tester.enterText(find.byType(TextField), _idValido);
    await tester.pump();

    expect(find.text('Comprobando con Spotify…'), findsOneWidget);
    expect(botonGuardar(tester).onPressed, isNull);

    espera.complete(ResultadoClientId.reconocido);
    await tester.pumpAndSettle();
    expect(find.text('Spotify reconoce esta app.'), findsOneWidget);
    expect(botonGuardar(tester).onPressed, isNotNull);
  });

  testWidgets('uno reconocido se guarda y deja pasar al login', (tester) async {
    final config = await montar(tester);

    await tester.enterText(find.byType(TextField), '  $_idValido  ');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Guardar y continuar'));
    await tester.tap(find.text('Guardar y continuar'));
    await tester.pumpAndSettle();

    expect(config.clientId, _idValido);
    expect(config.guardados, 1);
    expect(find.textContaining('Client ID guardado:'), findsOneWidget);
    expect(find.text('Iniciar sesión con Spotify'), findsOneWidget);
  });

  testWidgets('si Spotify no lo conoce lo dice y no se guarda', (tester) async {
    final config = await montar(
      tester,
      comprobador: (_) async => ResultadoClientId.desconocido,
    );

    await tester.enterText(find.byType(TextField), _idValido);
    await tester.pumpAndSettle();

    expect(find.textContaining('Spotify no conoce este Client ID'), findsOneWidget);
    expect(botonGuardar(tester).onPressed, isNull);
    expect(config.guardados, 0);
  });

  testWidgets('sin conexión deja continuar y lo avisa', (tester) async {
    final config = await montar(
      tester,
      comprobador: (_) async => ResultadoClientId.sinConexion,
    );

    await tester.enterText(find.byType(TextField), _idValido);
    await tester.pumpAndSettle();

    expect(find.textContaining('No se pudo comprobar'), findsOneWidget);
    expect(botonGuardar(tester).onPressed, isNotNull);

    await tester.ensureVisible(find.text('Guardar y continuar'));
    await tester.tap(find.text('Guardar y continuar'));
    await tester.pumpAndSettle();
    expect(config.clientId, _idValido);
  });

  testWidgets('una respuesta vieja no pisa lo último que se escribió',
      (tester) async {
    final primera = Completer<ResultadoClientId>();
    var llamadas = 0;
    await montar(tester, comprobador: (_) {
      llamadas++;
      return llamadas == 1
          ? primera.future
          : Future.value(ResultadoClientId.desconocido);
    });

    await tester.enterText(find.byType(TextField), _idValido);
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'ffffffffffffffffffffffffffffffff');
    await tester.pumpAndSettle();
    primera.complete(ResultadoClientId.reconocido);
    await tester.pumpAndSettle();

    expect(find.textContaining('Spotify no conoce'), findsOneWidget);
    expect(botonGuardar(tester).onPressed, isNull);
  });

  testWidgets('se puede olvidar el guardado para enlazar otra app', (tester) async {
    final config = await montar(tester, clientId: _idValido);

    await tester.tap(find.text('Olvidar el Client ID guardado'));
    await tester.pumpAndSettle();

    expect(config.clientId, '');
    expect(config.guardados, 1);
    expect(tester.widget<TextField>(find.byType(TextField)).controller?.text, '');
    expect(find.textContaining('Client ID guardado:'), findsNothing);
  });

  group('sin desbordes', () {
    const tamanos = <String, Size>{
      'ventana grande': Size(1920, 1080),
      'dos columnas': Size(1000, 700),
      'ventana pequeña': Size(480, 640),
      'muy estrecha': Size(320, 520),
    };
    for (final e in tamanos.entries) {
      for (final conId in [false, true]) {
        testWidgets('${e.key}${conId ? ' con Client ID' : ''} y texto grande',
            (tester) async {
          await montar(
            tester,
            clientId: conId ? _idValido : '',
            tam: e.value,
            escalaTexto: 1.4,
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (!conId) {
            await tester.enterText(find.byType(TextField), 'zz');
            await tester.pumpAndSettle();
          } else {
            await tester.ensureVisible(find.text('Cambiar'));
            await tester.tap(find.text('Cambiar'));
            await tester.pumpAndSettle();
          }
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  test('el resumen del Client ID no lo enseña entero', () {
    expect(resumenDeClientId(_idValido), '012345…cdef');
    expect(resumenDeClientId('corto'), 'corto');
  });
}
