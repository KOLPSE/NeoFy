import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../core/settings.dart';
import '../core/temas.dart';

/// Los gestos y las reacciones comparten los muelles del tema activo.
bool fluidoActivo(BuildContext context) =>
    EstiloNeoFy.de(context).fluido && !modoRendimiento.value;

bool permitirMovimiento(BuildContext context) =>
    EstiloNeoFy.de(context).movimiento.seMueve &&
    !modoRendimiento.value &&
    !MediaQuery.disableAnimationsOf(context);

const _fundido = Duration(milliseconds: 120);

/// Reacciona a una acción puntual. No se asignan controladores a las filas
/// de una lista ni se escucha el reloj de reproducción.
class ReaccionFluida extends StatefulWidget {
  const ReaccionFluida({
    super.key,
    required this.cambio,
    required this.child,
    this.error = false,
  });

  final int cambio;
  final Widget child;
  final bool error;

  @override
  State<ReaccionFluida> createState() => _ReaccionFluidaState();
}

class _ReaccionFluidaState extends State<ReaccionFluida>
    with SingleTickerProviderStateMixin {
  late final AnimationController _impulso;

  @override
  void initState() {
    super.initState();
    _impulso = AnimationController.unbounded(vsync: this);
  }

  @override
  void didUpdateWidget(ReaccionFluida anterior) {
    super.didUpdateWidget(anterior);
    if (!fluidoActivo(context) ||
        anterior.cambio == widget.cambio ||
        (widget.error && widget.cambio == 0)) {
      return;
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _impulso.value = 0.65;
      _impulso.animateTo(0, duration: _fundido, curve: Curves.easeOut);
      return;
    }
    // Conserva la posición al interrumpir una reacción en marcha.
    final muelle = widget.error
        ? SpringDescription.withDampingRatio(
            mass: 1,
            stiffness: 1400,
            ratio: 0.30,
          )
        : EstiloNeoFy.de(context).movimiento.espacialNormal;
    _impulso.animateWith(
      SpringSimulation(
        muelle,
        _impulso.value,
        0,
        (widget.error ? 36 : 28) + _impulso.velocity.clamp(-5, 5),
      ),
    );
  }

  @override
  void dispose() {
    _impulso.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!fluidoActivo(context)) return widget.child;
    final reducir = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: _impulso,
      child: RepaintBoundary(child: widget.child),
      builder: (context, hijo) {
        final t = _impulso.value.clamp(-1.0, 1.0);
        if (reducir) return Opacity(opacity: 1 - t.abs() * 0.28, child: hijo);
        if (widget.error) {
          return Transform.translate(offset: Offset(6 * t, 0), child: hijo);
        }
        return Transform.scale(scale: 1 + 0.28 * t, child: hijo);
      },
    );
  }
}

class Pulsable extends StatefulWidget {
  const Pulsable({
    super.key,
    required this.child,
    this.escalaPulsada = 0.96,
    this.escalaSobre = 1.02,
    this.activo = true,
  });

  final Widget child;
  final double escalaPulsada;
  final double escalaSobre;
  final bool activo;

  @override
  State<Pulsable> createState() => _PulsableState();
}

class _PulsableState extends State<Pulsable>
    with SingleTickerProviderStateMixin {
  AnimationController? _escala;

  bool _encima = false;
  bool _pulsado = false;

  @override
  void dispose() {
    _escala?.dispose();
    super.dispose();
  }

  Movimiento get _movimiento => EstiloNeoFy.de(context).movimiento;

  bool get _habilitado => widget.activo && permitirMovimiento(context);

  double get _destino {
    if (!_habilitado) return 1;
    if (_pulsado) return widget.escalaPulsada;
    if (_encima) return widget.escalaSobre;
    return 1;
  }

  void _asentar({bool rapido = false}) {
    if (widget.activo &&
        MediaQuery.disableAnimationsOf(context) &&
        _movimiento.seMueve &&
        !modoRendimiento.value) {
      setState(() {});
      return;
    }
    final destino = _destino;
    if (!_habilitado) {
      _escala?.value = 1;
      return;
    }
    var creada = false;
    var escala = _escala;
    if (escala == null) {
      if (destino == 1) return;
      escala = _escala = AnimationController.unbounded(vsync: this, value: 1);
      creada = true;
    }
    escala.animateWith(
      SpringSimulation(
        rapido ? _movimiento.espacialRapido : _movimiento.espacialNormal,
        escala.value,
        destino,
        escala.velocity,
      ),
    );
    if (creada && mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) {
        _encima = true;
        _asentar();
      },
      onExit: (_) {
        _encima = false;
        _pulsado = false;
        _asentar();
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) {
          _pulsado = true;
          _asentar(rapido: true);
        },
        onPointerUp: (_) {
          _pulsado = false;
          _asentar(rapido: true);
        },
        onPointerCancel: (_) {
          _pulsado = false;
          _asentar(rapido: true);
        },
        child:
            widget.activo &&
                MediaQuery.disableAnimationsOf(context) &&
                !modoRendimiento.value &&
                _movimiento.seMueve
            ? AnimatedOpacity(
                opacity: _pulsado ? 0.8 : 1,
                duration: _fundido,
                child: widget.child,
              )
            : !_habilitado || _escala == null
            ? widget.child
            : AnimatedBuilder(
                animation: _escala!,
                builder: (context, hijo) => Transform.scale(
                  scale: _escala!.value,
                  filterQuality: FilterQuality.low,
                  child: hijo,
                ),
                child: widget.child,
              ),
      ),
    );
  }
}

