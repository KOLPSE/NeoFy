import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neofy_android/core/almacen.dart';
import 'package:neofy_android/core/memoria.dart';
import 'package:neofy_android/core/motor.dart';
import 'package:neofy_android/ui/widgets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final mensajes = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  var pssMb = 0;
  var limpiezas = 0;
  late Motor motor;
  final topes = <int>[];

  setUp(() {
    pssMb = 100;
    motor = Motor();
    limpiezas = 0;
    topes.clear();
    modoRendimiento.value = false;
    mensajes.setMockMethodCallHandler(const MethodChannel('neofy/engine'), (m) async {
      if (m.method == 'memoria') return pssMb * 1024;
      if (m.method == 'liberarMemoria') limpiezas++;
      return null;
    });
    mensajes.setMockMethodCallHandler(SystemChannels.skia, (m) async {
      topes.add((m.arguments as int) >> 20);
      return null;
    });
  });

  testWidgets('no molesta por debajo del tope y suelta antes de llegar a 150 MB', (t) async {
    final g = GuardaMemoria(motor);
    await t.pump(const Duration(seconds: 11));
    expect(limpiezas, 0);
    expect(topes, [24]);

    pssMb = kTopeMemoriaMb - 5;
    await t.pump(const Duration(seconds: 10));
    await t.pump();
    expect(limpiezas, 1);
    expect(topes, [24, 0, 24]);

    // Bajo del tope: no se aprieta mas.
    pssMb = 110;
    await t.pump(const Duration(seconds: 3));
    expect(limpiezas, 1);
    expect(motor.registro.last, contains('memoria: 145 → 110 MB'));
    g.dispose();
  });

  testWidgets('si limpiar no basta, se queda con lo minimo sin quitar las portadas', (t) async {
    pssMb = 200;
    final g = GuardaMemoria(motor);
    await t.pump(const Duration(seconds: 10));
    await t.pump(const Duration(seconds: 3));
    await t.pump();
    expect(limpiezas, 2);
    expect(topes.last, 8);
    expect(PaintingBinding.instance.imageCache.maximumSizeBytes, 3 << 20);
    expect(modoRendimiento.value, isFalse);
    g.dispose();
  });

  testWidgets('si ya no queda nada que soltar, deja de limpiar y no recarga las portadas en bucle', (t) async {
    pssMb = 200;
    final g = GuardaMemoria(motor);
    for (var i = 0; i < 120; i++) {
      await t.pump(const Duration(seconds: 5)); // diez minutos
    }
    expect(limpiezas, 3);

    // Solo si vuelve a crecer de verdad.
    pssMb = 230;
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(seconds: 5));
    }
    expect(limpiezas, 4);
    g.dispose();
  });

  testWidgets('el modo rendimiento recorta la memoria y quita las portadas que ya se ven', (t) async {
    final g = GuardaMemoria(Motor());
    await t.pumpWidget(const MaterialApp(home: Portada('https://i.scdn.co/image/x', semilla: 'x')));
    expect(find.byType(Image), findsOneWidget);

    modoRendimiento.value = true;
    await t.pump();
    await t.pump();
    expect(find.byType(Image), findsNothing);
    expect(limpiezas, 1);
    expect(topes.last, 8);
    expect(PaintingBinding.instance.imageCache.maximumSizeBytes, 1 << 20);
    modoRendimiento.value = false;
    g.dispose();
  });
}
