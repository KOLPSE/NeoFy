import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:http/http.dart' as http;

import '../core/app_config.dart' show kLimiteDesfaseLetraMs;
import '../core/detector_voz.dart';
import '../core/letras_service.dart';
import '../core/models.dart';
import '../core/player_state.dart';
import '../core/seleccion_letra.dart' show kToleranciaDuracionLetraMs;
import '../core/sincronizacion_voz.dart';
import 'art_image.dart';
import 'letra_sincronizada.dart';
import 'now_playing_bar.dart' show formatMs;
import 'controles_neofy.dart';
import 'texto_traducido.dart';

class LyricsView extends StatefulWidget {
  const LyricsView({
    super.key,
    required this.track,
    required this.player,
    required this.onClose,
    this.fuenteVoz,
    this.cliente,
    this.letrasService,
    this.inmersivo = false,
  });

  final Track track;
  final PlayerController player;
  final VoidCallback onClose;
  final FuenteDeteccionVoz? fuenteVoz;
  final http.Client? cliente;
  final LetrasService? letrasService;
  final bool inmersivo;

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

typedef _SegmentoKaraoke = ({String anterior, String actual, String siguiente});

class _LyricsViewState extends State<LyricsView>
    with SingleTickerProviderStateMixin {
  static const int _pasoFinoMs = 500;

  late Future<ResultadoLetra?> _request;
  ResultadoLetra? _ultimoResultado;
  var _cargas = 0;
  var _duracionCargadaMs = 0;
  late bool _motorFallbackCargado;
  bool get _letrasPropio => widget.letrasService == null;
  late final LetrasService _letras =
      widget.letrasService ?? LetrasService(cliente: widget.cliente);
  final _activeLine = GlobalKey();
  final _segmento = ValueNotifier<_SegmentoKaraoke>(
    (anterior: '', actual: '', siguiente: ''),
  );
  final _indice = ValueNotifier<int>(-1);
  final _desfaseVoz = ValueNotifier<int>(0);
  bool _tickersActivos = true;
  Duration _ultimoTickLatido = Duration.zero;
  Ticker? _latido;
  late FuenteDeteccionVoz _fuenteVoz;
  late bool _fuentePropia;
  final _controladorVoz = ControladorSincronizacionPorVoz();
  var _lineas = const <LineaDeLetra>[];
  late int _desfaseGuardado;
  late int _desfaseMs;
  late ModoVisualizacionLetra _modoLetra;
  late bool _sincVoz;
  bool _ajustando = false;
  bool _guardando = false;
  bool _follow = true;

  @override
  void initState() {
    super.initState();
    final config = widget.player.config;
    _motorFallbackCargado = widget.player.enModoFallback;
    _desfaseGuardado = config.desfaseLetraPara(
      widget.track.uri,
      esFallback: _motorFallbackCargado,
    );
    _desfaseMs = _desfaseGuardado;
    _modoLetra = config.modoLetraPorPalabras
        ? ModoVisualizacionLetra.palabras
        : ModoVisualizacionLetra.letras;
    _sincVoz = config.sincronizacionPorVoz;
    _fuentePropia = widget.fuenteVoz == null;
    _fuenteVoz = widget.fuenteVoz ?? CapturaVozWasapi();
    _fuenteVoz.estado.addListener(_sincronizarTiempo);
    if (_sincVoz) unawaited(_fuenteVoz.iniciar());
    widget.player.progressMs.addListener(_sincronizarTiempo);
    widget.player.addListener(_actualizarLatido);
    widget.player.addListener(_revisarDuracion);
    _request = _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final activos = TickerMode.valuesOf(context).enabled;
    if (activos != _tickersActivos) {
      _tickersActivos = activos;
      _actualizarLatido();
      if (_sincVoz) {
        if (activos) {
          unawaited(_fuenteVoz.iniciar());
        } else {
          unawaited(_fuenteVoz.detener());
        }
      }
    }
  }

  @override
  void didUpdateWidget(covariant LyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      oldWidget.player.progressMs.removeListener(_sincronizarTiempo);
      oldWidget.player.removeListener(_actualizarLatido);
      oldWidget.player.removeListener(_revisarDuracion);
      widget.player.progressMs.addListener(_sincronizarTiempo);
      widget.player.addListener(_actualizarLatido);
      widget.player.addListener(_revisarDuracion);
    }
    if (oldWidget.track.uri == widget.track.uri &&
        (_pista.durationMs - _duracionCargadaMs).abs() >
            kToleranciaDuracionLetraMs) {
      _request = _load();
    }
    if (oldWidget.fuenteVoz != widget.fuenteVoz) {
      _fuenteVoz.estado.removeListener(_sincronizarTiempo);
      if (_fuentePropia) {
        _fuenteVoz.dispose();
      } else {
        unawaited(_fuenteVoz.detener());
      }
      _fuentePropia = widget.fuenteVoz == null;
      _fuenteVoz = widget.fuenteVoz ?? CapturaVozWasapi();
      _fuenteVoz.estado.addListener(_sincronizarTiempo);
      if (_sincVoz) unawaited(_fuenteVoz.iniciar());
    }
  }

