import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:neofy_android/core/almacen.dart';
import 'package:neofy_android/core/auth.dart';
import 'package:neofy_android/core/canal.dart';
import 'package:neofy_android/core/motor.dart';
import 'package:neofy_android/core/updater.dart';
import 'package:neofy_android/core/web_api.dart';
import 'package:neofy_android/ui/app.dart';
import 'package:neofy_android/ui/reproductor.dart';
import 'package:neofy_android/ui/widgets.dart';

/// Dibuja las pantallas con datos ficticios y las fuentes reales. Con
/// `NEOFY_CAPTURAS=<carpeta>` guarda ademas un PNG de cada una.
final _capturas = Platform.environment['NEOFY_CAPTURAS'];
late HttpServer _servidor;
final _raiz = GlobalKey();
final List<(String, String)> _ordenes = [];
final List<String> _peticiones = [];

Future<Uint8List> _portada(int n) async {
  final g = ui.PictureRecorder();
  final c = Canvas(g);
  final tono = (n * 47 % 360).toDouble();
  c.drawRect(
    const Rect.fromLTWH(0, 0, 300, 300),
    Paint()..color = HSLColor.fromAHSL(1, tono, 0.6, 0.45).toColor(),
  );
  c.drawCircle(
    Offset(90.0 + n % 5 * 30, 150),
    80,
    Paint()..color = HSLColor.fromAHSL(1, (tono + 60) % 360, 0.7, 0.6).toColor(),
  );
  final img = await g.endRecording().toImage(300, 300);
  return (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

List<Map<String, dynamic>> _img(int n) => [
  {'url': 'http://127.0.0.1:${_servidor.port}/$n.png', 'width': 300},
];
const _titulos = ['Marea baja', 'Azoteas', 'Todo lo que dejamos a medias en aquella casa', 'Norte', 'Vidrio', 'Kilómetro cero', 'Domingo', 'Luz de cruce'];
const _grupos = ['Las Orillas', 'Nora Vidal', 'Tren de Noche', 'Costa Fría'];

Map<String, dynamic> _artista(int n) => {
  'uri': 'spotify:artist:a$n', 'id': 'a$n', 'type': 'artist', 'name': _grupos[n % 4], 'images': _img(n + 20),
};
Map<String, dynamic> _album(int n) => {
  'uri': 'spotify:album:d$n', 'id': 'd$n', 'type': 'album',
  'name': _titulos[(n + 3) % 8], 'artists': [_artista(n)], 'images': _img(n + 8),
};
Map<String, dynamic> _pista(int n) => {
  'uri': 'spotify:track:t$n', 'id': 't$n', 'type': 'track', 'duration_ms': 201000,
  'name': n < 8 ? _titulos[n] : 'Canción $n', 'artists': [_artista(n)], 'album': _album(n),
};
Map<String, dynamic> _lista(int n) => {
  'uri': 'spotify:playlist:p$n', 'id': 'p$n', 'type': 'playlist',
  'name': const ['Para conducir', 'Cocina', 'Entrenar', 'Lluvia', 'Viernes', 'Clásicos'][n % 6],
  'owner': {'display_name': 'Ana'}, 'images': _img(n + 14),
};

class _ApiFalsa extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest r) async {
    _peticiones.add('${r.method} ${r.url.path}');
    final desde = int.parse(r.url.queryParameters['offset'] ?? '0');
    Map<String, dynamic> pag(List<Object?> l, {int? total, bool mas = false}) =>
        {'items': l, 'total': total ?? l.length, 'next': mas ? 'x' : null};
    List<T> n<T>(int c, T Function(int) f) => List.generate(c, f);
    final ruta = r.url.path.replaceFirst('/v1', '');
    final Object cuerpo = switch (ruta) {
      '/me/playlists' => pag(n(6, _lista)),
      '/me/albums' => pag(n(5, (i) => {'album': _album(i)})),
      '/me/following' => {'artists': pag(n(4, _artista))},
      '/me/player/recently-played' => pag(n(14, (i) => {'track': _pista(i)})),
      '/me/top/artists' => pag(n(4, _artista)),
      '/me/top/tracks' => pag(n(8, _pista)),
      '/browse/new-releases' => {'albums': pag(n(6, _album))},
      '/me/library/contains' => [true],
      // Una lista de 1000, con una entrada nula por pagina como hace Spotify.
      _ when ruta.startsWith('/playlists/') || ruta == '/me/tracks' => pag(
        [null, ...n(49, (i) => {'item': _pista(desde + i)})],
        total: 1000,
        mas: desde + 50 < 1000,
      ),
      _ when ruta.endsWith('/top-tracks') => {'tracks': n(5, _pista)},
      _ when ruta.endsWith('/albums') => pag(n(5, _album)),
      '/search' => {
        'tracks': pag(n(6, _pista)), 'artists': pag(n(4, _artista)),
        'albums': pag(n(5, _album)), 'playlists': pag([null, ...n(5, _lista)]),
      },
      _ => <String, dynamic>{},
    };
    return http.StreamedResponse(Stream.value(utf8.encode(jsonEncode(cuerpo))), 200);
  }
}

