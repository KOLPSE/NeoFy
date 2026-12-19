import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;

import '../core/settings.dart' show modoRendimiento;
import '../core/temas.dart';
import 'movimiento.dart';
import 'texto_traducido.dart';

/// Controles de selección de NeoFy: selector desplegable, control segmentado,
/// interruptor con título, deslizador con valor, filtro y fila de opción.
///
/// Todos leen colores, radio y movimiento del tema activo, responden a ratón
/// y teclado (Tab, flechas, Enter, Espacio, Esc) y recortan el texto en vez de
/// desbordar en ventanas pequeñas.

const Duration _kDuracionControl = Duration(milliseconds: 160);

bool _seMueve(BuildContext context) =>
    EstiloNeoFy.de(context).movimiento.seMueve && !modoRendimiento.value;

Duration _duracion(BuildContext context) =>
    _seMueve(context) ? _kDuracionControl : Duration.zero;

bool get _tecladoActivo =>
    FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

/// Etiqueta de un control. Se traduce al idioma de Ajustes salvo que sea un
/// dato (por ejemplo «320 kbit/s»).
class _Etiqueta extends StatelessWidget {
  const _Etiqueta(this.texto, {required this.traducir, this.style});

  final String texto;
  final bool traducir;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return traducir
        ? T(texto, style: style, maxLines: 1, overflow: TextOverflow.ellipsis)
        : Text(
            texto,
            style: style,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );
  }
}

/// Borde de un campo: reposo, hover, foco con teclado o abierto.
Color _colorDeBorde(
  ColorScheme esquema, {
  required bool abierto,
  required bool enfocado,
  required bool encima,
}) {
  if (abierto || enfocado) return esquema.primary;
  if (encima) return esquema.outline;
  return esquema.outlineVariant;
}

// ---------------------------------------------------------------------------
// Selector desplegable
// ---------------------------------------------------------------------------

class OpcionSelector<V> {
  const OpcionSelector({
    required this.valor,
    required this.etiqueta,
    this.traducir = true,
    this.icono,
  });

  final V valor;
  final String etiqueta;

  /// Falso para datos que no son texto de interfaz («320 kbit/s»).
  final bool traducir;
  final IconData? icono;
}

/// Sustituye a `DropdownButton`: campo redondeado con el borde y el foco del
/// resto de la interfaz y un menú del mismo estilo que los menús contextuales.
class SelectorNeoFy<V> extends StatefulWidget {
  const SelectorNeoFy({
    super.key,
    required this.valor,
    required this.opciones,
    required this.onChanged,
    this.etiquetaSemantica,
    this.anchoMinimo = 132,
    this.anchoMaximo = 240,
  });

  /// Opción elegida. Si no coincide con ninguna se muestra el campo vacío.
  final V? valor;
  final List<OpcionSelector<V>> opciones;

  /// Null deja el selector desactivado.
  final ValueChanged<V>? onChanged;
  final String? etiquetaSemantica;
  final double anchoMinimo;
  final double anchoMaximo;

  @override
  State<SelectorNeoFy<V>> createState() => _SelectorNeoFyState<V>();
}

class _SelectorNeoFyState<V> extends State<SelectorNeoFy<V>> {
  final _controlador = MenuController();
  final _foco = FocusNode(debugLabel: 'SelectorNeoFy');
  final _claveCampo = GlobalKey();
  var _abierto = false;
  var _encima = false;
  var _enfocado = false;
  double _anchoMenu = 0;

  bool get _activo => widget.onChanged != null && widget.opciones.isNotEmpty;

  @override
  void dispose() {
    _foco.dispose();
    super.dispose();
  }

  void _alternar() {
    if (!_activo) return;
    if (_controlador.isOpen) {
      _controlador.close();
      return;
    }
    final caja = _claveCampo.currentContext?.findRenderObject();
    if (caja is RenderBox && caja.hasSize) {
      setState(() => _anchoMenu = caja.size.width);
    }
    _foco.requestFocus();
    _controlador.open();
  }

  void _cerrar() {
    if (_controlador.isOpen) _controlador.close();
  }

  void _abrirConFlecha() {
    if (_activo && !_controlador.isOpen) _alternar();
  }

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final radio = EstiloNeoFy.de(context).radio;
    final radioItem = math.max(0.0, radio - 4);

