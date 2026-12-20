import 'package:flutter/material.dart';

import '../core/settings.dart';
import '../core/temas.dart';

/// Curva única de salida para toda la interfaz de NeoFy.
const Curve kCurvaNeoFy = Cubic(0.22, 1.0, 0.36, 1.0);

/// Escala de duraciones unificada.
const Duration kDuracionFeedback = Duration(milliseconds: 140);
const Duration kDuracionPanel = Duration(milliseconds: 180);
const Duration kDuracionVista = Duration(milliseconds: 240);

/// Alias conservados para desplegables existentes.
const Curve kCurvaDesplegable = kCurvaNeoFy;
const Duration kDuracionDesplegable = kDuracionVista;

bool permitirMovimiento(BuildContext context) =>
    EstiloNeoFy.de(context).movimiento.seMueve &&
    !modoRendimiento.value &&
    !MediaQuery.disableAnimationsOf(context);

Duration duracionNeoFy(BuildContext context, Duration base) =>
    permitirMovimiento(context) ? base : Duration.zero;

/// Respuesta táctil discreta al pulsar (sin agrandar tarjetas al pasar el ratón).
class Pulsable extends StatefulWidget {
  const Pulsable({
    super.key,
    required this.child,
    this.escalaPulsada = 0.98,
    this.activo = true,
  });

  final Widget child;
  final double escalaPulsada;
  final bool activo;

  @override
  State<Pulsable> createState() => _PulsableState();
}

class _PulsableState extends State<Pulsable> {
  bool _pulsado = false;

  void _fijar(bool valor) {
    if (_pulsado == valor || !mounted) return;
    setState(() => _pulsado = valor);
  }

  @override
  Widget build(BuildContext context) {
    final mueve = widget.activo && permitirMovimiento(context);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: widget.activo ? (_) => _fijar(true) : null,
      onPointerUp: widget.activo ? (_) => _fijar(false) : null,
      onPointerCancel: widget.activo ? (_) => _fijar(false) : null,
      child: mueve
          ? AnimatedScale(
              scale: _pulsado ? widget.escalaPulsada : 1.0,
              duration: kDuracionFeedback,
              curve: kCurvaNeoFy,
              filterQuality: FilterQuality.low,
              child: widget.child,
            )
          : widget.child,
    );
  }
}

class EntradaDeLista extends StatefulWidget {
  const EntradaDeLista({super.key, required this.child, this.animar = true});

  final Widget child;
  final bool animar;

  @override
  State<EntradaDeLista> createState() => _EntradaDeListaState();
}

class _EntradaDeListaState extends State<EntradaDeLista>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late final CurvedAnimation _alto = CurvedAnimation(
    parent: _c,
    curve: kCurvaNeoFy,
  );
  late final CurvedAnimation _opacidad = CurvedAnimation(
    parent: _c,
    curve: const Interval(0, 0.7, curve: Curves.linear),
  );

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: kDuracionVista,
      value: widget.animar ? 0 : 1,
    );
    if (widget.animar) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _c.duration = duracionNeoFy(context, kDuracionVista);
        _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _alto.dispose();
    _opacidad.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!permitirMovimiento(context)) {
      return FadeTransition(opacity: _opacidad, child: widget.child);
    }
    return SizeTransition(
      sizeFactor: _alto,
      alignment: Alignment.topCenter,
      child: FadeTransition(opacity: _opacidad, child: widget.child),
    );
  }
}

class Plegable extends StatefulWidget {
  const Plegable({
    super.key,
    required this.abierto,
    required this.contenidoAbierto,
    required this.contenidoCerrado,
    this.recorteDirecto = false,
  });

  final bool abierto;
  final Widget contenidoAbierto;
  final Widget contenidoCerrado;
  final bool recorteDirecto;

  @override
  State<Plegable> createState() => _PlegableState();
}