Future<Servicios> _servicios(String dir) async {
  final motor = Motor();
  return Servicios(
    motor: motor,
    api: WebApi(motor, cliente: _ApiFalsa()),
    auth: SpotifyAuth(motor),
    carpetas: await CarpetasStore.abrir(dir),
    ajustes: await Ajustes.abrir(dir, CanalActualizacion.preview),
    updater: Updater(motor: motor, cliente: _ApiFalsa()),
  );
}

void _conectar(Servicios s) => s.motor.procesar({'t': 'conectado', 'usuario': 'ana', 'dispositivo': 'Móvil'});
void _sonar(Servicios s, [int n = 0]) {
  s.motor.procesar({
    't': 'pista', 'uri': 'spotify:track:t$n', 'nombre': _titulos[n], 'artistas': _grupos[n % 4],
    'album': 'x', 'dur': 201000, 'portada': 'http://127.0.0.1:${_servidor.port}/${n + 8}.png',
  });
  s.motor.procesar({'t': 'estado', 's': 'playing', 'pos': 74000});
}

/// Deja pasar red y decodificacion reales y unas cuantas imagenes.
Future<void> _asentar(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await t.pump(const Duration(milliseconds: 250));
  }
}

Future<void> _foto(WidgetTester t, String nombre) async {
  await _asentar(t);
  if (_capturas == null) return;
  await t.runAsync(() async {
    final b = _raiz.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 2);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$_capturas/$nombre.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

Future<Servicios> _montar(WidgetTester t, {Size tam = const Size(393, 852), double letra = 1, bool conectar = true}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = tam;
  t.platformDispatcher.textScaleFactorTestValue = letra;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearAllTestValues);
  _ordenes.clear();
  _peticiones.clear();
  debugDisableShadows = false; // las capturas llevan sombras reales
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('neofy/engine'), (m) async {
    if (m.method == 'comando') _ordenes.add((m.arguments['cmd'] as String, m.arguments['arg'] as String));
    return switch (m.method) { 'token' => 'tk', 'version' => 'librespot 0.8.0', _ => null };
  });
  late Servicios s;
  await t.runAsync(() async {
    s = await _servicios(Directory.systemTemp.createTempSync('neofy').path);
  });
  if (conectar) _conectar(s);
  await t.pumpWidget(RepaintBoundary(key: _raiz, child: ServiciosScope(servicios: s, child: const RaizNeoFy())));
  await _asentar(t);
  return s;
}

