import 'package:flutter/material.dart';

import '../core/idioma.dart';
import '../core/motor.dart';
import '../core/web_api.dart';
import 'app.dart';
import 'menu.dart';
import 'reproductor.dart';
import 'tema.dart';
import 'widgets.dart';

/// Lo que viene despues. Se pide al abrir y al cambiar de cancion, sin sondeos.
class PaginaCola extends StatefulWidget {
  const PaginaCola({super.key});

  @override
  State<PaginaCola> createState() => _PaginaColaState();
}

class _PaginaColaState extends State<PaginaCola> {
  late final Motor _motor = ServiciosScope.de(context).motor;
  List<Item>? _items;
  Object? _error;
  String? _uri;
  int _peticion = 0;

  @override
  void initState() {
    super.initState();
    _uri = _motor.pista?.uri;
    _motor.addListener(_alCambiar);
    _cargar();
  }

  void _alCambiar() {
    if (_motor.pista?.uri == _uri) return;
    _uri = _motor.pista?.uri;
    _cargar();
  }

  Future<void> _cargar() async {
    final n = ++_peticion;
    try {
      final items = await ServiciosScope.de(context).api.cola();
      if (mounted && n == _peticion) {
        setState(() {
          _items = items;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted && n == _peticion) setState(() => _error = e);
    }
  }

  @override
  void dispose() {
    _motor.removeListener(_alCambiar);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _motor,
    builder: (context, _) {
      final p = _motor.pista;
      final items = _items;
      return FondoReproductor(
        pista: p,
        child: Builder(
          builder: (context) => Column(
            children: [
              CabeceraReproductor(titulo: tr('Cola'), cerrar: tr('Cerrar cola')),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    if (p != null) ...[
                      _titulo(context, tr('Sonando')),
                      FilaItem(
                        titulo: p.nombre,
                        subtitulo: p.artistas,
                        portada: Portada(p.portada, semilla: p.uri),
                        activa: true,
                        sonando: _motor.estado == EstadoReproduccion.sonando,
                        onTap: _motor.alternar,
                      ),
                    ],
                    if (_error != null)
                      Aviso('$_error', accion: tr('Reintentar'), alPulsar: _cargar)
                    else if (items == null)
                      const Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (items.isEmpty)
                      Aviso(tr('No hay nada más en la cola.'))
                    else ...[
                      _titulo(context, tr('A continuación')),
                      for (final (i, t) in items.indexed)
                        FilaItem.deItem(
                          t,
                          conTipo: false,
                          onTap: () => _motor.saltar(i + 1),
                          onLongPress: () => mostrarMenu(context, t),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _titulo(BuildContext context, String t) => Padding(
    padding: const EdgeInsets.fromLTRB(kMargen, 16, kMargen, 4),
    child: Text(t, style: Theme.of(context).textTheme.titleMedium),
  );
}
