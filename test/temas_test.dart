import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/settings.dart';
import 'package:neofy/core/tema_store.dart';
import 'package:neofy/core/temas.dart';
import 'package:neofy/core/temas_incluidos.dart';
import 'package:neofy/ui/temas_dialog.dart';
import 'package:path/path.dart' as p;

import '../tool/tema.dart' as herramienta;

class _FakeConfigTemas extends AppConfig {
  _FakeConfigTemas({super.tema});

  int guardados = 0;

  @override
  Future<void> save() async {
    guardados++;
  }
}

const _temaMaterialPrueba = Tema(
  id: 'material-prueba',
  nombre: 'Material prueba',
  brillo: BrilloDeTema.oscuro,
  radio: 26,
  radioBoton: 999,
  radioCaratula: 16,
  navegacion: EstiloDeNavegacion.pildora,
  movimiento: Movimiento(esquema: EsquemaDeMovimiento.expresivo),
  progreso: EstiloDeProgreso.onda,
  tipografia: Tipografia(pesoTitulos: 600),
  formas: Formas(
    extraPequeno: 8,
    pequeno: 16,
    medio: 20,
    grande: 28,
    extraGrande: 36,
  ),
  colores: Paleta(
    primario: Color(0xFFCFBDFE),
    sobrePrimario: Color(0xFF36275D),
    fondo: Color(0xFF141218),
    superficie: Color(0xFF2B292F),
    panel: Color(0xFF211F24),
    texto: Color(0xFFE6E0E9),
    textoTenue: Color(0xFFCAC4CF),
    borde: Color(0xFF948F99),
    error: Color(0xFFFFB4AB),
  ),
);

const _temaCristalPrueba = Tema(
  id: 'cristal-prueba',
  nombre: 'Cristal prueba',
  brillo: BrilloDeTema.oscuro,
  radio: 18,
  radioCaratula: 12,
  colores: Paleta(
    primario: Color(0xFF0A84FF),
    sobrePrimario: Color(0xFFFFFFFF),
    fondo: Color(0xFF05070E),
    superficie: Color(0xFF121A2B),
    panel: Color(0xFF16203A),
    texto: Color(0xFFF5F7FF),
    textoTenue: Color(0xFFA9B6D4),
    borde: Color(0xFF2B3A5C),
    error: Color(0xFFFF453A),
  ),
  cristal: Cristal(
    activo: true,
    desenfoque: 28,
    opacidad: 0.16,
    saturacion: 1.8,
    brillo: 0.14,
    borde: 0.16,
    radio: 22,
  ),
  fondo: FondoDeTema(
    usarCaratula: true,
    desenfoque: 60,
    oscurecer: 0.55,
    degradado: [Color(0xFF0B1026), Color(0xFF1A0E2E), Color(0xFF05070E)],
    anguloDegradado: 135,
  ),
);

