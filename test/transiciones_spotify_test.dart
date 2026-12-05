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
  testWidgets(
    'Ajustes entrega Crossfade de 12 segundos y AutoMix a librespot',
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

      Finder selector() => find.byType(DropdownButton<ModoTransicion>);
      tester.widget<DropdownButton<ModoTransicion>>(selector()).onChanged!(
        ModoTransicion.crossfade,
      );
      await tester.pumpAndSettle();
      tester.widget<Slider>(find.byType(Slider)).onChanged!(12);
      await tester.pumpAndSettle();
      expect(find.text('12 s'), findsOneWidget);

      tester.widget<DropdownButton<ModoTransicion>>(selector()).onChanged!(
        ModoTransicion.automix,
      );
      await tester.pumpAndSettle();
      expect(cambios, [
        (ModoTransicion.crossfade, 5),
        (ModoTransicion.crossfade, 12),
        (ModoTransicion.automix, 12),
      ]);
    },
  );
}
