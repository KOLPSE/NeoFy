import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:desktop_webview_window/src/cookie.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neofy/core/acceso_youtube.dart';
import 'package:neofy/core/analisis_reproductor.dart';
import 'package:neofy/core/audio_con_sesion.dart';
import 'package:neofy/core/audio_stream_resolver.dart';
import 'package:neofy/core/precarga_pistas.dart';
import 'package:neofy/core/sesion_youtube.dart';

class _Almacen implements AlmacenSeguro {
  final Map<String, String> datos = {};
  bool falla = false;
  int lecturasFallidas = 0;

  @override
  Future<String?> leer(String clave) async {
    if (lecturasFallidas > 0) {
      lecturasFallidas--;
      throw const FileSystemException('llavero bloqueado');
    }
    return datos[clave];
  }

  @override
  Future<void> guardar(String clave, String valor) async {
    if (falla) throw const FileSystemException('llavero bloqueado');
    datos[clave] = valor;
  }

  @override
  Future<void> borrar(String clave) async => datos.remove(clave);
}

WebviewCookie _cookie(String nombre, {String dominio = '.youtube.com'}) =>
    WebviewCookie(
      // El plugin de Windows deja el nulo final de la cadena C.
      name: '$nombre\u0000',
      value: 'v-$nombre\u0000',
      domain: '$dominio\u0000',
      path: '/\u0000',
      expires: DateTime.now().add(const Duration(days: 300)),
      secure: true,
      httpOnly: true,
      sessionOnly: false,
    );

class _Ventana extends Fake implements Webview {
  _Ventana(this.cookies, {this.host = 'www.youtube.com'});

  List<WebviewCookie> cookies;
  String host;
  final List<String> rutas = [];
  final Completer<void> cierre = Completer();

  @override
  Future<void> get onClose => cierre.future;
  @override
  void launch(String url, {bool triggerOnUrlRequestEvent = true}) => rutas.add(url);
  @override
  Future<List<WebviewCookie>> getAllCookies() async => cookies;
  @override
  Future<String?> evaluateJavaScript(String javaScript) async => jsonEncode(jsonEncode({
        'host': host,
        'visitorData': 'visitante',
        'datasyncId': '||usuario',
        'indice': '1',
      }));
  @override
  void close() {
    if (!cierre.isCompleted) cierre.complete();
  }
}

final _completas = [
  _cookie('LOGIN_INFO'),
  _cookie('SAPISID'),
  _cookie('__Secure-3PAPISID'),
  _cookie('OTRA', dominio: '.google.com'),
];

