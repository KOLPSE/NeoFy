import 'dart:math' as m;

import 'package:flutter/material.dart';

import '../core/motor.dart';
import 'app.dart';
import 'widgets.dart';

/// Minirreproductor persistente. La vista ampliada se abre bajo demanda.
class MiniReproductor extends StatelessWidget {
  const MiniReproductor({super.key});

  @override
  Widget build(BuildContext context) {
    final motor = ServiciosScope.de(context).motor;
    return ListenableBuilder(
      listenable: motor,
      builder: (context, _) {
        final p = motor.pista;
        if (p == null) return const SizedBox.shrink();
        final suena = motor.estado == EstadoReproduccion.sonando;
        return Material(
          color: const Color(0xFF242424),
          child: InkWell(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                fullscreenDialog: true,
                builder: (_) => ServiciosScope(
                  servicios: ServiciosScope.de(context),
                  child: const Reproductor(),
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  Portada(p.portada, tam: 44),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.nombre, maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text(
                          p.artistas,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: Colors.white60),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: suena ? 'Pausa' : 'Reproducir',
                    icon: Icon(suena ? Icons.pause : Icons.play_arrow),
                    onPressed: motor.alternar,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class Reproductor extends StatefulWidget {
  const Reproductor({super.key});

  @override
  State<Reproductor> createState() => _ReproductorState();
}

class _ReproductorState extends State<Reproductor> {
  // El progreso se redibuja como maximo una vez por segundo y solo con la vista abierta.
  late final Stream<int> _reloj = Stream.periodic(const Duration(seconds: 1), (i) => i);
  double? _arrastre;

  String _fmt(int ms) {
    final s = ms ~/ 1000;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final motor = ServiciosScope.de(context).motor;
    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.transparent, title: const Text('Reproduciendo')),
      body: ListenableBuilder(
        listenable: motor,
        builder: (context, _) {
          final p = motor.pista;
          if (p == null) return const Center(child: Text('Nada en reproducción'));
          final suena = motor.estado == EstadoReproduccion.sonando;
          final ancho = MediaQuery.sizeOf(context).width - 64;
          return Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              children: [
                Portada(p.portada, tam: ancho.clamp(160, 360)),
                const SizedBox(height: 24),
                Text(p.nombre, style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
                Text(p.artistas, style: const TextStyle(color: Colors.white70), textAlign: TextAlign.center),
                const SizedBox(height: 16),
                StreamBuilder<int>(
                  stream: suena ? _reloj : const Stream.empty(),
                  builder: (_, _) {
                    final total = m.max(1.0, p.duracionMs.toDouble());
                    final pos = m.min(total, _arrastre ?? motor.posicionMs.toDouble());
                    return Column(
                      children: [
                        Slider(
                          value: pos,
                          max: total,
                          onChanged: (v) => setState(() => _arrastre = v),
                          onChangeEnd: (v) {
                            motor.buscarPosicion(v.round());
                            setState(() => _arrastre = null);
                          },
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [Text(_fmt(pos.round())), Text(_fmt(p.duracionMs))],
                        ),
                      ],
                    );
                  },
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(iconSize: 40, icon: const Icon(Icons.skip_previous), onPressed: motor.anterior),
                    IconButton.filled(
                      iconSize: 48,
                      icon: Icon(suena ? Icons.pause : Icons.play_arrow),
                      onPressed: motor.alternar,
                    ),
                    IconButton(iconSize: 40, icon: const Icon(Icons.skip_next), onPressed: motor.siguiente),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
