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
              trailing: DropdownButton<ModoTransicion>(
                value: modo,
                items: const [
                  DropdownMenuItem(
                    value: ModoTransicion.desactivado,
                    child: T('Desactivado'),
                  ),
                  DropdownMenuItem(
                    value: ModoTransicion.crossfade,
                    child: T('Crossfade'),
                  ),
                  DropdownMenuItem(
                    value: ModoTransicion.automix,
                    child: T('AutoMix'),
                  ),
                ],
                onChanged: (valor) {
                  if (valor != null) _guardar(context, valor, segundos);
                },
              ),
            ),
            if (modo == ModoTransicion.automix)
              T(
                'AutoMix ajusta la mezcla al ritmo de las canciones y usa Crossfade cuando el ritmo no coincide.',
                style: theme.textTheme.bodySmall,
              ),
            if (modo != ModoTransicion.desactivado) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: T(
                      modo == ModoTransicion.automix
                          ? 'Duración de respaldo'
                          : 'Duración de Crossfade',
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
                onChanged: (valor) => _guardar(context, modo, valor.round()),
              ),
            ],
          ],
        );
      },
    );
  }
}
