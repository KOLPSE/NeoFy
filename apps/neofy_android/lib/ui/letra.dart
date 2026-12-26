import 'dart:async';

import 'package:flutter/material.dart';
import 'package:neofy_core/letra_sincronizada.dart';
import 'package:neofy_core/lrclib.dart';

import '../core/idioma.dart';
import '../core/motor.dart';
import 'app.dart';
import 'reproductor.dart';
import 'tema.dart';
import 'widgets.dart';

/// Letra sincronizada por lineas. En lugar de sondear la posicion programa un
/// unico temporizador para el comienzo de la linea siguiente.
class PaginaLetra extends StatefulWidget {
  const PaginaLetra({super.key});

  @override
  State<PaginaLetra> createState() => _PaginaLetraState();
}

class _PaginaLetraState extends State<PaginaLetra> {
  late final Motor _motor = ServiciosScope.de(context).motor;
  late final AppLifecycleListener _ciclo;
  final _scroll = ScrollController();
  List<GlobalKey> _claves = const [];
  ResultadoLetra? _letra;
  bool _cargando = true;
  Object? _error;
  String? _uri;
  int _linea = -1;
  Timer? _siguiente;
  bool _visible = true;
  bool _ajustando = false;

  int get _desfase => ServiciosScope.de(context).ajustes.desfases[_uri] ?? 0;

