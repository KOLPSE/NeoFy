import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/followed_playlists_store.dart';
import 'package:neofy/core/liked_store.dart';
import 'package:neofy/core/models.dart';
import 'package:neofy/core/spotify_api.dart';
import 'package:neofy/core/tema_store.dart';
import 'package:neofy/core/traductor.dart';
import 'package:neofy/ui/botones_transporte.dart';
import 'package:neofy/ui/cabecera_coleccion.dart';
import 'package:neofy/ui/corazon_animado.dart';
import 'package:neofy/ui/fila_biblioteca_spotify.dart';
import 'package:neofy/ui/like_button.dart';
import 'package:neofy/ui/playlist_follow_button.dart';
import 'package:neofy/ui/track_tile.dart';

/// Piezas de la cabecera, la barra de acciones y la tabla de pistas del tema
/// Experimental, probadas sueltas (las pantallas completas ya las cubre
/// `experimental_ui_test.dart`). Aquí no hay fuentes reales: los tamaños que
/// se miden son de cajas, no de texto.

class _ConfigExperimental extends AppConfig {
  _ConfigExperimental({String? tema}) : super(tema: tema ?? kIdTemaExperimental);

  @override
  Future<void> save() async {}
}

class _AuthFalsa extends SpotifyAuth {
  _AuthFalsa() : super(AppConfig());

  @override
  bool hasScope(String scope) => true;
}

class _ApiFalsa extends SpotifyApi {
  _ApiFalsa() : super(_AuthFalsa());
}

class _ApiGuardados extends SpotifyApi {
  _ApiGuardados(super.auth, {this.guardadaAlInicio = false});

  final bool guardadaAlInicio;
  final List<String> llamadas = [];

  @override
  Future<List<bool>> savedContains(List<String> uris) async =>
      [for (final _ in uris) guardadaAlInicio];

  @override
  Future<void> saveTracks(List<String> uris) async =>
      llamadas.add('save ${uris.join(",")}');

  @override
  Future<void> removeSavedTracks(List<String> uris) async =>
      llamadas.add('remove ${uris.join(",")}');
}

const _pista = Track(
  id: 't1',
  uri: 'spotify:track:t1',
  name: 'Una canción',
  artists: 'Un artista',
  album: 'Un álbum',
  artSmall: null,
  artMedium: null,
  durationMs: 185000,
  isLocal: false,
);

const _playlist = Playlist(
  id: 'pl1',
  uri: 'spotify:playlist:pl1',
  name: 'Mi playlist',
  owner: 'Marta',
  ownerId: 'marta',
  art: null,
  trackCount: 42,
);

ThemeData _temaExperimental() => TemaStore(_ConfigExperimental()).themeDataOscuro;

/// El hijo recibe como máximo [ancho] (el lienzo de pruebas mide 800), pero
/// puede quedarse más estrecho, como en la app real.
Widget _app(Widget hijo, {double ancho = 800, ThemeData? tema}) => MaterialApp(
      theme: tema ?? _temaExperimental(),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: ancho),
            child: hijo,
          ),
        ),
      ),
    );

Future<void> _pasarRaton(WidgetTester tester, Finder objetivo) async {
  final raton = await tester.createGesture(kind: PointerDeviceKind.mouse);
  addTearDown(raton.removePointer);
  await raton.addPointer(location: Offset.zero);
  await raton.moveTo(tester.getCenter(objetivo));
  await tester.pump();
}

