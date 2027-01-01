import 'dart:async';

import 'package:flutter/material.dart';

import '../core/updater.dart';
import 'controles_neofy.dart';
import 'paneles_neofy.dart';
import 'texto_traducido.dart';
import 'track_tile.dart' show formatearFechaAdicion;

/// La versión elegida y qué hacer con ella.
typedef EleccionDeVersion = ({
  VersionPublicada version,
  bool abrir,
  bool sinLogin,
});

/// Enseña todas las versiones publicadas y devuelve la elegida, o `null` si se
/// cancela. Con [sePuedenAbrir] ofrece también abrirlas sin instalarlas.
Future<EleccionDeVersion?> elegirVersionDeNeoFy(
  BuildContext context,
  Updater updater, {
  bool sePuedenAbrir = false,
}) async {
  final elegida = ValueNotifier<VersionPublicada?>(null);
  final sinLogin = ValueNotifier(true);
  return mostrarPanelNeoFy<EleccionDeVersion>(
    context: context,
    key: const ValueKey('panel-versiones'),
    titulo: 'Otras versiones',
    ancho: 468,
    contenido: (ctx) => _ListaDeVersiones(
      updater: updater,
      elegida: elegida,
      sinLogin: sinLogin,
      sePuedenAbrir: sePuedenAbrir,
    ),
    acciones: (ctx) => [
      TextButton(
        onPressed: () => Navigator.of(ctx).pop(),
        child: const T('Cancelar'),
      ),
      ValueListenableBuilder(
        valueListenable: elegida,
        builder: (ctx, version, _) {
          final abrible = sePuedenAbrir && version?.portable != null;
          VoidCallback? con({required bool abrir}) => version == null
              ? null
              : () => Navigator.of(ctx).pop((
                  version: version,
                  abrir: abrir,
                  sinLogin: sinLogin.value,
                ));
          if (!abrible) {
            return FilledButton(
              onPressed: con(abrir: false),
              child: const T('Instalar'),
            );
          }
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: con(abrir: false),
                child: const T('Instalar'),
              ),
              FilledButton(
                onPressed: con(abrir: true),
                child: const T('Abrir sin instalar'),
              ),
            ],
          );
        },
      ),
    ],
  );
}

class _ListaDeVersiones extends StatefulWidget {
  const _ListaDeVersiones({
    required this.updater,
    required this.elegida,
    required this.sinLogin,
    required this.sePuedenAbrir,
  });

  final Updater updater;
  final ValueNotifier<VersionPublicada?> elegida;
  final ValueNotifier<bool> sinLogin;
  final bool sePuedenAbrir;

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
      return T('No hay otras versiones.', style: gris);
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
          if (widget.sePuedenAbrir && elegida?.portable != null) ...[
            const SizedBox(height: 12),
            ValueListenableBuilder(
              valueListenable: widget.sinLogin,
              builder: (context, sinLogin, _) => FilaInterruptorNeoFy(
                titulo: 'Saltarse el login',
                subtitulo:
                    'Al abrirla sin instalar, entra con la sesión que ya '
                    'tienes y enseña tu biblioteca.',
                valor: sinLogin,
                onChanged: (valor) => widget.sinLogin.value = valor,
              ),
            ),
          ],
          if (elegida != null && !elegida.seActualizaSola) ...[
            const SizedBox(height: 12),
            T(
              'Si la instalas, puedes perder tus ajustes y para volver tendrás '
              'que descargar el instalador de la nueva.',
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
