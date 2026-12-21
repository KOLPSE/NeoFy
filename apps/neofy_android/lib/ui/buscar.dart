import 'dart:async';

import 'package:flutter/material.dart';

import '../core/web_api.dart';
import 'app.dart';
import 'biblioteca.dart';
import 'carpetas.dart';
import 'widgets.dart';

class PestanaBuscar extends StatefulWidget {
  const PestanaBuscar({super.key});

  @override
  State<PestanaBuscar> createState() => _PestanaBuscarState();
}

class _PestanaBuscarState extends State<PestanaBuscar> {
  Timer? _espera;
  int _generacion = 0;
  Map<String, List<Item>> _resultados = {};
  bool _buscando = false;
  String? _error;

  @override
  void dispose() {
    _espera?.cancel();
    super.dispose();
  }

  void _cambio(String texto) {
    _espera?.cancel();
    if (texto.trim().isEmpty) {
      setState(() { _resultados = {}; _error = null; });
      return;
    }
    // Espera a que se deje de escribir y descarta respuestas obsoletas.
    _espera = Timer(const Duration(milliseconds: 450), () async {
      final gen = ++_generacion;
      setState(() { _buscando = true; _error = null; });
      try {
        final r = await ServiciosScope.de(context).api.buscar(texto.trim());
        if (mounted && gen == _generacion) setState(() => _resultados = r);
      } catch (e) {
        if (mounted && gen == _generacion) setState(() => _error = '$e');
      } finally {
        if (mounted && gen == _generacion) setState(() => _buscando = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final secciones = _resultados.entries.where((e) => e.value.isNotEmpty).toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            onChanged: _cambio,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Canciones, álbumes, artistas, listas',
              border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(24))),
            ),
          ),
        ),
        if (_buscando) const LinearProgressIndicator(),
        if (_error != null) Padding(padding: const EdgeInsets.all(16), child: Text(_error!, style: const TextStyle(color: Colors.redAccent))),
        Expanded(
          child: ListView(
            children: [
              for (final seccion in secciones) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text(seccion.key, style: Theme.of(context).textTheme.titleMedium),
                ),
                for (final item in seccion.value)
                  FilaItem(
                    item: item,
                    alPulsar: () => abrirItem(context, item),
                    alMantener: item.tipo == 'playlist' ? () => agregarACarpeta(context, item) : null,
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
