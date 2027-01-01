import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/updater.dart';
import 'package:neofy/ui/versiones_dialog.dart';

String _exe(String version) =>
    'https://git.neogex.xyz/neofy/$version/NeoFy-$version-windows-x64.exe';

Map<String, dynamic> _release(String version, {String? url}) => {
  'tag_name': 'v$version',
  'released_at': '2026-12-26T17:00:00Z',
  'description': 'Notas de $version',
  'assets': {
    'links': [
      {'name': 'Windows', 'url': url ?? _exe(version)},
    ],
  },
};

Updater _updater(List<Map<String, dynamic>> releases) => Updater(
  cliente: MockClient(
    (peticion) async => http.Response.bytes(
      utf8.encode(
        jsonEncode(
          peticion.url.path.endsWith('/packages')
              ? [
                  {'name': 'neofy-portable', 'version': '0.1.0'},
                  {'name': 'neofy', 'version': '1.8.2'},
                ]
              : releases,
        ),
      ),
      200,
    ),
  ),
  instalaSolo: true,
  canalInicial: CanalActualizacion.estable,
  versionActual: '1.8.3',
);

void main() {
  final releases = [
    _release('1.8.3.103'),
    _release('1.8.3'),
    _release('0.1.0'),
    _release('1.8.2'),
    _release('1.8.1', url: 'https://otro.sitio/NeoFy.exe'),
    _release('1.8.0', url: 'https://git.neogex.xyz/NeoFy.AppImage'),
  ];

  test('ofrece las de las dos ramas que se pueden instalar, en orden', () async {
    final updater = _updater(releases);
    addTearDown(updater.dispose);

    final versiones = await updater.otrasVersiones();

    expect(
      [for (final v in versiones) v.version],
      ['1.8.3.103', '1.8.2', '0.1.0'],
    );
    expect([for (final v in versiones) v.seActualizaSola], [true, true, false]);
    expect([for (final v in versiones) v.portable != null], [
      false,
      false,
      true,
    ]);
  });

  test('una anterior queda lista para instalarse y se puede descartar', () async {
    final updater = _updater(releases);
    addTearDown(updater.dispose);
    await updater.buscar();
    expect(updater.estado, EstadoActualizacion.alDia);

    final versiones = await updater.otrasVersiones();
    expect(updater.elegir(versiones[1]), isTrue);
    expect(updater.estado, EstadoActualizacion.disponible);
    expect(updater.versionDisponible, '1.8.2');

    updater.volverAOfrecer();
    await pumpEventQueue();
    expect(updater.estado, EstadoActualizacion.alDia);
    expect(updater.versionDisponible, isNull);
  });

  testWidgets('el panel deja instalar, o abrir sin login si se puede', (t) async {
    final updater = _updater(releases);
    addTearDown(updater.dispose);
    EleccionDeVersion? eleccion;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => eleccion = await elegirVersionDeNeoFy(
                context,
                updater,
                sePuedenAbrir: true,
              ),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    );
    final aviso = find.textContaining('puedes perder tus ajustes');

    await t.tap(find.text('abrir'));
    await t.pumpAndSettle();
    await t.tap(find.text('NeoFy 1.8.2'));
    await t.pumpAndSettle();
    expect(aviso, findsNothing);
    expect(find.text('Abrir sin instalar'), findsNothing);
    await t.tap(find.text('Instalar'));
    await t.pumpAndSettle();
    expect(eleccion?.version.version, '1.8.2');
    expect(eleccion?.abrir, isFalse);

    await t.tap(find.text('abrir'));
    await t.pumpAndSettle();
    await t.tap(find.text('NeoFy 0.1.0'));
    await t.pumpAndSettle();
    expect(aviso, findsOneWidget);
    expect(find.text('Saltarse el login'), findsOneWidget);
    await t.tap(find.text('Abrir sin instalar'));
    await t.pumpAndSettle();
    expect(eleccion?.version.version, '0.1.0');
    expect(eleccion?.abrir, isTrue);
    expect(eleccion?.sinLogin, isTrue);
  });
}
