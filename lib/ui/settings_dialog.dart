import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../core/app_config.dart';
import '../core/diagnostico_audio.dart';
import '../core/librespot.dart';
import '../core/resource_monitor.dart';
import '../core/servidor_sonido.dart';
import '../core/sesion_youtube.dart' show SesionYouTubeException;
import '../core/settings.dart';
import '../core/temas.dart';
import '../core/traductor.dart' show TraductorScope;
import '../core/updater.dart';
import 'actualizacion/anfitrion_actualizacion.dart';
import 'controles_neofy.dart';
import 'movimiento.dart';
import 'paneles_neofy.dart';
import 'texto_traducido.dart';
import 'version_antigua_dialog.dart';
import 'versiones_dialog.dart';

Future<void> mostrarAjustes(
  BuildContext context, {
  required ResourceMonitor monitor,
  required Settings settings,
  required Updater updater,
  required Future<void> Function() onSalirParaActualizar,
  List<Widget> apariencia = const [],
  List<Widget> audio = const [],
}) {
  return mostrarPanelNeoFy<void>(
    context: context,
    key: const ValueKey('panel-ajustes'),
    titulo: 'Ajustes',
    ancho: 428,
    contenido: (ctx) => PanelAjustes(
      monitor: monitor,
      settings: settings,
      updater: updater,
      onSalirParaActualizar: onSalirParaActualizar,
      apariencia: apariencia,
      audio: audio,
    ),
    acciones: (ctx) => [
      TextButton(
        onPressed: () => Navigator.of(ctx).pop(),
        child: T('Cerrar'),
      ),
    ],
  );
}

class PanelAjustes extends StatelessWidget {
  const PanelAjustes({
    super.key,
    required this.monitor,
    required this.settings,
    required this.updater,
    required this.onSalirParaActualizar,
    required this.apariencia,
    required this.audio,
    this.enPagina = false,
    this.onCuenta,
  });

  final ResourceMonitor monitor;
  final Settings settings;
  final Updater updater;

  final Future<void> Function() onSalirParaActualizar;

  final List<Widget> apariencia;
  final List<Widget> audio;
  final bool enPagina;
  final VoidCallback? onCuenta;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final nocturno = EstiloNeoFy.de(context).usaInterfazNocturna;
    final controles = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (nocturno) ...[
          if (onCuenta != null)
            _SeccionDeAjustes(
              titulo: 'Cuenta',
              icono: Icons.person_outline,
              controles: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const T('Cuenta conectada'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: onCuenta,
                ),
              ],
            ),
          if (apariencia.isNotEmpty)
            _SeccionDeAjustes(
              titulo: 'Apariencia e idioma',
              icono: Icons.palette_outlined,
              controles: apariencia,
            ),
          if (audio.isNotEmpty)
            _SeccionDeAjustes(
              titulo: 'Audio',
              icono: Icons.headphones,
              controles: audio,
            ),
          const _TituloDeAjustes('Rendimiento', Icons.speed),
        ],
        AnimatedBuilder(
          animation: monitor,
          builder: (context, _) {
            final uso = monitor.uso;
            return Row(
              children: [
                Expanded(
                  child: _Medida(
                    icono: Icons.memory,
                    etiqueta: 'RAM',
                    valor: UsoDeRecursos.mb(uso.total),
                  ),
                ),
                Expanded(
                  child: _Medida(
                    icono: Icons.speed,
                    etiqueta: 'CPU',
                    valor: '${uso.cpu.toStringAsFixed(1)} %',
                  ),
                ),
              ],
            );
          },
        ),
        const Divider(height: 28),
        AnimatedBuilder(
          animation: settings,
          builder: (context, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilaInterruptorNeoFy(
                valor: settings.performanceMode,
                onChanged: (v) => unawaited(settings.setPerformanceMode(v)),
                titulo: 'Modo rendimiento',
                subtitulo: 'Elimina las portadas por cuadrados de color',
              ),
              if (nocturno)
                const _TituloDeAjustes('Discord', Icons.chat_bubble_outline)
              else
                const Divider(height: 12),
              FilaInterruptorNeoFy(
                valor: settings.discordRpcEnabled,
                onChanged: (v) => unawaited(settings.setDiscordRpcEnabled(v)),
                titulo: 'Rich Presence',
                subtitulo:
                    'Muestra en tu perfil de Discord la canción que estás escuchando.',
              ),
              if (settings.discordRpcEnabled) ...[
                const SizedBox(height: 8),
                _CampoDiscordClientId(settings: settings),
              ],
            ],
          ),
        ),
        if (nocturno)
          _SeccionDeAjustes(
            titulo: 'Soporte',
            icono: Icons.help_outline,
            controles: _soporte(),
          )
        else
          for (final bloque in [...apariencia, ...audio, ..._soporte()]) ...[
            const Divider(height: 12),
            bloque,
          ],
      ],
    );
    if (enPagina) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 740),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                T('Ajustes', style: theme.textTheme.headlineMedium),
                const SizedBox(height: 16),
                controles,
              ],
            ),
          ),
        ),
      );
    }
    // Dentro del panel propio ([mostrarAjustes]): título y «Cerrar» los
    // pinta el panel.
    return SizedBox(
      width: 380,
      child: SingleChildScrollView(child: controles),
    );
  }

  List<Widget> _soporte() => [
    _Actualizaciones(
      updater: updater,
      settings: settings,
      monitor: monitor,
      onSalirParaActualizar: onSalirParaActualizar,
    ),
  ];
}