void main() {
  late Directory tmp;
  late _Almacen almacen;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('neofy_sesion_yt_');
    almacen = _Almacen();
  });
  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  SesionYouTube crear(_Ventana ventana, {void Function(CreateConfiguration)? al}) =>
      SesionYouTube(
        almacen: almacen,
        perfil: Directory('${tmp.path}/perfil'),
        crearVentana: (c) async {
          al?.call(c);
          return ventana;
        },
      );

  group('sesión de YouTube', () {
    test('se inicia una vez y sigue ahí al volver a abrir NeoFy', () async {
      final ventana = _Ventana(_completas);
      final sesion = crear(ventana);
      await sesion.iniciar();
      expect(sesion.activa, isTrue);
      expect(Uri.parse(ventana.rutas.single).host, 'accounts.google.com');
      expect(ventana.cierre.isCompleted, isTrue);

      // Otro arranque: solo queda lo guardado y no se abre ninguna ventana.
      var ventanas = 0;
      final otra = crear(_Ventana(const []), al: (_) => ventanas++);
      expect(otra.activa, isFalse);
      await otra.cargar();
      expect(otra.activa, isTrue);
      expect(ventanas, 0);
      expect(otra.visitorData, 'visitante');
      expect(otra.comoNetscape(), contains('LOGIN_INFO\tv-LOGIN_INFO'));
      expect(otra.comoNetscape(), isNot(contains('\u0000')));
      expect(otra.comoNetscape(), isNot(contains('google.com')));

      await otra.cerrar();
      expect(almacen.datos, isEmpty);
      final tercera = crear(_Ventana(const []));
      await tercera.cargar();
      expect(tercera.activa, isFalse);
    });

    test('si el llavero aún no responde, se vuelve a leer', () async {
      await crear(_Ventana(_completas)).iniciar();
      almacen.lecturasFallidas = 1;
      final sesion = crear(_Ventana(const []));
      await sesion.cargar();
      expect(sesion.activa, isFalse);
      await Future<void>.delayed(Duration.zero);
      await sesion.cargar();
      expect(sesion.activa, isTrue);
    });

    test('recupera la que dejó la 1.7.3.132 sin enseñar ventana', () async {
      Directory('${tmp.path}/perfil').createSync();
      final sesion = crear(
        _Ventana(_completas),
        al: (c) => expect(c.openHidden, isTrue),
      );
      await sesion.cargar();
      expect(sesion.activa, isTrue);
      expect(almacen.datos, isNotEmpty);
    });

    test('espera a volver a YouTube y avisa si se cierra antes', () async {
      final ventana = _Ventana(_completas, host: 'accounts.google.com');
      final sesion = crear(ventana);
      final inicio = sesion.iniciar();
      unawaited(Future.delayed(const Duration(milliseconds: 1000), ventana.close));
      await expectLater(inicio, throwsA(isA<SesionYouTubeException>()));
      expect(sesion.activa, isFalse);
    });

    test('si no se puede guardar vale hasta cerrar la app y se dice', () async {
      almacen.falla = true;
      final sesion = crear(_Ventana(_completas));
      await expectLater(sesion.iniciar(), throwsA(isA<SesionYouTubeException>()));
      expect(sesion.activa, isTrue);
    });

    test('firma las peticiones con la cuenta elegida', () async {
      final sesion = crear(_Ventana(_completas));
      await sesion.iniciar();
      final cabeceras = sesion.cabeceras(segundos: 1000);
      expect(cabeceras['Cookie'], contains('SAPISID=v-SAPISID'));
      expect(cabeceras['X-Goog-AuthUser'], '1');
      expect(
        cabeceras['Authorization'],
        matches(RegExp(r'^SAPISIDHASH 1000_[0-9a-f]{40}_u SAPISID3PHASH 1000_')),
      );
    });
  });

  test('completa el visitante que faltaba y lo guarda', () async {
    final sesion = crear(_Ventana(_completas));
    Directory('${tmp.path}/perfil').createSync();
    await sesion.cargar();
    expect(sesion.visitorData, isNull);
    var peticiones = 0;
    final cliente = MockClient((r) async {
      peticiones++;
      expect(r.headers['Cookie'], contains('LOGIN_INFO'));
      return http.Response(
        r'ytcfg.set({"LOGGED_IN":true,"VISITOR_DATA":"Cgt\u003dabc","DATASYNC_ID":"u||","SESSION_INDEX":"2"});',
        200,
      );
    });
    final juntas = await Future.wait([
      sesion.visitante(cliente),
      sesion.visitante(cliente),
    ]);
    expect(juntas, ['Cgt=abc', 'Cgt=abc']);
    expect(peticiones, 1);
    expect(sesion.indice, '2');
    final otra = crear(_Ventana(const []));
    await otra.cargar();
    expect(otra.visitorData, 'Cgt=abc');
  });

  test('la vía inmediata usa el visitante de la cuenta y evita la lenta', () async {
    final clientes = <String>[];
    var lentas = 0;
    var acepta = true;
    var ahora = DateTime(2026);
    final resolver = AudioStreamResolver(
      enableYtDlpFallback: false,
      clock: () => ahora,
      visitanteDeSesion: () async => 'de-la-cuenta',
      playerPostFn: (id, cliente, body, _, _) async {
        final visitante = body['context']['client']['visitorData'];
        clientes.add('$cliente:$visitante');
        if (!acepta || visitante != 'de-la-cuenta') {
          return {
            'playabilityStatus': {
              'status': 'LOGIN_REQUIRED',
              'reason': 'Sign in to confirm you’re not a bot',
            },
          };
        }
        return {
          'playabilityStatus': {'status': 'OK'},
          'streamingData': {
            'adaptiveFormats': [
              {'mimeType': 'audio/mp4', 'bitrate': 1, 'url': 'https://r/$id'},
            ],
          },
        };
      },
      conSesion: (id, {excluir = const {}}) async {
        lentas++;
        return ResolvedAudioStream(
          videoId: id,
          url: 'https://lenta/$id',
          mimeType: 'audio/mp4',
          bitrate: 1,
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
          userAgent: '',
          clientName: 'TV',
        );
      },
    );
    addTearDown(resolver.dispose);
    expect((await resolver.resolve('a'))!.url, 'https://r/a');
    expect(clientes, ['VISIONOS:de-la-cuenta']);
    expect(lentas, 0);
    expect(resolver.viaLenta, isFalse);

    // Si YouTube la rechaza varias veces seguidas, se deja un rato de probar.
    acepta = false;
    for (final id in ['b', 'c', 'd']) {
      expect((await resolver.resolve(id))!.url, 'https://lenta/$id');
    }
    expect(resolver.viaLenta, isTrue);
    clientes.clear();
    await resolver.resolve('e');
    expect(clientes, isEmpty);

    acepta = true;
    ahora = ahora.add(const Duration(minutes: 11));
    expect((await resolver.resolve('f'))!.url, 'https://r/f');
    expect(resolver.viaLenta, isFalse);
  });

  test('en el canal principal no se pide a nombre de otro canal', () async {
    Future<Map<String, String>> con(String datasync) async {
      final sesion = crear(_Ventana(_completas));
      Directory('${tmp.path}/perfil').createSync();
      almacen.datos.clear();
      await sesion.cargar();
      await sesion.visitante(MockClient((_) async => http.Response(
            '{"LOGGED_IN":true,"VISITOR_DATA":"v","DATASYNC_ID":"$datasync"}',
            200,
          )));
      return {...sesion.cabeceras(), 'canal': '${sesion.canalDelegado}'};
    }

    final principal = await con('usuario||');
    expect(principal['canal'], 'null');
    expect(principal, isNot(contains('X-Goog-PageId')));
    expect(principal['Authorization'], contains('_u'));
    final marca = await con('canal||usuario');
    expect(marca['X-Goog-PageId'], 'canal');
  });

  test('recuerda lo preparado al reabrir y comparte la espera', () async {
    final archivo = File('${tmp.path}/dir.json');
    final expira = DateTime.now().add(const Duration(hours: 6));
    final pedidas = <String>[];
    final paso = Completer<void>();
    final iniciada = Completer<void>();
    AudioStreamResolver nuevo() => AudioStreamResolver(
          enableYtDlpFallback: false,
          archivoCache: () => archivo,
          playerPostFn: (_, _, _, _, _) async => fail('no hace falta'),
          conSesion: (id, {excluir = const {}}) async {
            pedidas.add('$id$excluir');
            if (!iniciada.isCompleted) iniciada.complete();
            await paso.future;
            final url = 'https://r/$id?expire=${expira.millisecondsSinceEpoch ~/ 1000}';
            return ResolvedAudioStream(
              videoId: id,
              url: url,
              mimeType: 'audio/mp4',
              bitrate: 1,
              expiresAt: AudioStreamResolver.caducidadDe(url),
              userAgent: 'ua',
              clientName: 'TV',
            );
          },
        );
    final uno = nuevo();
    final preparando = uno.preparar('a', ligera: true);
    await iniciada.future;
    final clic = uno.resolve('a');
    paso.complete();
    await preparando;
    expect((await clic)!.url, startsWith('https://r/a'));
    expect(pedidas, ['a{YTDLP}']);
    await uno.guardarPendientes();

    final dos = nuevo();
    final audio = await dos.resolve('a');
    expect(pedidas, hasLength(1));
    expect(audio!.expiresAt.difference(DateTime.now()).inHours, 5);
    final guardando = dos.guardarPendientes();
    dos.invalidate('a');
    await Future.wait([guardando, dos.guardarPendientes()]);
    expect(jsonDecode(await archivo.readAsString()), isEmpty);
    uno.dispose();
    dos.dispose();
  });

  test('la precarga atiende antes lo último pedido y no se acumula', () async {
    final hechas = <String>[];
    final paso = Completer<void>();
    final cola = ColaDePrecarga(simultaneas: 1, maximo: 3);
    Future<void> Function() tarea(String id) => () async {
          hechas.add(id);
          if (id == '0') await paso.future;
          if (id == '5') throw StateError('una precarga fallida no molesta');
        };
    for (var i = 0; i <= 5; i++) {
      cola.pedir('$i', tarea('$i'));
    }
    paso.complete();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(hechas, ['0', '5', '4', '3']);
  });

  test('el registro de tiempos escribe en orden', () async {
    final f = File('${tmp.path}/r.log');
    RegistroDeArranque(f)
      ..anotar('uno')
      ..anotar('dos');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(f.readAsLinesSync().map((l) => l.split(' ').last), ['uno', 'dos']);
  });

  group('audio con sesión', () {
    late File analisis;
    late List<String> programas;
    late SesionYouTube sesion;

    setUp(() async {
      analisis = File('${tmp.path}/${AnalisisReproductor.nombreIncluido}')
        ..writeAsStringSync('// 0123abcd-20800\n');
      programas = [];
      sesion = crear(_Ventana(_completas));
      await sesion.iniciar();
    });

    AudioConSesion motor({
      required http.Client cliente,
      ProcessResult Function(List<String> args)? ytDlp,
    }) =>
        AudioConSesion(
          sesion: sesion,
          visitorData: () async => 'v',
          cliente: cliente,
          carpeta: Directory('${tmp.path}/retos'),
          buscar: (n) => n == AnalisisReproductor.nombreIncluido
              ? analisis
              : n.endsWith('.js')
                  ? null
                  : File('${tmp.path}/$n'),
          ejecutar: (programa, args, _) async {
            final nombre = programa.split(RegExp(r'[/\\]')).last.split('.').first;
            programas.add(nombre);
            if (nombre == 'yt-dlp') return ytDlp!(args);
            final retos = (jsonDecode(args.last) as List).cast<Map>();
            return ProcessResult(
              1,
              0,
              jsonEncode({
                'responses': [
                  for (final r in retos)
                    {
                      'data': {
                        for (final c in r['challenges'] as List) c: 'ok-$c',
                      },
                    },
                ],
              }),
              '',
            );
          },
        );

    http.Response player(Object formatos) => http.Response(
          jsonEncode({
            'playabilityStatus': {'status': 'OK'},
            'streamingData': {'adaptiveFormats': formatos},
          }),
          200,
        );

    test('la vía rápida resuelve reto y firma sin lanzar yt-dlp', () async {
      http.Request? peticion;
      var intentos = 0;
      final audio = await motor(
        cliente: MockClient((r) async {
          if (r.url.host == 'r.googlevideo.com') {
            // Los primeros segundos YouTube aún no deja descargar.
            return http.Response('', ++intentos < 3 ? 403 : 206);
          }
          if (r.url.path != '/youtubei/v1/player') return http.Response('', 404);
          peticion = r;
          return player([
            {
              'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
              'bitrate': 130000,
              'signatureCipher': Uri(queryParameters: {
                's': 'FIRMA==',
                'sp': 'sig',
                'url': 'https://r.googlevideo.com/videoplayback?itag=140&n=RETO',
              }).query,
            },
          ]);
        }),
      ).resolver('vid');
      final url = Uri.parse(audio!.url);
      expect(url.queryParameters, {'itag': '140', 'n': 'ok-RETO', 'sig': 'ok-FIRMA=='});
      expect(audio.clientName, AudioConSesion.clienteRapido);
      expect(programas, ['qjs']);
      expect(intentos, 3);
      expect(peticion!.headers['Authorization'], startsWith('SAPISIDHASH'));
      final cuerpo = jsonDecode(peticion!.body) as Map;
      expect(cuerpo['context']['client']['visitorData'], 'visitante');
      expect(
        cuerpo['playbackContext']['contentPlaybackContext']['signatureTimestamp'],
        20800,
      );
    });

    test('si no puede, usa yt-dlp y borra el archivo de cookies', () async {
      late File cookies;
      final audio = await motor(
        cliente: MockClient((_) async => http.Response('', 500)),
        ytDlp: (args) {
          cookies = File(args[args.indexOf('--cookies') + 1]);
          expect(cookies.readAsStringSync(), contains('LOGIN_INFO'));
          return ProcessResult(
            1,
            0,
            '${jsonEncode({
                  'url': 'https://r.googlevideo.com/a',
                  'abr': 129.5,
                  'duration': 200.5,
                  'http_headers': {'User-Agent': 'UA'},
                })}\n',
            '',
          );
        },
      ).resolver('vid');
      expect(audio!.clientName, AudioConSesion.clienteYtDlp);
      expect(audio.durationMs, 200500);
      expect(audio.userAgent, 'UA');
      expect(cookies.existsSync(), isFalse);
      expect(cookies.parent.existsSync(), isFalse);
    });

    test('solo pide iniciar sesión si YouTube confirma que ha caducado', () async {
      AudioConSesion con(String portada) => motor(
            cliente: MockClient((r) async => r.url.path == '/'
                ? http.Response(portada, portada.isEmpty ? 500 : 200)
                : http.Response('', 500)),
            ytDlp: (_) => ProcessResult(
                1, 1, '', 'ERROR: Sign in to confirm you’re not a bot'),
          );
      await expectLater(
        con('{"LOGGED_IN":false}').resolver('vid'),
        throwsA(AccesoYouTube.sesionCaducada),
      );
      expect(await con('').resolver('vid'), isNull);
      expect(await con('{"LOGGED_IN":true}').resolver('vid'), isNull);
    });

    test('guarda las cookies que YouTube renueva', () async {
      await motor(
        cliente: MockClient((r) async => r.url.path == '/youtubei/v1/player'
            ? http.Response('{}', 200, headers: {
                'set-cookie':
                    '__Secure-3PAPISID=nueva; Domain=.youtube.com; Path=/; Secure; Expires=Wed, 01 Jan 2098 00:00:00 GMT,'
                    'LOGIN_INFO=EXPIRED; Domain=.youtube.com; Path=/; Expires=Thu, 01 Jan 1970 00:00:00 GMT,'
                    'AJENA=x; Domain=.google.com; Path=/',
              }, request: r)
            : http.Response('', 500)),
        ytDlp: (args) {
          final f = File(args[args.indexOf('--cookies') + 1]);
          f.writeAsStringSync(
            f.readAsStringSync().replaceFirst('v-SAPISID', 'de-yt-dlp'),
          );
          return ProcessResult(1, 1, '', 'ERROR: Video unavailable');
        },
      ).resolver('vid');
      final otra = crear(_Ventana(const []));
      await otra.cargar();
      final cookies = otra.cabeceras()['Cookie'];
      expect(cookies, contains('__Secure-3PAPISID=nueva'));
      expect(cookies, contains('SAPISID=de-yt-dlp'));
      expect(cookies, contains('LOGIN_INFO=v-LOGIN_INFO'));
      expect(cookies, isNot(contains('AJENA')));
    });

    test('el resolvedor usa la sesión ante el aviso y deja de insistir', () async {
      var anonimas = 0;
      final conSesion = <String>[];
      final resolver = AudioStreamResolver(
        enableYtDlpFallback: false,
        playerPostFn: (_, _, _, _, _) async {
          anonimas++;
          return {
            'playabilityStatus': {
              'status': 'LOGIN_REQUIRED',
              'reason': 'Sign in to confirm you’re not a bot',
            },
          };
        },
        conSesion: (id, {excluir = const {}}) async {
          conSesion.add('$id$excluir');
          return id == 'sin'
              ? null
              : ResolvedAudioStream(
                  videoId: id,
                  url: 'https://r/$id',
                  mimeType: 'audio/mp4',
                  bitrate: 1,
                  expiresAt: DateTime.now().add(const Duration(hours: 1)),
                  userAgent: '',
                  clientName: 'TV',
                );
        },
      );
      addTearDown(resolver.dispose);
      expect((await resolver.resolve('a'))!.url, 'https://r/a');
      expect((await resolver.resolve('b'))!.url, 'https://r/b');
      expect(anonimas, 1);
      await resolver.resolve('b', forceRefresh: true, excluirClientes: {'TV'});
      expect(conSesion, ['a{}', 'b{}', 'b{TV}']);
      await expectLater(
        resolver.resolve('sin'),
        throwsA(AccesoYouTube.verificacion),
      );
    });

    test('con la sesión en regla no vuelve a pedir que se inicie', () async {
      var valida = true;
      final resolver = AudioStreamResolver(
        enableYtDlpFallback: false,
        playerPostFn: (_, _, _, _, _) async => {
          'playabilityStatus': {
            'status': 'LOGIN_REQUIRED',
            'reason': 'Sign in to confirm you’re not a bot',
          },
        },
        conSesion: (_, {excluir = const {}}) async => null,
        sesionValida: () async => valida,
      );
      addTearDown(resolver.dispose);
      expect(await resolver.resolve('a'), isNull);
      valida = false;
      await expectLater(
        resolver.resolve('a'),
        throwsA(AccesoYouTube.verificacion),
      );
    });
  });
}
