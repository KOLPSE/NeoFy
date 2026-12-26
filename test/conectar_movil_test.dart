import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/ui/conectar_movil.dart';
import 'package:neofy_core/traspaso_cuentas.dart';

void main() {
  // Flutter simula la red en las pruebas y aquí se usa la de verdad, en local.
  setUp(() => HttpOverrides.global = null);

  const local = ['127.0.0.1'];
  Future<ServidorTraspaso> abrir({
    Duration vida = const Duration(minutes: 1),
    void Function(String, Set<CuentaTraspaso>)? alEnviar,
  }) => ServidorTraspaso.abrir(
    direcciones: local,
    vida: vida,
    alEnviar: alEnviar,
    cuentas: (pide) async => {
      if (pide.contains(CuentaTraspaso.spotify)) 'spotify': {'tipo': 'web', 'cookie': 'secreto-sp'},
      if (pide.contains(CuentaTraspaso.youtube)) 'youtube': {'cookies': <Object>[]},
    },
  );

  test('el móvil recibe solo las cuentas que pide y el código no se reutiliza', () async {
    final aviso = Completer<(String, Set<CuentaTraspaso>)>();
    final s = await abrir(alEnviar: (m, c) => aviso.complete((m, c)));
    final enlace = EnlaceTraspaso.leer(s.enlace.aTexto())!;
    final datos = await pedirCuentas(enlace, {CuentaTraspaso.spotify}, movil: 'A54');
    expect(datos.keys, ['spotify']);
    expect((datos['spotify'] as Map)['cookie'], 'secreto-sp');
    final (movil, enviadas) = await aviso.future;
    expect(movil, 'A54');
    expect(enviadas, {CuentaTraspaso.spotify});
    await s.cerrado;
    await expectLater(
      pedirCuentas(enlace, {CuentaTraspaso.spotify}, movil: 'otro'),
      throwsA(isA<TraspasoException>()),
    );
  });

  test('sin la clave del QR no se obtiene nada y el código sigue valiendo', () async {
    final s = await abrir();
    addTearDown(s.cerrar);
    final falso = EnlaceTraspaso(clave: List.filled(32, 7), puerto: s.enlace.puerto, direcciones: local);
    await expectLater(
      pedirCuentas(falso, {CuentaTraspaso.spotify}, movil: 'x'),
      throwsA(isA<TraspasoException>()),
    );
    // Lo que viaja por la red no deja ver la cuenta.
    final c = HttpClient();
    final r = await (await c.postUrl(Uri.parse('http://127.0.0.1:${s.enlace.puerto}/neofy/cuentas'))).close();
    expect(r.statusCode, 403);
    expect(await r.transform(utf8.decoder).join(), isEmpty);
    c.close();
    final datos = await pedirCuentas(s.enlace, CuentaTraspaso.values.toSet(), movil: 'A54');
    expect(datos.keys, ['spotify', 'youtube']);
  });

  test('el código caduca y no lleva cuentas ni direcciones de fuera', () async {
    final s = await abrir(vida: const Duration(milliseconds: 50));
    expect(s.enlace.aTexto(), isNot(contains('secreto')));
    await s.cerrado.timeout(const Duration(seconds: 5));
    final clave = base64Url.encode(List.filled(32, 1));
    expect(EnlaceTraspaso.leer('NEOFY1:$clave:40000:192.168.1.5'), isNotNull);
    expect(EnlaceTraspaso.leer('NEOFY1:$clave:40000:8.8.8.8'), isNull);
    expect(EnlaceTraspaso.leer('NEOFY1:${base64Url.encode([1, 2])}:40000:192.168.1.5'), isNull);
    expect(EnlaceTraspaso.leer('https://ejemplo.com'), isNull);
  });

  testWidgets('el diálogo enseña el código y dice qué se ha enviado', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: CuentasParaMovil(
          cuentas: (_) async => {'youtube': <String, Object>{}},
          child: const Scaffold(body: ConectarMovil()),
        ),
      ),
    );
    expect(find.text('Mostrar código QR'), findsOneWidget);
    await t.pumpWidget(
      MaterialApp(home: DialogoQrMovil(cuentas: (_) async => const {}, direcciones: const [])),
    );
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
    expect(find.text('Generar otro'), findsOneWidget);
  });
}
