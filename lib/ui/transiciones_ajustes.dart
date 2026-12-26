import 'package:flutter/material.dart';

import '../core/app_config.dart';
import '../core/settings.dart';
import 'controles_neofy.dart';
import 'texto_traducido.dart';

class ConfiguracionDeTransiciones extends StatelessWidget {
  const ConfiguracionDeTransiciones({super.key, required this.settings});

  final Settings settings;

  Future<void> _guardar(
    BuildContext context,
    ModoTransicion modo,
    int segundos,
  ) async {
    try {
      await settings.setTransiciones(modo, segundos);
    } on Exception {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: T('No se pudieron aplicar las transiciones.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final modo = settings.modoTransicion;
        final segundos = settings.crossfadeSegundos;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const T('Transiciones entre canciones'),
              subtitle: const T(
                'Se aplican al reproducir en el dispositivo NeoFy.',
              ),
              trailing: SelectorNeoFy<ModoTransicion>(
                valor: modo,
                etiquetaSemantica: 'Transiciones entre canciones',
                opciones: const [
                  OpcionSelector(
                    valor: ModoTransicion.desactivado,
                    etiqueta: 'Desactivado',
                  ),
                  OpcionSelector(
                    valor: ModoTransicion.crossfade,
                    etiqueta: 'Crossfade',
                  ),
                ],
                onChanged: (valor) => _guardar(context, valor, segundos),
              ),
            ),
            if (modo != ModoTransicion.desactivado) ...[
              const SizedBox(height: 8),
              DeslizadorNeoFy(
                etiqueta: 'Duración de Crossfade',
                textoValor: '$segundos s',
                valor: segundos.toDouble(),
                min: kCrossfadeMinSegundos.toDouble(),
                max: kCrossfadeMaxSegundos.toDouble(),
                divisiones: kCrossfadeMaxSegundos - kCrossfadeMinSegundos,
                onChanged: (valor) => _guardar(context, modo, valor.round()),
              ),
            ],
          ],
        );
      },
    );
  }
}
