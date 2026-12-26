import 'dart:async';

import 'package:flutter/material.dart';
import 'package:neofy_core/novedades.dart';

import 'texto_traducido.dart';

/// Se presenta antes de Inicio, sin esperar al catálogo ni a la red.
class NovedadesScreen extends StatefulWidget {
  const NovedadesScreen({
    super.key,
    required this.resumen,
    required this.continuar,
  });
  final Novedades resumen;
  final VoidCallback continuar;

  @override
  State<NovedadesScreen> createState() => _NovedadesScreenState();
}

class _NovedadesScreenState extends State<NovedadesScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.resumen.marcarVistas());
    });
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    final resumen = widget.resumen;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 536),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colores.surfaceContainer,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: colores.outlineVariant),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.auto_awesome_rounded,
                            color: colores.primary,
                            size: 28,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'NeoFy ${resumen.version}',
                              style: tema.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      for (final (titulo, icono, frases) in [
                        (
                          'Novedades de la versión',
                          Icons.add_rounded,
                          resumen.nuevas,
                        ),
                        (
                          'Correcciones',
                          Icons.check_rounded,
                          resumen.correcciones,
                        ),
                      ])
                        if (frases.isNotEmpty) ...[
                          const SizedBox(height: 22),
                          T(
                            titulo,
                            style: tema.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          for (final frase in frases)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(icono, color: colores.primary, size: 18),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: T(
                                      frase,
                                      style: tema.textTheme.bodyMedium,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      const SizedBox(height: 24),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton(
                          autofocus: true,
                          onPressed: widget.continuar,
                          child: const T('Entendido'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