    final elegida = widget.opciones
        .where((o) => o.valor == widget.valor)
        .cast<OpcionSelector<V>?>()
        .firstWhere((_) => true, orElse: () => null);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown): _abrirConFlecha,
        const SingleActivator(LogicalKeyboardKey.arrowUp): _abrirConFlecha,
        const SingleActivator(LogicalKeyboardKey.escape): _cerrar,
      },
      child: MenuAnchor(
        controller: _controlador,
        onOpen: () => setState(() => _abierto = true),
        onClose: () => setState(() => _abierto = false),
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(esquema.surfaceContainerHigh),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          elevation: WidgetStatePropertyAll(modoRendimiento.value ? 2 : 8),
          padding: const WidgetStatePropertyAll(EdgeInsets.all(4)),
          minimumSize: WidgetStatePropertyAll(Size(_anchoMenu, 0)),
          maximumSize: WidgetStatePropertyAll(
            Size(math.max(360, _anchoMenu), double.infinity),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radio),
              side: BorderSide(color: esquema.outlineVariant),
            ),
          ),
        ),
        menuChildren: [
          for (final opcion in widget.opciones)
            _ItemDeSelector<V>(
              opcion: opcion,
              elegida: opcion.valor == widget.valor,
              radio: radioItem,
              onElegir: () => widget.onChanged?.call(opcion.valor),
            ),
        ],
        builder: (context, controlador, _) =>
            _campo(context, esquema, radio, elegida),
      ),
    );
  }

  Widget _campo(
    BuildContext context,
    ColorScheme esquema,
    double radio,
    OpcionSelector<V>? elegida,
  ) {
    final theme = Theme.of(context);
    final activo = _activo;
    final borde = _colorDeBorde(
      esquema,
      abierto: _abierto,
      enfocado: _enfocado && _tecladoActivo,
      encima: _encima && activo,
    );
    final colorTexto = activo
        ? esquema.onSurface
        : esquema.onSurface.withValues(alpha: 0.38);
    final mueve = _seMueve(context);

    return Semantics(
      button: true,
      enabled: activo,
      expanded: _abierto,
      label: widget.etiquetaSemantica,
      value: elegida?.etiqueta,
      excludeSemantics: true,
      onTap: activo ? _alternar : null,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        widthFactor: 1,
        heightFactor: 1,
        child: ConstrainedBox(
          key: _claveCampo,
          constraints: BoxConstraints(
            minWidth: widget.anchoMinimo,
            maxWidth: widget.anchoMaximo,
            minHeight: 40,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              focusNode: _foco,
              onTap: activo ? _alternar : null,
              onHover: (v) => setState(() => _encima = v),
              onFocusChange: (v) => setState(() => _enfocado = v),
              borderRadius: BorderRadius.circular(radio),
              mouseCursor: activo
                  ? SystemMouseCursors.click
                  : SystemMouseCursors.basic,
              hoverColor: Colors.transparent,
              focusColor: Colors.transparent,
              highlightColor: Colors.transparent,
              splashFactory: NoSplash.splashFactory,
              child: AnimatedContainer(
                duration: _duracion(context),
                curve: kCurvaDesplegable,
                padding: const EdgeInsets.only(left: 12, right: 8),
                decoration: BoxDecoration(
                  color: esquema.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(radio),
                  border: Border.all(
                    color: borde,
                    width: (_abierto || (_enfocado && _tecladoActivo))
                        ? 1.5
                        : 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (elegida?.icono != null) ...[
                      Icon(elegida!.icono, size: 18, color: colorTexto),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: elegida == null
                          ? const SizedBox(width: 1)
                          : _Etiqueta(
                              elegida.etiqueta,
                              traducir: elegida.traducir,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colorTexto,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                    ),
                    const SizedBox(width: 6),
                    AnimatedRotation(
                      turns: _abierto ? 0.5 : 0,
                      duration: mueve ? _kDuracionControl : Duration.zero,
                      curve: kCurvaDesplegable,
                      child: Icon(
                        Icons.expand_more,
                        size: 20,
                        color: activo
                            ? esquema.onSurfaceVariant
                            : esquema.onSurface.withValues(alpha: 0.38),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ItemDeSelector<V> extends StatelessWidget {
  const _ItemDeSelector({
    required this.opcion,
    required this.elegida,
    required this.radio,
    required this.onElegir,
  });

  final OpcionSelector<V> opcion;
  final bool elegida;
  final double radio;
  final VoidCallback onElegir;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final esquema = theme.colorScheme;
    return Semantics(
      selected: elegida,
      inMutuallyExclusiveGroup: true,
      child: MenuItemButton(
        onPressed: onElegir,
        leadingIcon: opcion.icono == null
            ? null
            : Icon(
                opcion.icono,
                size: 18,
                color: elegida ? esquema.primary : esquema.onSurfaceVariant,
              ),
        trailingIcon: elegida
            ? Icon(Icons.check, size: 18, color: esquema.primary)
            : const SizedBox(width: 18),
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(0, 40)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 10),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(radio)),
          ),
          backgroundColor: WidgetStatePropertyAll(
            elegida
                ? esquema.primary.withValues(alpha: 0.12)
                : Colors.transparent,
          ),
          foregroundColor: WidgetStatePropertyAll(esquema.onSurface),
          overlayColor: WidgetStateProperty.resolveWith((estados) {
            if (estados.contains(WidgetState.pressed)) {
              return esquema.primary.withValues(alpha: 0.18);
            }
            if (estados.contains(WidgetState.focused)) {
              return esquema.primary.withValues(alpha: 0.16);
            }
            if (estados.contains(WidgetState.hovered)) {
              return esquema.primary.withValues(alpha: 0.08);
            }
            return Colors.transparent;
          }),
          textStyle: WidgetStatePropertyAll(
            theme.textTheme.bodyMedium?.copyWith(
              fontWeight: elegida ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
        child: _Etiqueta(opcion.etiqueta, traducir: opcion.traducir),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Control segmentado
// ---------------------------------------------------------------------------

class SegmentoNeoFy<V> {
  const SegmentoNeoFy({
    required this.valor,
    required this.etiqueta,
    this.icono,
    this.traducir = true,
  });

  final V valor;
  final String etiqueta;
  final IconData? icono;

  /// Falso para nombres propios que no se traducen («Preview»).
  final bool traducir;
}

/// Sustituye a `SegmentedButton`: grupo de opciones excluyentes con el
/// segmento activo en el color de acento. Las flechas mueven el foco entre
/// segmentos y Enter o Espacio eligen.
class SegmentadoNeoFy<V> extends StatelessWidget {
  const SegmentadoNeoFy({
    super.key,
    required this.segmentos,
    required this.seleccion,
    required this.onChanged,
    this.expandir = true,
  });

  final List<SegmentoNeoFy<V>> segmentos;

  /// Null no marca ninguno (tema experimental).
  final V? seleccion;

  /// Null desactiva todo el grupo.
  final ValueChanged<V>? onChanged;

  /// Reparte el ancho disponible a partes iguales. Falso ocupa lo justo.
  final bool expandir;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final radio = EstiloNeoFy.de(context).radio;
    final radioInterior = math.max(0.0, radio - 3);
    return Semantics(
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: esquema.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(radio),
          border: Border.all(color: esquema.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: FocusTraversalGroup(
            policy: ReadingOrderTraversalPolicy(),
            child: Row(
              mainAxisSize: expandir ? MainAxisSize.max : MainAxisSize.min,
              children: [
                for (final segmento in segmentos)
                  if (expandir)
                    Expanded(child: _segmento(segmento, radioInterior))
                  else
                    Flexible(child: _segmento(segmento, radioInterior)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _segmento(SegmentoNeoFy<V> segmento, double radio) => _Segmento<V>(
    segmento: segmento,
    elegido: segmento.valor == seleccion,
    radio: radio,
    onTap: onChanged == null ? null : () => onChanged!(segmento.valor),
  );
}

class _Segmento<V> extends StatefulWidget {
  const _Segmento({
    required this.segmento,
    required this.elegido,
    required this.radio,
    required this.onTap,
  });

  final SegmentoNeoFy<V> segmento;
  final bool elegido;
  final double radio;
  final VoidCallback? onTap;

  @override
  State<_Segmento<V>> createState() => _SegmentoState<V>();
}

class _SegmentoState<V> extends State<_Segmento<V>> {
  var _encima = false;
  var _enfocado = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final esquema = theme.colorScheme;
    final activo = widget.onTap != null;
    final elegido = widget.elegido;
    final conFoco = _enfocado && _tecladoActivo;

    final Color fondo;
    final Color texto;
    if (elegido) {
      fondo = activo
          ? esquema.primary
          : esquema.onSurface.withValues(alpha: 0.12);
      texto = activo
          ? contrasteSobre(esquema.primary)
          : esquema.onSurface.withValues(alpha: 0.38);
    } else {
      fondo = _encima && activo
          ? esquema.primary.withValues(alpha: 0.10)
          : Colors.transparent;
      texto = activo
          ? esquema.onSurface
          : esquema.onSurface.withValues(alpha: 0.38);
    }

    return Semantics(
      button: true,
      selected: elegido,
      enabled: activo,
      inMutuallyExclusiveGroup: true,
      label: widget.segmento.etiqueta,
      excludeSemantics: true,
      onTap: widget.onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: widget.onTap,
          onHover: (v) => setState(() => _encima = v),
          onFocusChange: (v) => setState(() => _enfocado = v),
          borderRadius: BorderRadius.circular(widget.radio),
          mouseCursor: activo
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          highlightColor: Colors.transparent,
          splashFactory: NoSplash.splashFactory,
          child: AnimatedContainer(
            duration: _duracion(context),
            curve: kCurvaDesplegable,
            constraints: const BoxConstraints(minHeight: 32),
            padding: EdgeInsets.symmetric(
              horizontal: widget.segmento.icono == null ? 6 : 12,
            ),
            decoration: BoxDecoration(
              color: fondo,
              borderRadius: BorderRadius.circular(widget.radio),
              border: conFoco
                  ? Border.all(color: esquema.primary, width: 1.5)
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (widget.segmento.icono != null) ...[
                  Icon(widget.segmento.icono, size: 18, color: texto),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: _Etiqueta(
                    widget.segmento.etiqueta,
                    traducir: widget.segmento.traducir,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: texto,
                      fontWeight: elegido ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Interruptor
// ---------------------------------------------------------------------------

/// Sustituye a `SwitchListTile` y a los `Switch` sueltos: toda la fila
/// conmuta, con título, texto de apoyo opcional y el interruptor del tema.
class FilaInterruptorNeoFy extends StatelessWidget {
  const FilaInterruptorNeoFy({
    super.key,
    required this.titulo,
    required this.valor,
    required this.onChanged,
    this.subtitulo,
    this.compacto = false,
  });

  final String titulo;
  final String? subtitulo;
  final bool valor;

  /// Null desactiva la fila.
  final ValueChanged<bool>? onChanged;

  /// Interruptor y título juntos, sin ocupar todo el ancho (barras de
  /// herramientas y paneles pequeños).
  final bool compacto;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final esquema = theme.colorScheme;
    final radio = math.max(0.0, EstiloNeoFy.de(context).radio - 4);
    final activo = onChanged != null;
    final colorTitulo = activo
        ? null
        : esquema.onSurface.withValues(alpha: 0.38);

    final interruptor = ExcludeFocus(
      child: Switch(value: valor, onChanged: onChanged),
    );
    final textos = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        T(
          titulo,
          style: theme.textTheme.bodyLarge?.copyWith(color: colorTitulo),
        ),
        if (subtitulo != null)
          T(
            subtitulo!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: esquema.onSurfaceVariant,
            ),
          ),
      ],
    );

    return Semantics(
      container: true,
      toggled: valor,
      enabled: activo,
      label: titulo,
      hint: subtitulo,
      excludeSemantics: true,
      onTap: activo ? () => onChanged!(!valor) : null,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: activo ? () => onChanged!(!valor) : null,
          borderRadius: BorderRadius.circular(radio),
          focusColor: esquema.primary.withValues(alpha: 0.12),
          splashFactory: NoSplash.splashFactory,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: compacto
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        interruptor,
                        const SizedBox(width: 8),
                        Flexible(child: textos),
                        const SizedBox(width: 4),
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(child: textos),
                        const SizedBox(width: 12),
                        interruptor,
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Deslizador
// ---------------------------------------------------------------------------

/// Sustituye a los `Slider` de ajustes: etiqueta y valor arriba, barra con la
/// geometría del tema debajo. Sin etiqueta solo pinta la barra.
class DeslizadorNeoFy extends StatelessWidget {
  const DeslizadorNeoFy({
    super.key,
    required this.valor,
    required this.min,
    required this.max,
    required this.onChanged,
    this.onChangeEnd,
    this.divisiones,
    this.etiqueta,
    this.textoValor,
    this.formatoSemantico,
  });

  final double valor;
  final double min;
  final double max;
  final int? divisiones;

  /// Null desactiva el deslizador.
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
  final String? etiqueta;

  /// Valor a la derecha de la etiqueta («6 s»).
  final String? textoValor;
  final String Function(double valor)? formatoSemantico;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final esquema = theme.colorScheme;
    final radio = math.max(4.0, EstiloNeoFy.de(context).radio / 2);
    final barra = Slider(
      value: valor.clamp(min, max),
      min: min,
      max: max,
      divisions: divisiones,
      onChanged: onChanged,
      onChangeEnd: onChangeEnd,
      semanticFormatterCallback: formatoSemantico,
    );
    if (etiqueta == null && textoValor == null) return barra;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (etiqueta != null)
              Expanded(
                child: T(
                  etiqueta!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: esquema.onSurfaceVariant,
                  ),
                ),
              )
            else
              const Spacer(),
            if (textoValor != null) ...[
              const SizedBox(width: 12),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: esquema.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(radio),
                  border: Border.all(color: esquema.outlineVariant),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  child: Text(
                    textoValor!,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        barra,
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Filtro
// ---------------------------------------------------------------------------

/// Sustituye a los `ChoiceChip` sueltos: píldora de filtro con el acento del
/// tema cuando está elegida. Sigue siendo un `ChoiceChip` por dentro.
class FiltroNeoFy extends StatelessWidget {
  const FiltroNeoFy({
    super.key,
    required this.etiqueta,
    required this.seleccionado,
    required this.onSelected,
    this.forma,
  });

  final String etiqueta;
  final bool seleccionado;
  final ValueChanged<bool> onSelected;
  final OutlinedBorder? forma;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: forma,
      label: T(etiqueta),
      selected: seleccionado,
      onSelected: onSelected,
    );
  }
}

// ---------------------------------------------------------------------------
// Fila de opción excluyente
// ---------------------------------------------------------------------------

/// Fila de una lista de opciones excluyentes (idiomas): marca a la izquierda,
/// título y detalle, y tinte de acento en la elegida.
class FilaOpcionNeoFy extends StatelessWidget {
  const FilaOpcionNeoFy({
    super.key,
    required this.titulo,
    required this.elegida,
    required this.onTap,
    this.detalle,
    this.traducirTitulo = false,
    this.traducirDetalle = false,
  });

  final String titulo;
  final String? detalle;
  final bool elegida;
  final VoidCallback onTap;
  final bool traducirTitulo;
  final bool traducirDetalle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final esquema = theme.colorScheme;
    final radio = math.max(0.0, EstiloNeoFy.de(context).radio - 4);
    return Semantics(
      button: true,
      selected: elegida,
      inMutuallyExclusiveGroup: true,
      label: titulo,
      hint: detalle,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(radio),
          focusColor: esquema.primary.withValues(alpha: 0.14),
          splashFactory: NoSplash.splashFactory,
          child: AnimatedContainer(
            duration: _duracion(context),
            curve: kCurvaDesplegable,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            decoration: BoxDecoration(
              color: elegida
                  ? esquema.primary.withValues(alpha: 0.12)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(radio),
            ),
            child: Row(
              children: [
                Icon(
                  elegida ? Icons.check_circle : Icons.circle_outlined,
                  size: 18,
                  color: elegida ? esquema.primary : esquema.onSurfaceVariant,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Etiqueta(
                        titulo,
                        traducir: traducirTitulo,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: elegida
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                      if (detalle != null)
                        _Etiqueta(
                          detalle!,
                          traducir: traducirDetalle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: esquema.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
