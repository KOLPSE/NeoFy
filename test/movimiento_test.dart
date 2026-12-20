import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/settings.dart';
import 'package:neofy/core/tema_store.dart';
import 'package:neofy/ui/movimiento.dart';

void main() {
  late TemaStore temas;

  setUp(() {
    modoRendimiento.value = false;
    temas = TemaStore(AppConfig());
  });

  tearDown(() {
    temas.dispose();
    modoRendimiento.value = false;
  });

  Widget escena(Widget child, {bool reducir = false}) => MaterialApp(
    theme: temas.themeDataOscuro,
    home: MediaQuery(
      data: MediaQueryData(
        disableAnimations: reducir,
        size: const Size(800, 600),
      ),
      child: Scaffold(body: Center(child: child)),
    ),
  );

  testWidgets('duracionNeoFy respeta rendimiento y reducir movimiento', (t) async {
    Duration? medida;
    Future<void> montar({required bool reducir}) => t.pumpWidget(
      escena(
        Builder(
          builder: (context) {
            medida = duracionNeoFy(context, kDuracionVista);
            return const SizedBox.shrink();
          },
        ),
        reducir: reducir,
      ),
    );

    await montar(reducir: false);
    expect(medida, kDuracionVista);

    await montar(reducir: true);
    expect(medida, Duration.zero);

    modoRendimiento.value = true;
    await montar(reducir: false);
    expect(medida, Duration.zero);
  });

  testWidgets('cerrar widgets de movimiento inactivos no lanza excepciones', (
    t,
  ) async {
    for (final reducir in [false, true]) {
      modoRendimiento.value = !reducir;
      await t.pumpWidget(
        escena(
          const Column(
            children: [
              Pulsable(child: Text('Acción')),
              EntradaDeLista(animar: false, child: Text('Elemento')),
              GiroConMuelle(abierto: true, child: Text('Giro')),
              PildoraDeNavegacion(
                seleccionado: true,
                color: Colors.green,
                child: Text('Selección'),
              ),
            ],
          ),
          reducir: reducir,
        ),
      );
      await t.pumpWidget(const SizedBox.shrink());
      expect(t.takeException(), isNull);
    }
  });

  testWidgets('Pulsable se contrae al pulsar y no se agranda en reposo', (t) async {
    const key = ValueKey('pulsable');
    await t.pumpWidget(
      escena(
        Pulsable(
          child: Material(
            color: Colors.blue,
            child: InkWell(
              onTap: () {},
              child: const SizedBox.square(key: key, dimension: 48),
            ),
          ),
        ),
      ),
    );

    double escala() => t
        .renderObject<RenderBox>(find.byKey(key))
        .getTransformTo(null)
        .entry(0, 0);

    expect(escala(), closeTo(1.0, 0.001));
    final gesto = await t.startGesture(t.getCenter(find.byKey(key)));
    await t.pump();
    expect(t.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 0.98);
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 200));
    expect(escala(), closeTo(0.98, 0.002));
    await gesto.up();
    await t.pump();
    expect(t.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 1.0);
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 200));
    expect(escala(), closeTo(1.0, 0.001));
  });

  testWidgets('EntradaDeLista conserva despliegue de altura con movimiento', (
    t,
  ) async {
    await t.pumpWidget(
      escena(
        const EntradaDeLista(
          child: SizedBox(width: 100, height: 40, child: Text('Fila')),
        ),
      ),
    );
    expect(
      find.descendant(
        of: find.byType(EntradaDeLista),
        matching: find.byType(SizeTransition),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(EntradaDeLista),
        matching: find.byType(FadeTransition),
      ),
      findsOneWidget,
    );
    await t.pumpAndSettle();
  });
}
