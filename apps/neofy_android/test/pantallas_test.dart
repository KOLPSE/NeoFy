import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:neofy_core/comprobar_client_id.dart';
import 'package:neofy_core/lrclib.dart';
import 'package:neofy_core/podcasts.dart';
import 'package:neofy_core/models.dart' show Track;
import 'package:neofy_android/core/almacen.dart';
import 'package:neofy_android/core/auth.dart';
import 'package:neofy_android/core/canal.dart';
import 'package:neofy_android/core/clave.dart';
import 'package:neofy_android/core/motor.dart';
import 'package:neofy_android/core/updater.dart';
import 'package:neofy_android/core/web_api.dart';
import 'package:neofy_android/ui/app.dart';
import 'package:neofy_android/ui/clave.dart';
import 'package:neofy_android/ui/reproductor.dart';
import 'package:neofy_android/ui/tema.dart';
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
  'owner': {'id': n.isEven ? 'ana' : 'otra', 'display_name': 'Ana'}, 'images': _img(n + 14),
};

Map<String, dynamic> _programa(int n) => {
  'uri': 'spotify:show:s$n', 'id': 's$n', 'type': 'show', 'name': const ['La hora azul', 'Ruido de fondo', 'Tres acordes'][n % 3],
  'publisher': 'Radio Costa', 'images': _img(n + 2),
};
Map<String, dynamic> _episodio(int n) => {
  'uri': 'spotify:episode:e$n', 'id': 'e$n', 'type': 'episode', 'name': 'Episodio número $n',
  'duration_ms': 2700000, 'release_date': '2026-11-0${n % 9 + 1}', 'images': _img(n + 2),
};
Object? _cuerpo;
bool _pcActivo = false;

class _ApiFalsa extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest r) async {
    _peticiones.add('${r.method} ${r.url.path}');
    if (r is http.Request && r.body.isNotEmpty) _cuerpo = jsonDecode(r.body);
    final desde = int.parse(r.url.queryParameters['offset'] ?? '0');
    Map<String, dynamic> pag(List<Object?> l, {int? total, bool mas = false}) =>
        {'items': l, 'total': total ?? l.length, 'next': mas ? 'x' : null};
    List<T> n<T>(int c, T Function(int) f) => List.generate(c, f);
    final ruta = r.url.path.replaceFirst('/v1', '');
    final Object cuerpo = switch (ruta) {
      '/me/playlists' when r.method == 'POST' => {..._lista(0), 'id': 'nueva', 'uri': 'spotify:playlist:nueva', 'name': 'Verano'},
      '/me/shows' => pag(n(3, (i) => {'show': _programa(i)})),
      '/me/player/devices' => {
        'devices': [
          {'id': 'Móvil', 'name': 'Móvil', 'type': 'Smartphone', 'is_active': false},
          {'id': 'pc', 'name': 'NeoFy en el PC', 'type': 'Computer', 'is_active': _pcActivo},
        ],
      },
      '/me/playlists' => pag(n(6, _lista)),
      '/me/albums' => pag(n(5, (i) => {'album': _album(i)})),
      '/me/following' => {'artists': pag(n(4, _artista))},
      '/me/player/recently-played' => pag(n(14, (i) => {'track': _pista(i)})),
      '/me/top/artists' => pag(n(4, _artista)),
      '/me/top/tracks' => pag(n(8, _pista)),
      '/browse/new-releases' => {'albums': pag(n(6, _album))},
      '/me/library/contains' => [true],
      '/me/player/queue' => {'queue': n(6, (i) => _pista(i + 1))},
      // Una lista de 1000, con una entrada nula por pagina como hace Spotify.
      _ when ruta.startsWith('/shows/') && ruta.endsWith('/episodes') => pag(n(12, _episodio)),
      _ when ruta.startsWith('/shows/') => {..._programa(0), 'description': 'Entrevistas y discos nuevos, cada semana.'},
      _ when ruta.startsWith('/tracks/') => _pista(1),
      _ when ruta.startsWith('/artists/') && ruta.split('/').length == 3 => _artista(1),
      _ when ruta.endsWith('/related-artists') => {'artists': n(4, _artista)},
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
        'shows': pag(n(3, _programa)), 'episodes': pag(n(3, _episodio)),
      },
      _ => <String, dynamic>{},
    };
    return http.StreamedResponse(Stream.value(utf8.encode(jsonEncode(cuerpo))), 200);
  }
}

