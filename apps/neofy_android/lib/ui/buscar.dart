import 'dart:async';

import 'package:flutter/material.dart';

import '../core/web_api.dart';
import 'app.dart';
import 'coleccion.dart';
import 'menu.dart';
import 'tema.dart';
import 'widgets.dart';

/// Ultima busqueda: volver a la pestaña la encuentra como estaba.
String _texto = '';
int _filtro = 0;
Map<String, List<Item>> _resultados = {};

class PestanaBuscar extends StatefulWidget {
  const PestanaBuscar({super.key});

  @override
  State<PestanaBuscar> createState() => _PestanaBuscarState();
}

class _PestanaBuscarState extends State<PestanaBuscar> {
  final _campo = TextEditingController(text: _texto);
  Timer? _espera;
  int _generacion = 0;
  bool _buscando = false;
  String? _error;

  static const _secciones = ['Canciones', 'Artistas', 'Álbumes', 'Listas'];

  @override
  void dispose() {
    _espera?.cancel();
    _campo.dispose();
    super.dispose();
  }

  void _cambio(String texto) {
    _texto = texto;
    _espera?.cancel();
    _generacion++;
    if (texto.trim().isEmpty) {
      setState(() {
        _resultados = {};
        _error = null;
        _buscando = false;
      });
      return;
    }
    setState(() {});
    // Espera a que se deje de escribir.
    _espera = Timer(const Duration(milliseconds: 450), _buscar);
  }

  Future<void> _buscar() async {
    final gen = ++_generacion;
    setState(() {
      _buscando = true;
      _error = null;
    });
    try {
      final r = await ServiciosScope.de(context).api.buscar(_texto.trim());
      if (mounted && gen == _generacion) setState(() => _resultados = r);
    } catch (e) {
      if (mounted && gen == _generacion) setState(() => _error = '$e');
    } finally {
      if (mounted && gen == _generacion) setState(() => _buscando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final visibles = [
      for (final (i, s) in _secciones.indexed)
        if ((_filtro == 0 || _filtro == i + 1) && (_resultados[s]?.isNotEmpty ?? false)) s,
    ];
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(kMargen, 12, kMargen, 8),
              child: TextField(
                controller: _campo,
                onChanged: _cambio,
                onSubmitted: (_) {
                  _espera?.cancel();
                  if (_texto.trim().isNotEmpty) _buscar();
                },
                textInputAction: TextInputAction.search,
                style: const TextStyle(fontSize: 16),
                decoration: InputDecoration(
                  hintText: '¿Qué quieres escuchar?',
                  hintStyle: TextStyle(color: c.onSurfaceVariant),
                  prefixIcon: Icon(Icons.search_rounded, color: c.onSurface),
                  suffixIcon: _texto.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Borrar',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            _campo.clear();
                            _cambio('');
                          },
                        ),
                  filled: true,
                  fillColor: c.surfaceContainerHigh,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  border: const OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(24)),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: const BorderRadius.all(Radius.circular(24)),
                    borderSide: BorderSide(color: c.onSurface, width: 1.5),
                  ),
                ),
              ),
            ),
            if (_resultados.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: FilaDeChips(
                  etiquetas: const ['Todo', ..._secciones],
                  elegido: _filtro,
                  onCambio: (i) => setState(() => _filtro = i),
                ),
              ),
            SizedBox(height: 2, child: _buscando ? const LinearProgressIndicator() : null),
            Expanded(
              child: _error != null
                  ? SingleChildScrollView(
                      child: Aviso(_error!, accion: 'Reintentar', alPulsar: _buscar),
                    )
                  : _texto.trim().isNotEmpty && visibles.isEmpty && !_buscando && _espera?.isActive != true
                  ? Aviso('Sin resultados para «${_texto.trim()}».')
                  : CustomScrollView(
                      key: PageStorageKey('buscar-$_filtro'),
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      slivers: [
                        for (final s in visibles) ...[
                          if (_filtro == 0)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(kMargen, 16, kMargen, 4),
                                child: Text(s, style: Theme.of(context).textTheme.titleLarge),
                              ),
                            ),
                          SliverList.builder(
                            itemCount: _filtro == 0
                                ? _resultados[s]!.length.clamp(0, 4)
                                : _resultados[s]!.length,
                            itemBuilder: (context, i) => _fila(context, _resultados[s]!, i),
                          ),
                        ],
                        const SliverToBoxAdapter(child: SizedBox(height: 24)),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fila(BuildContext context, List<Item> lista, int i) => lista[i].tipo == 'track'
      ? FilaPista(pista: lista[i], onTap: () => reproducirDesde(context, lista, i))
      : FilaItem.deItem(
          lista[i],
          onTap: () => abrirItem(context, lista[i]),
          onLongPress: () => mostrarMenu(context, lista[i]),
        );
}
