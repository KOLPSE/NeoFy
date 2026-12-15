import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_config.dart';
import '../core/settings.dart';
import '../core/tema_store.dart';
import '../core/temas_incluidos.dart';
import 'controles_neofy.dart';
import 'texto_traducido.dart';

class BotonDeTemas extends StatelessWidget {
  const BotonDeTemas({super.key, required this.temas, required this.settings});

  final TemaStore temas;
  final Settings settings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedBuilder(
      animation: temas,
      builder: (context, _) {
        final seleccionado = temas.siguiendoAlSistema
            ? kIdTemaDelSistema
            : temas.idSeleccionado;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            T('Tema', style: theme.textTheme.bodyMedium),
            const SizedBox(height: 2),
            T(
              'Elige entre NeoFy Claro, NeoFy Nocturno o seguir la apariencia del sistema.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            SegmentadoNeoFy<String>(
              segmentos: const [
                SegmentoNeoFy(
                  valor: kIdTemaDelSistema,
                  icono: Icons.brightness_auto_outlined,
                  etiqueta: 'Automático',
                ),
                SegmentoNeoFy(
                  valor: kIdTemaClaro,
                  icono: Icons.light_mode_outlined,
                  etiqueta: 'Claro',
                ),
                SegmentoNeoFy(
                  valor: kIdTemaNocturno,
                  icono: Icons.dark_mode_outlined,
                  etiqueta: 'Oscuro',
                ),
              ],
              seleccion:
                  seleccionado == kIdTemaExperimental ? null : seleccionado,
              onChanged: (valor) => unawaited(temas.seleccionar(valor)),
            ),
            const SizedBox(height: 10),
            _TarjetaTemaExperimental(
              seleccionado: seleccionado == kIdTemaExperimental,
              onTap: () => unawaited(temas.seleccionar(kIdTemaExperimental)),
            ),
            const SizedBox(height: 10),
            ValueListenableBuilder<bool>(
              valueListenable: menusEnElemento,
              builder: (context, activo, _) => FilaInterruptorNeoFy(
                valor: activo,
                onChanged: (v) => unawaited(settings.setMenusEnElemento(v)),
                titulo: 'Menús dentro del elemento',
                subtitulo:
                    'Los menús se despliegan ocupando el hueco del propio '
                    'elemento en vez de flotar encima.',
              ),
            ),
          ],
        );
      },
    );
  }
}

class _TarjetaTemaExperimental extends StatelessWidget {
  const _TarjetaTemaExperimental({
    required this.seleccionado,
    required this.onTap,
  });

  final bool seleccionado;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colores = theme.colorScheme;
    return Material(
      color: seleccionado
          ? colores.primaryContainer.withValues(alpha: 0.35)
          : colores.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: seleccionado ? colores.primary : colores.outlineVariant,
          width: seleccionado ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(
                Icons.science_outlined,
                size: 20,
                color: seleccionado ? colores.primary : colores.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'NeoFy Experimental',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    T(
                      'Interfaz 1:1 en pruebas sin modificar los temas estables.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colores.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                seleccionado
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 20,
                color: seleccionado ? colores.primary : colores.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
