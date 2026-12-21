import 'dart:async';

import 'package:flutter/material.dart';

import '../core/idioma.dart';
import '../core/motor.dart';
import 'app.dart';
import 'hoja.dart';
import 'widgets.dart';

IconData _icono(String tipo) => switch (tipo) {
  'computer' => Icons.computer_rounded,
  'smartphone' => Icons.smartphone_rounded,
  'tablet' => Icons.tablet_rounded,
  'tv' || 'castvideo' => Icons.tv_rounded,
  _ => Icons.speaker_rounded,
};

/// Trae la musica a este movil. Si Spotify no puede pasarla, sigue con lo
/// ultimo que sono aqui.
Future<void> escucharAqui(Servicios s) async {
  final id = s.motor.dispositivo;
  try {
    if (id == null) throw const FormatException();
    await s.api.transferir(id, sonar: true);
    s.otroDispositivo.value = null;
  } catch (_) {
    if (s.motor.pista == null) rethrow;
    await s.motor.reproducir();
  }
}

Future<void> mostrarDispositivos(BuildContext context) {
  final s = ServiciosScope.de(context);
  final mensajero = ScaffoldMessenger.of(context);
  Future<void> pasar(BuildContext hoja, Future<void> Function() hacer) async {
    Navigator.pop(hoja);
    try {
      await hacer();
    } catch (e) {
      mensajero.showSnackBar(SnackBar(content: Text('${tr('No se pudo cambiar de dispositivo')}: $e')));
    }
  }

  final pedido = s.api.dispositivos();
  return mostrarHoja<void>(
    context,
    titulo: tr('Escuchar en'),
    opciones: (hoja) => [
      ListenableBuilder(
        listenable: s.motor,
        builder: (_, _) => OpcionHoja(
          icono: Icons.smartphone_rounded,
          texto: tr('Este móvil'),
          detalle: s.motor.conectado ? null : tr('Conectando…'),
          elegida: s.motor.aqui && s.otroDispositivo.value == null,
          onTap: () => pasar(hoja, () => escucharAqui(s)),
        ),
      ),
      FutureBuilder(
        future: pedido,
        builder: (context, r) {
          if (r.hasError) return Aviso('${r.error}');
          final otros = r.data?.where((d) => d.id != s.motor.dispositivo).toList();
          if (otros == null) {
            return const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          if (otros.isEmpty) {
            return Aviso(tr('Abre Spotify o NeoFy en otro dispositivo de tu cuenta para verlo aquí.'));
          }
          return Column(
            children: [
              for (final d in otros)
                OpcionHoja(
                  icono: _icono(d.tipo),
                  texto: d.nombre,
                  elegida: d.activo && !(s.motor.aqui && s.motor.estado == EstadoReproduccion.sonando),
                  onTap: () => pasar(hoja, () async {
                    await s.api.transferir(d.id, sonar: true);
                    s.otroDispositivo.value = d.nombre;
                  }),
                ),
            ],
          );
        },
      ),
    ],
  );
}

/// Apagado programado.
Future<void> mostrarTemporizador(BuildContext context) {
  final motor = ServiciosScope.de(context).motor;
  return mostrarHoja<void>(
    context,
    titulo: tr('Temporizador de apagado'),
    opciones: (hoja) {
      final hasta = motor.apagadoA;
      Widget opcion(String texto, int minutos, {bool elegida = false}) => OpcionHoja(
        texto: texto,
        elegida: elegida,
        onTap: () {
          Navigator.pop(hoja);
          unawaited(motor.programarApagado(minutos));
        },
      );
      return [
        if (hasta != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(tr('Se pausa a las {hora}', {'hora': TimeOfDay.fromDateTime(hasta).format(hoja)})),
          ),
        for (final m in const [15, 30, 45, 60, 90]) opcion(tr('{n} minutos', {'n': m}), m),
        opcion(tr('Al terminar lo que suena'), -1, elegida: motor.apagadoAlFinal),
        if (hasta != null || motor.apagadoAlFinal) opcion(tr('Quitar temporizador'), 0),
      ];
    },
  );
}
