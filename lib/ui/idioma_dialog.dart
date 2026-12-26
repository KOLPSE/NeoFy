import 'dart:async';

import 'package:flutter/material.dart';

import '../core/idiomas_spotify.dart';
import '../core/settings.dart';
import 'controles_neofy.dart';
import 'texto_traducido.dart';
import 'paneles_neofy.dart';

class BotonDeIdioma extends StatelessWidget {
  const BotonDeIdioma({super.key, required this.settings});

  final Settings settings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedBuilder(
      animation: settings,
      builder: (context, _) {
        return Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  T('Idioma', style: theme.textTheme.bodyMedium),
                  const SizedBox(height: 2),
                  Text(
                    nombreIdiomaPreferido(settings.idiomaPreferido),
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton(
              onPressed: () => unawaited(mostrarSelectorDeIdioma(context, settings)),
              child: T('Cambiar'),
            ),
          ],
        );
      },
    );
  }
}

Future<void> mostrarSelectorDeIdioma(BuildContext context, Settings settings) {
  return mostrarPanelNeoFy<void>(
    context: context,
    key: const ValueKey('panel-idioma-spotify'),
    titulo: 'Idioma de Spotify',
    ancho: 468,
    contenido: (ctx) => _DialogoDeIdioma(settings: settings),
    acciones: (ctx) => [
      TextButton(
        onPressed: () => Navigator.of(ctx).pop(),
        child: T('Cerrar'),
      ),
    ],
  );
}

class _DialogoDeIdioma extends StatefulWidget {
  const _DialogoDeIdioma({required this.settings});

  final Settings settings;

  @override
  State<_DialogoDeIdioma> createState() => _DialogoDeIdiomaState();
}

class _DialogoDeIdiomaState extends State<_DialogoDeIdioma> {
  final _busqueda = TextEditingController();
  final _focoBusqueda = FocusNode();
  String _filtro = '';
  List<IdiomaSpotify> _filtrados = idiomasFiltrados('');

  @override
  void initState() {
    super.initState();
    _busqueda.addListener(_alCambiarBusqueda);
  }

  void _alCambiarBusqueda() {
    if (_busqueda.text == _filtro) return;
    setState(() {
      _filtro = _busqueda.text;
      _filtrados = idiomasFiltrados(_filtro);
    });
  }

  @override
  void dispose() {
    _busqueda.removeListener(_alCambiarBusqueda);
    _focoBusqueda.dispose();
    _busqueda.dispose();
    super.dispose();
  }

  Future<void> _elegir(String codigo) async {
    await widget.settings.setIdiomaPreferido(codigo);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final preferido = widget.settings.idiomaPreferido;
    final lista = _filtrados;

    return SizedBox(
        width: 420,
        height: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CampoTextoTraducido(
              controller: _busqueda,
              focusNode: _focoBusqueda,
              label: '',
              hint: 'Buscar idioma o código (es_ES, en_US…)',
              prefixIcon: const Icon(Icons.search, size: 20),
              border: const OutlineInputBorder(),
            ),
            const SizedBox(height: 8),
            T(
              'Formato de la API de Spotify: idioma_PAÍS. Si no hay traducción, '
              'Spotify responde en inglés americano.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ListView.builder(
                itemCount: lista.isEmpty ? 3 : lista.length + 2,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return _FilaDeIdioma(
                      nombre: nombreIdiomaPreferido(kIdiomaSistema),
                      codigo: 'Automático',
                      elegido: preferido.isEmpty,
                      onTap: () => _elegir(kIdiomaSistema),
                    );
                  }
                  if (index == 1) return const Divider(height: 16);
                  if (lista.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: T(
                        'Ningún idioma coincide con «$_filtro».',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    );
                  }
                  final idioma = lista[index - 2];
                  return _FilaDeIdioma(
                    nombre: idioma.nombre,
                    codigo: idioma.codigo,
                    elegido: preferido == idioma.codigo,
                    onTap: () => _elegir(idioma.codigo),
                  );
                },
              ),
            ),
          ],
        ),
      );
  }
}

class _FilaDeIdioma extends StatelessWidget {
  const _FilaDeIdioma({
    required this.nombre,
    required this.codigo,
    required this.elegido,
    required this.onTap,
  });

  final String nombre;
  final String codigo;
  final bool elegido;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FilaOpcionNeoFy(
      titulo: nombre,
      detalle: codigo,
      traducirDetalle: codigo == 'Automático',
      elegida: elegido,
      onTap: onTap,
    );
  }
}
