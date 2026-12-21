import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../core/canal.dart';
import '../core/updater.dart';
import '../core/version.dart';
import 'app.dart';

class PestanaAjustes extends StatefulWidget {
  const PestanaAjustes({super.key});

  @override
  State<PestanaAjustes> createState() => _PestanaAjustesState();
}

class _PestanaAjustesState extends State<PestanaAjustes> {
  String _motor = '...';
  bool _tono = false;

  @override
  void initState() {
    super.initState();
    ServiciosScope.de(context).motor.version().then((v) {
      if (mounted) setState(() => _motor = v);
    });
  }

  Future<void> _cerrarSesion() async {
    final s = ServiciosScope.de(context);
    await s.motor.desconectar();
    // Olvida la sesion guardada en el movil: la proxima vez se pide autorizar.
    final dir = await s.motor.dirDatos();
    for (final sub in ['cred', 'vol', 'audio']) {
      final d = Directory(p.join(dir, sub));
      if (await d.exists()) await d.delete(recursive: true);
    }
    s.motor.sesionCerrada();
  }

  @override
  Widget build(BuildContext context) {
    final s = ServiciosScope.de(context);
    return ListView(
      children: [
        ListenableBuilder(
          listenable: s.motor,
          builder: (_, _) => ListTile(
            leading: const Icon(Icons.account_circle),
            title: Text(s.motor.usuario ?? 'Sin sesión'),
            subtitle: Text(s.motor.dispositivo == null ? 'Conectando…' : 'Este móvil es un dispositivo de reproducción'),
            trailing: TextButton(onPressed: _cerrarSesion, child: const Text('Cerrar sesión')),
          ),
        ),
        const Divider(),
        _Actualizaciones(s: s),
        const Divider(),
        const ListTile(title: Text('Diagnóstico')),
        SwitchListTile(
          secondary: const Icon(Icons.graphic_eq),
          title: const Text('Señal de prueba (440 Hz)'),
          subtitle: const Text('Comprueba la salida de audio sin Spotify'),
          value: _tono,
          onChanged: (v) {
            setState(() => _tono = v);
            s.motor.tono(v);
          },
        ),
        ListTile(
          leading: const Icon(Icons.info_outline),
          title: Text('NeoFy Android $kVersion'),
          subtitle: Text('Compilación $kCompilacion\nMotor: $_motor'),
        ),
        ListenableBuilder(
          listenable: s.motor,
          builder: (_, _) => s.motor.registro.isEmpty
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.all(16),
                  child: SelectableText(
                    s.motor.registro.reversed.take(12).join('\n'),
                    style: const TextStyle(fontSize: 11, color: Colors.white60),
                  ),
                ),
        ),
      ],
    );
  }
}

class _Actualizaciones extends StatelessWidget {
  const _Actualizaciones({required this.s});
  final Servicios s;

  @override
  Widget build(BuildContext context) {
    final u = s.updater;
    return ListenableBuilder(
      listenable: Listenable.merge([u, s.ajustes]),
      builder: (context, _) {
        final texto = switch (u.estado) {
          EstadoActualizacion.reposo => 'Sin comprobar',
          EstadoActualizacion.buscando => 'Buscando…',
          EstadoActualizacion.alDia => 'Estás al día ($kVersion)',
          EstadoActualizacion.disponible => 'Disponible ${u.versionDisponible}',
          EstadoActualizacion.descargando => 'Descargando ${(u.progreso * 100).round()} %',
          EstadoActualizacion.listaParaInstalar => 'Lista para instalar ${u.versionDisponible}',
          EstadoActualizacion.fallo => 'Error: ${u.error}',
        };
        return Column(
          children: [
            ListTile(
              leading: const Icon(Icons.system_update),
              title: const Text('Actualizaciones'),
              subtitle: Text(texto),
              trailing: switch (u.estado) {
                EstadoActualizacion.disponible => FilledButton(onPressed: u.descargar, child: const Text('Descargar')),
                EstadoActualizacion.listaParaInstalar => FilledButton(onPressed: u.instalar, child: const Text('Instalar')),
                EstadoActualizacion.buscando || EstadoActualizacion.descargando => const SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                _ => TextButton(onPressed: u.buscar, child: const Text('Buscar')),
              },
            ),
            if (u.estado == EstadoActualizacion.descargando)
              LinearProgressIndicator(value: u.progreso),
            if (u.estado == EstadoActualizacion.listaParaInstalar && u.error != null)
              Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(u.error!)),
            if (u.notas != null && u.estado == EstadoActualizacion.disponible)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(u.notas!, maxLines: 6, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.white70)),
              ),
            SegmentedButton<CanalActualizacion>(
              segments: const [
                ButtonSegment(value: CanalActualizacion.estable, label: Text('Estable')),
                ButtonSegment(value: CanalActualizacion.preview, label: Text('Preview')),
              ],
              selected: {s.ajustes.canal},
              onSelectionChanged: (v) async {
                await s.ajustes.fijarCanal(v.first);
                await u.cambiarCanal(v.first);
              },
            ),
          ],
        );
      },
    );
  }
}