  @override
  void dispose() {
    widget.player.progressMs.removeListener(_sincronizarTiempo);
    widget.player.removeListener(_actualizarLatido);
    widget.player.removeListener(_revisarDuracion);
    _fuenteVoz.estado.removeListener(_sincronizarTiempo);
    if (_fuentePropia) {
      _fuenteVoz.dispose();
    } else {
      unawaited(_fuenteVoz.detener());
    }
    _latido?.dispose();
    _latido = null;
    _segmento.dispose();
    _indice.dispose();
    _desfaseVoz.dispose();
    if (_letrasPropio) _letras.dispose();
    super.dispose();
  }

  Ticker _asegurarLatido() =>
      _latido ??= createTicker((elapsed) {
        if (elapsed - _ultimoTickLatido < const Duration(milliseconds: 33)) {
          return;
        }
        _ultimoTickLatido = elapsed;
        _sincronizarTiempo();
      });

  void _sincronizarTiempo() {
    if (!mounted) return;
    if (widget.player.state.track?.uri != widget.track.uri) return;
    final baseMs = widget.player.posicionActualMs + _desfaseMs;
    final ms = _sincVoz && _lineas.isNotEmpty
        ? _controladorVoz.actualizar(
            posicionBaseMs: baseMs,
            reproduciendo: widget.player.state.isPlaying,
            hayVoz: _fuenteVoz.estado.value.hayVoz,
            lineas: _lineas,
            modo: _modoLetra,
          )
        : baseMs;
    if (_desfaseVoz.value != _controladorVoz.desfaseAdaptativoMs) {
      _desfaseVoz.value = _controladorVoz.desfaseAdaptativoMs;
    }
    _mostrarTiempo(ms);
  }

  void _actualizarLatido() {
    if (!mounted) return;
    final animar =
        _lineas.isNotEmpty && widget.player.state.isPlaying && _tickersActivos;
    final latido = _latido;
    if (!animar) {
      if (latido != null && latido.isActive) {
        _sincronizarTiempo();
        latido.stop();
      }
      return;
    }
    if (latido != null && latido.isActive) return;
    _sincronizarTiempo();
    _ultimoTickLatido = Duration.zero;
    _asegurarLatido().start();
  }

  int _buscarIndiceLinea(int ms) {
    final n = _lineas.length;
    if (n == 0 || ms < _lineas.first.inicioMs) return -1;
    final actual = _indice.value;
    if (actual >= 0 && actual < n && _lineas[actual].inicioMs <= ms) {
      if (actual + 1 >= n || _lineas[actual + 1].inicioMs > ms) return actual;
      if (actual + 2 >= n || _lineas[actual + 2].inicioMs > ms) {
        return actual + 1;
      }
    }
    var izq = 0;
    var der = n - 1;
    var res = -1;
    while (izq <= der) {
      final mid = (izq + der) >> 1;
      if (_lineas[mid].inicioMs <= ms) {
        res = mid;
        izq = mid + 1;
      } else {
        der = mid - 1;
      }
    }
    return res;
  }