void main() {
  group('duracionLargaDeColeccion', () {
    test('minutos, horas exactas y horas con minutos', () {
      expect(duracionLargaDeColeccion(0), '1 min');
      expect(duracionLargaDeColeccion(42 * 60000), '42 min');
      expect(duracionLargaDeColeccion(59 * 60000 + 31000), '1 h');
      expect(duracionLargaDeColeccion(2 * 3600000), '2 h');
      expect(duracionLargaDeColeccion(2 * 3600000 + 45 * 60000), '2 h 45 min');
    });
  });

  group('TituloAjustableColeccion', () {
    double tamanoDe(WidgetTester tester, String texto) =>
        tester.widget<Text>(find.text(texto)).style!.fontSize!;

    testWidgets('un título corto sale a 96 px y en negrita máxima', (t) async {
      await t.pumpWidget(
        _app(const TituloAjustableColeccion(texto: 'Neo', color: Colors.white)),
      );
      final estilo = t.widget<Text>(find.text('Neo')).style!;
      expect(estilo.fontSize, 96);
      expect(estilo.fontWeight, FontWeight.w900);
      expect(estilo.letterSpacing, lessThan(0));
    });

    testWidgets('un título largo baja de tamaño hasta caber en una línea', (
      t,
    ) async {
      // Las pruebas pintan con la fuente Ahem (1 em por letra): 12 letras
      // caben a 56 px en 700 px, pero no a 64.
      const largo = 'Doce letras!';
      await t.pumpWidget(
        _app(
          const TituloAjustableColeccion(texto: largo, color: Colors.white),
          ancho: 700,
        ),
      );
      final texto = t.widget<Text>(find.text(largo));
      expect(texto.style!.fontSize, lessThan(96));
      expect(texto.style!.fontSize, greaterThan(32));
      expect(texto.maxLines, 1);
      expect(t.getSize(find.text(largo)).width, lessThanOrEqualTo(700));
    });

    testWidgets('en el tamaño mínimo pasa a dos líneas con puntos suspensivos', (
      t,
    ) async {
      final enorme = List.filled(40, 'palabra').join(' ');
      await t.pumpWidget(
        _app(
          TituloAjustableColeccion(texto: enorme, color: Colors.white),
          ancho: 320,
        ),
      );
      final texto = t.widget<Text>(find.text(enorme));
      expect(texto.style!.fontSize, TituloAjustableColeccion.tamanosAnchos.last);
      expect(texto.maxLines, 2);
      expect(texto.overflow, TextOverflow.ellipsis);
      expect(t.takeException(), isNull);
    });

    testWidgets('con la lista compacta empieza en 48 px', (t) async {
      await t.pumpWidget(
        _app(
          const TituloAjustableColeccion(
            texto: 'Neo',
            color: Colors.white,
            tamanos: TituloAjustableColeccion.tamanosCompactos,
          ),
        ),
      );
      expect(tamanoDe(t, 'Neo'), 48);
    });
  });

  group('LineaMetaColeccion', () {
    testWidgets('avatar con la inicial, nombre en negrita y datos tras viñeta', (
      t,
    ) async {
      await t.pumpWidget(
        _app(
          const LineaMetaColeccion(
            nombre: 'marta',
            partes: ['2024', '12 canciones, 42 min'],
          ),
        ),
      );
      expect(find.text('M'), findsOneWidget);
      final nombre = t.widget<Text>(find.text('marta'));
      expect(nombre.style!.fontWeight, FontWeight.w700);
      expect(find.text(' • 2024 • 12 canciones, 42 min'), findsOneWidget);
    });

    testWidgets('sin nombre solo salen los datos y no hay avatar', (t) async {
      await t.pumpWidget(
        _app(const LineaMetaColeccion(nombre: '', partes: ['12 canciones'])),
      );
      expect(find.text('12 canciones'), findsOneWidget);
      expect(find.byType(CircleAvatar), findsNothing);
    });

    testWidgets('un nombre pulsable sustituye al texto sin perder la inicial', (
      t,
    ) async {
      await t.pumpWidget(
        _app(
          const LineaMetaColeccion(
            nombre: 'Banda Nova',
            nombreWidget: Text('Banda Nova (enlace)'),
            partes: ['2020'],
          ),
        ),
      );
      expect(find.text('B'), findsOneWidget);
      expect(find.text('Banda Nova (enlace)'), findsOneWidget);
      expect(find.text('Banda Nova'), findsNothing);
    });

    testWidgets('en 360 px de ancho recorta en vez de desbordar', (t) async {
      await t.pumpWidget(
        _app(
          const LineaMetaColeccion(
            nombre: 'Una persona con un nombre muy largo de verdad',
            partes: ['2024', '1234 canciones, 90 h 20 min'],
          ),
          ancho: 360,
        ),
      );
      expect(t.takeException(), isNull);
    });
  });

  group('BotonAccionColeccion', () {
    testWidgets('mide 48×48, es gris en reposo y blanco con el ratón encima', (
      t,
    ) async {
      await t.pumpWidget(
        _app(
          BotonAccionColeccion(
            icono: Icons.shuffle_rounded,
            tooltip: 'Reproducción aleatoria',
            onPressed: () {},
          ),
        ),
      );
      final boton = find.byType(IconButton);
      expect(t.getSize(boton), const Size(48, 48));
      final colores = Theme.of(t.element(boton)).colorScheme;
      Color colorIcono() {
        final icono = find.byIcon(Icons.shuffle_rounded);
        return t.widget<Icon>(icono).color ??
            IconTheme.of(t.element(icono)).color!;
      }

      expect(colorIcono(), colores.onSurfaceVariant);
      await _pasarRaton(t, boton);
      await t.pumpAndSettle();
      expect(colorIcono(), colores.onSurface);
    });

    testWidgets('activo se pinta con el color primario', (t) async {
      await t.pumpWidget(
        _app(
          BotonAccionColeccion(
            icono: Icons.check_circle_rounded,
            tooltip: 'Quitar de mis playlists',
            activo: true,
            onPressed: () {},
          ),
        ),
      );
      final colores = Theme.of(t.element(find.byType(IconButton))).colorScheme;
      final icono = t.widget<Icon>(find.byIcon(Icons.check_circle_rounded));
      final color = icono.color ??
          IconTheme.of(t.element(find.byIcon(Icons.check_circle_rounded)))
              .color;
      expect(color, colores.primary);
    });

    testWidgets('pulsarlo llama a onPressed y el tooltip está en español', (
      t,
    ) async {
      var pulsado = 0;
      await t.pumpWidget(
        _app(
          BotonAccionColeccion(
            icono: Icons.shuffle_rounded,
            tooltip: 'Reproducción aleatoria',
            onPressed: () => pulsado++,
          ),
        ),
      );
      await t.tap(find.byType(IconButton));
      expect(pulsado, 1);
      expect(find.byTooltip('Reproducción aleatoria'), findsOneWidget);
    });
  });

  group('BarraAccionesColeccionSticky', () {
    Future<ScrollController> montar(
      WidgetTester t, {
      bool? fijaArriba,
      VoidCallback? onShuffle,
    }) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await t.pumpWidget(
        _app(
          BarraAccionesColeccionSticky(
            scroll: scroll,
            tituloCompacto: 'Mi playlist',
            fijaArriba: fijaArriba,
            onPlay: () {},
            onShuffle: onShuffle ?? () {},
          ),
        ),
      );
      return scroll;
    }

    testWidgets('abierta: 72 px de alto con play de 56 y aleatorio', (t) async {
      await montar(t, fijaArriba: false);
      expect(BarraAccionesColeccionSticky.altura, 72);
      final play = find.ancestor(
        of: find.byIcon(Icons.play_arrow_rounded),
        matching: find.byType(InkWell),
      );
      expect(t.getSize(play), const Size(56, 56));
      expect(t.widget<Icon>(find.byIcon(Icons.play_arrow_rounded)).size, 32);
      expect(find.byIcon(Icons.shuffle_rounded), findsOneWidget);
      expect(find.text('Mi playlist'), findsNothing);
    });

    testWidgets('fija arriba: play de 40, título a la vista y sin aleatorio', (
      t,
    ) async {
      await montar(t, fijaArriba: true);
      expect(find.text('Mi playlist'), findsOneWidget);
      expect(find.byIcon(Icons.shuffle_rounded), findsNothing);
      final play = find.ancestor(
        of: find.byIcon(Icons.play_arrow_rounded),
        matching: find.byType(InkWell),
      );
      expect(t.getSize(play), const Size(40, 40));
      expect(t.widget<Icon>(find.byIcon(Icons.play_arrow_rounded)).size, 24);
    });

    testWidgets('sin fijaArriba sigue al scroll con el umbral por defecto', (
      t,
    ) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await t.pumpWidget(
        MaterialApp(
          theme: _temaExperimental(),
          home: Scaffold(
            body: Column(
              children: [
                BarraAccionesColeccionSticky(
                  scroll: scroll,
                  tituloCompacto: 'Mi playlist',
                  onPlay: () {},
                  onShuffle: () {},
                ),
                Expanded(
                  child: ListView(
                    controller: scroll,
                    children: const [SizedBox(height: 3000)],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('Mi playlist'), findsNothing);
      scroll.jumpTo(300);
      await t.pump();
      expect(find.text('Mi playlist'), findsOneWidget);
    });
  });

  group('PlaylistFollowButton con estiloSpotify', () {
    late FollowedPlaylistsStore seguidas;

    setUp(() {
      seguidas = FollowedPlaylistsStore(
        api: _ApiFalsa(),
        auth: _AuthFalsa(),
        obtenerUserId: () => 'yo',
      );
    });
    tearDown(() => seguidas.dispose());

    testWidgets('sin guardar: círculo con «+»; guardada: círculo verde', (
      t,
    ) async {
      await t.pumpWidget(
        _app(
          PlaylistFollowButton(
            followed: seguidas,
            playlist: _playlist,
            estiloSpotify: true,
          ),
        ),
      );
      expect(find.byIcon(Icons.add_circle_outline_rounded), findsOneWidget);
      expect(find.byTooltip('Guardar en mis playlists'), findsOneWidget);

      seguidas.seedFollowed([_playlist.id]);
      await t.pumpAndSettle();
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
      expect(find.byTooltip('Quitar de mis playlists'), findsOneWidget);
      final colores = Theme.of(t.element(find.byType(IconButton))).colorScheme;
      final icono = t.widget<Icon>(find.byIcon(Icons.check_circle_rounded));
      final color = icono.color ??
          IconTheme.of(t.element(find.byIcon(Icons.check_circle_rounded)))
              .color;
      expect(color, colores.primary);
    });

    testWidgets('sin el estilo nuevo conserva el corazón de siempre', (
      t,
    ) async {
      await t.pumpWidget(
        _app(
          PlaylistFollowButton(followed: seguidas, playlist: _playlist),
          tema: ThemeData.dark(),
        ),
      );
      expect(find.byIcon(Icons.add_circle_outline_rounded), findsNothing);
      expect(find.byIcon(Icons.check_circle_rounded), findsNothing);
    });
  });

  group('FilaBibliotecaSpotify', () {
    Widget fila({String subtitulo = 'Playlist • Marta', bool sonando = false}) =>
        FilaBibliotecaSpotify(
          portada: (encima) => const SizedBox.square(dimension: 48),
          titulo: 'Mi playlist',
          subtitulo: subtitulo,
          sonando: sonando,
          onTap: () {},
        );

    testWidgets('mide 64 px, sin botón «⋯» ni acciones visibles', (t) async {
      await t.pumpWidget(_app(fila(), ancho: 300));
      expect(t.getSize(find.byType(FilaBibliotecaSpotify)).height, 64);
      expect(find.byIcon(Icons.more_horiz), findsNothing);
      expect(find.byIcon(Icons.more_vert), findsNothing);
      expect(find.text('Playlist • Marta'), findsOneWidget);
    });

    testWidgets('el título del contexto que suena va en verde', (t) async {
      await t.pumpWidget(_app(fila(sonando: true), ancho: 300));
      final colores = Theme.of(t.element(find.text('Mi playlist'))).colorScheme;
      expect(
        t.widget<Text>(find.text('Mi playlist')).style!.color,
        colores.primary,
      );
    });

    testWidgets('el subtítulo largo se recorta sin desbordar', (t) async {
      await t.pumpWidget(
        _app(
          fila(subtitulo: 'Playlist • ${'un propietario larguísimo ' * 6}'),
          ancho: 220,
        ),
      );
      expect(t.takeException(), isNull);
    });

    testWidgets('admite indicador a la derecha (p. ej. carpeta) manteniendo 64 px', (
      t,
    ) async {
      await t.pumpWidget(
        _app(
          FilaBibliotecaSpotify(
            portada: (_) => const SizedBox.square(dimension: 48),
            titulo: 'Carpeta Rock',
            subtitulo: '3 playlists',
            onTap: () {},
            derecha: const Icon(Icons.chevron_right_rounded, size: 18),
          ),
          ancho: 280,
        ),
      );
      expect(t.getSize(find.byType(FilaBibliotecaSpotify)).height, 64);
      expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);
      expect(find.byIcon(Icons.more_horiz), findsNothing);
      expect(find.byIcon(Icons.more_vert), findsNothing);
    });
  });

  group('tabla de pistas', () {
    testWidgets('la fila mide 56 px y el encabezado 36', (t) async {
      await t.pumpWidget(
        _app(
          const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              EncabezadoPistas(),
              TrackTile(
                track: _pista,
                actions: TrackActions(),
                leadingNumber: 1,
              ),
            ],
          ),
        ),
      );
      expect(
        t.getSize(find.byType(TrackTile)).height,
        MedidasTablaPistas.altoFila,
      );
      expect(MedidasTablaPistas.altoFila, 56);
      expect(MedidasTablaPistas.altoCabecera, 36);
      expect(find.byTooltip('Duración'), findsOneWidget);
      expect(find.byIcon(Icons.schedule), findsOneWidget);
    });

    testWidgets('con margenExterno la fila queda 24 px dentro de cada lado', (
      t,
    ) async {
      await t.pumpWidget(
        _app(
          const TrackTile(
            track: _pista,
            actions: TrackActions(),
            leadingNumber: 1,
            margenExterno: MedidasTablaPistas.margenExterno,
          ),
          ancho: 800,
        ),
      );
      final material = find.descendant(
        of: find.byType(TrackTile),
        matching: find.byType(Material),
      );
      final primero = t.getRect(material.first);
      expect(primero.left, MedidasTablaPistas.margenExterno);
      expect(primero.right, 800 - MedidasTablaPistas.margenExterno);
    });

    testWidgets('mostrarPortada: false quita la portada y su hueco', (t) async {
      Future<double> xDelTitulo({required bool portada}) async {
        await t.pumpWidget(
          _app(
            TrackTile(
              track: _pista,
              actions: const TrackActions(),
              leadingNumber: 1,
              mostrarPortada: portada,
            ),
          ),
        );
        return t.getTopLeft(find.text('Una canción')).dx;
      }

      final con = await xDelTitulo(portada: true);
      final sin = await xDelTitulo(portada: false);
      expect(
        con - sin,
        MedidasTablaPistas.anchoPortada + MedidasTablaPistas.hueco,
      );
    });

    testWidgets('el «⋯» solo aparece con el ratón encima de la fila', (
      t,
    ) async {
      await t.pumpWidget(
        _app(
          const TrackTile(
            track: _pista,
            actions: TrackActions(),
            leadingNumber: 1,
          ),
        ),
      );
      final opacidad = find.descendant(
        of: find.byType(TrackTile),
        matching: find.byType(Visibility),
      );
      bool visible() =>
          t.widgetList<Visibility>(opacidad).any((v) => v.visible);
      expect(visible(), isFalse);
      await _pasarRaton(t, find.byType(TrackTile));
      expect(visible(), isTrue);
    });

    testWidgets('la columna Álbum solo sale cuando la tabla es ancha', (
      t,
    ) async {
      Future<void> montar(double ancho) => t.pumpWidget(
            _app(
              const TrackTile(
                track: _pista,
                actions: TrackActions(),
                leadingNumber: 1,
                mostrarAlbum: true,
              ),
              ancho: ancho,
            ),
          );
      await montar(500);
      expect(find.text('Un álbum'), findsNothing);
      await montar(800);
      expect(find.text('Un álbum'), findsOneWidget);
      expect(
        MedidasTablaPistas.anchoAlbumEnTabla(800, 24),
        MedidasTablaPistas.anchoAlbum(752),
      );
    });

    testWidgets('EncabezadoPistas oculta la columna Álbum con mostrarAlbum: false', (
      t,
    ) async {
      await t.pumpWidget(
        _app(const EncabezadoPistas(mostrarAlbum: false), ancho: 800),
      );
      expect(find.text('Título'), findsOneWidget);
      expect(find.text('Álbum'), findsNothing);
      expect(find.byIcon(Icons.schedule), findsOneWidget);
    });

    testWidgets(
      'BarraFiltroYOrdenPistas y EncabezadoPistas traducen sus textos al inglés',
      (t) async {
        final dir = Directory.systemTemp.createTempSync('neofy_trad_cab_');
        final traductor = Traductor(
          localeEfectivo: () => 'en_US',
          directorio: dir,
        );
        final ctrl = TextEditingController(text: 'rock');
        addTearDown(() {
          ctrl.dispose();
          traductor.dispose();
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        });

        await t.pumpWidget(
          MaterialApp(
            theme: _temaExperimental(),
            home: TraductorScope(
              notifier: traductor,
              child: Scaffold(
                body: SizedBox(
                  width: 800,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      BarraFiltroYOrdenPistas(
                        controlador: ctrl,
                        total: 10,
                        visibles: 2,
                        orden: OrdenPistas.defecto,
                        onCambiarConsulta: (_) {},
                        onRestablecerOrden: () {},
                      ),
                      const EncabezadoPistas(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();

        final campo = t.widget<TextField>(find.byType(TextField));
        expect(campo.decoration?.hintText, 'Find in playlist');
        expect(find.byTooltip('Clear filter'), findsOneWidget);
        expect(find.text('Title'), findsOneWidget);
        expect(find.text('Album'), findsOneWidget);
        expect(find.byTooltip('Duration'), findsOneWidget);
      },
    );

    testWidgets('en contenedor estrecho (Cola 300 px) no recorta el título a unas letras', (
      t,
    ) async {
      final auth = _AuthFalsa();
      final api = _ApiGuardados(auth, guardadaAlInicio: true);
      final likes = LikedStore(api: api, auth: auth);
      addTearDown(likes.dispose);

      await t.pumpWidget(
        _app(
          TrackTile(
            track: _pista,
            likes: likes,
            actions: TrackActions(onQueue: () {}),
            leadingNumber: 1,
          ),
          ancho: 300,
        ),
      );
      await t.pump(const Duration(milliseconds: 200));
      await t.pumpAndSettle();

      // El título debe recibir espacio amplio (>140 px) incluso con número y
      // check de guardada; la duración se omite en modo compacto.
      expect(find.text('3:05'), findsNothing);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
      final columnaTexto = find.ancestor(
        of: find.text('Una canción'),
        matching: find.byType(Expanded),
      ).first;
      expect(t.getSize(columnaTexto).width, greaterThanOrEqualTo(140));

      // Al pasar el ratón aparecen guardar y «⋯» sin desbordar.
      await _pasarRaton(t, find.byType(TrackTile));
      expect(find.byIcon(Icons.more_horiz), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('el tema clásico conserva los 64 px', (t) async {
      await t.pumpWidget(
        _app(
          const TrackTile(
            track: _pista,
            actions: TrackActions(),
            leadingNumber: 1,
          ),
          tema: ThemeData.dark(),
        ),
      );
      expect(t.getSize(find.byType(TrackTile)).height, 64);
    });
  });

  group('guardar canción (+ / check)', () {
    Future<_ApiGuardados> montar(
      WidgetTester t, {
      required bool guardada,
      ThemeData? tema,
      double size = 20,
    }) async {
      final auth = _AuthFalsa();
      final api = _ApiGuardados(auth, guardadaAlInicio: guardada);
      final likes = LikedStore(api: api, auth: auth);
      addTearDown(likes.dispose);
      await t.pumpWidget(
        _app(
          Center(
            child: LikeButton(
              likes: likes,
              uri: _pista.uri,
              pista: _pista,
              size: size,
            ),
          ),
          tema: tema,
        ),
      );
      // El almacén agrupa las consultas con un temporizador de 120 ms.
      await t.pump(const Duration(milliseconds: 200));
      await t.pumpAndSettle();
      return api;
    }

    testWidgets('sin guardar muestra «+» gris y no hay corazón', (t) async {
      await montar(t, guardada: false);
      final icono = t.widget<Icon>(find.byIcon(Icons.add_circle_outline_rounded));
      final colores = Theme.of(t.element(find.byType(LikeButton))).colorScheme;
      expect(icono.color, colores.onSurfaceVariant);
      expect(find.byType(CorazonAnimado), findsNothing);
      expect(find.byIcon(Icons.favorite_border), findsNothing);
    });

    testWidgets('al pasar el ratón el «+» se pone blanco', (t) async {
      await montar(t, guardada: false);
      await _pasarRaton(t, find.byType(BotonGuardarSpotify));
      final colores = Theme.of(t.element(find.byType(LikeButton))).colorScheme;
      expect(
        t.widget<Icon>(find.byIcon(Icons.add_circle_outline_rounded)).color,
        colores.onSurface,
      );
    });

    testWidgets('guardada muestra un check verde fijo', (t) async {
      await montar(t, guardada: true);
      final colores = Theme.of(t.element(find.byType(LikeButton))).colorScheme;
      expect(
        t.widget<Icon>(find.byIcon(Icons.check_circle_rounded)).color,
        colores.primary,
      );
      expect(find.byIcon(Icons.add_circle_outline_rounded), findsNothing);
    });

    testWidgets('pulsar guarda y el icono pasa a check', (t) async {
      final api = await montar(t, guardada: false);
      await t.tap(find.byType(BotonGuardarSpotify));
      // Tras guardar, el almacén programa un volcado a disco a los 400 ms.
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(api.llamadas, ['save spotify:track:t1']);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    });

    testWidgets('pulsar un check lo quita', (t) async {
      final api = await montar(t, guardada: true);
      await t.tap(find.byType(BotonGuardarSpotify));
      // Tras guardar, el almacén programa un volcado a disco a los 400 ms.
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(api.llamadas, ['remove spotify:track:t1']);
      expect(find.byIcon(Icons.add_circle_outline_rounded), findsOneWidget);
    });

    testWidgets('respeta el tamaño y la caja pedidos', (t) async {
      await montar(t, guardada: false, size: 18);
      expect(t.widget<Icon>(find.byIcon(Icons.add_circle_outline_rounded)).size, 18);
      expect(t.getSize(find.byType(BotonGuardarSpotify)), const Size(36, 36));
    });

    testWidgets('los demás temas conservan el corazón', (t) async {
      await montar(t, guardada: false, tema: ThemeData.dark());
      expect(find.byType(CorazonAnimado), findsOneWidget);
      expect(find.byType(BotonGuardarSpotify), findsNothing);
    });
  });

  group('barra de reproducción', () {
    testWidgets('el play Spotify es un círculo blanco de 32 px', (t) async {
      await t.pumpWidget(
        _app(
          BotonPlayExpresivo(
            sonando: false,
            onPressed: () {},
            tooltip: 'Reproducir',
            estiloSpotify: true,
          ),
        ),
      );
      final inkwell = find.descendant(
        of: find.byType(BotonPlayExpresivo),
        matching: find.byType(InkWell),
      );
      expect(t.getSize(inkwell), const Size(32, 32));
      final material = t.widget<Material>(
        find.descendant(
          of: find.byType(BotonPlayExpresivo),
          matching: find.byType(Material),
        ).first,
      );
      expect(material.color, Theme.of(t.element(inkwell)).colorScheme.onSurface);
      expect(
        t.widget<Icon>(find.byIcon(Icons.play_arrow_rounded)).color,
        Colors.black,
      );
    });

    testWidgets('al sonar el play pasa a pausa', (t) async {
      await t.pumpWidget(
        _app(
          BotonPlayExpresivo(
            sonando: true,
            onPressed: () {},
            tooltip: 'Pausar',
            estiloSpotify: true,
          ),
        ),
      );
      expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
      expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
    });
  });
}
