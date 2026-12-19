import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_config.dart';
import '../core/settings.dart';
import '../core/tema_store.dart';
import '../core/temas.dart';
import '../core/temas_incluidos.dart';
import 'controles_neofy.dart';
import 'fila_biblioteca_spotify.dart' show textoFijoVisible;
import 'texto_traducido.dart';

/// Nombre visible de cada acento de [kAcentosDeInterfaz].
const Map<String, String> kNombresDeAcento = {
  '': 'Verde NeoFy',
  '#3D91F4': 'Azul',
  '#8D67AB': 'Morado',
  '#E8115B': 'Rosa',
  '#F59B23': 'Naranja',
  '#E22134': 'Rojo',
  '#1DB9A7': 'Turquesa',
};

/// Bloque «Apariencia» de Ajustes: diseño de la interfaz, brillo, acento y
/// los interruptores acotados (densidad, paneles, Modo Fluido y menús).
class BotonDeTemas extends StatelessWidget {
  const BotonDeTemas({super.key, required this.temas, required this.settings});

  final TemaStore temas;
  final Settings settings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tenue = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return AnimatedBuilder(
      animation: temas,
      builder: (context, _) {
        final clasico = temas.preset == PresetDeInterfaz.clasico;
        return LayoutBuilder(
          builder: (context, espacio) {
            final ancho = espacio.maxWidth;
            final iconos = ancho >= 390;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                T('Diseño de la interfaz', style: theme.textTheme.bodyMedium),
                const SizedBox(height: 2),
                T(
                  'Reducido muestra lo esencial para escuchar música. '
                  'Clásico recupera el diseño anterior.',
                  style: tenue,
                ),
                const SizedBox(height: 10),
                SegmentadoNeoFy<PresetDeInterfaz>(
                  key: const ValueKey('selector-preset-interfaz'),
                  segmentos: [
                    SegmentoNeoFy(
                      valor: PresetDeInterfaz.neofy,
                      icono: iconos ? Icons.space_dashboard_outlined : null,
                      etiqueta: 'NeoFy',
                      traducir: false,
                    ),
                    SegmentoNeoFy(
                      valor: PresetDeInterfaz.reducido,
                      icono: iconos ? Icons.view_agenda_outlined : null,
                      etiqueta: 'Reducido',
                    ),
                    SegmentoNeoFy(
                      valor: PresetDeInterfaz.clasico,
                      icono: iconos ? Icons.history_outlined : null,
                      etiqueta: 'Clásico',
                    ),
                  ],
                  seleccion: temas.preset,
                  onChanged: (v) => unawaited(temas.seleccionarPreset(v)),
                ),
                const SizedBox(height: 16),
                T('Brillo', style: theme.textTheme.bodyMedium),
                const SizedBox(height: 10),
                SegmentadoNeoFy<BrilloDeInterfaz>(
                  key: const ValueKey('selector-brillo-interfaz'),
                  segmentos: [
                    SegmentoNeoFy(
                      valor: BrilloDeInterfaz.sistema,
                      icono: iconos ? Icons.brightness_auto_outlined : null,
                      etiqueta: 'Automático',
                    ),
                    SegmentoNeoFy(
                      valor: BrilloDeInterfaz.claro,
                      icono: iconos ? Icons.light_mode_outlined : null,
                      etiqueta: 'Claro',
                    ),
                    SegmentoNeoFy(
                      valor: BrilloDeInterfaz.oscuro,
                      icono: iconos ? Icons.dark_mode_outlined : null,
                      etiqueta: 'Oscuro',
                    ),
                  ],
                  seleccion: temas.brillo,
                  onChanged: (v) => unawaited(temas.seleccionarBrillo(v)),
                ),
                const SizedBox(height: 16),
                T('Color de acento', style: theme.textTheme.bodyMedium),
                const SizedBox(height: 10),
                _SelectorDeAcento(
                  seleccionado: temas.acento,
                  onElegir: (hex) => unawaited(temas.seleccionarAcento(hex)),
                ),
                const SizedBox(height: 16),
                T('Densidad', style: theme.textTheme.bodyMedium),
                const SizedBox(height: 10),
                SegmentadoNeoFy<bool>(
                  key: const ValueKey('selector-densidad-interfaz'),
                  segmentos: const [
                    SegmentoNeoFy(
                      valor: false,
                      icono: Icons.density_medium_rounded,
                      etiqueta: 'Normal',
                    ),
                    SegmentoNeoFy(
                      valor: true,
                      icono: Icons.density_small_rounded,
                      etiqueta: 'Compacta',
                    ),
                  ],
                  seleccion: temas.densidadCompacta,
                  onChanged: (v) => unawaited(temas.setDensidadCompacta(v)),
                ),
                const SizedBox(height: 10),
                FilaInterruptorNeoFy(
                  key: const ValueKey('interruptor-paneles-separados'),
                  valor: temas.panelesSeparados,
                  onChanged: clasico
                      ? null
                      : (v) => unawaited(temas.setPanelesSeparados(v)),
                  titulo: 'Paneles separados',
                  subtitulo: clasico
                      ? 'Solo en los diseños NeoFy y Reducido.'
                      : 'Deja espacio entre la biblioteca, la lista y el reproductor.',
                ),
                const SizedBox(height: 6),
                ValueListenableBuilder<bool>(
                  valueListenable: modoRendimiento,
                  builder: (context, rendimiento, _) => FilaInterruptorNeoFy(
                    key: const ValueKey('interruptor-modo-fluido'),
                    valor: temas.modoFluido && !rendimiento,
                    onChanged: rendimiento
                        ? null
                        : (v) => unawaited(temas.setModoFluido(v)),
                    titulo: 'Modo Fluido',
                    subtitulo: rendimiento
                        ? 'No disponible con el modo rendimiento activo.'
                        : 'Anima las portadas al abrirlas y resalta los cambios en Me gusta y la cola.',
                  ),
                ),
                const SizedBox(height: 6),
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
      },
    );
  }
}

class _SelectorDeAcento extends StatelessWidget {
  const _SelectorDeAcento({required this.seleccionado, required this.onElegir});