class CalidadDeAudio extends StatelessWidget {
  const CalidadDeAudio({
    super.key,
    required this.settings,
    required this.onReiniciar,
  });

  final Settings settings;
  final Future<void> Function() onReiniciar;

  @override
  Widget build(BuildContext context) {
    const opciones = [96, 160, 320];
    return AnimatedBuilder(
      animation: settings,
      builder: (context, _) => ListTile(
        contentPadding: EdgeInsets.zero,
        title: const T('Calidad de streaming'),
        trailing: SelectorNeoFy<int>(
          valor: opciones.contains(settings.bitrate) ? settings.bitrate : null,
          etiquetaSemantica: 'Calidad de streaming',
          opciones: [
            for (final bitrate in opciones)
              OpcionSelector(
                valor: bitrate,
                etiqueta: '$bitrate kbit/s',
                traducir: false,
              ),
          ],
          onChanged: (valor) async {
            if (valor == settings.bitrate) return;
            await settings.setBitrate(valor);
            await onReiniciar();
          },
        ),
      ),
    );
  }
}

class _TituloDeAjustes extends StatelessWidget {
  const _TituloDeAjustes(this.titulo, this.icono);

  final String titulo;
  final IconData icono;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12, top: 4),
      child: Row(
        children: [
          Icon(icono, size: 20, color: tema.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Semantics(
              header: true,
              child: T(titulo, style: tema.textTheme.titleMedium),
            ),
          ),
        ],
      ),
    );
  }
}

class _SeccionDeAjustes extends StatelessWidget {
  const _SeccionDeAjustes({
    required this.titulo,
    required this.icono,
    required this.controles,
  });

  final String titulo;
  final IconData icono;
  final List<Widget> controles;