class _LrclibFalso extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest r) async {
    final letra = {
      'id': 1, 'trackName': 'Marea baja', 'artistName': 'Las Orillas', 'albumName': 'x', 'duration': 201,
      'syncedLyrics': '[00:10.00] La orilla se ha quedado sin nosotros\n[01:12.00] Baja la marea y no decimos nada\n'
          '[01:20.00] Queda un barco en la arena\n[01:31.00]\n[01:40.00] Y la casa con las luces encendidas\n[02:00.00] Baja la marea',
    };
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(r.url.path.endsWith('search') ? [letra] : letra))), 200);
  }
}

late String _dir;

Future<Servicios> _servicios(String dir) async {
  _dir = dir;
  final motor = Motor();
  return Servicios(
    motor: motor,
    api: WebApi(motor, cliente: _ApiFalsa(), conInterna: false),
    auth: SpotifyAuth(motor, clave: await ClaveSpotify.abrir(dir)),
    carpetas: await CarpetasStore.abrir(dir),
    ajustes: await Ajustes.abrir(dir, CanalActualizacion.preview),
    updater: Updater(motor: motor, cliente: _ApiFalsa()),
    letras: Lrclib(cliente: _LrclibFalso(), agente: 'prueba'),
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
  _cuerpo = null;
  _pcActivo = false;
  debugDisableShadows = false; // las capturas llevan sombras reales
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('neofy/engine'), (m) async {
    if (m.method == 'temporizador') _ordenes.add(('temporizador', '${m.arguments['minutos']}'));
    if (m.method == 'compartir') _ordenes.add(('compartir', m.arguments['texto'] as String));
    if (m.method == 'comando') _ordenes.add((m.arguments['cmd'] as String, m.arguments['arg'] as String));
    return switch (m.method) {
      'creditos' => jsonEncode({
        'roleCredits': [
          {'roleTitle': 'Written by', 'artists': [{'name': 'Nora Vidal'}, {'name': 'Leo Sanz'}]},
        ],
      }),
      'dirDatos' => _dir,
      'token' => 'tk', 'version' => 'librespot 0.8.0', _ => null };
  });
  late Servicios s;
  await t.runAsync(() async {
    s = await _servicios(Directory.systemTemp.createTempSync('neofy').path);
    s.olvidarCuenta(); // cada prueba empieza como una cuenta nueva
    await s.ajustes.fijarIdioma('es');
  });
  if (conectar) _conectar(s);
  await t.pumpWidget(RepaintBoundary(key: _raiz, child: ServiciosScope(servicios: s, child: const RaizNeoFy())));
  await _asentar(t);
  return s;
}