  final String seleccionado;
  final ValueChanged<String> onElegir;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final verde = temaParaPreset(
      EstiloNeoFy.de(context).preset,
      oscuro: tema.brightness == Brightness.dark,
    ).colores.primario;
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final hex in kAcentosDeInterfaz)
          _MuestraDeAcento(
            key: ValueKey('acento-${hex.isEmpty ? 'serie' : hex}'),
            color: hex.isEmpty ? verde : parsearColor(hex)!,
            nombre: kNombresDeAcento[hex] ?? hex,
            elegido: hex == seleccionado,
            onTap: () => onElegir(hex),
          ),
      ],
    );
  }
}

class _MuestraDeAcento extends StatefulWidget {
  const _MuestraDeAcento({
    super.key,
    required this.color,
    required this.nombre,
    required this.elegido,
    required this.onTap,
  });

  final Color color;
  final String nombre;
  final bool elegido;
  final VoidCallback onTap;

  @override
  State<_MuestraDeAcento> createState() => _MuestraDeAcentoState();
}

class _MuestraDeAcentoState extends State<_MuestraDeAcento> {
  bool _foco = false;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final borde = widget.elegido || _foco
        ? esquema.onSurface
        : esquema.outlineVariant;
    return Tooltip(
      message: textoFijoVisible(context, widget.nombre),
      child: Semantics(
        button: true,
        selected: widget.elegido,
        label: widget.nombre,
        child: FocusableActionDetector(
          onShowFocusHighlight: (v) => setState(() => _foco = v),
          mouseCursor: SystemMouseCursors.click,
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                widget.onTap();
                return null;
              },
            ),
          },
          child: GestureDetector(
            onTap: widget.onTap,
            child: Container(
              width: 30,
              height: 30,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: borde,
                  width: widget.elegido || _foco ? 2 : 1,
                ),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: widget.color,
                  shape: BoxShape.circle,
                ),
                child: widget.elegido
                    ? Icon(
                        Icons.check_rounded,
                        size: 16,
                        color: contrasteSobre(widget.color),
                      )
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
