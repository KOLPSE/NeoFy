import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../core/temas.dart';
import 'art_image.dart';
import 'movimiento.dart';

/// Las vistas de NeoFy comparten una ruta. Solo al navegar buscamos la
/// miniatura visible más cercana al clic, sin registrar filas ni crear
/// controladores para cada una de las pistas de una lista.
class OrigenPortada extends InheritedWidget {
  const OrigenPortada({super.key, required this.rect, required super.child});
  final Rect? Function() rect;

  @override
  bool updateShouldNotify(OrigenPortada oldWidget) => false;

  static Rect? buscar(
    BuildContext context,
    String? url,
    Offset puntero, {
    bool reproductor = false,
  }) {
    if (!permitirMovimiento(context) ||
        !fluidoActivo(context) ||
        (!reproductor && (url == null || url.isEmpty))) {
      return null;
    }
    final pantalla = Offset.zero & MediaQuery.sizeOf(context);
    Rect? mejor;
    var distancia = double.infinity;
    void visitar(Element e) {
      final w = e.widget;
      if (w is Offstage && w.offstage) return;
      if (w is! ArtImage) {
        e.visitChildren(visitar);
        return;
      }
      if (reproductor
          ? w.key != const ValueKey('portada-reproductor')
          : w.url != url && w.urlGrande != url) {
        return;
      }
      final caja = e.findRenderObject();
      if (caja is! RenderBox || !caja.hasSize || !caja.attached) return;
      final rect = caja.localToGlobal(Offset.zero) & caja.size;
      if (rect.isEmpty || !pantalla.contains(rect.center)) return;
      final d = (rect.center - puntero).distanceSquared;
      if (d < distancia) {
        distancia = d;
        mejor = rect;
      }
    }

    context.visitChildElements(visitar);
    return mejor;
  }
}

/// El portal permite cruzar el recorte de la lista. Su contenido desaparece
/// con el destino incluso si se vuelve atrás durante la transición.
class PortadaCompartida extends StatefulWidget {
  const PortadaCompartida({super.key, required this.child});
  final Widget child;

  @override
  State<PortadaCompartida> createState() => _PortadaCompartidaState();
}

class _PortadaCompartidaState extends State<PortadaCompartida>
    with SingleTickerProviderStateMixin {
  final _portal = OverlayPortalController();
  AnimationController? _avance;
  bool _iniciada = false;
  Rect? _origen;
  Rect? _destino;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_iniciada) return;
    _iniciada = true;
    if (!fluidoActivo(context) || !permitirMovimiento(context)) return;
    _origen = context.getInheritedWidgetOfExactType<OrigenPortada>()?.rect();
    if (_origen == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final caja = context.findRenderObject() as RenderBox;
      final overlay =
          Overlay.of(context).context.findRenderObject() as RenderBox;
      if (!caja.hasSize || caja.size.isEmpty || !permitirMovimiento(context)) {
        setState(() => _origen = null);
        return;
      }
      _destino = caja.localToGlobal(Offset.zero, ancestor: overlay) & caja.size;
      _origen = overlay.globalToLocal(_origen!.topLeft) & _origen!.size;
      _portal.show();
      final muelle = EstiloNeoFy.de(context).movimiento.espacialNormal;
      final avance = _avance = AnimationController.unbounded(vsync: this);
      avance
          .animateWith(
            SpringSimulation(
              muelle,
              0,
              1,
              0,
              snapToEnd: true,
              tolerance: const Tolerance(distance: 0.003, velocity: 0.12),
            ),
          )
          .then((_) {
            if (!mounted) return;
            _portal.hide();
            setState(() => _origen = null);
          });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_origen == null) return widget.child;
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (context) => Positioned.fromRect(
        rect: _destino!,
        child: IgnorePointer(
          child: AnimatedBuilder(
            animation: _avance!,
            child: RepaintBoundary(child: widget.child),
            builder: (context, hijo) {
              final a = _origen!;
              final b = _destino!;
              final resto = permitirMovimiento(context) && fluidoActivo(context)
                  ? 1 - _avance!.value
                  : 0.0;
              return Transform.translate(
                offset: (a.center - b.center) * resto,
                child: Transform.scale(
                  scale: 1 + (a.width / b.width - 1) * resto,
                  child: hijo,
                ),
              );
            },
          ),
        ),
      ),
      child: Opacity(opacity: 0, child: widget.child),
    );
  }

  @override
  void dispose() {
    _avance?.dispose();
    super.dispose();
  }
}
