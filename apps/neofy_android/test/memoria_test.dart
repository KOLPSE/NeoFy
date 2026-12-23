import 'package:flutter/foundation.dart';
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

  testWidgets('si limpiar no basta, baja hasta el ultimo nivel sin quitar las portadas', (t) async {
    pssMb = 200;
    final g = GuardaMemoria(motor);
    await t.pumpWidget(const MaterialApp(home: Portada('https://i.scdn.co/image/x', semilla: 'x', tam: 200)));
    int ancho() => (t.widget<Image>(find.byType(Image)).image as ResizeImage).width!;
    expect(ancho(), 320);

    await t.pump(const Duration(seconds: 10));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(seconds: 2));
    }
    expect(limpiezas, 3);
    expect(topes.last, 4);
    expect(PaintingBinding.instance.imageCache.maximumSizeBytes, 1 << 20);
    expect(motor.registro.last, contains('nivel 3 de 3'));
    // Siguen ahi, a menor resolucion.
    expect(modoRendimiento.value, isFalse);
    expect(ancho(), 160);
    g.dispose();
  });

  testWidgets('no baja mas niveles de los necesarios', (t) async {
    pssMb = 145;
    final g = GuardaMemoria(motor);
    await t.pump(const Duration(seconds: 10));
    await t.pump(const Duration(seconds: 1));
    pssMb = 142; // la primera limpieza no llega
    await t.pump(const Duration(seconds: 1));
    pssMb = 120; // la segunda si
    await t.pump(const Duration(seconds: 2));
    await t.pump();
    expect(limpiezas, 2);
    expect(topes.last, 8);
    expect(portadasLigeras.value, isFalse);
    g.dispose();
  });

  testWidgets('por encima del tope insiste cada minuto, sin vaciar las portadas', (t) async {
    pssMb = 200;
    final g = GuardaMemoria(motor);
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    expect(limpiezas, 3);

    // Una portada ya vista tiene que seguir guardada tras diez minutos.
    final cache = PaintingBinding.instance.imageCache;
    final imagen = await t.runAsync(() => createTestImage(width: 8, height: 8, cache: false));
    cache.putIfAbsent('vista', () => OneFrameImageStreamCompleter(SynchronousFuture(ImageInfo(image: imagen!))));
    await t.pump();
    for (var i = 0; i < 600; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    expect(limpiezas, inInclusiveRange(11, 14));
    expect(cache.containsKey('vista'), isTrue);

    // En cuanto baja, deja de limpiar.
    pssMb = 120;
    await t.pump(const Duration(seconds: 3));
    final antes = limpiezas;
    for (var i = 0; i < 180; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    expect(limpiezas, antes);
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
