import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../core/almacen.dart';
import '../core/canal.dart';
import '../core/updater.dart';
import '../core/version.dart';
import 'app.dart';
import 'tema.dart';

class PaginaAjustes extends StatefulWidget {
  const PaginaAjustes({super.key});

  @override
  State<PaginaAjustes> createState() => _PaginaAjustesState();
}

class _PaginaAjustesState extends State<PaginaAjustes> {
  String _motor = '…';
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
    s.olvidarCuenta();
    s.motor.sesionCerrada();
  }

  @override
  Widget build(BuildContext context) {
    final s = ServiciosScope.de(context);
    final c = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Ajustes')),
      body: ListenableBuilder(
        listenable: Listenable.merge([s.motor, s.ajustes, s.updater]),
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(kMargen, 4, kMargen, 32),
          children: [
            _Bloque('Cuenta', [
              ListTile(
                title: Text(s.motor.usuario ?? 'Sin sesión'),
                subtitle: Text(s.motor.conectado ? 'Conectado' : 'Conectando…'),
                trailing: TextButton(onPressed: _cerrarSesion, child: const Text('Cerrar sesión')),
              ),
            ]),
            _Bloque('Aspecto', [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Segmentado<ThemeMode>(
                  opciones: const {
                    ThemeMode.dark: 'Oscuro',
                    ThemeMode.light: 'Claro',
                    ThemeMode.system: 'Sistema',
                  },
                  valor: s.ajustes.brillo,
                  onCambio: s.ajustes.fijarBrillo,
                ),
              ),
              SwitchListTile(
                title: const Text('Modo rendimiento'),
                subtitle: const Text('Sin colores de portada ni animaciones y con menos memoria'),
                value: modoRendimiento.value,
                onChanged: s.ajustes.fijarRendimiento,
              ),
            ]),
            _Bloque('Actualizaciones', _actualizaciones(context, s)),
            _Bloque('Diagnóstico', [
              SwitchListTile(
                title: const Text('Señal de prueba (440 Hz)'),
                subtitle: const Text('Comprueba la salida de audio sin Spotify'),
                value: _tono,
                onChanged: (v) {
                  setState(() => _tono = v);
                  s.motor.tono(v);
                },
              ),
              ListTile(
                title: const Text('Versión'),
                subtitle: Text('$kVersion · $kCompilacion\n$_motor'),
              ),
              if (s.motor.registro.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: SelectableText(
                    s.motor.registro.reversed.take(12).join('\n'),
                    style: TextStyle(fontSize: 12, height: 1.4, color: c.onSurfaceVariant),
                  ),
                ),
            ]),
          ],
        ),
      ),
    );
  }

  List<Widget> _actualizaciones(BuildContext context, Servicios s) {
    final u = s.updater;
    final c = Theme.of(context).colorScheme;
    final texto = switch (u.estado) {
      EstadoActualizacion.reposo => 'Sin comprobar',
      EstadoActualizacion.buscando => 'Buscando…',
      EstadoActualizacion.alDia => 'Estás al día',
      EstadoActualizacion.disponible => 'Disponible ${u.versionDisponible}',
      EstadoActualizacion.descargando => 'Descargando ${(u.progreso * 100).round()} %',
      EstadoActualizacion.listaParaInstalar => 'Lista para instalar ${u.versionDisponible}',
      EstadoActualizacion.fallo => 'Error: ${u.error}',
    };
    return [
      ListTile(
        title: Text(texto),
        trailing: switch (u.estado) {
          EstadoActualizacion.disponible => FilledButton(onPressed: u.descargar, child: const Text('Descargar')),
          EstadoActualizacion.listaParaInstalar => FilledButton(onPressed: u.instalar, child: const Text('Instalar')),
          EstadoActualizacion.buscando || EstadoActualizacion.descargando => const SizedBox.square(
            dimension: 22,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
          _ => TextButton(onPressed: u.buscar, child: const Text('Buscar')),
        },
      ),
      if (u.estado == EstadoActualizacion.descargando) LinearProgressIndicator(value: u.progreso),
      if (u.estado == EstadoActualizacion.listaParaInstalar && u.error != null)
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(u.error!)),
      if (u.notas != null && u.estado == EstadoActualizacion.disponible)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            u.notas!,
            maxLines: 6,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: c.onSurfaceVariant),
          ),
        ),
      Padding(
        padding: const EdgeInsets.all(12),
        child: Segmentado<CanalActualizacion>(
          opciones: const {
            CanalActualizacion.estable: 'Estable',
            CanalActualizacion.preview: 'Preview',
          },
          valor: s.ajustes.canal,
          onCambio: (v) async {
            await s.ajustes.fijarCanal(v);
            await u.cambiarCanal(v);
          },
        ),
      ),
    ];
  }
}

class _Bloque extends StatelessWidget {
  const _Bloque(this.titulo, this.hijos);
  final String titulo;
  final List<Widget> hijos;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(titulo, style: Theme.of(context).textTheme.titleMedium),
        ),
        Material(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(kRadio),
          clipBehavior: Clip.antiAlias,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: hijos),
        ),
      ],
    ),
  );
}

/// Selector de opciones en una pieza, como `SegmentadoNeoFy` de escritorio.
class Segmentado<V> extends StatelessWidget {
  const Segmentado({super.key, required this.opciones, required this.valor, required this.onCambio});
  final Map<V, String> opciones;
  final V valor;
  final ValueChanged<V> onCambio;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(kRadio)),
      child: Row(
        children: [
          for (final MapEntry(key: v, value: texto) in opciones.entries)
            Expanded(
              child: Semantics(
                button: true,
                selected: v == valor,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onCambio(v),
                  child: AnimatedContainer(
                    duration: duracionNeoFy(context, kDuracionFeedback),
                    constraints: const BoxConstraints(minHeight: 40),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: v == valor ? c.surfaceContainerHighest : Colors.transparent,
                      borderRadius: BorderRadius.circular(kRadio - 2),
                    ),
                    child: Text(
                      texto,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: v == valor ? FontWeight.w600 : FontWeight.w400,
                        color: v == valor ? c.onSurface : c.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