  void _mostrarTiempo(int ms) {
    final actual = _buscarIndiceLinea(ms);
    if (actual != _indice.value) {
      _indice.value = actual;
      _centerLine();
    }
    if (actual >= 0 && actual < _lineas.length) {
      final linea = _lineas[actual];
      if (linea.texto.isNotEmpty) {
        _segmento.value = linea.en(ms, modo: _modoLetra);
      }
    }
  }

  /// La pista tal como la conoce el reproductor ahora: en el respaldo Free la
  /// duración puede corregirse cuando el audio resuelto dura otra cosa, y la
  /// letra elegida para la duración anterior deja de valer.
  Track get _pista {
    final actual = widget.player.state.track;
    return actual != null && actual.uri == widget.track.uri
        ? actual
        : widget.track;
  }

  void _revisarDuracion() {
    if (!mounted) return;
    final esFallback = widget.player.enModoFallback;
    if (esFallback != _motorFallbackCargado) {
      _motorFallbackCargado = esFallback;
      final nuevoDesfase = widget.player.config.desfaseLetraPara(
        widget.track.uri,
        esFallback: esFallback,
      );
      if (!_ajustando) {
        _desfaseGuardado = nuevoDesfase;
        _desfaseMs = nuevoDesfase;
      }
      setState(() {});
      _sincronizarTiempo();
    }
    if ((_pista.durationMs - _duracionCargadaMs).abs() <=
        kToleranciaDuracionLetraMs) {
      return;
    }
    setState(() {
      _request = _load();
    });
  }

  int _posicionParaLinea(LineaDeLetra linea) {
    final destino = math.max(0, linea.inicioMs - _desfaseMs);
    final duracion = _pista.durationMs;
    return duracion > 0 ? math.min(destino, duracion) : destino;
  }

  void _previsualizarDesfase(int ms) {
    _controladorVoz.reiniciar();
    _desfaseVoz.value = 0;
    setState(() {
      _desfaseMs = ms.clamp(-kLimiteDesfaseLetraMs, kLimiteDesfaseLetraMs);
    });
    _sincronizarTiempo();
  }

  Future<void> _cambiarModoLetra(ModoVisualizacionLetra modo) async {
    if (_modoLetra == modo) return;
    setState(() => _modoLetra = modo);
    final config = widget.player.config;
    config.modoLetraPorPalabras = modo == ModoVisualizacionLetra.palabras;
    _sincronizarTiempo();
    try {
      await config.save();
    } catch (_) {}
  }

  Future<void> _cambiarSincronizacionVoz(bool activa) async {
    if (_sincVoz == activa) return;
    _controladorVoz.reiniciar();
    _desfaseVoz.value = 0;
    setState(() => _sincVoz = activa);
    final config = widget.player.config;
    config.sincronizacionPorVoz = activa;
    if (activa) {
      unawaited(_fuenteVoz.iniciar());
    } else {
      unawaited(_fuenteVoz.detener());
    }
    _sincronizarTiempo();
    try {
      await config.save();
    } catch (_) {}
  }

  Future<void> _ajustarRapidoDesfase(int deltaMs) async {
    if (_guardando || _lineas.isEmpty) return;
    final nuevo = (_desfaseMs + deltaMs).clamp(
      -kLimiteDesfaseLetraMs,
      kLimiteDesfaseLetraMs,
    );
    if (nuevo == _desfaseMs) return;
    _previsualizarDesfase(nuevo);
    await _guardarDesfase(cerrarPanel: false);
  }