/// Equivale al CSS del desplegable:
/// `transition: max-height 0.3s cubic-bezier(0.2, 0, 0, 1)`.
const Curve kCurvaDesplegable = Cubic(0.2, 0.0, 0.0, 1.0);

const Duration kDuracionDesplegable = Duration(milliseconds: 300);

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
    curve: kCurvaDesplegable,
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
      duration: kDuracionDesplegable,
      value: widget.animar ? 0 : 1,
    );
    if (widget.animar) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final mueve =
            EstiloNeoFy.de(context).movimiento.seMueve &&
            !modoRendimiento.value;
        _c.duration = !mueve
            ? Duration.zero
            : MediaQuery.disableAnimationsOf(context)
            ? _fundido
            : kDuracionDesplegable;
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
    if (MediaQuery.disableAnimationsOf(context) || fluidoActivo(context)) {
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
      duration: kDuracionDesplegable,
      value: widget.abierto ? 1 : 0,
    );
  }

  late final _alto = CurvedAnimation(
    parent: _c,
    curve: kCurvaDesplegable,
    reverseCurve: kCurvaDesplegable,
  );
  late final _opacidad = CurvedAnimation(
    parent: _c,
    curve: const Interval(0, 2 / 3, curve: Curves.linear),
    reverseCurve: const Interval(0, 2 / 3, curve: Curves.linear),
  );
  late final _recorte = CurvedAnimation(
    parent: _c,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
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
    final mueve =
        EstiloNeoFy.de(context).movimiento.seMueve && !modoRendimiento.value;
    if (!mueve) {
      _c.value = abrir ? 1 : 0;
      return;
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.duration = _c.reverseDuration = _fundido;
      if (abrir) {
        _c.forward();
      } else {
        _c.reverse();
      }
      return;
    }
    _c.duration = widget.recorteDirecto
        ? const Duration(milliseconds: 205)
        : kDuracionDesplegable;
    _c.reverseDuration = widget.recorteDirecto
        ? const Duration(milliseconds: 155)
        : kDuracionDesplegable;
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
        if (MediaQuery.disableAnimationsOf(context)) {
          return IgnorePointer(
            ignoring: !widget.abierto,
            child: FadeTransition(opacity: _c, child: lista),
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
      duration: kDuracionDesplegable,
      value: widget.abierto ? 1 : 0,
    );
  }

  late final CurvedAnimation _curva = CurvedAnimation(
    parent: _c,
    curve: kCurvaDesplegable,
  );
  late final Animation<double> _giro = Tween<double>(
    begin: 0.5,
    end: 0,
  ).animate(_curva);

  @override
  void didUpdateWidget(covariant GiroConMuelle viejo) {
    super.didUpdateWidget(viejo);
    if (viejo.abierto == widget.abierto) return;
    final mueve = permitirMovimiento(context);
    _c.duration = mueve ? kDuracionDesplegable : Duration.zero;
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
        duration: modoRendimiento.value ? Duration.zero : _fundido,
        child: RotatedBox(
          quarterTurns: widget.abierto ? 0 : 2,
          child: widget.child,
        ),
      );
    }
    return RotationTransition(turns: _giro, child: widget.child);
  }
}

class PildoraDeNavegacion extends StatefulWidget {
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
  State<PildoraDeNavegacion> createState() => _PildoraDeNavegacionState();
}

class _PildoraDeNavegacionState extends State<PildoraDeNavegacion>
    with SingleTickerProviderStateMixin {
  late final AnimationController _apertura;

  @override
  void initState() {
    super.initState();
    _apertura = AnimationController.unbounded(
      vsync: this,
      value: widget.seleccionado ? 1 : 0,
    );
  }

  @override
  void didUpdateWidget(covariant PildoraDeNavegacion viejo) {
    super.didUpdateWidget(viejo);
    if (viejo.seleccionado == widget.seleccionado) return;
    final movimiento = EstiloNeoFy.de(context).movimiento;
    final destino = widget.seleccionado ? 1.0 : 0.0;
    if (!permitirMovimiento(context)) {
      _apertura.value = destino;
      return;
    }
    _apertura.animateWith(
      SpringSimulation(
        movimiento.espacialRapido,
        _apertura.value,
        destino,
        _apertura.velocity,
      ),
    );
  }

  @override
  void dispose() {
    _apertura.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return AnimatedContainer(
        duration: modoRendimiento.value ? Duration.zero : _fundido,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          color: widget.seleccionado
              ? widget.color
              : widget.color.withValues(alpha: 0),
        ),
        child: widget.child,
      );
    }
    return AnimatedBuilder(
      animation: _apertura,
      builder: (context, hijo) {
        final t = _apertura.value.clamp(0.0, 1.2);
        return Stack(
          children: [
            Positioned.fill(
              child: Center(
                child: FractionallySizedBox(
                  widthFactor: t,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: widget.color.withValues(alpha: t.clamp(0.0, 1.0)),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ),
            ),
            hijo!,
          ],
        );
      },
      child: widget.child,
    );
  }
}
