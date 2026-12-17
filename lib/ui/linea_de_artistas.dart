import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/settings.dart';
import '../core/temas.dart';
import 'titulo_desplazable.dart';

class LineaDeArtistas extends StatefulWidget {
  const LineaDeArtistas({
    super.key,
    required this.artistas,
    required this.texto,
    this.estilo,
    this.onAbrir,
  });

  final List<ArtistaDePista> artistas;
  final String texto;
  final TextStyle? estilo;
  final void Function(ArtistaDePista artista)? onAbrir;

  @override
  State<LineaDeArtistas> createState() => _LineaDeArtistasState();
}

class _LineaDeArtistasState extends State<LineaDeArtistas>
    with SingleTickerProviderStateMixin {
  late final AnimationController _avance;
  bool _encima = false;
  int? _sobre;
  String? _textoMedido;
  TextStyle? _estiloMedido;
  TextDirection? _dirMedida;
  double _anchoMedido = 0;
  double _altoMedido = 0;

  (double, double) _asegurarMedida(
    TextStyle estilo,
    TextDirection direccion,
  ) {
    if (_textoMedido == widget.texto &&
        _estiloMedido == estilo &&
        _dirMedida == direccion) {
      return (_anchoMedido, _altoMedido);
    }
    // Se mide cada tramo por separado porque así lo pinta _fila: si se midiera
    // la línea entera como un solo texto, el ancho real de la Row (nombre +
    // ", " + nombre…) sale unos píxeles mayor y desborda cuando hay muchos
    // artistas.
    (double ancho, double alto) medirTramo(String texto) {
      final medidor = TextPainter(
        text: TextSpan(text: texto, style: estilo),
        textDirection: direccion,
      )..layout();
      final medida = (medidor.width, medidor.height);
      medidor.dispose();
      return medida;
    }

    // La altura también sale de los nombres reales: uno con acentos u otro
    // alfabeto puede levantar métricas de fuente de reserva más altas que las
    // de una muestra cualquiera, y si el hueco se queda corto el ClipRect corta
    // el renglón.
    var anchoDelTexto = 0.0;
    var altoDelTexto = 0.0;
    for (var i = 0; i < widget.artistas.length; i++) {
      if (i > 0) {
        final sep = medirTramo(', ');
        anchoDelTexto += sep.$1;
        altoDelTexto = math.max(altoDelTexto, sep.$2);
      }
      final nombre = medirTramo(widget.artistas[i].name);
      anchoDelTexto += nombre.$1;
      altoDelTexto = math.max(altoDelTexto, nombre.$2);
    }
    _textoMedido = widget.texto;
    _estiloMedido = estilo;
    _dirMedida = direccion;
    _anchoMedido = anchoDelTexto;
    _altoMedido = altoDelTexto;
    return (_anchoMedido, _altoMedido);
  }

  @override
  void initState() {
    super.initState();
    _avance = AnimationController.unbounded(vsync: this, value: 0);
  }

  @override
  void didUpdateWidget(covariant LineaDeArtistas viejo) {
    super.didUpdateWidget(viejo);
    if (viejo.texto != widget.texto) {
      _avance.stop();
      _avance.value = 0;
      _sobre = null;
    }
  }

  @override
  void dispose() {
    _avance.dispose();
    super.dispose();
  }

  bool get _puedeMoverse =>
      EstiloNeoFy.de(context).movimiento.seMueve && !modoRendimiento.value;

  void _empezar(double recorrido) {
    if (!_puedeMoverse || recorrido <= 0) return;
    final velocidad =
        kVelocidadDelTitulo * EstiloNeoFy.de(context).movimiento.velocidad;
    final quedan = recorrido - _avance.value;
    if (quedan <= 0) return;
    _avance.animateTo(
      recorrido,
      duration: Duration(milliseconds: (quedan / velocidad * 1000).round()),
      curve: Curves.linear,
    );
  }

  void _volver() {
    if (!_puedeMoverse) {
      _avance.value = 0;
      return;
    }
    _avance.animateTo(0, duration: kVueltaDelTitulo, curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final estilo =
        DefaultTextStyle.of(context).style.merge(widget.estilo);
    if (widget.artistas.isEmpty) {
      return TituloDesplazable(texto: widget.texto, estilo: widget.estilo);
    }

    return LayoutBuilder(
      builder: (context, restricciones) {
        final (anchoDelTexto, altoDelTexto) =
            _asegurarMedida(estilo, Directionality.of(context));
        final hueco = restricciones.maxWidth;
        final recorrido = anchoDelTexto - hueco;

        if (recorrido <= 0.5) {
          return FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: _fila(estilo),
          );
        }

        final textoCompleto = widget.texto.isNotEmpty
            ? widget.texto
            : widget.artistas.map((a) => a.name).join(', ');

        return MouseRegion(
          onEnter: (_) {
            if (!_encima) setState(() => _encima = true);
            _empezar(recorrido);
          },
          onExit: (_) {
            if (_encima || _sobre != null) {
              setState(() {
                _encima = false;
                _sobre = null;
              });
            }
            _volver();
          },
          child: AnimatedBuilder(
            animation: _avance,
            builder: (context, _) {
              final desplazado = _avance.value.clamp(0.0, recorrido);
              if (!_encima && desplazado <= 0.5) {
                return Text(
                  textoCompleto,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: estilo,
                );
              }
              return SizedBox(
                height: altoDelTexto,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.centerLeft,
                    minWidth: anchoDelTexto,
                    maxWidth: anchoDelTexto,
                    minHeight: altoDelTexto,
                    maxHeight: altoDelTexto,
                    child: Transform.translate(
                      offset: Offset(-desplazado, 0),
                      child: _fila(estilo),
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _fila(TextStyle estilo) {
    final theme = Theme.of(context);
    final tenue = estilo.color ?? theme.colorScheme.onSurfaceVariant;
    final activo = theme.colorScheme.primary;

    final hijos = <Widget>[];
    for (var i = 0; i < widget.artistas.length; i++) {
      if (i > 0) {
        hijos.add(Text(', ', style: estilo, maxLines: 1, softWrap: false));
      }
      final a = widget.artistas[i];
      final sePuede = a.sePuedeAbrir && widget.onAbrir != null;
      final encima = _sobre == i;
      hijos.add(
        MouseRegion(
          cursor: sePuede
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          onEnter: sePuede
              ? (_) => setState(() => _sobre = i)
              : null,
          onExit: sePuede
              ? (_) => setState(() {
                    if (_sobre == i) _sobre = null;
                  })
              : null,
          child: GestureDetector(
            onTap: sePuede ? () => widget.onAbrir!(a) : null,
            child: Text(
              a.name,
              maxLines: 1,
              softWrap: false,
              style: estilo.copyWith(
                color: encima && sePuede ? activo : tenue,
                decoration:
                    encima && sePuede ? TextDecoration.underline : null,
                decorationColor: activo,
              ),
            ),
          ),
        ),
      );
    }
    return Row(mainAxisSize: MainAxisSize.min, children: hijos);
  }
}
