import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_config.dart';
import '../core/settings.dart';
import 'texto_traducido.dart';

/// Selector de modo de transición entre pistas y duración del crossfade.
class ConfiguracionDeTransiciones extends StatelessWidget {
  const ConfiguracionDeTransiciones({
    super.key,
    required this.settings,
    this.compacto = false,
  });

  final Settings settings;
  final bool compacto;

  String _descripcion(ModoTransicion modo) => switch (modo) {
    ModoTransicion.desactivado =>
      'Reproduce las pistas una tras otra sin solapamiento.',
    ModoTransicion.crossfade =>
      'Desfase simple (crossfade) entre la pista saliente y la entrante.',
    ModoTransicion.automix =>
      'Transición inteligente estilo DJ (AutoMix) con mezcla armónica y de ritmo.',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedBuilder(
      animation: settings,
      builder: (context, _) {
        final modo = settings.modoTransicion;
        final segundos = settings.crossfadeSegundos;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!compacto) ...[
              T(
                'Transiciones entre canciones',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 8),
            ],
            SegmentedButton<ModoTransicion>(
              showSelectedIcon: false,
              direction: compacto ? Axis.vertical : Axis.horizontal,
              selected: {modo},
              onSelectionChanged: (seleccion) {
                unawaited(settings.setModoTransicion(seleccion.single));
              },
              segments: const [
                ButtonSegment(
                  value: ModoTransicion.desactivado,
                  label: T('Desactivado'),
                ),
                ButtonSegment(
                  value: ModoTransicion.crossfade,
                  label: T('Crossfade'),
                ),
                ButtonSegment(
                  value: ModoTransicion.automix,
                  label: T('AutoMix'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            T(
              _descripcion(modo),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            T(
              'Disponible en la reproducción libre mediante YouTube.',
              style: theme.textTheme.bodySmall,
            ),
            if (modo == ModoTransicion.automix)
              T(
                'Si no hay análisis de audio, se aplica el desfase configurado.',
                style: theme.textTheme.bodySmall,
              ),
            if (modo == ModoTransicion.crossfade) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: T(
                      'Duración del desfase',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  Text(
                    '$segundos s',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              Slider(
                value: segundos.toDouble(),
                min: kCrossfadeMinSegundos.toDouble(),
                max: kCrossfadeMaxSegundos.toDouble(),
                divisions: kCrossfadeMaxSegundos - kCrossfadeMinSegundos,
                label: '$segundos s',
                onChanged: (valor) =>
                    unawaited(settings.setCrossfadeSegundos(valor.round())),
              ),
            ],
          ],
        );
      },
    );
  }
}
