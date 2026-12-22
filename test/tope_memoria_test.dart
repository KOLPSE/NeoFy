import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/resource_monitor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('al pasar del tope suelta memoria una vez, no en cada lectura', () async {
    var avisos = 0;
    final m = ResourceMonitor(
      pidsDeSidecars: () => const [],
      antesDePodar: () => avisos++,
    )..techoBytes = 1;
    addTearDown(m.dispose);
    m.start();
    expect(avisos, 1);
    m
      ..setVisible(false)
      ..setVisible(true);
    expect(avisos, 1);
  });

  test('por debajo del tope no se toca nada', () {
    var avisos = 0;
    final m = ResourceMonitor(
      pidsDeSidecars: () => const [],
      antesDePodar: () => avisos++,
    )..techoBytes = 1 << 40;
    addTearDown(m.dispose);
    m.start();
    expect(avisos, 0);
  });
}
