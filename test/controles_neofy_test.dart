import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/temas.dart';
import 'package:neofy/core/temas_incluidos.dart';
import 'package:neofy/ui/controles_neofy.dart';

Widget _app(Widget hijo, {Tema? tema, double ancho = 600}) => MaterialApp(
  theme: construirThemeData(tema ?? temaNeoFyNocturno),
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: ancho,
        child: Align(alignment: Alignment.topLeft, child: hijo),
      ),
    ),
  ),
);

const _opciones = [
  OpcionSelector(valor: 1, etiqueta: '96 kbit/s', traducir: false),
  OpcionSelector(valor: 2, etiqueta: '160 kbit/s', traducir: false),
  OpcionSelector(valor: 3, etiqueta: '320 kbit/s', traducir: false),
];

void main() {
  group('SelectorNeoFy', () {
    testWidgets('muestra la opción elegida y no usa DropdownButton', (t) async {
      await t.pumpWidget(
        _app(
          SelectorNeoFy<int>(valor: 3, opciones: _opciones, onChanged: (_) {}),
        ),
      );
      expect(find.text('320 kbit/s'), findsOneWidget);
      expect(find.byType(DropdownButton<int>), findsNothing);
    });

    testWidgets('abre el menú, marca la elegida y cambia con el ratón', (
      t,
    ) async {
      int? elegido;
      await t.pumpWidget(
        _app(
          SelectorNeoFy<int>(
            valor: 3,
            opciones: _opciones,
            onChanged: (v) => elegido = v,
          ),
        ),
      );
      await t.tap(find.byType(SelectorNeoFy<int>));
      await t.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsNWidgets(3));
      expect(find.byIcon(Icons.check), findsOneWidget);

      await t.tap(find.widgetWithText(MenuItemButton, '160 kbit/s'));
      await t.pumpAndSettle();
      expect(elegido, 2);
      expect(find.byType(MenuItemButton), findsNothing);
    });

    testWidgets('se maneja con teclado: Enter abre, flechas y Enter eligen', (
      t,
    ) async {
      int? elegido;
      await t.pumpWidget(
        _app(
          SelectorNeoFy<int>(
            valor: 1,
            opciones: _opciones,
            onChanged: (v) => elegido = v,
          ),
        ),
      );
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsNWidgets(3));

      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(elegido, isNotNull);
      expect(find.byType(MenuItemButton), findsNothing);
    });

    testWidgets('Esc cierra el menú sin cambiar nada', (t) async {
      var cambios = 0;
      await t.pumpWidget(
        _app(
          SelectorNeoFy<int>(
            valor: 1,
            opciones: _opciones,
            onChanged: (_) => cambios++,
          ),
        ),
      );
      await t.tap(find.byType(SelectorNeoFy<int>));
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsNothing);
      expect(cambios, 0);
    });

    testWidgets('desactivado no abre el menú', (t) async {
      await t.pumpWidget(
        _app(SelectorNeoFy<int>(valor: 1, opciones: _opciones, onChanged: null)),
      );
      await t.tap(find.byType(SelectorNeoFy<int>));
      await t.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsNothing);
    });

    testWidgets('sin desbordes en 260 px con texto largo y en tema claro', (
      t,
    ) async {
      await t.pumpWidget(
        _app(
          SelectorNeoFy<int>(
            valor: 1,
            onChanged: (_) {},
            opciones: const [
              OpcionSelector(
                valor: 1,
                etiqueta:
                    'Una opción con un nombre larguísimo que no cabe en el campo',
                traducir: false,
              ),
            ],
          ),
          tema: temaNeoFyClaro,
          ancho: 260,
        ),
      );
      await t.tap(find.byType(SelectorNeoFy<int>));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  });

  group('SegmentadoNeoFy', () {
    Widget segmentado(
      void Function(String) alCambiar, {
      String? seleccion = 'a',
      double ancho = 400,
    }) => _app(
      SegmentadoNeoFy<String>(
        seleccion: seleccion,
        onChanged: alCambiar,
        segmentos: const [
          SegmentoNeoFy(valor: 'a', etiqueta: 'Automático'),
          SegmentoNeoFy(valor: 'b', etiqueta: 'Claro'),
          SegmentoNeoFy(valor: 'c', etiqueta: 'Oscuro'),
        ],
      ),
      ancho: ancho,
    );

    testWidgets('elige con toque y marca el segmento activo', (t) async {
      String? elegido;
      await t.pumpWidget(segmentado((v) => elegido = v));
      await t.tap(find.text('Oscuro'));
      await t.pumpAndSettle();
      expect(elegido, 'c');
      expect(find.byType(SegmentedButton<String>), findsNothing);
      expect(
        t.getSemantics(find.text('Automático')),
        isSemantics(isSelected: true),
      );
    });

    testWidgets('admite ninguna selección', (t) async {
      await t.pumpWidget(segmentado((_) {}, seleccion: null));
      expect(find.text('Claro'), findsOneWidget);
    });

    testWidgets('con teclado: Tab llega al segmento y Espacio lo elige', (
      t,
    ) async {
      String? elegido;
      await t.pumpWidget(segmentado((v) => elegido = v));
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pump();
      expect(elegido, 'b');
    });

    testWidgets('desactivado no responde', (t) async {
      await t.pumpWidget(
        _app(
          const SegmentadoNeoFy<String>(
            seleccion: 'a',
            onChanged: null,
            segmentos: [
              SegmentoNeoFy(valor: 'a', etiqueta: 'Uno'),
              SegmentoNeoFy(valor: 'b', etiqueta: 'Dos'),
            ],
          ),
        ),
      );
      await t.tap(find.text('Dos'));
      await t.pump();
      expect(t.takeException(), isNull);
    });

    testWidgets('no desborda en 220 px', (t) async {
      await t.pumpWidget(segmentado((_) {}, ancho: 220));
      expect(t.takeException(), isNull);
    });
  });

  group('FilaInterruptorNeoFy', () {
    testWidgets('toda la fila conmuta y el Switch sigue siendo el del tema', (
      t,
    ) async {
      var valor = false;
      await t.pumpWidget(
        _app(
          StatefulBuilder(
            builder: (context, setState) => FilaInterruptorNeoFy(
              titulo: 'Rich Presence',
              subtitulo: 'Muestra la canción en Discord.',
              valor: valor,
              onChanged: (v) => setState(() => valor = v),
            ),
          ),
        ),
      );
      await t.tap(find.text('Rich Presence'));
      await t.pump();
      expect(valor, isTrue);
      expect(t.widget<Switch>(find.byType(Switch)).value, isTrue);
      await t.tap(find.byType(Switch));
      await t.pump();
      expect(valor, isFalse);
    });

    testWidgets('con teclado se activa con Espacio', (t) async {
      var valor = false;
      await t.pumpWidget(
        _app(
          StatefulBuilder(
            builder: (context, setState) => FilaInterruptorNeoFy(
              titulo: 'Modo rendimiento',
              valor: valor,
              onChanged: (v) => setState(() => valor = v),
            ),
          ),
        ),
      );
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pump();
      expect(valor, isTrue);
    });

    testWidgets('modo compacto y desactivado no desbordan', (t) async {
      await t.pumpWidget(
        _app(
          const FilaInterruptorNeoFy(
            compacto: true,
            titulo: 'Sincronizar con voz',
            valor: true,
            onChanged: null,
          ),
          ancho: 120,
        ),
      );
      expect(t.takeException(), isNull);
    });
  });

  group('DeslizadorNeoFy', () {
    testWidgets('muestra etiqueta y valor y propaga el cambio', (t) async {
      double? nuevo;
      await t.pumpWidget(
        _app(
          DeslizadorNeoFy(
            etiqueta: 'Duración de Crossfade',
            textoValor: '6 s',
            valor: 6,
            min: 1,
            max: 12,
            divisiones: 11,
            onChanged: (v) => nuevo = v,
          ),
        ),
      );
      expect(find.text('Duración de Crossfade'), findsOneWidget);
      expect(find.text('6 s'), findsOneWidget);
      t.widget<Slider>(find.byType(Slider)).onChanged!(9);
      expect(nuevo, 9);
    });

    testWidgets('sin etiqueta solo pinta la barra', (t) async {
      await t.pumpWidget(
        _app(
          DeslizadorNeoFy(valor: 0, min: -500, max: 500, onChanged: (_) {}),
        ),
      );
      expect(find.byType(Slider), findsOneWidget);
      expect(find.byType(Text), findsNothing);
    });
  });

  group('FiltroNeoFy y FilaOpcionNeoFy', () {
    testWidgets('el filtro es un ChoiceChip sin marca de verificación', (
      t,
    ) async {
      bool? elegido;
      await t.pumpWidget(
        _app(
          FiltroNeoFy(
            etiqueta: 'Canciones',
            seleccionado: false,
            onSelected: (v) => elegido = v,
          ),
        ),
      );
      await t.tap(find.widgetWithText(ChoiceChip, 'Canciones'));
      expect(elegido, isTrue);
      expect(find.byIcon(Icons.check), findsNothing);
    });

    testWidgets('la fila de opción marca la elegida y responde al toque', (
      t,
    ) async {
      var toques = 0;
      await t.pumpWidget(
        _app(
          FilaOpcionNeoFy(
            titulo: 'Español (España)',
            detalle: 'es_ES',
            elegida: true,
            onTap: () => toques++,
          ),
        ),
      );
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      await t.tap(find.text('Español (España)'));
      expect(toques, 1);
    });
  });

  testWidgets('los temas aportan el estilo de menús y deslizadores', (t) async {
    final tema = construirThemeData(temaNeoFyNocturno);
    expect(tema.popupMenuTheme.color, tema.colorScheme.surfaceContainerHigh);
    expect(tema.sliderTheme.trackHeight, 4);
    expect(tema.chipTheme.showCheckmark, isFalse);
  });
}
