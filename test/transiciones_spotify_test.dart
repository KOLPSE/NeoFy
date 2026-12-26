import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/settings.dart';
import 'package:neofy/ui/controles_neofy.dart';
import 'package:neofy/ui/transiciones_ajustes.dart';

class _ConfigEnMemoria extends AppConfig {
  @override
  Future<void> save() async {}
}

void main() {
  testWidgets(
    'Ajustes activa Crossfade de 12 segundos y permite desactivarlo',
    (tester) async {
      final settings = Settings(_ConfigEnMemoria());
      final cambios = <(ModoTransicion, int)>[];
      settings.onCambioTransiciones = () async {
        cambios.add((settings.modoTransicion, settings.crossfadeSegundos));
      };
      addTearDown(settings.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ConfiguracionDeTransiciones(settings: settings)),
        ),
      );

      Future<void> elegir(String etiqueta) async {
        await tester.tap(find.byType(SelectorNeoFy<ModoTransicion>));
        await tester.pumpAndSettle();
        expect(find.widgetWithText(MenuItemButton, 'AutoMix'), findsNothing);
        await tester.tap(find.widgetWithText(MenuItemButton, etiqueta));
        await tester.pumpAndSettle();
      }

      await elegir('Crossfade');
      tester.widget<Slider>(find.byType(Slider)).onChanged!(12);
      await tester.pumpAndSettle();
      expect(find.text('12 s'), findsOneWidget);

      await elegir('Desactivado');
      expect(find.byType(Slider), findsNothing);
      expect(cambios, [
        (ModoTransicion.crossfade, 5),
        (ModoTransicion.crossfade, 12),
        (ModoTransicion.desactivado, 12),
      ]);
    },
  );
}
