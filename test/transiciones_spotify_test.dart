import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/settings.dart';
import 'package:neofy/ui/transiciones_ajustes.dart';

class _ConfigEnMemoria extends AppConfig {
  @override
  Future<void> save() async {}
}

void main() {
  test('ModoTransicion degrada automix a crossfade en el canal estable', () {
    expect(ModoTransicion.desdeValor('automix'), ModoTransicion.crossfade);
    expect(ModoTransicion.desdeValor('crossfade'), ModoTransicion.crossfade);
    expect(
      ModoTransicion.desdeValor('desactivado'),
      ModoTransicion.desactivado,
    );
    expect(ModoTransicion.desdeValor(null), ModoTransicion.desactivado);
  });

  testWidgets(
    'Ajustes activa Crossfade de hasta 12 segundos y lo entrega a librespot',
    (tester) async {
      final settings = Settings(_ConfigEnMemoria());
      final cambios = <(ModoTransicion, int)>[];
      settings.onCambioTransiciones = () async {
        cambios.add((settings.modoTransicion, settings.crossfadeSegundos));
      };
      addTearDown(settings.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ConfiguracionDeTransiciones(settings: settings),
          ),
        ),
      );

      expect(find.byType(Slider), findsNothing);
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();

      expect(find.byType(Slider), findsOneWidget);
      tester.widget<Slider>(find.byType(Slider)).onChanged!(12);
      await tester.pumpAndSettle();
      expect(find.text('12 s'), findsOneWidget);

      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(find.byType(Slider), findsNothing);

      expect(cambios, [
        (ModoTransicion.crossfade, 5),
        (ModoTransicion.crossfade, 12),
        (ModoTransicion.desactivado, 12),
      ]);
    },
  );
}