  @override
  Widget build(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Material(
        color: colores.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(EstiloNeoFy.de(context).radio),
          side: BorderSide(color: colores.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _TituloDeAjustes(titulo, icono),
              for (var i = 0; i < controles.length; i++) ...[
                if (i > 0) const Divider(height: 24),
                controles[i],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class ReiniciarAudioDeNeoFy extends StatefulWidget {
  const ReiniciarAudioDeNeoFy({super.key, required this.onReiniciar});

  final Future<void> Function() onReiniciar;

  @override
  State<ReiniciarAudioDeNeoFy> createState() => _ReiniciarAudioState();
}

class _ReiniciarAudioState extends State<ReiniciarAudioDeNeoFy> {
  bool _enMarcha = false;

  Future<void> _reiniciar() async {
    setState(() => _enMarcha = true);
    try {
      await widget.onReiniciar();
    } finally {
      if (mounted) setState(() => _enMarcha = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              T('Audio', style: theme.textTheme.bodyMedium),
              const SizedBox(height: 2),
              T(
                _enMarcha
                    ? 'Reabriendo la salida…'
                    : 'Si deja de escucharse, vuelve a abrir la salida.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        OutlinedButton(
          onPressed: _enMarcha ? null : () => unawaited(_reiniciar()),
          child: T('Reiniciar'),
        ),
      ],
    );
  }
}

/// Abre el acceso a YouTube y, si no termina bien, dice por qué.
Future<void> iniciarSesionYouTube(
  BuildContext context,
  Future<void> Function() iniciar,
) async {
  final avisos = ScaffoldMessenger.maybeOf(context);
  try {
    await iniciar();
  } catch (e) {
    avisos?.showSnackBar(
      SnackBar(
        content: T(
          e is SesionYouTubeException
              ? e.mensaje
              : 'No se pudo abrir la ventana de YouTube.',
        ),
      ),
    );
  }
}

/// Cuenta de YouTube con la que suena la música sin Premium.
class CuentaDeYouTube extends StatefulWidget {
  const CuentaDeYouTube({
    super.key,
    required this.activa,
    required this.onIniciar,
    required this.onCerrar,
  });

  final bool activa;
  final Future<void> Function() onIniciar;
  final Future<void> Function() onCerrar;

  @override
  State<CuentaDeYouTube> createState() => _CuentaDeYouTubeState();
}

class _CuentaDeYouTubeState extends State<CuentaDeYouTube> {
  bool _ocupado = false;

  Future<void> _pulsar() async {
    setState(() => _ocupado = true);
    try {
      if (widget.activa) {
        await widget.onCerrar();
      } else {
        await iniciarSesionYouTube(context, widget.onIniciar);
      }
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              T('Cuenta de YouTube', style: theme.textTheme.bodyMedium),
              const SizedBox(height: 2),
              T(
                widget.activa
                    ? 'Sesión guardada en este equipo.'
                    : 'Sin Premium, el audio viene de YouTube, que suele pedir una cuenta.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        OutlinedButton(
          onPressed: _ocupado ? null : () => unawaited(_pulsar()),
          child: T(widget.activa ? 'Cerrar sesión' : 'Iniciar sesión'),
        ),
      ],
    );
  }
}

/// Copia al portapapeles el estado del motor de audio, el equipo y las
/// últimas líneas del log para poder diagnosticar cortes o silencios en
/// Premium sin pedir al usuario que busque ficheros.
class DiagnosticoDeAudio extends StatefulWidget {
  const DiagnosticoDeAudio({
    super.key,
    required this.settings,
    required this.librespot,
    this.errorReproductor,
  });

  final Settings settings;
  final LibrespotManager librespot;
  final String? errorReproductor;

  @override
  State<DiagnosticoDeAudio> createState() => _DiagnosticoDeAudioState();
}

class _DiagnosticoDeAudioState extends State<DiagnosticoDeAudio> {
  bool _copiando = false;

  Future<void> _copiar() async {
    setState(() => _copiando = true);
    try {
      final datos = DatosDiagnosticoAudio(
        sistema: '${Platform.operatingSystem} '
            '${Platform.operatingSystemVersion}',
        nucleos: Platform.numberOfProcessors,
        bitrate: widget.settings.bitrate,
        modoRendimiento: widget.settings.performanceMode,
        estadoLibrespot: widget.librespot.status,
        log: widget.librespot.logTail.reversed.take(60).toList().reversed
            .toList(),
        mmcss: await estadoMmcss(),
        servidorDeSonido: await servidorDeSonidoResponde(),
        errorReproductor: widget.errorReproductor,
      );
      await Clipboard.setData(
        ClipboardData(text: textoDiagnosticoAudio(datos)),
      );
      if (!mounted) return;
      final aviso = await traducirTexto(
        context,
        'Diagnóstico copiado. Pégalo en tu mensaje de soporte.',
      );
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(aviso), duration: const Duration(seconds: 3)),
      );
    } finally {
      if (mounted) setState(() => _copiando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              T('Diagnóstico de audio', style: theme.textTheme.bodyMedium),
              const SizedBox(height: 2),
              T(
                'Si suena lento o se queda en silencio, copia este informe '
                'y envíalo a soporte.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        OutlinedButton(
          key: const ValueKey('copiar-diagnostico-audio'),
          onPressed: _copiando ? null : () => unawaited(_copiar()),
          child: T('Copiar'),
        ),
      ],
    );
  }
}

/// «1,4 GB», «850 MB». Son datos, no texto de interfaz: no se traducen.
String formatearTamanoCache(int bytes) {
  const mb = 1024 * 1024;
  if (bytes < 1024 * mb) return '${(bytes / mb).round()} MB';
  final gb = bytes / (1024 * mb);
  final texto = gb >= 10 ? gb.round().toString() : gb.toStringAsFixed(1);
  return '${texto.replaceAll('.', ',')} GB';
}

String etiquetaLimiteCache(int mb) =>
    mb >= 1024 && mb % 1024 == 0 ? '${mb ~/ 1024} GB' : '$mb MB';

/// Tamaño de la caché de audio de Premium y botón para vaciarla. Es la
/// alternativa posible a descargar playlists: lo que ya sonó se guarda en el
/// equipo y vuelve a sonar al instante y sin gastar datos.
class CacheDeAudio extends StatefulWidget {
  const CacheDeAudio({
    super.key,
    required this.settings,
    required this.onReiniciar,
    this.onVaciar,
    this.medir,
  });

  final Settings settings;

  /// Reabre librespot para que aplique el nuevo límite.
  final Future<void> Function() onReiniciar;

  /// Borra la caché. Null oculta el botón.
  final Future<void> Function()? onVaciar;

  /// Bytes ocupados ahora. Por defecto mide la carpeta de librespot.
  final Future<int> Function()? medir;

  @override
  State<CacheDeAudio> createState() => _CacheDeAudioState();
}

class _CacheDeAudioState extends State<CacheDeAudio> {
  int? _ocupado;
  bool _vaciando = false;

  @override
  void initState() {
    super.initState();
    unawaited(_medir());
  }

  Future<void> _medir() async {
    final medir = widget.medir ?? LibrespotManager.tamanoCacheAudio;
    try {
      final bytes = await medir();
      if (mounted) setState(() => _ocupado = bytes);
    } catch (_) {
      if (mounted) setState(() => _ocupado = null);
    }
  }

  Future<void> _vaciar() async {
    final vaciar = widget.onVaciar;
    if (vaciar == null) return;
    final ok = await confirmarNeoFy(
      context,
      titulo: 'Vaciar caché de audio',
      mensaje:
          'Las canciones ya escuchadas se volverán a descargar al '
          'reproducirlas. La música se corta un momento mientras se vacía.',
      textoConfirmar: 'Vaciar',
      destructiva: true,
    );
    if (!ok || !mounted) return;
    setState(() => _vaciando = true);
    try {
      await vaciar();
    } finally {
      if (mounted) setState(() => _vaciando = false);
      await _medir();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ocupado = _ocupado;
    return AnimatedBuilder(
      animation: widget.settings,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    T('Caché de audio', style: theme.textTheme.bodyMedium),
                    const SizedBox(height: 2),
                    T(
                      'Lo que escuchas se guarda en el equipo y vuelve a '
                      'sonar al instante, sin gastar datos.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              SelectorNeoFy<int>(
                key: const ValueKey('selector-cache-audio'),
                valor: widget.settings.cacheAudioMb,
                etiquetaSemantica: 'Caché de audio',
                anchoMinimo: 110,
                opciones: [
                  for (final mb in kOpcionesCacheAudioMb)
                    OpcionSelector(
                      valor: mb,
                      etiqueta: etiquetaLimiteCache(mb),
                      traducir: false,
                    ),
                ],
                onChanged: (mb) async {
                  if (mb == widget.settings.cacheAudioMb) return;
                  await widget.settings.setCacheAudioMb(mb);
                  await widget.onReiniciar();
                  await _medir();
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  ocupado == null ? '' : formatearTamanoCache(ocupado),
                  key: const ValueKey('ocupado-cache-audio'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (widget.onVaciar != null)
                TextButton(
                  key: const ValueKey('vaciar-cache-audio'),
                  onPressed: _vaciando || ocupado == 0
                      ? null
                      : () => unawaited(_vaciar()),
                  child: T(_vaciando ? 'Vaciando…' : 'Vaciar'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Actualizaciones extends StatelessWidget {
  const _Actualizaciones({
    required this.updater,
    required this.settings,
    required this.monitor,
    required this.onSalirParaActualizar,
  });

  final Updater updater;
  final Settings settings;
  final ResourceMonitor monitor;
  final Future<void> Function() onSalirParaActualizar;

  Future<void> _elegirVersion(BuildContext context) async {
    final anfitrion = AnfitrionActualizacion.de(context);
    final prestar = anfitrion?.prestar;
    final eleccion = await elegirVersionDeNeoFy(
      context,
      updater,
      sePuedenAbrir: prestar != null,
    );
    if (eleccion == null || !context.mounted) return;
    final version = eleccion.version;
    if (eleccion.abrir && prestar != null) {
      return abrirVersionAntigua(
        context,
        version: version,
        sinLogin: eleccion.sinLogin,
        prestamo: prestar(),
        salir: onSalirParaActualizar,
      );
    }
    // La animación parte de una foto de NeoFy: que no salga el panel a medio
    // cerrar.
    await Future<void>.delayed(
      duracionNeoFy(context, kDuracionPanel) + const Duration(milliseconds: 40),
    );
    if (!context.mounted || !updater.elegir(version)) return;
    await _actualizar(context);
  }

  Future<void> _actualizar(BuildContext context) async {
    final anfitrion = AnfitrionActualizacion.de(context);
    if (anfitrion != null) {
      final navegador = Navigator.of(context, rootNavigator: true);
      return anfitrion.empezar(
        PeticionActualizacion(
          updater: updater,
          memoria: monitor.registro.instantanea(),
          traductor: TraductorScope.of(context),
          salir: onSalirParaActualizar,
          hoja: cajaDelPanel(context),
          alTapar: () => navegador.popUntil((ruta) => ruta.isFirst),
        ),
      );
    }
    await updater.descargar();
    if (updater.estado != EstadoActualizacion.listaParaInstalar) return;
    if (await updater.instalar()) {
      await onSalirParaActualizar();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedBuilder(
      animation: Listenable.merge([updater, settings]),
      builder: (context, _) {
        final estado = updater.estado;
        final canal = settings.canalActualizacion;
        final enPreview = settings.enModoPreview;
        final esPreview = updater.canal == CanalActualizacion.preview;
        final cambioAEstable = updater.esCambioAEstable;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${nombreVentanaNeoFy(preview: enPreview)} ${updater.versionActual}',
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 2),
                      if (estado == EstadoActualizacion.fallo &&
                          updater.error != null)
                        Text(
                          updater.error!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        )
                      else
                        T(
                          switch (estado) {
                            EstadoActualizacion.buscando => 'Buscando…',
                            EstadoActualizacion.alDia =>
                              esPreview && !kEsCompilacionPreview
                                  ? 'Sin versiones preview más recientes'
                                  : 'Estás al día',
                            EstadoActualizacion.disponible =>
                              cambioAEstable
                                  ? (updater.instalaSolo
                                        ? 'Versión estable disponible: ${updater.versionDisponible}'
                                        : 'Versión estable disponible (${updater.versionDisponible}). '
                                              'Descárgala desde $kHostActualizaciones o actualiza tu paquete de Linux.')
                                  : esPreview
                                  ? (updater.instalaSolo
                                        ? 'Hay una versión preview nueva: ${updater.versionDisponible}'
                                        : 'Hay una versión preview nueva (${updater.versionDisponible}). '
                                              'Descárgala desde $kHostActualizaciones/$kProyectoActualizaciones.')
                                  : (updater.instalaSolo
                                        ? 'Hay una versión nueva: ${updater.versionDisponible}'
                                        : 'Hay una versión nueva (${updater.versionDisponible}). '
                                              'Descárgala desde $kHostActualizaciones o actualiza tu paquete de Linux.'),
                            EstadoActualizacion.descargando =>
                              'Descargando… ${(updater.progreso * 100).round()} %',
                            EstadoActualizacion.listaParaInstalar =>
                              'Instalando; NeoFy se reiniciará',
                            EstadoActualizacion.fallo => 'No se pudo comprobar',
                            EstadoActualizacion.reposo =>
                              'Comprobar si hay novedades',
                          },
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: estado == EstadoActualizacion.disponible
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      if (estado == EstadoActualizacion.descargando) ...[
                        const SizedBox(height: 6),
                        LinearProgressIndicator(
                          minHeight: 3,
                          value: updater.progreso > 0 ? updater.progreso : null,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                if (estado == EstadoActualizacion.disponible &&
                    updater.instalaSolo)
                  FilledButton(
                    onPressed: () => unawaited(_actualizar(context)),
                    child: T(cambioAEstable ? 'Instalar' : 'Actualizar'),
                  )
                else if (estado != EstadoActualizacion.descargando &&
                    estado != EstadoActualizacion.listaParaInstalar)
                  OutlinedButton(
                    onPressed: estado == EstadoActualizacion.buscando
                        ? null
                        : () => unawaited(updater.buscar()),
                    child: T('Buscar'),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                T('Rama de actualizaciones', style: theme.textTheme.bodyMedium),
                const SizedBox(height: 2),
                T(
                  'Las novedades llegan primero a Preview y después a Estable. '
                  'Puedes cambiar en cualquier momento.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                SegmentadoNeoFy<CanalActualizacion>(
                  segmentos: const [
                    SegmentoNeoFy(
                      valor: CanalActualizacion.estable,
                      etiqueta: 'Estable',
                    ),
                    SegmentoNeoFy(
                      valor: CanalActualizacion.preview,
                      etiqueta: 'Preview',
                      traducir: false,
                    ),
                  ],
                  seleccion: canal,
                  onChanged: updater.ocupado
                      ? null
                      : (valor) =>
                            unawaited(settings.setCanalActualizacion(valor)),
                ),
              ],
            ),
            if (updater.instalaSolo) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        T(
                          'Otras versiones',
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 2),
                        T(
                          'Instala o abre cualquier versión publicada.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton(
                    key: const ValueKey('elegir-version'),
                    onPressed: updater.ocupado
                        ? null
                        : () => unawaited(_elegirVersion(context)),
                    child: const T('Elegir'),
                  ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

class _Medida extends StatelessWidget {
  const _Medida({
    required this.icono,
    required this.etiqueta,
    required this.valor,
  });

  final IconData icono;
  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Icon(icono, size: 20, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(height: 6),
        Text(valor, style: theme.textTheme.titleLarge),
        Text(
          etiqueta,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _CampoDiscordClientId extends StatefulWidget {
  const _CampoDiscordClientId({required this.settings});

  final Settings settings;

  @override
  State<_CampoDiscordClientId> createState() => _CampoDiscordClientIdState();
}

class _CampoDiscordClientIdState extends State<_CampoDiscordClientId> {
  late final TextEditingController _controller;
  late final FocusNode _foco;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.settings.discordClientId);
    _foco = FocusNode()..addListener(_alPerderElFoco);
  }

  void _alPerderElFoco() {
    if (!_foco.hasFocus) _guardar();
  }

  void _guardar() =>
      unawaited(widget.settings.setDiscordClientId(_controller.text));

  @override
  void didUpdateWidget(covariant _CampoDiscordClientId oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_foco.hasFocus && widget.settings.discordClientId != _controller.text) {
      _controller.text = widget.settings.discordClientId;
    }
  }

  @override
  void dispose() {
    _foco.removeListener(_alPerderElFoco);
    _foco.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CampoTextoTraducido(
      controller: _controller,
      focusNode: _foco,
      label: 'Client ID de Discord',
      hint: 'Pega aquí el Client ID de tu aplicación',
      helper:
          'Crea una app en el Discord Developer Portal con un asset llamado "logo"',
      helperMaxLines: 2,
      helperStyle: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
      onSubmitted: (_) => _guardar(),
    );
  }
}
