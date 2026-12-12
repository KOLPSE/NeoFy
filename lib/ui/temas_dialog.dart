import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_config.dart';
import '../core/settings.dart';
import '../core/tema_store.dart';
import '../core/temas_incluidos.dart';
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
            SegmentedButton<String>(
              showSelectedIcon: false,
              emptySelectionAllowed: true,
              segments: const [
                ButtonSegment<String>(
                  value: kIdTemaDelSistema,
                  icon: Icon(Icons.brightness_auto_outlined, size: 18),
                  label: T('Automático'),
                ),
                ButtonSegment<String>(
                  value: kIdTemaClaro,
                  icon: Icon(Icons.light_mode_outlined, size: 18),
                  label: T('Claro'),
                ),
                ButtonSegment<String>(
                  value: kIdTemaNocturno,
                  icon: Icon(Icons.dark_mode_outlined, size: 18),
                  label: T('Oscuro'),
                ),
              ],
              selected: seleccionado == kIdTemaExperimental
                  ? const <String>{}
                  : {seleccionado},
              onSelectionChanged: (sel) {
                if (sel.isEmpty) return;
                unawaited(temas.seleccionar(sel.first));
              },
            ),
            const SizedBox(height: 10),
            _TarjetaTemaExperimental(
              seleccionado: seleccionado == kIdTemaExperimental,
              onTap: () => unawaited(temas.seleccionar(kIdTemaExperimental)),
            ),
            const SizedBox(height: 10),
            ValueListenableBuilder<bool>(
              valueListenable: menusEnElemento,
              builder: (context, activo, _) => SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: activo,
                onChanged: (v) => unawaited(settings.setMenusEnElemento(v)),
                title: const T('Menús dentro del elemento'),
                subtitle: T(
                  'Los menús se despliegan ocupando el hueco del propio '
                  'elemento en vez de flotar encima.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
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
