import 'package:flutter/material.dart';

import '../core/app_config.dart';
import '../core/settings.dart';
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
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final activo = settings.modoTransicion == ModoTransicion.crossfade;
        final segundos = settings.crossfadeSegundos;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const T('Crossfade entre canciones'),
              subtitle: const T(
                'Se aplica al reproducir en el dispositivo NeoFy.',
              ),
              value: activo,
              onChanged: (valor) => _guardar(
                context,
                valor ? ModoTransicion.crossfade : ModoTransicion.desactivado,
                segundos,
              ),
            ),
            if (activo) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: T(
                      'Duración de Crossfade',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  Text('$segundos s', style: theme.textTheme.labelMedium),
                ],
              ),
              Slider(
                value: segundos.toDouble(),
                min: kCrossfadeMinSegundos.toDouble(),
                max: kCrossfadeMaxSegundos.toDouble(),
                divisions: kCrossfadeMaxSegundos - kCrossfadeMinSegundos,
                label: '$segundos s',
                onChanged: (valor) => _guardar(
                  context,
                  ModoTransicion.crossfade,
                  valor.round(),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