void main() {
  group('parsearColor', () {
    test('acepta los formatos que documenta TEMAS.md', () {
      expect(parsearColor('#1DB954'), const Color(0xFF1DB954));
      expect(parsearColor('1DB954'), const Color(0xFF1DB954));
      expect(parsearColor('0x1DB954'), const Color(0xFF1DB954));
      expect(parsearColor('#F55'), const Color(0xFFFF5555));
      expect(parsearColor('#801DB954'), const Color(0x801DB954));
      expect(parsearColor('29,185,84'), const Color(0xFF1DB954));
      expect(parsearColor('29, 185, 84, 128'), const Color(0x801DB954));
    });

    test('rechaza lo que no es un color en vez de inventarse uno', () {
      expect(parsearColor(null), isNull);
      expect(parsearColor(''), isNull);
      expect(parsearColor('rojo'), isNull);
      expect(parsearColor('#12345'), isNull);
      expect(parsearColor('300,0,0'), isNull);
      expect(parsearColor('29,185'), isNull);
    });

    test('la app y la herramienta entienden lo mismo', () {
      const corpus = [
        '#1DB954',
        '1db954',
        '#F55',
        '#801DB954',
        '29,185,84',
        '29,185,84,128',
        'rojo',
        '#12345',
        '300,0,0',
        '',
      ];
      for (final crudo in corpus) {
        final enLaApp = parsearColor(crudo);
        final enLaHerramienta = herramienta.parsearColor(crudo);
        expect(
          enLaApp?.toARGB32(),
          enLaHerramienta,
          reason: 'discrepan con "$crudo"',
        );
      }
    });
  });

  group('Tema.desdeJson', () {
    test('un tema mínimo se completa solo', () {
      final cargado = leerTemaDeTexto('''
        {"nombre": "Mínimo", "brillo": "oscuro",
         "colores": {"primario": "#1DB954"}}
      ''');
      final tema = cargado.tema;

      expect(cargado.avisos, isEmpty);
      expect(tema.id, 'minimo');
      expect(tema.nombre, 'Mínimo');
      expect(tema.esOscuro, isTrue);
      expect(tema.colores.primario, const Color(0xFF1DB954));
      expect(tema.colores.fondo, const Color(0xFF121212));
      expect(tema.colores.panel, isNot(tema.colores.fondo));
      expect(tema.cristal.activo, isFalse);
      expect(tema.fondo.hayAlgoQuePintar, isFalse);
    });

    test('sin nombre o sin primario se niega a cargar', () {
      expect(
        () => leerTemaDeTexto('{"brillo": "oscuro", '
            '"colores": {"primario": "#FFF"}}'),
        throwsA(isA<ErrorDeTema>()),
      );
      expect(
        () => leerTemaDeTexto('{"nombre": "X", "colores": {}}'),
        throwsA(isA<ErrorDeTema>()),
      );
      expect(
        () => leerTemaDeTexto('{"nombre": "X"}'),
        throwsA(isA<ErrorDeTema>()),
      );
    });

    test('el JSON roto da un error legible, no un stack trace', () {
      expect(
        () => leerTemaDeTexto('{"nombre": "X",}'),
        throwsA(isA<ErrorDeTema>()
            .having((e) => e.mensaje, 'mensaje', contains('JSON'))),
      );
    });

    test('un color ilegible avisa y sigue, no tumba el tema', () {
      final cargado = leerTemaDeTexto('''
        {"nombre": "Torcido", "brillo": "claro",
         "colores": {"primario": "#1DB954", "texto": "azulito"}}
      ''');
      expect(cargado.avisos, isNotEmpty);
      expect(cargado.avisos.first, contains('texto'));
      expect(cargado.tema.colores.texto, isNotNull);
    });

    test('un brillo inventado avisa y cae en oscuro', () {
      final cargado = leerTemaDeTexto('''
        {"nombre": "Raro", "brillo": "morado",
         "colores": {"primario": "#1DB954"}}
      ''');
      expect(cargado.avisos.single, contains('brillo'));
      expect(cargado.tema.esOscuro, isTrue);
    });

    test('un degradado de un solo color se descarta con aviso', () {
      final cargado = leerTemaDeTexto('''
        {"nombre": "Medio", "colores": {"primario": "#1DB954"},
         "fondo": {"degradado": ["#000000"]}}
      ''');
      expect(cargado.avisos, isNotEmpty);
      expect(cargado.tema.fondo.degradado, isEmpty);
    });

    test('los números fuera de rango se recortan en vez de romper', () {
      final tema = leerTemaDeTexto('''
        {"nombre": "Bestia", "colores": {"primario": "#1DB954"},
         "cristal": {"desenfoque": 9000, "opacidad": -3}}
      ''').tema;
      expect(tema.cristal.desenfoque, 80);
      expect(tema.cristal.opacidad, 0);
    });
  });

  group('recursos del tema', () {
    test('no deja salir de la carpeta del tema', () {
      final carpeta = p.join(p.separator, 'temas', 'mio');
      final tema = leerTemaDeTexto(
        '{"nombre": "X", "colores": {"primario": "#1DB954"}}',
        carpeta: carpeta,
      ).tema;

      expect(tema.rutaDeRecurso('fondo.jpg'), isNotNull);
      expect(tema.rutaDeRecurso('sub/fondo.jpg'), isNotNull);
      expect(tema.rutaDeRecurso('../../otro.jpg'), isNull);
      expect(tema.rutaDeRecurso(r'..\..\otro.jpg'), isNull);
    });

    test('un tema sin carpeta no resuelve nada', () {
      final tema = leerTemaDeTexto(
        '{"nombre": "X", "colores": {"primario": "#1DB954"}}',
      ).tema;
      expect(tema.rutaDeRecurso('fondo.jpg'), isNull);
    });
  });

  group('ThemeData', () {
    test('las claves del tema llegan al ColorScheme que usa la UI', () {
      final tema = leerTemaDeTexto('''
        {"nombre": "Prueba", "brillo": "oscuro", "radio": 20,
         "colores": {"primario": "#1DB954", "fondo": "#101010",
                     "panel": "#050505", "superficie": "#1A1A1A",
                     "texto": "#EEEEEE", "textoTenue": "#999999",
                     "borde": "#333333"}}
      ''').tema;
      final datos = construirThemeData(tema);
      final esquema = datos.colorScheme;

      expect(esquema.brightness, Brightness.dark);
      expect(esquema.primary, const Color(0xFF1DB954));
      expect(esquema.surface, const Color(0xFF101010));
      expect(esquema.surfaceContainer, const Color(0xFF050505));
      expect(esquema.surfaceContainerHigh, const Color(0xFF1A1A1A));
      expect(esquema.onSurface, const Color(0xFFEEEEEE));
      expect(esquema.onSurfaceVariant, const Color(0xFF999999));
      expect(esquema.outline, const Color(0xFF333333));

      final estilo = datos.extension<EstiloNeoFy>();
      expect(estilo, isNotNull);
      expect(estilo!.radio, 20);
      expect(estilo.idDelTema, 'prueba');
    });

    test('no hay ondulacion de Material al pulsar', () {
      final datos = construirThemeData(_temaMaterialPrueba);
      expect(datos.splashFactory, NoSplash.splashFactory);
      expect(datos.splashColor, Colors.transparent);
      expect(datos.highlightColor, Colors.transparent);
    });

    test('los botones reaccionan al hover sin ripple al pulsar', () {
      final datos = construirThemeData(_temaMaterialPrueba);
      const hover = {WidgetState.hovered};
      const reposo = <WidgetState>{};

      final contorno = datos.outlinedButtonTheme.style!.overlayColor!;
      expect(contorno.resolve(hover), isNot(Colors.transparent));
      expect(contorno.resolve(reposo), Colors.transparent);

      final relleno = datos.filledButtonTheme.style!.overlayColor!;
      expect(relleno.resolve(hover), isNot(Colors.transparent));
      expect(relleno.resolve(reposo), Colors.transparent);

      final texto = datos.textButtonTheme.style!.overlayColor!;
      expect(texto.resolve(hover), isNot(Colors.transparent));
      expect(texto.resolve(reposo), Colors.transparent);

      final icono = datos.iconButtonTheme.style!.overlayColor!;
      expect(icono.resolve(hover), isNot(Colors.transparent));
      expect(icono.resolve(reposo), Colors.transparent);
    });

    test('sin cristal ni fondo, el Scaffold sigue siendo opaco', () {
      final datos = construirThemeData(_temaMaterialPrueba);
      expect(datos.scaffoldBackgroundColor, _temaMaterialPrueba.colores.fondo);
    });

    test('con cristal el Scaffold se vuelve transparente para que se vea', () {
      final datos = construirThemeData(_temaCristalPrueba);
      expect(datos.scaffoldBackgroundColor, Colors.transparent);
      expect(datos.extension<EstiloNeoFy>()!.cristal.activo, isTrue);
    });

    test('el pulgar del switch contrasta con el raíl en claro y en oscuro',
        () {
      double ratio(Color a, Color b) {
        final l1 = a.computeLuminance();
        final l2 = b.computeLuminance();
        final claro = l1 > l2 ? l1 : l2;
        final oscuro = l1 > l2 ? l2 : l1;
        return (claro + 0.05) / (oscuro + 0.05);
      }

      for (final tema in temasIncluidos) {
        final datos = construirThemeData(tema);
        final sw = datos.switchTheme;
        final pulgar = sw.thumbColor;
        final rail = sw.trackColor;
        expect(pulgar, isNotNull, reason: tema.id);
        expect(rail, isNotNull, reason: tema.id);

        const apagado = <WidgetState>{};
        const encendido = {WidgetState.selected};

        final pulgarOff = pulgar!.resolve(apagado)!;
        final railOff = rail!.resolve(apagado)!;
        final pulgarOn = pulgar.resolve(encendido)!;
        final railOn = rail.resolve(encendido)!;

        expect(
          ratio(pulgarOff, railOff),
          greaterThanOrEqualTo(3),
          reason: '${tema.id} apagado: pulgar $pulgarOff sobre raíl $railOff',
        );
        expect(
          ratio(pulgarOn, railOn),
          greaterThanOrEqualTo(3),
          reason: '${tema.id} encendido: pulgar $pulgarOn sobre raíl $railOn',
        );
      }
    });

    test('el texto sobre el primario contrasta en los dos sentidos', () {
      expect(contrasteSobre(const Color(0xFF000000)), Colors.white);
      expect(contrasteSobre(const Color(0xFFFFFFFF)), Colors.black);
    });
  });

  group('temas incluidos', () {
    test('los ids son únicos y no chocan con el de "sigue al sistema"', () {
      final ids = temasIncluidos.map((t) => t.id).toList();
      expect(ids.toSet().length, ids.length);
      expect(ids, isNot(contains(kIdTemaDelSistema)));
    });

    test('paletas claras y oscuras de ambos diseños', () {
      final ids = temasIncluidos.map((t) => t.id).toSet();
      expect(ids, {
        temaNeoFyNocturno.id,
        temaNeoFyClaro.id,
        temaNeoFyExperimental.id,
        temaNeoFyExperimentalClaro.id,
      });
    });

    test('NeoFy Claro comparte la interfaz de NeoFy Nocturno en modo claro',
        () {
      final claro = TemaStore(AppConfig(tema: temaNeoFyClaro.id));
      final auto = TemaStore(AppConfig(tema: kIdTemaDelSistema));
      addTearDown(claro.dispose);
      addTearDown(auto.dispose);

      expect(claro.modo, ThemeMode.light);
      expect(claro.themeDataClaro.colorScheme.brightness, Brightness.light);
      expect(
        claro.themeDataClaro.extension<EstiloNeoFy>()!.usaInterfazNocturna,
        isTrue,
      );
      expect(temaNeoFyClaro.radio, temaNeoFyNocturno.radio);
      expect(temaNeoFyClaro.radioBoton, temaNeoFyNocturno.radioBoton);
      expect(temaNeoFyClaro.radioCaratula, temaNeoFyNocturno.radioCaratula);
      expect(
        temaNeoFyClaro.tipografia.pesoTitulos,
        temaNeoFyNocturno.tipografia.pesoTitulos,
      );
      expect(auto.temaParaClaro.id, temaNeoFyClaro.id);
      expect(auto.temaParaOscuro.id, temaNeoFyNocturno.id);
    });

    test('la configuración nueva abre el diseño base oscuro', () {
      final nuevo = TemaStore(AppConfig());
      addTearDown(nuevo.dispose);

      expect(nuevo.idSeleccionado, temaNeoFyExperimental.id);
      expect(
        nuevo.themeDataOscuro.extension<EstiloNeoFy>()!.usaInterfazNocturna,
        isTrue,
      );
    });

    test('la migración conserva el brillo y aplica los retoques al diseño base', () {
      for (final (id, modo) in [
        (kIdTemaClaro, ThemeMode.light),
        (kIdTemaNocturno, ThemeMode.dark),
        (kIdTemaSistema, ThemeMode.system),
        ('azul-claro', ThemeMode.light),
        (kIdTemaExperimental, ThemeMode.dark),
      ]) {
        final store = TemaStore(AppConfig.desdeMapa({
          'tema': id,
          'temaColores': {kIdTemaClaro: {'panel': '#FDFDFD'}},
        }));
        addTearDown(store.dispose);
        expect(store.preset, PresetDeInterfaz.neofy);
        expect(store.modo, modo);
        expect(store.temaParaClaro.colores.panel, const Color(0xFFFDFDFD));
        expect(store.themeDataClaro.extension<EstiloNeoFy>()!.esExperimental, isTrue);
        expect(store.temaParaOscuro.id, kIdTemaExperimental);
      }
    });

    test('el acento es legible en ambos brillos y los ajustes son independientes', () async {
      final config = _FakeConfigTemas();
      final store = TemaStore(config);
      addTearDown(store.dispose);
      await store.seleccionarBrillo(BrilloDeInterfaz.sistema);
      await store.setDensidadCompacta(true);
      await store.setPanelesSeparados(false);
      for (final hex in kAcentosDeInterfaz) {
        await store.seleccionarAcento(hex);
        for (final data in [store.themeDataClaro, store.themeDataOscuro]) {
          final estilo = data.extension<EstiloNeoFy>()!;
          expect(estilo.altoPista, 46);
          expect(estilo.radioPanel, 0);
          final c = data.colorScheme;
          final p = c.primary.computeLuminance() + 0.05;
          for (final fondo in [c.surfaceContainer, c.surface]) {
            final f = fondo.computeLuminance() + 0.05;
            expect(p > f ? p / f : f / p, greaterThanOrEqualTo(4.5), reason: hex);
          }
        }
      }
      await store.seleccionarPreset(PresetDeInterfaz.clasico);
      expect(store.modo, ThemeMode.system);
      expect(store.acento, kAcentosDeInterfaz.last);
      expect(store.themeDataClaro.extension<EstiloNeoFy>()!.esExperimental, isFalse);
    });

    test('cada tema retirado migra a NeoFy Claro o NeoFy Nocturno', () {
      for (final entrada in kTemasRetirados.entries) {
        final destino = temaIncluidoPorId(entrada.value);
        expect(destino, isNotNull, reason: '${entrada.key} → ${entrada.value}');
        final eraClaro = entrada.key.endsWith('claro');
        expect(destino!.esOscuro, !eraClaro,
            reason: '${entrada.key} era ${eraClaro ? "claro" : "oscuro"}');
      }
    });

    test('cargar() migra temas retirados y temas desconocidos de comunidad',
        () async {
      for (final entrada in <String, String>{
        'material-oscuro': kIdTemaNocturno,
        'material-claro': kIdTemaClaro,
        'liquid-glass': kIdTemaNocturno,
        'mi-tema-comunidad': kIdTemaNocturno,
      }.entries) {
        final cfg = _FakeConfigTemas(tema: entrada.key);
        final store = TemaStore(cfg);
        addTearDown(store.dispose);
        await store.cargar();
        expect(store.idSeleccionado, entrada.value, reason: entrada.key);
        expect(cfg.guardados, 1);
      }
    });

    testWidgets('selector directo de temas permite elegir Automático, Claro y Oscuro',
        (t) async {
      final cfg = _FakeConfigTemas(tema: kIdTemaNocturno);
      final temas = TemaStore(cfg);
      final settings = Settings(cfg);
      addTearDown(temas.dispose);
      addTearDown(settings.dispose);

      await t.pumpWidget(
        MaterialApp(
          theme: construirThemeData(temaNeoFyNocturno),
          home: Scaffold(
            body: SingleChildScrollView(child: BotonDeTemas(temas: temas, settings: settings)),
          ),
        ),
      );
      await t.pumpAndSettle();

      expect(find.text('Automático'), findsOneWidget);
      expect(find.text('Claro'), findsOneWidget);
      expect(find.text('Oscuro'), findsOneWidget);
      expect(find.text('Menús dentro del elemento'), findsOneWidget);

      await t.tap(find.text('Claro'));
      await t.pumpAndSettle();
      expect(temas.idSeleccionado, kIdTemaClaro);

      await t.tap(find.text('Automático'));
      await t.pumpAndSettle();
      expect(temas.siguiendoAlSistema, isTrue);

      await t.tap(find.text('Oscuro'));
      await t.pumpAndSettle();
      expect(temas.idSeleccionado, kIdTemaNocturno);

      expect(find.text('NeoFy'), findsOneWidget);
      await t.tap(find.text('NeoFy'));
      await t.pumpAndSettle();
      expect(temas.idSeleccionado, kIdTemaExperimental);
      expect(
        temas.themeDataOscuro.extension<EstiloNeoFy>()!.esExperimental,
        isTrue,
      );
      expect(
        temas.themeDataOscuro.extension<EstiloNeoFy>()!.usaInterfazNocturna,
        isTrue,
      );
    });

    test('solo el movimiento expresivo rebasa; el sobrio no', () {
      const expresivo = Movimiento(esquema: EsquemaDeMovimiento.expresivo);
      const sobrio = Movimiento();
      const ninguno = Movimiento(esquema: EsquemaDeMovimiento.ninguno);

      expect(expresivo.rebota, isTrue);
      expect(sobrio.rebota, isFalse);
      expect(ninguno.seMueve, isFalse);

      expect(
        expresivo.espacialRapido.damping,
        lessThan(sobrio.espacialRapido.damping),
        reason: 'menos amortiguación es lo que produce el rebote',
      );
      expect(expresivo.efecto.damping, sobrio.efecto.damping,
          reason: 'los muelles de efecto nunca rebasan, en ningún esquema');
    });

    test('la velocidad acorta la duración, y por tanto sube la rigidez', () {
      const normal = Movimiento(esquema: EsquemaDeMovimiento.expresivo);
      const rapido =
          Movimiento(esquema: EsquemaDeMovimiento.expresivo, velocidad: 2);
      expect(rapido.espacialNormal.stiffness,
          greaterThan(normal.espacialNormal.stiffness));
    });

    test('con radio 12, la escala derivada es exactamente la de Material 3',
        () {
      final escala = Formas.desdeRadio(12);
      expect(escala.extraPequeno, 4);
      expect(escala.pequeno, 8);
      expect(escala.medio, 12);
      expect(escala.grande, 16);
      expect(escala.extraGrande, 24);
    });

    test('la escala llega a los sitios que dice Compose', () {
      final datos = construirThemeData(_temaMaterialPrueba);
      final formas = _temaMaterialPrueba.escalaDeFormas;

      BorderRadius radioDe(ShapeBorder? forma) =>
          ((forma! as RoundedRectangleBorder).borderRadius as BorderRadius);

      expect(radioDe(datos.cardTheme.shape).topLeft.x, formas.medio);
      expect(radioDe(datos.dialogTheme.shape).topLeft.x, formas.extraGrande);
      expect(radioDe(datos.popupMenuTheme.shape).topLeft.x, formas.pequeno);
      expect(radioDe(datos.snackBarTheme.shape).topLeft.x,
          formas.extraPequeno);
    });

    test('engorda title y label cuando pesoTitulos es 600', () {
      final datos = construirThemeData(_temaMaterialPrueba);
      expect(datos.textTheme.titleLarge?.fontWeight, FontWeight.w600);
      expect(datos.textTheme.labelLarge?.fontWeight, FontWeight.w600);
      expect(datos.textTheme.bodyLarge?.fontWeight,
          isNot(FontWeight.w600),
          reason: 'el cuerpo se queda en normal; solo title y label suben');
    });

    test('cada uno construye su ThemeData sin reventar', () {
      for (final tema in temasIncluidos) {
        final datos = construirThemeData(tema);
        expect(datos.colorScheme.brightness,
            tema.esOscuro ? Brightness.dark : Brightness.light);
        expect(datos.extension<EstiloNeoFy>()!.idDelTema, tema.id);
      }
    });

    test('ningún tema incluido usa cristal', () {
      for (final tema in temasIncluidos) {
        expect(tema.cristal.activo, isFalse, reason: 'en ${tema.id}');
      }
    });

    test('el texto se lee sobre el fondo en todos', () {
      for (final tema in temasIncluidos) {
        final fondo = tema.colores.fondo.computeLuminance();
        final texto = tema.colores.texto.computeLuminance();
        final claro = fondo > texto ? fondo : texto;
        final oscuro = fondo > texto ? texto : fondo;
        final contraste = (claro + 0.05) / (oscuro + 0.05);
        expect(contraste, greaterThan(7),
            reason: '${tema.id} no llega ni a AAA de texto normal');
      }
    });

    test('serializar y volver a leer da el mismo tema', () {
      for (final tema in temasIncluidos) {
        final vuelta = Tema.desdeJson(tema.aJson());
        expect(vuelta.id, tema.id);
        expect(vuelta.nombre, tema.nombre);
        expect(vuelta.brillo, tema.brillo);
        expect(vuelta.colores.primario, tema.colores.primario);
        expect(vuelta.colores.fondo, tema.colores.fondo);
        expect(vuelta.colores.panel, tema.colores.panel);
        expect(vuelta.cristal.activo, tema.cristal.activo);
        expect(vuelta.fondo.usarCaratula, tema.fondo.usarCaratula);
        expect(vuelta.fondo.degradado, tema.fondo.degradado);
        expect(vuelta.radio, tema.radio);
        expect(vuelta.radioBoton, tema.radioBoton);
        expect(vuelta.radioCaratula, tema.radioCaratula);
        expect(vuelta.navegacion, tema.navegacion);
        expect(vuelta.movimiento.esquema, tema.movimiento.esquema);
      }
    });
  });

  group('la herramienta y la app no se separan', () {
    test('todo tema incluido pasa el validador de tool/tema.dart sin un solo '
        'aviso', () {
      for (final tema in temasIncluidos) {
        final problemas = herramienta.validarManifiesto(tema.aJson());
        expect(problemas, isEmpty, reason: '${tema.id}: $problemas');
      }
    });

    test('lo que serializa la app no lleva bloques inertes', () {
      const planoTema = Tema(
        id: 'plano',
        nombre: 'Plano',
        brillo: BrilloDeTema.oscuro,
        colores: Paleta(
          primario: Color(0xFF1DB954),
          sobrePrimario: Color(0xFFFFFFFF),
          fondo: Color(0xFF121212),
          superficie: Color(0xFF1C1C1C),
          panel: Color(0xFF0A0A0A),
          texto: Color(0xFFF2F2F2),
          textoTenue: Color(0xFFA8A8A8),
          borde: Color(0xFF2A2A2A),
          error: Color(0xFFFF6B6B),
        ),
      );
      final plano = planoTema.aJson();
      expect(plano.containsKey('cristal'), isFalse);
      expect(plano.containsKey('fondo'), isFalse);
      expect(plano.containsKey('tipografia'), isFalse);

      final conCristal = _temaCristalPrueba.aJson();
      expect(conCristal.containsKey('cristal'), isTrue);
      expect(conCristal.containsKey('fondo'), isTrue);
    });

    test('las plantillas que reparte la herramienta son válidas', () {
      for (final plantilla
          in [herramienta.plantilla, herramienta.plantillaCristal]) {
        final texto = plantilla.replaceAll('__NOMBRE__', 'Prueba');
        final cargado = leerTemaDeTexto(texto);
        expect(cargado.avisos, isEmpty);
        expect(cargado.tema.nombre, 'Prueba');

        final problemas = herramienta.validarManifiesto(
          Tema.desdeJson(cargado.tema.aJson()).aJson(),
        );
        expect(problemas.where((p) => p.grave), isEmpty);
      }
    });

    test('la herramienta conoce todas las claves que la app serializa', () {
      final serializado = _temaCristalPrueba.aJson();
      expect(serializado.keys, everyElement(isIn(herramienta.clavesDeRaiz)));

      final colores = serializado['colores'] as Map<String, dynamic>;
      expect(colores.keys, everyElement(isIn(herramienta.clavesDeColores)));
    });

    test('la herramienta y la app dan el mismo id para un nombre', () {
      for (final nombre in ['Mi Tema', 'Añoranza  Azul', '¡¿?!', 'ÁÉÍÓÚñ']) {
        expect(herramienta.aId(nombre), idDesdeNombre(nombre),
            reason: 'con "$nombre"');
      }
    });
  });

  group('validador de la herramienta', () {
    test('caza el error típico: una clave mal escrita', () {
      final problemas = herramienta.validarManifiesto({
        'nombre': 'X',
        'brillo': 'oscuro',
        'colores': {'primario': '#1DB954', 'primarioo': '#000000'},
      });
      expect(problemas.map((p) => p.ruta), contains('colores.primarioo'));
    });

    test('caza un color inválido como error, no como aviso', () {
      final problemas = herramienta.validarManifiesto({
        'nombre': 'X',
        'colores': {'primario': 'verde lima'},
      });
      final grave = problemas.firstWhere((p) => p.grave);
      expect(grave.ruta, 'colores.primario');
    });

    test('impide que un tema lea ficheros de fuera de su carpeta', () {
      final problemas = herramienta.validarManifiesto({
        'nombre': 'X',
        'colores': {'primario': '#1DB954'},
        'fondo': {'imagen': '../../../etc/passwd'},
      });
      expect(problemas.any((p) => p.grave && p.ruta == 'fondo.imagen'), isTrue);
    });

    test('avisa de un bloque fondo que no pinta nada', () {
      final problemas = herramienta.validarManifiesto({
        'nombre': 'X',
        'colores': {'primario': '#1DB954'},
        'fondo': {'opacidad': 0.5},
      });
      expect(problemas.any((p) => !p.grave && p.ruta == 'fondo'), isTrue);
    });

    test('un tema correcto no da ni un problema', () {
      final problemas = herramienta.validarManifiesto({
        'formato': 1,
        'nombre': 'Limpio',
        'autor': 'alguien',
        'version': '1.0.0',
        'descripcion': 'sin peros',
        'brillo': 'claro',
        'radio': 12,
        'colores': {'primario': '#1DB954', 'fondo': '#FFFFFF'},
      });
      expect(problemas, isEmpty);
    });
  });
}
