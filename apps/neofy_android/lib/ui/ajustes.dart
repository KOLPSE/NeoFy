import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../core/almacen.dart';
import '../core/canal.dart';
import '../core/idioma.dart';
import '../core/updater.dart';
import '../core/version.dart';
import 'app.dart';
import 'clave.dart';
import 'conectar_pc.dart';
import 'hoja.dart';
import 'menu.dart' show confirmar;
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
    if (!await confirmar(context, tr('¿Cerrar la sesión de Spotify en este móvil?'), tr('Cerrar sesión'))) return;
    await s.motor.desconectar();
    await s.auth.clave?.cerrar();
    await s.api.web?.cerrar();
    s.ajustes.recordarCuenta(null);
    // Olvida la sesion guardada en el movil: la proxima vez se pide autorizar.
    final dir = await s.motor.dirDatos();
    for (final sub in ['cred', 'vol', 'audio']) {
      final d = Directory(p.join(dir, sub));
      if (await d.exists()) await d.delete(recursive: true);
    }
    final ultima = File(p.join(dir, 'ultima.json'));
    if (await ultima.exists()) await ultima.delete();
    await s.ajustes.olvidarBusqueda();
    s.olvidarCuenta();
    s.motor.sesionCerrada();
  }

  @override
  Widget build(BuildContext context) {
    final s = ServiciosScope.de(context);
    final c = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Ajustes'))),
      body: ListenableBuilder(
        listenable: Listenable.merge([s.motor, s.ajustes, s.updater, ?s.auth.clave, ?s.youtube?.sesion]),
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(kMargen, 4, kMargen, 32),
          children: [
            _Bloque('Cuenta', [
              ListTile(
                title: Text(s.motor.usuario ?? tr('Sin sesión')),
                subtitle: Text(
                  [
                    tr(
                      s.motor.conectado
                          ? 'Conectado'
                          : s.motor.reconectando
                          ? 'Sin conexión, reintentando'
                          : 'Conectando…',
                    ),
                    if (s.motor.cuenta case final c?) c == 'premium' ? 'Premium' : 'Free',
                  ].join(' • '),
                ),
                trailing: TextButton(onPressed: _cerrarSesion, child: Text(tr('Cerrar sesión'))),
              ),
              if (s.youtube?.sesion case final yt?)
                ListTile(
                  title: const Text('YouTube Music'),
                  subtitle: Text(
                    tr(
                      yt.activa
                          ? 'Conectado'
                          : 'Sin conectar. La música sin Premium puede pedir esta cuenta.',
                    ),
                  ),
                  trailing: yt.activa
                      ? TextButton(onPressed: yt.cerrar, child: Text(tr('Cerrar sesión')))
                      : null,
                ),
              ListTile(
                leading: const Icon(Icons.qr_code_scanner_rounded),
                title: Text(tr('Conectar con el PC')),
                subtitle: Text(tr('Escanea el código QR de NeoFy en el PC y entra en las cuentas que falten')),
                onTap: () => conectarConPc(context),
              ),
              if (s.auth.clave case final k?)
                ListTile(
                  title: Text(tr('Tu API key de Spotify')),
                  subtitle: Text(
                    k.activa
                        ? tr('En uso: {id}', {'id': resumenDeClave(k.clientId)})
                        : tr(
                            k.rechazada
                                ? 'Spotify ya no la acepta. Toca para volver a entrar.'
                                : 'Carga tus listas sin compartir el límite de peticiones',
                          ),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PaginaClave())),
                ),
            ]),
            _Bloque('Aspecto', [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Segmentado<ThemeMode>(
                  opciones: {
                    ThemeMode.dark: tr('Oscuro'),
                    ThemeMode.light: tr('Claro'),
                    ThemeMode.system: tr('Sistema'),
                  },
                  valor: s.ajustes.brillo,
                  onCambio: s.ajustes.fijarBrillo,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                child: Segmentado<bool>(
                  opciones: {false: 'NeoFy', true: tr('Clásico')},
                  valor: aspecto.value.clasico,
                  onCambio: (v) => s.ajustes.fijarAspecto(clasico: v),
                ),
              ),
              const _Acentos(),
              SwitchListTile(
                title: Text(tr('Modo rendimiento')),
                subtitle: Text(tr('Cambia las portadas por cuadrados de color y quita las animaciones')),
                value: modoRendimiento.value,
                onChanged: s.ajustes.fijarRendimiento,
              ),
              _Eleccion(
                titulo: 'Idioma',
                valor: s.ajustes.idiomaElegido,
                opciones: {'': tr('Idioma del sistema'), ...kIdiomas},
                onCambio: s.ajustes.fijarIdioma,
              ),
            ]),
            _Bloque('Reproducción', [
              _Eleccion(
                titulo: 'Calidad del audio',
                valor: s.ajustes.calidad,
                opciones: {
                  for (final MapEntry(:key, :value) in kCalidades.entries) key: '${tr(value)} · $key kbit/s',
                },
                onCambio: (v) async {
                  await s.ajustes.fijarAudio(calidad: v);
                  await s.motor.rehacer();
                },
              ),
              _Eleccion(
                titulo: 'Transiciones',
                valor: s.ajustes.transicion,
                opciones: {
                  'desactivado': tr('Desactivado'),
                  'crossfade': tr('Crossfade'),
                },
                onCambio: (v) => s.ajustes.fijarTransicion(v, s.ajustes.segundosTransicion),
              ),
              if (s.ajustes.transicion == 'crossfade') const _Segundos(),
            ]),
            _Bloque('Almacenamiento', [
              _Eleccion(
                titulo: 'Música guardada en el móvil',
                detalle: 'Lo que ya ha sonado no se vuelve a descargar',
                valor: s.ajustes.cacheMb,
                opciones: {for (final mb in kTamanosCacheMb) mb: mb < 1024 ? '$mb MB' : '${mb ~/ 1024} GB'},
                onCambio: (v) async {
                  await s.ajustes.fijarAudio(cacheMb: v);
                  await s.motor.rehacer();
                },
              ),
              if (conPodcasts && s.descargas != null)
                SwitchListTile(
                  title: Text(tr('Borrar los episodios descargados al terminarlos')),
                  value: s.ajustes.borrarEscuchados,
                  onChanged: (v) => s.ajustes.fijarPodcasts(borrarEscuchados: v),
                ),
              const _Ocupado(),
            ]),
            _Bloque('Actualizaciones', _actualizaciones(context, s)),
            _Bloque('Diagnóstico', [
              SwitchListTile(
                title: Text(tr('Señal de prueba (440 Hz)')),
                subtitle: Text(tr('Comprueba la salida de audio sin Spotify')),
                value: _tono,
                onChanged: (v) {
                  setState(() => _tono = v);
                  s.motor.tono(v);
                },
              ),
              const _Consumo(),
              ListTile(
                title: Text(tr('Versión')),
                subtitle: Text('$kVersion · $kCompilacion\n$_motor'),
              ),
              ListTile(
                title: Text(tr('Licencias')),
                onTap: () => showLicensePage(
                  context: context,
                  useRootNavigator: true,
                  applicationName: 'NeoFy',
                  applicationVersion: kVersion,
                ),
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
      EstadoActualizacion.reposo => tr('Sin comprobar'),
      EstadoActualizacion.buscando => tr('Buscando…'),
      EstadoActualizacion.alDia => tr('Estás al día'),
      EstadoActualizacion.disponible => tr('Disponible {v}', {'v': u.versionDisponible}),
      EstadoActualizacion.descargando => tr('Descargando {n} %', {'n': (u.progreso * 100).round()}),
      EstadoActualizacion.listaParaInstalar => tr('Lista para instalar {v}', {'v': u.versionDisponible}),
      EstadoActualizacion.fallo => '${u.error}',
    };
    return [
      ListTile(
        title: Text(texto),
        trailing: switch (u.estado) {
          EstadoActualizacion.disponible => FilledButton(onPressed: u.descargar, child: Text(tr('Descargar'))),
          EstadoActualizacion.listaParaInstalar => FilledButton(onPressed: u.instalar, child: Text(tr('Instalar'))),
          EstadoActualizacion.buscando || EstadoActualizacion.descargando => const SizedBox.square(
            dimension: 22,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
          _ => TextButton(onPressed: u.buscar, child: Text(tr('Buscar'))),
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
          opciones: {
            CanalActualizacion.estable: tr('Estable'),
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

/// Lo que gasta NeoFy ahora mismo. Solo mide mientras se ve.
class _Consumo extends StatefulWidget {
  const _Consumo();

  @override
  State<_Consumo> createState() => _ConsumoState();
}

class _ConsumoState extends State<_Consumo> {
  late final AppLifecycleListener _ciclo;
  Timer? _reloj;
  bool _midiendo = false;
  Map<String, Object?> _ahora = const {};
  final _desdeAntes = Stopwatch();
  double? _cpu; // % de todo el procesador
  double? _red; // KB/s

  int _n(Map<String, Object?> m, String k) => (m[k] as num?)?.toInt() ?? 0;

  @override
  void initState() {
    super.initState();
    _ciclo = AppLifecycleListener(onShow: _empezar, onHide: _parar);
    _empezar();
  }

  void _empezar() {
    _reloj ??= Timer.periodic(const Duration(seconds: 1), (_) => _medir());
    WidgetsBinding.instance.addPostFrameCallback((_) => _medir());
  }

  void _parar() {
    _reloj?.cancel();
    _reloj = null;
  }

  @override
  void dispose() {
    _parar();
    _ciclo.dispose();
    super.dispose();
  }

  Future<void> _medir() async {
    // Tapado por otra pagina tampoco se mide.
    if (_midiendo || !mounted || !TickerMode.valuesOf(context).enabled) return;
    _midiendo = true;
    try {
      final m = await ServiciosScope.de(context).motor.consumo();
      if (!mounted) return;
      final ms = _desdeAntes.elapsedMilliseconds;
      if (_ahora.isNotEmpty && ms > 0) {
        final nucleos = _n(m, 'nucleos').clamp(1, 64);
        _cpu = (_n(m, 'cpuMs') - _n(_ahora, 'cpuMs')) * 100 / ms / nucleos;
        _red = (_n(m, 'redBytes') - _n(_ahora, 'redBytes')) / ms * 1000 / 1024;
      }
      _desdeAntes
        ..reset()
        ..start();
      setState(() => _ahora = m);
    } finally {
      _midiendo = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    String mb(int kb) => '${(kb / 1024).round()} MB';
    final total = _n(_ahora, 'pssKb');
    final partes = [
      (tr('Gráficos'), _n(_ahora, 'graficosKb')),
      (tr('Código'), _n(_ahora, 'codigoKb')),
      (tr('Audio y conexión'), _n(_ahora, 'nativaKb')),
    ];
    final resto = total - partes.fold<int>(0, (s, p) => s + p.$2);
    Widget fila(String nombre, String valor, [String? detalle]) => ListTile(
      title: Text(nombre),
      subtitle: detalle == null ? null : Text(detalle),
      trailing: Text(
        valor,
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
      ),
    );
    return Column(
      children: [
        fila(
          tr('Memoria'),
          total == 0 ? '…' : mb(total),
          total == 0
              ? null
              : [for (final p in partes) '${p.$1} ${mb(p.$2)}', '${tr('Interfaz y datos')} ${mb(resto)}'].join(' · '),
        ),
        fila(tr('Procesador'), _cpu == null ? '…' : '${_cpu!.toStringAsFixed(1)} %'),
        fila(tr('Red'), _red == null ? '…' : '${_red!.toStringAsFixed(_red! < 10 ? 1 : 0)} KB/s'),
      ],
    );
  }
}

/// Fila que muestra lo elegido y abre las opciones al tocarla.
class _Eleccion<V> extends StatelessWidget {
  const _Eleccion({
    required this.titulo,
    required this.valor,
    required this.opciones,
    required this.onCambio,
    this.detalle,
  });
  final String titulo;
  final String? detalle;
  final V valor;
  final Map<V, String> opciones;
  final ValueChanged<V> onCambio;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return ListTile(
      title: Text(tr(titulo)),
      subtitle: Text(
        [opciones[valor] ?? '', if (detalle != null) tr(detalle!)].join('\n'),
        style: TextStyle(color: c.onSurfaceVariant),
      ),
      trailing: Icon(Icons.chevron_right_rounded, color: c.onSurfaceVariant),
      onTap: () async {
        final v = await mostrarHoja<V>(
          context,
          titulo: tr(titulo),
          opciones: (hoja) => [
            for (final MapEntry(key: v, value: texto) in opciones.entries)
              OpcionHoja(texto: texto, elegida: v == valor, onTap: () => Navigator.pop(hoja, v)),
          ],
        );
        if (v != null && v != valor) onCambio(v);
      },
    );
  }
}

class _Acentos extends StatelessWidget {
  const _Acentos();

  @override
  Widget build(BuildContext context) {
    final ajustes = ServiciosScope.de(context).ajustes;
    final c = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
      child: Wrap(
        children: [
          for (final MapEntry(key: hex, value: nombre) in kAcentos.entries)
            Semantics(
              button: true,
              selected: aspecto.value.acento == hex,
              label: tr(nombre),
              child: InkResponse(
                radius: 24,
                onTap: () => ajustes.fijarAspecto(acento: hex),
                child: SizedBox.square(
                  dimension: 48,
                  child: Center(
                    child: Container(
                      width: 32,
                      height: 32,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          width: 2,
                          color: aspecto.value.acento == hex ? c.onSurface : Colors.transparent,
                        ),
                      ),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: hex.isEmpty
                              ? Paleta.oscura.primario
                              : Color(int.parse('FF${hex.substring(1)}', radix: 16)),
                        ),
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

/// Duracion del crossfade: se guarda al soltar.
class _Segundos extends StatefulWidget {
  const _Segundos();
  @override
  State<_Segundos> createState() => _SegundosState();
}

class _SegundosState extends State<_Segundos> {
  late double _v = ServiciosScope.de(context).ajustes.segundosTransicion.toDouble();

  @override
  Widget build(BuildContext context) {
    final ajustes = ServiciosScope.de(context).ajustes;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, kMargen, 8),
      child: Row(
        children: [
          Expanded(
            child: Slider(
              min: 1,
              max: 12,
              divisions: 11,
              value: _v,
              semanticFormatterCallback: (v) => '${v.round()} s',
              onChanged: (v) => setState(() => _v = v),
              onChangeEnd: (v) => ajustes.fijarTransicion(ajustes.transicion, v.round()),
            ),
          ),
          SizedBox(width: 36, child: Text('${_v.round()} s', textAlign: TextAlign.end)),
        ],
      ),
    );
  }
}

/// Lo que ocupa la musica guardada y el boton para vaciarla.
class _Ocupado extends StatefulWidget {
  const _Ocupado();
  @override
  State<_Ocupado> createState() => _OcupadoState();
}

class _OcupadoState extends State<_Ocupado> {
  int? _bytes;

  @override
  void initState() {
    super.initState();
    _medir();
  }

  Future<Directory> _carpeta() async =>
      Directory(p.join(await ServiciosScope.de(context).motor.dirDatos(), 'audio'));

  Future<void> _medir() async {
    var total = 0;
    try {
      final d = await _carpeta();
      if (await d.exists()) {
        await for (final f in d.list(recursive: true)) {
          if (f is File) total += await f.length();
        }
      }
    } on FileSystemException {
      // El motor puede borrar un archivo mientras se cuenta.
    }
    if (mounted) setState(() => _bytes = total);
  }

  Future<void> _vaciar() async {
    try {
      final d = await _carpeta();
      if (await d.exists()) {
        await for (final f in d.list()) {
          await f.delete(recursive: true);
        }
      }
    } on FileSystemException {
      // Lo que este en uso se borrara la proxima vez.
    }
    await _medir();
  }

  @override
  Widget build(BuildContext context) {
    final b = _bytes;
    return ListTile(
      title: Text(tr('Espacio ocupado')),
      subtitle: Text(b == null ? '…' : '${(b / 1048576).round()} MB'),
      trailing: TextButton(onPressed: b == null || b == 0 ? null : _vaciar, child: Text(tr('Vaciar'))),
    );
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
          child: Text(tr(titulo), style: Theme.of(context).textTheme.titleMedium),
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