  Future<void> _guardarDesfase({bool cerrarPanel = true}) async {
    if (_desfaseMs == _desfaseGuardado) {
      if (cerrarPanel) setState(() => _ajustando = false);
      return;
    }
    setState(() => _guardando = true);
    final uri = widget.track.uri;
    final config = widget.player.config;
    final esFallback = widget.player.enModoFallback;
    final antes = Map<String, int>.from(config.desfasesLetraMs);
    config.fijarDesfaseLetra(uri, _desfaseMs, esFallback: esFallback);
    try {
      await config.save();
      if (!mounted) return;
      setState(() {
        _desfaseGuardado = _desfaseMs;
        if (cerrarPanel) _ajustando = false;
      });
    } catch (_) {
      config.desfasesLetraMs
        ..clear()
        ..addAll(antes);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: T('No se pudo guardar la sincronización.')),
        );
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Future<ResultadoLetra?> _load({bool forzar = false}) async {
    final carga = ++_cargas;
    final pista = _pista;
    _duracionCargadaMs = pista.durationMs;
    final resultado = await _letras.obtener(pista, forzar: forzar);
    // Una respuesta tardía de una carga anterior no pisa a la más reciente.
    if (!mounted || carga != _cargas) return resultado;
    _ultimoResultado = resultado;
    _lineas = resultado != null && !resultado.instrumental
        ? resultado.lineas
        : const <LineaDeLetra>[];
    _indice.value = -1;
    _sincronizarTiempo();
    _actualizarLatido();
    return resultado;
  }