/// Contraste entre el color declarado de cada texto y el fondo que tiene
/// debajo de verdad. La guia de Flutter compara los pixeles mas repetidos y con
/// letra fina de 12 px mide el suavizado del borde, no el color.
Future<void> _comprobarContraste(WidgetTester t, String pantalla) async {
  final caja = _raiz.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final (ancho, alto, px) = (await t.runAsync(() async {
    final img = await caja.toImage();
    final datos = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
    return (img.width, img.height, datos);
  }))!;
  var mirados = 0;
  for (final e in find.byType(RichText).hitTestable().evaluate()) {
    final r = e.renderObject! as RenderParagraph;
    final texto = r.text.toPlainText();
    final color = r.text.style?.color;
    // Los iconos son una letra de una fuente privada.
    if (color == null || texto.trim().isEmpty || texto.runes.first >= 0xe000) continue;
    final zona = (r.localToGlobal(Offset.zero) & r.size).intersect(Offset.zero & Size(ancho * 1.0, alto * 1.0));
    if (zona.isEmpty) continue;
    final cuenta = <int, int>{};
    for (var y = zona.top.floor(); y < zona.bottom.floor(); y++) {
      for (var x = zona.left.floor(); x < zona.right.floor(); x++) {
        final i = (y * ancho + x) * 4;
        final v = px[i] << 16 | px[i + 1] << 8 | px[i + 2];
        // Un titulo grueso puede tener mas letra que fondo.
        if (v != color.toARGB32() & 0xFFFFFF) cuenta[v] = (cuenta[v] ?? 0) + 1;
      }
    }
    expect(cuenta, isNotEmpty, reason: '$pantalla: «$texto» no se ve');
    final fondo = Color(0xFF000000 | cuenta.entries.reduce((a, b) => a.value >= b.value ? a : b).key);
    final c = contraste(Color.alphaBlend(color, fondo), fondo);
    final grande = (r.text.style?.fontSize ?? 14) >= 18;
    expect(c, greaterThanOrEqualTo(grande ? 3 : 4.5), reason: '$pantalla: «$texto» $color sobre $fondo');
    mirados++;
  }
  expect(mirados, greaterThan(3), reason: pantalla);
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

  testWidgets('entrar con API key o sin ella', (t) async {
    final s = await _montar(t, conectar: false);
    await _foto(t, '20-acceso');
    expect(find.text('Entrar sin API key'), findsOneWidget);
    await _comprobarContraste(t, 'acceso');
    await t.tap(find.text('Entrar con mi API key'));
    await _asentar(t);
    expect(find.text('http://127.0.0.1:8898/callback'), findsOneWidget);
    await _foto(t, '21-clave');

    // Solo se puede seguir con un Client ID que Spotify reconozca.
    final nav = t.state<NavigatorState>(find.byType(Navigator).first)..pop();
    await _asentar(t);
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => PaginaClave(
          comprobador: (id) async =>
              id.startsWith('a') ? ResultadoClientId.reconocido : ResultadoClientId.desconocido,
        ),
      ),
    );
    await _asentar(t);
    FilledButton boton() => t.widget(find.widgetWithText(FilledButton, 'Guardar y entrar', skipOffstage: false));
    await t.scrollUntilVisible(find.text('Guardar y entrar'), 200, scrollable: find.byType(Scrollable).last);
    await t.enterText(find.byType(TextField), 'b' * 32);
    await _asentar(t);
    expect(boton().onPressed, isNull);
    expect(find.textContaining('no conoce este Client ID'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'a' * 32);
    await _asentar(t);
    expect(boton().onPressed, isNotNull);
    await _foto(t, '22-clave-lista');
    await _comprobarContraste(t, 'clave');

    // Con la clave ya puesta, Ajustes dice cual es.
    nav.pop();
    await t.runAsync(() => s.auth.clave!.guardar('a' * 32, {'access_token': 'x', 'refresh_token': 'y'}));
    _conectar(s);
    await _asentar(t);
    await t.tap(find.byTooltip('Ajustes'));
    await _asentar(t);
    expect(find.text('En uso: aaaa…aaaa'), findsOneWidget);
    await _foto(t, '23-ajustes-clave');
    await _desmontar(t);
  });

  testWidgets('tras un cierre, Inicio ligero sigue permitiendo navegar y recargar portadas', (t) async {
    final s = await _montar(t, tam: const Size(360, 780), conectar: false);
    s.inicio.inicioLigero = true;
    _conectar(s);
    await _asentar(t);
    expect(find.byType(SinPortadas), findsOneWidget);
    expect(find.descendant(of: find.byType(SinPortadas), matching: find.byType(Image)), findsNothing);
    await t.tap(find.text('Biblioteca'));
    await _asentar(t);
    await t.tap(find.text('Inicio').last);
    await _asentar(t);
    await t.widget<RefreshIndicator>(find.byType(RefreshIndicator).first).onRefresh();
    await _asentar(t);
    expect(find.byType(SinPortadas), findsNothing);
    expect(find.byType(Image), findsWidgets);
    expect(t.takeException(), isNull);
    await _desmontar(t);
  });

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

  testWidgets('cola y letra', (t) async {
    final s = await _montar(t);
    _sonar(s);
    await _asentar(t);
    await t.tap(find.byType(MiniReproductor));
    await _asentar(t);
    await t.tap(find.byTooltip('Letra'));
    await _foto(t, '15-letra');
    Color color(String l) => t.widget<AnimatedDefaultTextStyle>(
      find.ancestor(of: find.text(l), matching: find.byType(AnimatedDefaultTextStyle)).first).style.color!;
    expect(color('Baja la marea y no decimos nada'), Colors.white);
    // Tocar una linea lleva la cancion a ese momento.
    await t.tap(find.text('Queda un barco en la arena'));
    expect(_ordenes.last, ('posicion', '80000'));
    s.motor.procesar({'t': 'posicion', 'pos': 80000});
    await t.pump(const Duration(milliseconds: 500));
    expect(color('Queda un barco en la arena'), Colors.white);
    await t.tap(find.byTooltip('Cerrar letra'));
    await _asentar(t);
    await t.tap(find.byTooltip('Cola'));
    await _foto(t, '16-cola');
    await t.tap(find.text('Norte').last);
    expect(_ordenes.last, ('saltar', '3'));
    expect(t.takeException(), isNull);
    await _desmontar(t);
  });

  testWidgets('un corte de red conserva la pantalla y se recupera solo', (t) async {
    final s = await _montar(t);
    _sonar(s);
    s.motor.procesar({'t': 'reconectando'});
    await _foto(t, '17-sin-conexion');
    expect(find.textContaining('Sin conexión con Spotify'), findsOneWidget);
    expect(find.text('Iniciar sesión con Spotify'), findsNothing);
    expect(find.byType(MiniReproductor), findsOneWidget);
    expect(s.motor.pista, isNotNull);
    _conectar(s);
    await _asentar(t);
    expect(find.textContaining('Sin conexión con Spotify'), findsNothing);
    await _desmontar(t);
  });

  testWidgets('añadir a la cola va a este movil', (t) async {
    final s = await _montar(t);
    _sonar(s);
    await _asentar(t);
    await t.longPress(find.text('Azoteas').first);
    await _asentar(t);
    await t.tap(find.text('Añadir a la cola'));
    await _asentar(t);
    expect(_peticiones, contains('POST /v1/me/player/queue'));
    expect(find.text('Añadida a la cola'), findsOneWidget);
    await _desmontar(t);
  });

  testWidgets('playlists: crear, añadir, quitar y ordenar', (t) async {
    final s = await _montar(t);
    await t.tap(find.text('Biblioteca'));
    await _asentar(t);
    await t.tap(find.byTooltip('Crear'));
    await _foto(t, '30-crear');
    await t.tap(find.text('Nueva playlist'));
    await _asentar(t);
    await t.enterText(find.byType(TextField), 'Verano');
    await t.tap(find.text('Guardar'));
    await _asentar(t);
    expect(_peticiones, contains('POST /v1/me/playlists'));
    expect(_cuerpo, {'name': 'Verano', 'public': false});
    expect(find.text('Verano'), findsWidgets);

    // La nueva es propia: el menu de una cancion permite quitarla.
    await t.longPress(find.text('Azoteas').first);
    await _foto(t, '31-menu-cancion');
    await t.tap(find.text('Quitar de esta playlist'));
    await _asentar(t);
    expect(_peticiones, contains('DELETE /v1/playlists/nueva/items'));
    expect(_cuerpo, {'tracks': [{'uri': 'spotify:track:t1'}]});
    expect(find.text('Azoteas'), findsNothing);

    await t.longPress(find.text('Norte').first);
    await _asentar(t);
    await t.tap(find.text('Añadir a una playlist'));
    await _foto(t, '32-anadir-a');
    // Solo salen las que se pueden editar.
    expect(find.text('Cocina'), findsNothing);
    await t.tap(find.text('Entrenar').last);
    await _asentar(t);
    expect(_peticiones, contains('POST /v1/playlists/p2/items'));
    expect(_cuerpo, {'uris': ['spotify:track:t3']});

    await t.tap(find.byTooltip('Buscar en la lista'));
    await t.pump();
    await t.enterText(find.byType(TextField), 'kilometro');
    for (var i = 0; i < 12; i++) {
      await _asentar(t);
    }
    await _foto(t, '33-filtro');
    expect(find.text('Kilómetro cero'), findsOneWidget);
    expect(find.text('Norte'), findsNothing);
    await t.tap(find.text('Kilómetro cero'));
    expect(_ordenes.last.$1, 'cargarPistas');
    expect(_ordenes.last.$2, startsWith('0|spotify:track:t5'));
    expect(s.motor.contextoUri, 'spotify:playlist:nueva');
    expect(t.takeException(), isNull);
    await _desmontar(t);
  });

  testWidgets('Últimas primero carga la última página antes de reproducir', (t) async {
    await _montar(t);
    await t.tap(find.text('Biblioteca'));
    await _asentar(t);
    await t.tap(find.text('Para conducir').last);
    await _asentar(t);
    await t.tap(find.byTooltip('Ordenar'));
    await _asentar(t);
    await t.tap(find.text('Últimas primero'));
    for (var i = 0; i < 12 && find.text('Canción 998').evaluate().isEmpty; i++) {
      await _asentar(t);
    }
    expect(find.text('Canción 998'), findsOneWidget);
    await t.tap(find.text('Canción 998'));
    expect(_ordenes.last.$2, startsWith('0|spotify:track:t998'));
    expect(t.takeException(), isNull);
    await _desmontar(t);
  });

  testWidgets('pódcasts: biblioteca, episodios y mandos', (t) async {
    podcastsDePrueba = true;
    addTearDown(() => podcastsDePrueba = null);
    final s = await _montar(t);
    await t.tap(find.text('Biblioteca'));
    await _asentar(t);
    await t.tap(find.text('Pódcasts'));
    await _asentar(t);
    await t.tap(find.text('La hora azul'));
    await _foto(t, '34-podcast');
    expect(find.text('Entrevistas y discos nuevos, cada semana.'), findsOneWidget);
    expect(find.textContaining('45 min'), findsWidgets);
    await t.tap(find.text('Episodio número 1'));
    expect(_ordenes.last, ('cargar', 'spotify:show:s0#spotify:episode:e1'));
    s.motor.procesar({'t': 'pista', 'uri': 'spotify:episode:e1', 'nombre': 'Episodio número 1', 'artistas': 'La hora azul', 'album': '', 'dur': 5400000});
    s.motor.procesar({'t': 'estado', 's': 'paused', 'pos': 60000});
    await _asentar(t);
    await t.tap(find.byType(MiniReproductor));
    await _foto(t, '35-episodio');
    expect(find.text('1:30:00'), findsOneWidget);
    // Sustituyen a anterior y siguiente, que en un episodio saltarían de programa.
    expect(find.byTooltip('Siguiente'), findsNothing);
    expect(find.byTooltip('Anterior'), findsNothing);
    await t.tap(find.byTooltip('Adelantar 30 segundos'));
    expect(_ordenes.last, ('posicion', '90000'));
    await t.tap(find.byTooltip('Atrasar 15 segundos'));
    expect(_ordenes.last, ('posicion', '45000'));
    expect(find.byTooltip('Letra'), findsNothing);
    await _desmontar(t);
  });

  testWidgets('pódcasts: a medias, sin escuchar y velocidad', (t) async {
    podcastsDePrueba = true;
    addTearDown(() => podcastsDePrueba = null);
    final s = await _montar(t);
    final progreso = ProgresoPodcasts();
    s.conProgreso(progreso);
    Track pista(int n) => Track(
      id: 'e$n', uri: 'spotify:episode:e$n', name: 'Episodio número $n', artists: 'La hora azul', album: 'La hora azul',
      artSmall: null, artMedium: null, durationMs: 2700000, isLocal: false,
    );
    progreso.anotar(pista(1), 780000);
    progreso.anotar(pista(2), 0, terminado: true);
    await t.tap(find.text('Biblioteca'));
    await _asentar(t);
    await t.tap(find.text('Pódcasts'));
    await _foto(t, '37-seguir-escuchando');
    expect(find.text('Seguir escuchando'), findsOneWidget);
    expect(find.text('Quedan 32 min'), findsOneWidget);
    await t.tap(find.text('La hora azul').last);
    await _foto(t, '38-podcast-progreso');
    expect(find.textContaining('Quedan 32 min'), findsOneWidget);
    expect(find.textContaining('Escuchado'), findsOneWidget);
    await t.tap(find.text('Sin escuchar'));
    await _asentar(t);
    expect(find.textContaining('Escuchado'), findsNothing);
    expect(find.text('Episodio número 2'), findsNothing);
    await t.longPress(find.text('Episodio número 1'));
    await _foto(t, '39-menu-episodio');
    expect(find.text('Abrir en Spotify'), findsOneWidget);
    await t.tap(find.text('Marcar como escuchado'));
    await _asentar(t);
    expect(progreso.escuchado('spotify:episode:e1'), isTrue);
    await _desmontar(t);
  });

  testWidgets('pasar la musica entre dispositivos', (t) async {
    final s = await _montar(t);
    _sonar(s);
    await _asentar(t);
    await t.tap(find.byType(MiniReproductor));
    await _asentar(t);
    await t.tap(find.byTooltip('Dispositivos'));
    await _foto(t, '36-dispositivos');
    await t.tap(find.text('NeoFy en el PC'));
    await _asentar(t);
    expect(_peticiones, contains('PUT /v1/me/player'));
    expect(_cuerpo, {'device_ids': ['pc'], 'play': true});
    _pcActivo = true;
    s.motor.procesar({'t': 'estado', 's': 'paused', 'pos': 80000});
    s.motor.procesar({'t': 'aqui', 'v': false});
    await _asentar(t);
    await t.tap(find.byTooltip('Cerrar reproductor'));
    await _foto(t, '37-suena-en-otro');
    expect(find.text('Suena en NeoFy en el PC'), findsOneWidget);
    await t.tap(find.text('Escuchar aquí'));
    await _asentar(t);
    expect(_cuerpo, {'device_ids': ['Móvil'], 'play': true});
    s.motor.procesar({'t': 'estado', 's': 'playing', 'pos': 80000});
    await _asentar(t);
    expect(find.textContaining('Suena en'), findsNothing);
    await _desmontar(t);
  });

  testWidgets('temporizador, creditos, artista desde el reproductor y aleatorio inteligente', (t) async {
    final s = await _montar(t);
    _sonar(s);
    await _asentar(t);
    await t.tap(find.byType(MiniReproductor));
    await _asentar(t);
    await t.tap(find.byTooltip('Temporizador de apagado'));
    await _foto(t, '38-temporizador');
    await t.tap(find.text('30 minutos'));
    await _asentar(t);
    expect(_ordenes.last, ('temporizador', '30'));

    s.motor.procesar({'t': 'aleatorio', 'v': true});
    await t.pump();
    await t.tap(find.byTooltip('Aleatorio'));
    for (var i = 0; i < 5; i++) {
      await _asentar(t);
    }
    expect(s.motor.inteligente, isTrue);
    expect(_ordenes.last.$1, 'cargarPistas');
    // Sigue la que suena, por donde iba, y detras la mezcla.
    expect(_ordenes.last.$2, matches(RegExp(r'^0@7\d{4}\|spotify:track:t0,')));
    expect(find.byTooltip('Aleatorio inteligente'), findsOneWidget);

    await t.tap(find.byTooltip('Más opciones'));
    await _asentar(t);
    await t.tap(find.text('Créditos'));
    await _foto(t, '39-creditos');
    expect(find.text('Nora Vidal, Leo Sanz'), findsOneWidget);
    expect(find.text('Composición'), findsOneWidget);
    await t.tapAt(const Offset(20, 20));
    await _asentar(t);
    await t.tap(find.byTooltip('Más opciones'));
    await _asentar(t);
    await t.tap(find.text('Compartir'));
    await _asentar(t);
    expect(_ordenes.last, ('compartir', 'https://open.spotify.com/track/t0'));
    await t.tap(find.byTooltip('Más opciones'));
    await _asentar(t);
    await t.tap(find.text('Ir al artista'));
    await _foto(t, '40-artista');
    expect(find.byType(Reproductor), findsNothing);
    expect(find.text('Populares'), findsOneWidget);
    await _desmontar(t);
  });

  testWidgets('ajustes: idioma, calidad, transiciones y aspecto', (t) async {
    final s = await _montar(t);
    await t.tap(find.byTooltip('Ajustes'));
    await _asentar(t);
    Future<void> elegir(String fila, String opcion) async {
      await t.scrollUntilVisible(find.text(fila), 120, scrollable: find.byType(Scrollable).last);
      await t.tap(find.text(fila));
      await _asentar(t);
      if (fila == 'Transiciones') expect(find.text('AutoMix'), findsNothing);
      await t.tap(find.text(opcion).last);
      // Escribe varios archivos de verdad, uno detras de otro.
      for (var i = 0; i < 3; i++) {
        await _asentar(t);
      }
    }

    await elegir('Calidad del audio', 'Alta · 320 kbit/s');
    expect(_ordenes.last, ('rehacer', ''));
    expect(jsonDecode(File('$_dir/motor.json').readAsStringSync()), {'bitrate': 320, 'cacheMb': 256});
    await elegir('Transiciones', 'Crossfade');
    expect(File('$_dir/transiciones').readAsStringSync(), 'crossfade 5\n');
    expect(find.byType(Slider), findsOneWidget);
    await _foto(t, '41-ajustes-audio');
    await t.runAsync(() => s.ajustes.fijarAspecto(clasico: true, acento: '#3D91F4'));
    await t.drag(find.byType(ListView).last, const Offset(0, 900));
    await _asentar(t);
    await elegir('Idioma', 'English');
    // Cambia al momento y sin salir de Ajustes.
    expect(find.text('Audio quality'), findsOneWidget);
    await t.drag(find.byType(ListView).last, const Offset(0, 900));
    await _foto(t, '42-ajustes-ingles');
    expect(find.text('Settings'), findsOneWidget);
    final otra = (await t.runAsync(() => Ajustes.abrir(_dir, CanalActualizacion.preview)))!;
    expect((otra.calidad, otra.transicion, otra.idiomaElegido), (320, 'crossfade', 'en'));
    aspecto.value = (clasico: false, acento: '');
    await _desmontar(t);
  });

  testWidgets('busquedas recientes y biblioteca fijada', (t) async {
    final s = await _montar(t);
    await t.tap(find.text('Buscar'));
    await _asentar(t);
    await t.enterText(find.byType(TextField), 'marea');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await _asentar(t);
    await _foto(t, '43-buscar-todo');
    await t.tap(find.byTooltip('Borrar'));
    await _foto(t, '44-recientes');
    expect(find.text('Búsquedas recientes'), findsOneWidget);
    await t.tap(find.byTooltip('Quitar'));
    await _asentar(t);
    expect(find.text('Búsquedas recientes'), findsNothing);
    await t.runAsync(() => s.ajustes.alternarFijado('spotify:playlist:p4'));
    await t.tap(find.text('Biblioteca'));
    await _foto(t, '45-fijada');
    expect(t.getTopLeft(find.text('Viernes')).dy, lessThan(t.getTopLeft(find.text('Para conducir')).dy));
    await _desmontar(t);
  });

  testWidgets('una cuenta sin Premium lo dice', (t) async {
    final s = await _montar(t);
    s.motor.procesar({'t': 'cuenta', 'tipo': 'free'});
    await _foto(t, '46-free');
    expect(find.textContaining('no es Premium'), findsOneWidget);
    await _desmontar(t);
  });

  for (final brillo in [ThemeMode.dark, ThemeMode.light]) {
    testWidgets('accesibilidad: ${brillo.name}', (t) async {
      final manejador = t.ensureSemantics();
      final s = await _montar(t);
      modoRendimiento.value = true; // colores fijos: el contraste no depende de la portada
      await t.runAsync(() => s.ajustes.fijarBrillo(brillo));
      _sonar(s);
      Future<void> revisar(String pantalla) async {
        await _asentar(t);
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline), reason: pantalla);
        await expectLater(t, meetsGuideline(androidTapTargetGuideline), reason: pantalla);
        await _comprobarContraste(t, pantalla);
      }

      await revisar('inicio');
      await t.tap(find.text('Biblioteca'));
      await revisar('biblioteca');
      await t.tap(find.text('Canciones que te gustan').last);
      await revisar('lista');
      await t.tap(find.byType(MiniReproductor));
      await revisar('reproductor');
      await _desmontar(t);
      manejador.dispose();
    });
  }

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
    await _asentar(t);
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