Future<void> _desmontar(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 1));
  modoRendimiento.value = false;
  debugDisableShadows = true;
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null;
    final flutter = Platform.environment['FLUTTER_ROOT']!;
    Future<ByteData> leer(String f) async => ByteData.sublistView(File(f).readAsBytesSync());
    final fig = FontLoader('Figtree');
    for (final p in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      fig.addFont(leer('assets/fonts/Figtree-$p.ttf'));
    }
    await fig.load();
    await (FontLoader('MaterialIcons')
          ..addFont(leer('$flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf')))
        .load();
    final png = [for (var i = 0; i < 24; i++) await _portada(i)];
    _servidor = await HttpServer.bind('127.0.0.1', 0);
    _servidor.listen((r) {
      final n = int.parse(r.uri.pathSegments.first.split('.').first);
      r.response
        ..persistentConnection = false
        ..headers.contentType = ContentType('image', 'png')
        ..add(png[n % png.length])
        ..close();
    });
  });
  tearDownAll(() => _servidor.close(force: true));

  testWidgets('recorrido completo', (t) async {
    final s = await _montar(t);
    _sonar(s);
    await _foto(t, '01-inicio');
    expect(find.text('Vuelve a escuchar'), findsOneWidget);
    expect(find.text('Marea baja'), findsWidgets);

    await t.tap(find.text('Biblioteca'));
    await t.runAsync(() => s.carpetas.crear('Viajes'));
    await _foto(t, '02-biblioteca');
    expect(find.text('Viajes'), findsOneWidget);

    await t.tap(find.text('Para conducir').last);
    await _foto(t, '03-playlist');
    await t.drag(find.byType(CustomScrollView).last, const Offset(0, -500));
    await _foto(t, '04-playlist-desplazada');

    await t.tap(find.text('Buscar'));
    await _asentar(t);
    await t.enterText(find.byType(TextField), 'mar');
    await t.pump(const Duration(milliseconds: 500));
    await _foto(t, '05-buscar');
    await t.tap(find.widgetWithText(FilaItem, 'Las Orillas').last);
    await _foto(t, '06-artista');

    await t.tap(find.byType(MiniReproductor));
    await _foto(t, '07-reproductor');
    // Pausar y reanudar con el reproductor abierto rompia el reloj de progreso.
    s.motor.procesar({'t': 'estado', 's': 'paused', 'pos': 80000});
    await t.pump(const Duration(seconds: 1));
    s.motor.procesar({'t': 'estado', 's': 'playing', 'pos': 80000});
    s.motor.procesar({'t': 'aleatorio', 'v': true});
    s.motor.procesar({'t': 'repetir', 'contexto': true, 'pista': true});
    await t.pump(const Duration(seconds: 2));
    await _foto(t, '08-reproductor-activos');
    expect(t.takeException(), isNull);
    await _desmontar(t);
  });

  testWidgets('menu, ajustes, acceso y tema claro', (t) async {
    final s = await _montar(t);
    _sonar(s);
    await t.pump();
    await t.longPress(find.text('Para conducir').first);
    await _foto(t, '09-menu');
    await t.tapAt(const Offset(20, 20));
    await _asentar(t);
    await t.tap(find.byTooltip('Ajustes'));
    await _foto(t, '10-ajustes');
    await t.runAsync(() => s.ajustes.fijarBrillo(ThemeMode.light));
    await _foto(t, '11-ajustes-claro');
    await t.tap(find.text('Inicio').last);
    await _foto(t, '12-inicio-claro');
    s.motor.sesionCerrada();
    await _foto(t, '13-acceso-claro');
    await t.runAsync(() => s.ajustes.fijarBrillo(ThemeMode.dark));
    await _foto(t, '14-acceso');
    expect(t.takeException(), isNull);
    await _desmontar(t);
  });

  testWidgets('pulsar una cancion sigue con la lista desde ella', (t) async {
    final s = await _montar(t);
    await t.tap(find.text('Canciones que te gustan'));
    await _asentar(t);
    await t.tap(find.text('Azoteas').last);
    await t.pump();
    expect(_ordenes.last, ('cargar', 'spotify:user:ana:collection#spotify:track:t1'));
    await t.tap(find.byTooltip('Reproducir en aleatorio'));
    expect(_ordenes.last, ('cargarAleatorio', 'spotify:user:ana:collection'));
    expect(s.motor.contextoNombre, 'Canciones que te gustan');
    await _desmontar(t);
  });

  testWidgets('volver a una pestaña no repite peticiones y Atras no cierra a la primera', (t) async {
    await _montar(t);
    await t.tap(find.text('Biblioteca'));
    await _asentar(t);
    final antes = _peticiones.length;
    await t.tap(find.text('Inicio'));
    await _asentar(t);
    await t.tap(find.text('Biblioteca'));
    await _asentar(t);
    expect(_peticiones.length, antes);
    await t.binding.handlePopRoute();
    await _asentar(t);
    expect(find.text('Vuelve a escuchar'), findsOneWidget);
    await _desmontar(t);
  });

  testWidgets('una lista de 1000 solo construye las filas visibles', (t) async {
    await _montar(t);
    await t.tap(find.text('Para conducir').first);
    await _asentar(t);
    for (var i = 0; i < 60 && _peticiones.where((p) => p.contains('/playlists/p0')).length < 20; i++) {
      await t.drag(find.byType(CustomScrollView).last, const Offset(0, -3000));
      await _asentar(t);
    }
    // 20 paginas de 50: el desplazamiento cuenta tambien las entradas nulas.
    expect(_peticiones.where((p) => p.contains('/playlists/p0')).length, 20);
    expect(find.byType(FilaItem, skipOffstage: false).evaluate().length, lessThan(40));
    expect(t.takeException(), isNull);
    await _desmontar(t);
  });

  for (final (nombre, tam, letra) in [
    ('estrecho-letra-grande', const Size(320, 640), 1.8),
    ('horizontal', const Size(852, 393), 1.0),
  ]) {
    testWidgets('sin desbordes: $nombre', (t) async {
      final s = await _montar(t, tam: tam, letra: letra);
      _sonar(s, 2);
      await _foto(t, '20-$nombre-inicio');
      await t.tap(find.text('Biblioteca'));
      await _foto(t, '21-$nombre-biblioteca');
      await t.tap(find.text('Canciones que te gustan').last);
      await _foto(t, '22-$nombre-lista');
      await t.tap(find.byType(MiniReproductor));
      await _foto(t, '23-$nombre-reproductor');
      expect(t.takeException(), isNull);
      await t.binding.handlePopRoute();
      s.motor.sesionCerrada();
      await _foto(t, '24-$nombre-acceso');
      expect(t.takeException(), isNull);
      await _desmontar(t);
    });
  }

  testWidgets('modo rendimiento: sin animaciones en marcha', (t) async {
    modoRendimiento.value = true;
    final s = await _montar(t);
    modoRendimiento.value = true;
    _sonar(s);
    await t.pump();
    await t.tap(find.text('Biblioteca'));
    await _asentar(t);
    await t.pump();
    expect(t.binding.transientCallbackCount, 0);
    await _desmontar(t);
  });
}