  void _centerLine() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _activeLine.currentContext;
      if (!mounted || !_follow || target == null || !target.mounted) return;
      unawaited(
        Scrollable.ensureVisible(
          target,
          alignment: .35,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final inmersivo = widget.inmersivo;

    final botonSincronizacion = FutureBuilder<ResultadoLetra?>(
      future: _request,
      builder: (context, snapshot) {
        if (snapshot.data?.lineas.isNotEmpty != true) {
          return const SizedBox.shrink();
        }
        return IconButton(
          tooltip: 'Ajustar sincronización',
          isSelected: _ajustando,
          color: inmersivo
              ? (_ajustando ? colors.primary : Colors.white70)
              : null,
          icon: const Icon(Icons.sync_alt_rounded),
          onPressed: _guardando
              ? null
              : () {
                  if (_ajustando) {
                    _previsualizarDesfase(_desfaseGuardado);
                  }
                  setState(() => _ajustando = !_ajustando);
                },
        );
      },
    );

    final cuerpo = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (inmersivo)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
            child: Row(
              children: [
                Text(
                  'LRCLIB',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: Colors.white38,
                    letterSpacing: 0.6,
                  ),
                ),
                const Spacer(),
                if (!_follow)
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      backgroundColor: Colors.white.withValues(alpha: 0.12),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: const StadiumBorder(),
                    ),
                    onPressed: () {
                      setState(() => _follow = true);
                      _centerLine();
                    },
                    child: const T('Seguir letra'),
                  ),
                botonSincronizacion,
              ],
            ),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 8, 10),
            child: Row(
              children: [
                ArtImage(url: widget.track.artSmall, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const T('Letra'),
                      Text(
                        widget.track.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                    ],
                  ),
                ),
                if (!_follow)
                  TextButton(
                    onPressed: () {
                      setState(() => _follow = true);
                      _centerLine();
                    },
                    child: const T('Seguir letra'),
                  ),
                botonSincronizacion,
                IconButton(
                  onPressed: widget.onClose,
                  tooltip: 'Cerrar letra',
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
        ],
        if (_ajustando)
          inmersivo
              ? Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.only(top: 10),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.34),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.10),
                    ),
                  ),
                  child: _panelDeSincronizacion(),
                )
              : _panelDeSincronizacion(),
        if (!inmersivo) const Divider(height: 1),
        Expanded(
          child: FutureBuilder<ResultadoLetra?>(
            future: _request,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done &&
                  _ultimoResultado == null) {
                return Center(
                  child: CircularProgressIndicator(
                    color: inmersivo ? Colors.white70 : null,
                  ),
                );
              }
              if (snapshot.hasError && _ultimoResultado == null) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      T(
                        'No se pudo conectar con LRCLIB.',
                        style: inmersivo
                            ? const TextStyle(color: Colors.white70)
                            : null,
                      ),
                      TextButton(
                        onPressed: () => setState(() {
                          _request = _load(forzar: true);
                        }),
                        child: const T('Reintentar'),
                      ),
                    ],
                  ),
                );
              }
              final lyrics = snapshot.connectionState == ConnectionState.done
                  ? snapshot.data
                  : _ultimoResultado;
              if (lyrics == null) {
                return Center(
                  child: T(
                    'No hay letra disponible en LRCLIB.',
                    style: inmersivo
                        ? const TextStyle(color: Colors.white70)
                        : null,
                  ),
                );
              }
              if (lyrics.instrumental) {
                return Center(
                  child: T(
                    'Pista instrumental',
                    style: inmersivo
                        ? const TextStyle(color: Colors.white70)
                        : null,
                  ),
                );
              }
              if (lyrics.lineas.isEmpty) {
                final texto = Text(
                  lyrics.textoPlano,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: inmersivo ? Colors.white.withValues(alpha: 0.9) : null,
                    height: inmersivo ? 1.5 : null,
                  ),
                );
                final textoPlano = SingleChildScrollView(
                  padding: EdgeInsets.all(inmersivo ? 16 : 28),
                  child: lyrics.sincronizacionDescartada
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            T(
                              'La letra sincronizada es de otra versión y no se usa.',
                              key: const ValueKey('letra-sin-sincronizar'),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: inmersivo
                                    ? Colors.white60
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 12),
                            texto,
                          ],
                        )
                      : texto,
                );
                if (!inmersivo) return textoPlano;
                return ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (bounds) => const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.0, 0.06, 0.9, 1.0],
                    colors: [
                      Colors.transparent,
                      Colors.white,
                      Colors.white,
                      Colors.transparent,
                    ],
                  ).createShader(bounds),
                  child: textoPlano,
                );
              }
              if (widget.player.audioFallbackDifiereDeSpotify && !_sincVoz) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      key: const ValueKey('ofrecer-sincronizacion-voz'),
                      padding: EdgeInsets.fromLTRB(
                        inmersivo ? 8 : 18,
                        8,
                        inmersivo ? 8 : 18,
                        0,
                      ),
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          T(
                            'El audio difiere de la pista original.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: inmersivo
                                  ? Colors.white70
                                  : colors.onSurfaceVariant,
                            ),
                          ),
                          TextButton(
                            onPressed: () => _cambiarSincronizacionVoz(true),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              minimumSize: const Size(0, 28),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const T('Activar sincronización por voz'),
                          ),
                        ],
                      ),
                    ),
                    Expanded(child: _synced(lyrics)),
                  ],
                );
              }
              return _synced(lyrics);
            },
          ),
        ),
        if (!inmersivo)
          const Padding(
            padding: EdgeInsets.fromLTRB(18, 8, 18, 12),
            child: Text('LRCLIB'),
          ),
      ],
    );

    final vista = inmersivo
        ? cuerpo
        : DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  colors.primaryContainer,
                  colors.surface,
                  colors.surface,
                ],
              ),
            ),
            child: cuerpo,
          );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.bracketLeft, alt: true): () =>
            unawaited(_ajustarRapidoDesfase(-_pasoFinoMs)),
        const SingleActivator(LogicalKeyboardKey.minus, alt: true): () =>
            unawaited(_ajustarRapidoDesfase(-_pasoFinoMs)),
        const SingleActivator(LogicalKeyboardKey.bracketRight, alt: true): () =>
            unawaited(_ajustarRapidoDesfase(_pasoFinoMs)),
        const SingleActivator(LogicalKeyboardKey.equal, alt: true): () =>
            unawaited(_ajustarRapidoDesfase(_pasoFinoMs)),
      },
      child: Focus(child: vista),
    );
  }

  Widget _panelDeSincronizacion() {
    final signo = _desfaseMs > 0 ? '+' : '';
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const T('Sincronización de esta canción'),
          Row(
            children: [
              Tooltip(
                message: 'Retrasar la letra 0,5 s',
                child: TextButton(
                  key: const ValueKey('desfase-menos-500'),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: _guardando || _desfaseMs <= -kLimiteDesfaseLetraMs
                      ? null
                      : () => _previsualizarDesfase(_desfaseMs - _pasoFinoMs),
                  child: const Text('-0,5 s'),
                ),
              ),
              IconButton(
                tooltip: 'Retrasar la letra 100 ms',
                icon: const Icon(Icons.remove),
                onPressed: _guardando || _desfaseMs <= -kLimiteDesfaseLetraMs
                    ? null
                    : () => _previsualizarDesfase(_desfaseMs - 100),
              ),
              Expanded(
                child: DeslizadorNeoFy(
                  valor: _desfaseMs.toDouble(),
                  min: -kLimiteDesfaseLetraMs.toDouble(),
                  max: kLimiteDesfaseLetraMs.toDouble(),
                  divisiones: 2 * kLimiteDesfaseLetraMs ~/ 100,
                  formatoSemantico: (ms) => ms > 0
                      ? 'Adelantar ${ms.round()} milisegundos'
                      : ms < 0
                      ? 'Retrasar ${ms.abs().round()} milisegundos'
                      : 'Sin desplazamiento',
                  onChanged: _guardando
                      ? null
                      : (ms) => _previsualizarDesfase(ms.round()),
                ),
              ),
              IconButton(
                tooltip: 'Adelantar la letra 100 ms',
                icon: const Icon(Icons.add),
                onPressed: _guardando || _desfaseMs >= kLimiteDesfaseLetraMs
                    ? null
                    : () => _previsualizarDesfase(_desfaseMs + 100),
              ),
              Tooltip(
                message: 'Adelantar la letra 0,5 s',
                child: TextButton(
                  key: const ValueKey('desfase-mas-500'),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: _guardando || _desfaseMs >= kLimiteDesfaseLetraMs
                      ? null
                      : () => _previsualizarDesfase(_desfaseMs + _pasoFinoMs),
                  child: const Text('+0,5 s'),
                ),
              ),
              SizedBox(
                width: 80,
                child: Text('$signo$_desfaseMs ms', textAlign: TextAlign.end),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  T('Resaltado', style: theme.textTheme.bodyMedium),
                  const SizedBox(width: 10),
                  SegmentadoNeoFy<ModoVisualizacionLetra>(
                    expandir: false,
                    segmentos: const [
                      SegmentoNeoFy(
                        valor: ModoVisualizacionLetra.letras,
                        etiqueta: 'Por letras',
                      ),
                      SegmentoNeoFy(
                        valor: ModoVisualizacionLetra.palabras,
                        etiqueta: 'Por palabras',
                      ),
                    ],
                    seleccion: _modoLetra,
                    onChanged: _cambiarModoLetra,
                  ),
                ],
              ),
              FilaInterruptorNeoFy(
                compacto: true,
                valor: _sincVoz,
                onChanged: _cambiarSincronizacionVoz,
                titulo: 'Sincronizar con voz',
              ),
              if (_sincVoz)
                ValueListenableBuilder<EstadoVoz>(
                  valueListenable: _fuenteVoz.estado,
                  builder: (context, voz, _) {
                    return ValueListenableBuilder<int>(
                      valueListenable: _desfaseVoz,
                      builder: (context, ajusteMs, _) {
                        final etiqueta = !voz.disponible
                            ? 'Audio no disponible'
                            : voz.hayVoz
                            ? 'Voz detectada'
                            : 'Esperando voz';
                        final signoVoz = ajusteMs > 0 ? '+' : '';
                        final texto = ajusteMs == 0
                            ? etiqueta
                            : '$etiqueta · $signoVoz$ajusteMs ms';
                        return Text(
                          texto,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: voz.hayVoz
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        );
                      },
                    );
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: _guardando || _desfaseMs == 0
                      ? null
                      : () => _previsualizarDesfase(0),
                  child: const T('Restablecer'),
                ),
                FilledButton(
                  onPressed: _guardando ? null : _guardarDesfase,
                  child: const T('Guardar'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _synced(ResultadoLetra lyrics) {
    final theme = Theme.of(context);
    final inmersivo = widget.inmersivo;
    final lineStyle = theme.textTheme.headlineSmall?.copyWith(
      fontWeight: FontWeight.w700,
      height: inmersivo ? 1.32 : null,
    );
    return ValueListenableBuilder<int>(
      valueListenable: _indice,
      builder: (context, index, _) {
        final lista = NotificationListener<UserScrollNotification>(
          onNotification: (notification) {
            if (_follow && notification.direction != ScrollDirection.idle) {
              setState(() => _follow = false);
            }
            return false;
          },
          child: SingleChildScrollView(
            padding: inmersivo
                ? const EdgeInsets.fromLTRB(0, 36, 8, 160)
                : const EdgeInsets.fromLTRB(18, 38, 18, 180),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, line) in lyrics.lineas.indexed)
                  Padding(
                    key: index == i ? _activeLine : ValueKey(i),
                    padding: EdgeInsets.only(bottom: inmersivo ? 6 : 8),
                    child: TextButton(
                      onPressed: () {
                        _controladorVoz.reiniciar();
                        _desfaseVoz.value = 0;
                        widget.player.seek(_posicionParaLinea(line));
                      },
                      style: TextButton.styleFrom(
                        backgroundColor: index == i
                            ? (inmersivo
                                  ? Colors.white.withValues(alpha: 0.12)
                                  : theme.colorScheme.primaryContainer
                                        .withValues(alpha: .52))
                            : null,
                        foregroundColor: index == i
                            ? (inmersivo
                                  ? Colors.white
                                  : theme.colorScheme.primary)
                            : (inmersivo
                                  ? Colors.white.withValues(alpha: 0.50)
                                  : theme.colorScheme.onSurfaceVariant),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: EdgeInsets.symmetric(
                          horizontal: inmersivo ? 14 : 12,
                          vertical: inmersivo ? 12 : 14,
                        ),
                        alignment: Alignment.centerLeft,
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 48,
                            child: Text(
                              formatMs(_posicionParaLinea(line)),
                              style: inmersivo
                                  ? TextStyle(
                                      color: index == i
                                          ? Colors.white70
                                          : Colors.white38,
                                      fontSize: 12,
                                    )
                                  : null,
                            ),
                          ),
                          Expanded(
                            child: i == index && line.texto.isNotEmpty
                                ? _pintarKaraoke(line, lineStyle)
                                : Text(
                                    line.texto.isEmpty ? '♪' : line.texto,
                                    style: lineStyle,
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
        if (!inmersivo) return lista;
        return ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0.0, 0.08, 0.88, 1.0],
            colors: [
              Colors.transparent,
              Colors.white,
              Colors.white,
              Colors.transparent,
            ],
          ).createShader(bounds),
          child: lista,
        );
      },
    );
  }

  Widget _pintarKaraoke(LineaDeLetra linea, TextStyle? estilo) {
    final colores = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: ValueListenableBuilder<_SegmentoKaraoke>(
        valueListenable: _segmento,
        builder: (context, texto, _) {
          return Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: texto.anterior,
                  style: TextStyle(color: colores.primary),
                ),
                TextSpan(
                  text: texto.actual,
                  style: TextStyle(
                    color: colores.onSurface,
                    shadows: [Shadow(color: colores.primary, blurRadius: 9)],
                  ),
                ),
                TextSpan(text: texto.siguiente),
              ],
            ),
            style: estilo?.copyWith(color: colores.onSurfaceVariant),
            semanticsLabel: linea.texto,
          );
        },
      ),
    );
  }
}
