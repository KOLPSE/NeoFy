import 'package:flutter/material.dart';

import '../core/app_config.dart';
import '../core/settings.dart';
import 'controles_neofy.dart';
import 'texto_traducido.dart';

class ConfiguracionDeTransiciones extends StatelessWidget {
  const ConfiguracionDeTransiciones({
    super.key,
    required this.settings,
    this.admiteAutomix = true,
  });

  final Settings settings;

  /// AutoMix lo aplica `librespot` (Premium). En Free el respaldo solo sabe
  /// hacer Crossfade, así que no se ofrece.
  final bool admiteAutomix;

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
        // Un AutoMix guardado de una sesión Premium se muestra y se aplica
        // como Crossfade cuando no está disponible.
        final modo =
            !admiteAutomix && settings.modoTransicion == ModoTransicion.automix
            ? ModoTransicion.crossfade
            : settings.modoTransicion;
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
                opciones: [
                  const OpcionSelector(
                    valor: ModoTransicion.desactivado,
                    etiqueta: 'Desactivado',
                  ),
                  const OpcionSelector(
                    valor: ModoTransicion.crossfade,
                    etiqueta: 'Crossfade',
                  ),
                  if (admiteAutomix)
                    const OpcionSelector(
                      valor: ModoTransicion.automix,
                      etiqueta: 'AutoMix',
                    ),
                ],
                onChanged: (valor) => _guardar(context, valor, segundos),
              ),
            ),
            if (modo == ModoTransicion.automix)
              T(
                'AutoMix ajusta la mezcla al ritmo de las canciones y usa Crossfade cuando el ritmo no coincide.',
                style: theme.textTheme.bodySmall,
              ),
            if (modo != ModoTransicion.desactivado) ...[
              const SizedBox(height: 8),
              DeslizadorNeoFy(
                etiqueta: modo == ModoTransicion.automix
                    ? 'Duración de respaldo'
                    : 'Duración de Crossfade',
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
