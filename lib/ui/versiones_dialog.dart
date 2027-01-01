import 'dart:async';

import 'package:flutter/material.dart';

import '../core/updater.dart';
import 'controles_neofy.dart';
import 'paneles_neofy.dart';
import 'texto_traducido.dart';
import 'track_tile.dart' show formatearFechaAdicion;

/// Enseña las versiones de la rama elegida y devuelve la que se quiere
/// instalar, o `null` si se cancela.
Future<VersionPublicada?> elegirVersionDeNeoFy(
  BuildContext context,
  Updater updater,
) async {
  final elegida = ValueNotifier<VersionPublicada?>(null);
  return mostrarPanelNeoFy<VersionPublicada>(
    context: context,
    key: const ValueKey('panel-versiones'),
    titulo: 'Instalar otra versión',
    ancho: 428,
    contenido: (ctx) => _ListaDeVersiones(updater: updater, elegida: elegida),
    acciones: (ctx) => [
      TextButton(
        onPressed: () => Navigator.of(ctx).pop(),
        child: const T('Cancelar'),
      ),
      ValueListenableBuilder(
        valueListenable: elegida,
        builder: (ctx, version, _) => FilledButton(
          onPressed: version == null
              ? null
              : () => Navigator.of(ctx).pop(version),
          child: const T('Instalar'),
        ),
      ),
    ],
  );
}

class _ListaDeVersiones extends StatefulWidget {
  const _ListaDeVersiones({required this.updater, required this.elegida});

  final Updater updater;
  final ValueNotifier<VersionPublicada?> elegida;

  @override
  State<_ListaDeVersiones> createState() => _ListaDeVersionesState();
}

class _ListaDeVersionesState extends State<_ListaDeVersiones> {
  List<VersionPublicada>? _versiones;
  bool _fallo = false;

  @override
  void initState() {
    super.initState();
    unawaited(_cargar());
  }

  Future<void> _cargar() async {
    try {
      final versiones = await widget.updater.otrasVersiones();
      if (mounted) setState(() => _versiones = versiones);
    } catch (e) {
      debugPrint('No se pudieron leer las versiones: $e');
      if (mounted) setState(() => _fallo = true);
    }
  }

  void _reintentar() {
    setState(() => _fallo = false);
    unawaited(_cargar());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final gris = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final versiones = _versiones;
    if (_fallo) {
      return Row(
        children: [
          Expanded(
            child: T('No se han podido cargar las versiones.', style: gris),
          ),
          const SizedBox(width: 12),
          OutlinedButton(
            onPressed: _reintentar,
            child: const T('Reintentar'),
          ),
        ],
      );
    }
    if (versiones == null) {
      return const SizedBox(
        height: 120,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (versiones.isEmpty) {
      return T('No hay otras versiones en esta rama.', style: gris);
    }
    return ValueListenableBuilder(
      valueListenable: widget.elegida,
      builder: (context, elegida, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 360),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: versiones.length,
                itemBuilder: (context, i) {
                  final version = versiones[i];
                  final fecha = formatearFechaAdicion(context, version.fecha);
                  return FilaOpcionNeoFy(
                    titulo: 'NeoFy ${version.version}',
                    detalle: fecha.isEmpty ? null : fecha,
                    elegida: version == elegida,
                    onTap: () => widget.elegida.value = version,
                  );
                },
              ),
            ),
          ),
          if (elegida != null && !elegida.seActualizaSola) ...[
            const SizedBox(height: 12),
            T(
              'Esta versión ya no encuentra actualizaciones. Para volver a una '
              'nueva tendrás que descargar el instalador.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
