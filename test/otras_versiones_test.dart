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
    (_) async => http.Response.bytes(utf8.encode(jsonEncode(releases)), 200),
  ),
  instalaSolo: true,
  canalInicial: CanalActualizacion.estable,
  versionActual: '1.8.3',
);

void main() {
  final releases = [
    _release('1.8.3.103'),
    _release('1.8.3'),
    _release('1.5.8'),
    _release('1.8.2'),
    _release('1.8.1', url: 'https://otro.sitio/NeoFy.exe'),
    _release('1.8.0', url: 'https://git.neogex.xyz/NeoFy.AppImage'),
  ];

  test('ofrece solo las de la rama que se pueden instalar, en orden', () async {
    final updater = _updater(releases);
    addTearDown(updater.dispose);

    final versiones = await updater.otrasVersiones();

    expect([for (final v in versiones) v.version], ['1.8.2', '1.5.8']);
    expect([for (final v in versiones) v.seActualizaSola], [true, false]);
  });

  test('una anterior queda lista para instalarse y se puede descartar', () async {
    final updater = _updater(releases);
    addTearDown(updater.dispose);
    await updater.buscar();
    expect(updater.estado, EstadoActualizacion.alDia);

    expect(updater.elegir((await updater.otrasVersiones()).first), isTrue);
    expect(updater.estado, EstadoActualizacion.disponible);
    expect(updater.versionDisponible, '1.8.2');

    updater.volverAOfrecer();
    await pumpEventQueue();
    expect(updater.estado, EstadoActualizacion.alDia);
    expect(updater.versionDisponible, isNull);
  });

  testWidgets('el panel devuelve la versión elegida y avisa de las antiguas', (
    t,
  ) async {
    final updater = _updater(releases);
    addTearDown(updater.dispose);
    VersionPublicada? elegida;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  elegida = await elegirVersionDeNeoFy(context, updater),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('abrir'));
    await t.pumpAndSettle();

    final aviso = find.textContaining('descargar el instalador');
    await t.tap(find.text('NeoFy 1.5.8'));
    await t.pumpAndSettle();
    expect(aviso, findsOneWidget);

    await t.tap(find.text('NeoFy 1.8.2'));
    await t.pumpAndSettle();
    expect(aviso, findsNothing);

    await t.tap(find.text('Instalar'));
    await t.pumpAndSettle();
    expect(elegida?.version, '1.8.2');
  });
}