  void _mover(int ms) {
    ServiciosScope.de(context).ajustes.fijarDesfase(_uri ?? '', ms == 0 ? 0 : _desfase + ms);
    setState(() {});
    _seguir();
  }
  DateTime _tocada = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _ciclo = AppLifecycleListener(
      onShow: () {
        _visible = true;
        _seguir();
      },
      onHide: () {
        _visible = false;
        _siguiente?.cancel();
      },
    );
    _motor.addListener(_alCambiar);
    _cargar();
  }

  @override
  void dispose() {
    _motor.removeListener(_alCambiar);
    _siguiente?.cancel();
    _ciclo.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _alCambiar() {
    if (_motor.pista?.uri != _uri) {
      _cargar();
    } else {
      _seguir();
    }
  }

  Future<void> _cargar({bool forzar = false}) async {
    final p = _motor.pista;
    _uri = p?.uri;
    _siguiente?.cancel();
    setState(() {
      _letra = null;
      _error = null;
      _linea = -1;
      _cargando = p != null;
    });
    if (p == null) return;
    try {
      final r = await ServiciosScope.de(context).letras.obtener(
        uri: p.uri,
        titulo: p.nombre,
        artistas: p.artistas,
        artistaPrincipal: p.artistas.split(', ').first,
        album: p.album,
        duracionMs: p.duracionMs,
        forzar: forzar,
      );
      if (!mounted || _uri != p.uri) return;
      setState(() {
        _letra = r;
        _claves = [for (final _ in r?.lineas ?? const <LineaDeLetra>[]) GlobalKey()];
        _cargando = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _seguir());
    } catch (e) {
      if (!mounted || _uri != p.uri) return;
      setState(() {
        _error = e;
        _cargando = false;
      });
    }
  }

  void _seguir() {
    _siguiente?.cancel();
    final lineas = _letra?.lineas ?? const <LineaDeLetra>[];
    if (!mounted || !_visible || lineas.isEmpty) return;
    final ms = _motor.posicionMs + _desfase;
    final actual = lineas.lastIndexWhere((l) => l.inicioMs <= ms);
    if (actual != _linea) {
      setState(() => _linea = actual);
      // Si se esta leyendo otra parte, no arrancarla de las manos.
      if (DateTime.now().difference(_tocada) > const Duration(seconds: 4)) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _centrar());
      }
    }
    if (_motor.estado == EstadoReproduccion.sonando && actual + 1 < lineas.length) {
      final falta = lineas[actual + 1].inicioMs - ms;
      _siguiente = Timer(Duration(milliseconds: falta.clamp(20, 1 << 30)), _seguir);
    }
  }

  void _centrar() {
    if (!mounted || _linea < 0 || _linea >= _claves.length) return;
    final c = _claves[_linea].currentContext;
    if (c == null) return;
    Scrollable.ensureVisible(
      c,
      alignment: 0.38,
      duration: duracionNeoFy(c, const Duration(milliseconds: 420)),
      curve: kCurvaNeoFy,
    );
  }

  @override
  Widget build(BuildContext context) => FondoReproductor(
    pista: _motor.pista,
    child: Column(
      children: [
        CabeceraReproductor(
          titulo: _motor.pista?.nombre ?? tr('Letra'),
          cerrar: tr('Cerrar letra'),
          accion: (_letra?.lineas.isEmpty ?? true)
              ? null
              : IconButton(
                  tooltip: tr('Ajustar sincronización'),
                  color: Colors.white,
                  icon: const Icon(Icons.tune_rounded),
                  onPressed: () => setState(() => _ajustando = !_ajustando),
                ),
        ),
        if (_ajustando && (_letra?.lineas.isNotEmpty ?? false))
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: tr('Retrasar la letra'),
                color: Colors.white,
                icon: const Icon(Icons.remove_rounded),
                onPressed: () => _mover(-250),
              ),
              TextButton(
                onPressed: () => _mover(0),
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                child: Text('${_desfase > 0 ? '+' : ''}${(_desfase / 1000).toStringAsFixed(2)} s'),
              ),
              IconButton(
                tooltip: tr('Adelantar la letra'),
                color: Colors.white,
                icon: const Icon(Icons.add_rounded),
                onPressed: () => _mover(250),
              ),
            ],
          ),
        Expanded(child: _cuerpo()),
      ],
    ),
  );

  Widget _cuerpo() {
    if (_cargando) return const Center(child: CircularProgressIndicator());
    final l = _letra;
    if (_error != null) {
      return SingleChildScrollView(
        child: Aviso(
          tr('No se pudo cargar la letra.'),
          accion: tr('Reintentar'),
          alPulsar: () => _cargar(forzar: true),
        ),
      );
    }
    if (l == null) return Center(child: Aviso(tr('No hay letra para esta canción.')));
    if (l.instrumental) return Center(child: Aviso(tr('Es instrumental.')));
    const estilo = TextStyle(fontSize: 24, height: 1.3, fontWeight: FontWeight.w700);
    if (l.lineas.isEmpty) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 48),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Esta letra no está sincronizada.'),
              style: const TextStyle(fontSize: 13, color: Colors.white70),
            ),
            const SizedBox(height: 16),
            Text(l.textoPlano, style: const TextStyle(fontSize: 18, height: 1.6, color: Colors.white)),
          ],
        ),
      );
    }
    return NotificationListener<ScrollStartNotification>(
      onNotification: (n) {
        if (n.dragDetails != null) _tocada = DateTime.now();
        return false;
      },
      child: SingleChildScrollView(
        controller: _scroll,
        padding: EdgeInsets.fromLTRB(24, 24, 24, MediaQuery.sizeOf(context).height * 0.5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, linea) in l.lineas.indexed)
              Semantics(
                key: _claves[i],
                button: true,
                selected: i == _linea,
                child: InkWell(
                  onTap: () {
                    _tocada = DateTime.fromMillisecondsSinceEpoch(0);
                    _motor.buscarPosicion((linea.inicioMs - _desfase).clamp(0, 1 << 31));
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: AnimatedDefaultTextStyle(
                      duration: duracionNeoFy(context, kDuracionVista),
                      style: estilo.copyWith(
                        fontFamily: 'Figtree',
                        color: i == _linea
                            ? Colors.white
                            : Colors.white.withValues(alpha: i < _linea ? 0.6 : 0.5),
                      ),
                      child: Text(linea.texto.isEmpty ? '♪' : linea.texto),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
