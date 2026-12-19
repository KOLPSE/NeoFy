import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/settings.dart';
import 'package:neofy/core/tema_store.dart';
import 'package:neofy/core/temas.dart';
import 'package:neofy/ui/art_image.dart';
import 'package:neofy/ui/movimiento.dart';
import 'package:neofy/ui/transicion_portada.dart';

void main() {
  late TemaStore temas;

  setUp(() {
    modoRendimiento.value = false;
    temas = TemaStore(AppConfig(modoFluido: true));
  });
  tearDown(() {
    temas.dispose();
    modoRendimiento.value = false;
  });

  test(
    'rendimiento desactiva los muelles y restaura la preferencia al salir',
    () {
      EstiloNeoFy estilo() => temas.themeDataOscuro.extension<EstiloNeoFy>()!;
      expect(estilo().movimiento.rebota, isTrue);
      modoRendimiento.value = true;
      expect(estilo().fluido, isFalse);
      expect(estilo().movimiento.rebota, isFalse);
      modoRendimiento.value = false;
      expect(estilo().fluido, isTrue);
      expect(estilo().movimiento, kMovimientoFluido);
    },
  );

  Widget escena(Widget child, {bool reducir = false}) => MaterialApp(
    theme: temas.themeDataOscuro,
    home: MediaQuery(
      data: MediaQueryData(
        disableAnimations: reducir,
        size: const Size(800, 600),
      ),
      child: Center(child: child),
    ),
  );

  testWidgets('cerrar vistas con los efectos inactivos no crea animaciones', (
    t,
  ) async {
    for (final reducir in [false, true]) {
      modoRendimiento.value = !reducir;
      await t.pumpWidget(
        MaterialApp(
          theme: temas.themeDataOscuro,
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reducir),
            child: const Column(
              children: [
                ReaccionFluida(cambio: 0, child: Text('Contador')),
                PortadaCompartida(child: Text('Portada')),
                EntradaDeLista(animar: false, child: Text('Elemento')),
                GiroConMuelle(abierto: true, child: Text('Giro')),
                PildoraDeNavegacion(
                  seleccionado: true,
                  color: Colors.green,
                  child: Text('Selección'),
                ),
              ],
            ),
          ),
        ),
      );
      await t.pumpWidget(const SizedBox.shrink());
      expect(t.takeException(), isNull);
    }
  });

  testWidgets('el pulso se ve antes de 100 ms y se puede interrumpir', (
    t,
  ) async {
    const key = ValueKey('pulso');
    Widget pulso(int cambio) => escena(
      ReaccionFluida(
        cambio: cambio,
        child: const SizedBox.square(key: key, dimension: 24),
      ),
    );
    double escala() => t
        .renderObject<RenderBox>(find.byKey(key))
        .getTransformTo(null)
        .getMaxScaleOnAxis();
    await t.pumpWidget(pulso(0));
    await t.pumpWidget(pulso(1));
    await t.pump(const Duration(milliseconds: 48));
    expect(escala(), greaterThan(1.02));
    await t.pumpWidget(pulso(2));
    await t.pumpAndSettle();
    expect(escala(), closeTo(1, 0.001));
  });

  testWidgets('reducir movimiento sustituye el temblor por un fundido', (
    t,
  ) async {
    Widget campo(int cambio) => escena(
      ReaccionFluida(cambio: cambio, error: true, child: const Text('Nombre')),
      reducir: true,
    );
    await t.pumpWidget(campo(0));
    await t.pumpWidget(campo(1));
    await t.pump(const Duration(milliseconds: 32));
    final dentro = find.descendant(
      of: find.byType(ReaccionFluida),
      matching: find.byType(Opacity),
    );
    expect(t.widget<Opacity>(dentro).opacity, lessThan(1));
    expect(t.getCenter(find.text('Nombre')), const Offset(400, 300));
    await t.pumpAndSettle();
    expect(t.widget<Opacity>(dentro).opacity, 1);
  });

  testWidgets(
    'la portada sale del reproductor y el portal se retira al volver',
    (t) async {
      late BuildContext origen;
      await t.pumpWidget(
        escena(
          Builder(
            builder: (context) {
              origen = context;
              return const ArtImage(
                key: ValueKey('portada-reproductor'),
                url: null,
                size: 56,
              );
            },
          ),
        ),
      );
      final rect = OrigenPortada.buscar(
        origen,
        null,
        Offset.zero,
        reproductor: true,
      );
      expect(rect?.width, 56);
      Widget destino({bool reducir = false}) => escena(
        OrigenPortada(
          rect: () => rect,
          child: const PortadaCompartida(
            child: SizedBox.square(dimension: 180, child: Text('Portada')),
          ),
        ),
        reducir: reducir,
      );
      await t.pumpWidget(destino());
      await t.pump(const Duration(milliseconds: 32));
      expect(find.byType(OverlayPortal), findsOneWidget);
      await t.pumpWidget(escena(const SizedBox()));
      await t.pumpAndSettle();
      expect(find.text('Portada'), findsNothing);
      await t.pumpWidget(destino(reducir: true));
      expect(find.byType(OverlayPortal), findsNothing);
      await t.pumpWidget(escena(const SizedBox()));
      await t.pumpWidget(destino());
      await t.pumpAndSettle();
      expect(find.text('Portada'), findsOneWidget);
      expect(find.byType(OverlayPortal), findsNothing);
    },
  );
}