class _PlegableState extends State<Plegable>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: kDuracionVista,
      value: widget.abierto ? 1 : 0,
    );
  }

  late final _alto = CurvedAnimation(
    parent: _c,
    curve: kCurvaNeoFy,
    reverseCurve: kCurvaNeoFy,
  );
  late final _opacidad = CurvedAnimation(
    parent: _c,
    curve: const Interval(0, 2 / 3, curve: Curves.linear),
    reverseCurve: const Interval(0, 2 / 3, curve: Curves.linear),
  );
  late final _recorte = CurvedAnimation(
    parent: _c,
    curve: kCurvaNeoFy,
    reverseCurve: kCurvaNeoFy,
  );

  @override
  void didUpdateWidget(covariant Plegable viejo) {
    super.didUpdateWidget(viejo);
    if (viejo.abierto == widget.abierto) return;
    _lanzar(widget.abierto);
  }

  @override
  void dispose() {
    _alto.dispose();
    _opacidad.dispose();
    _recorte.dispose();
    _c.dispose();
    super.dispose();
  }

  void _lanzar(bool abrir) {
    if (!permitirMovimiento(context)) {
      _c.value = abrir ? 1 : 0;
      return;
    }
    _c.duration = widget.recorteDirecto ? kDuracionPanel : kDuracionVista;
    _c.reverseDuration = kDuracionPanel;
    if (abrir) {
      _c.forward();
    } else {
      _c.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: RepaintBoundary(child: widget.contenidoAbierto),
      builder: (context, lista) {
        if (_c.value <= 0 && !widget.abierto) {
          return widget.contenidoCerrado;
        }
        if (!permitirMovimiento(context)) {
          return IgnorePointer(
            ignoring: !widget.abierto,
            child: widget.abierto ? lista : widget.contenidoCerrado,
          );
        }
        if (widget.recorteDirecto) {
          final opacidadFijada = (1 - _c.value * 5).clamp(0.0, 1.0);
          return Stack(
            children: [
              if (opacidadFijada > 0)
                IgnorePointer(
                  child: Opacity(
                    opacity: opacidadFijada,
                    child: widget.contenidoCerrado,
                  ),
                ),
              SizeTransition(
                sizeFactor: _recorte,
                alignment: Alignment.topCenter,
                child: IgnorePointer(
                  ignoring: !widget.abierto,
                  child: ExcludeFocus(
                    excluding: !widget.abierto,
                    child: lista!,
                  ),
                ),
              ),
            ],
          );
        }
        return Stack(
          children: [
            SizeTransition(
              sizeFactor: _alto,
              alignment: Alignment.topCenter,
              child: FadeTransition(opacity: _opacidad, child: lista),
            ),
            if (_opacidad.value < 0.97)
              IgnorePointer(
                ignoring: _opacidad.value > 0.2,
                child: FadeTransition(
                  opacity: ReverseAnimation(_opacidad),
                  child: widget.contenidoCerrado,
                ),
              ),
          ],
        );
      },
    );
  }
}

class GiroConMuelle extends StatefulWidget {
  const GiroConMuelle({super.key, required this.abierto, required this.child});

  final bool abierto;
  final Widget child;

  @override
  State<GiroConMuelle> createState() => _GiroConMuelleState();
}

class _GiroConMuelleState extends State<GiroConMuelle>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: kDuracionPanel,
      value: widget.abierto ? 1 : 0,
    );
  }

  late final CurvedAnimation _curva = CurvedAnimation(
    parent: _c,
    curve: kCurvaNeoFy,
    reverseCurve: kCurvaNeoFy,
  );
  late final Animation<double> _giro = Tween<double>(
    begin: 0.5,
    end: 0,
  ).animate(_curva);

  @override
  void didUpdateWidget(covariant GiroConMuelle viejo) {
    super.didUpdateWidget(viejo);
    if (viejo.abierto == widget.abierto) return;
    _c.duration = duracionNeoFy(context, kDuracionPanel);
    if (widget.abierto) {
      _c.forward();
    } else {
      _c.reverse();
    }
  }

  @override
  void dispose() {
    _curva.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return AnimatedOpacity(
        opacity: widget.abierto ? 1 : 0.82,
        duration: duracionNeoFy(context, kDuracionFeedback),
        child: RotatedBox(
          quarterTurns: widget.abierto ? 0 : 2,
          child: widget.child,
        ),
      );
    }
    return RotationTransition(turns: _giro, child: widget.child);
  }
}

class PildoraDeNavegacion extends StatelessWidget {
  const PildoraDeNavegacion({
    super.key,
    required this.seleccionado,
    required this.color,
    required this.child,
  });

  final bool seleccionado;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final duracion = duracionNeoFy(context, kDuracionFeedback);
    return AnimatedContainer(
      duration: duracion,
      curve: kCurvaNeoFy,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: seleccionado ? color : color.withValues(alpha: 0),
      ),
      child: child,
    );
  }
}
