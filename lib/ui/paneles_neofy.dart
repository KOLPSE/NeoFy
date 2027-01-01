import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/models.dart';
import '../core/settings.dart' show modoRendimiento;
import '../core/traductor.dart';
import 'art_image.dart';
import 'fila_biblioteca_spotify.dart' show textoFijoVisible;
import 'movimiento.dart';
import 'texto_traducido.dart';

// Sistema propio de paneles de NeoFy.
//
// Sustituye a AlertDialog, SimpleDialog, PopupMenuButton y showMenu: una
// sola superficie (mismo color, radio y sombra en todos los temas), paneles
// centrados para confirmar o pedir un nombre, y popovers anclados al control
// que los abre con navegación por teclado y cierre con Esc o clic fuera.

/// Color de fondo de menús y paneles: toma la superficie elevada del tema
/// activo (en claro y en oscuro).
Color colorPanelNeoFy(BuildContext context) {
  final colores = Theme.of(context).colorScheme;
  return colores.surfaceContainerHigh;
}

/// Caja con el aspecto común de los paneles de NeoFy.
class SuperficiePanelNeoFy extends StatelessWidget {
  const SuperficiePanelNeoFy({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(4),
    this.radio = 10,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radio;

  @override
  Widget build(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    final oscuro = colores.brightness == Brightness.dark;
    return Material(
      type: MaterialType.transparency,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colorPanelNeoFy(context),
          borderRadius: BorderRadius.circular(radio),
          border: Border.all(
            color: colores.onSurface.withValues(alpha: oscuro ? 0.10 : 0.08),
          ),
          boxShadow: modoRendimiento.value
              ? null
              : oscuro
              ? const [
                  BoxShadow(
                    color: Color(0x52000000),
                    blurRadius: 20,
                    offset: Offset(0, 8),
                  ),
                ]
              : const [
                  BoxShadow(
                    color: Color(0x14000000),
                    blurRadius: 20,
                    offset: Offset(0, 8),
                  ),
                  BoxShadow(
                    color: Color(0x0A000000),
                    blurRadius: 4,
                    offset: Offset(0, 1),
                  ),
                ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radio),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Las rutas de diálogo quedan fuera del árbol de la pantalla: se reenvuelve
/// el traductor, igual que hace `showDialogTraducido`.
Widget _conTraductor(BuildContext origen, Widget hijo) =>
    TraductorScope(notifier: TraductorScope.of(origen), child: hijo);

Widget _transicion(
  BuildContext context,
  Animation<double> animacion,
  Widget hijo, {
  Alignment origen = Alignment.center,
  double desplazamientoY = 0.015,
}) {
  final curva = CurvedAnimation(
    parent: animacion,
    curve: kCurvaNeoFy,
    reverseCurve: Curves.easeIn,
  );
  return FadeTransition(
    opacity: curva,
    child: SlideTransition(
      position: Tween<Offset>(
        begin: Offset(0, desplazamientoY),
        end: Offset.zero,
      ).animate(curva),
      child: ScaleTransition(
        alignment: origen,
        scale: Tween<double>(begin: 0.97, end: 1).animate(curva),
        child: hijo,
      ),
    ),
  );
}

// ─────────────────────────────────────────────────────────── panel centrado

/// Panel centrado con título, contenido y botones. [contenido] y [acciones]
/// reciben el contexto del panel, desde el que se cierra con
/// `Navigator.of(ctx).pop(valor)`.
Future<V?> mostrarPanelNeoFy<V>({
  required BuildContext context,
  String? titulo,
  bool traducirTitulo = true,
  Widget? subtitulo,
  required Widget Function(BuildContext ctx) contenido,
  List<Widget> Function(BuildContext ctx)? acciones,
  double ancho = 400,
  Key? key,
  bool barrierDismissible = true,
}) {
  final origen = context;
  return showGeneralDialog<V>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: const Color(0x8A000000),
    transitionDuration: duracionNeoFy(context, kDuracionPanel),
    pageBuilder: (ctx, _, _) => _conTraductor(
      origen,
      _PanelCentrado(
        key: key,
        titulo: titulo,
        traducirTitulo: traducirTitulo,
        subtitulo: subtitulo,
        ancho: ancho,
        contenido: Builder(builder: contenido),
        acciones: acciones == null ? null : Builder(
          builder: (c) => Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: acciones(c),
          ),
        ),
      ),
    ),
    transitionBuilder: (ctx, animacion, _, hijo) =>
        _transicion(ctx, animacion, hijo),
  );
}

/// Caja del panel abierto encima de NeoFy que contiene a [context], o `null`
/// si está en una página normal.
RenderBox? cajaDelPanel(BuildContext context) {
  if (ModalRoute.of(context)?.isFirst ?? true) return null;
  RenderBox? caja;
  context.visitAncestorElements((e) {
    if (e.widget is! SuperficiePanelNeoFy) return true;
    final r = e.renderObject;
    if (r is RenderBox) caja = r;
    return false;
  });
  return caja;
}

class _PanelCentrado extends StatelessWidget {
  const _PanelCentrado({
    super.key,
    required this.titulo,
    required this.traducirTitulo,
    required this.subtitulo,
    required this.ancho,
    required this.contenido,
    required this.acciones,
  });

  final String? titulo;
  final bool traducirTitulo;
  final Widget? subtitulo;
  final double ancho;
  final Widget contenido;
  final Widget? acciones;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final tamano = MediaQuery.sizeOf(context);
    final estiloTitulo = tema.textTheme.titleLarge?.copyWith(
      fontWeight: FontWeight.w700,
    );
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: math.min(ancho, tamano.width - 32),
            maxHeight: tamano.height - 48,
          ),
          child: SuperficiePanelNeoFy(
            radio: 12,
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (titulo != null) ...[
                  traducirTitulo
                      ? T(titulo!, style: estiloTitulo)
                      : Text(titulo!, style: estiloTitulo),
                  if (subtitulo != null) ...[
                    const SizedBox(height: 2),
                    DefaultTextStyle.merge(
                      style: tema.textTheme.bodySmall?.copyWith(
                        color: tema.colorScheme.onSurfaceVariant,
                      ),
                      child: subtitulo!,
                    ),
                  ],
                  const SizedBox(height: 16),
                ],
                Flexible(child: contenido),
                if (acciones != null) ...[
                  const SizedBox(height: 20),
                  acciones!,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Pregunta de sí o no con el panel propio. Devuelve `true` solo si se
/// confirma; Esc, clic fuera o «Cancelar» devuelven `false`.
Future<bool> confirmarNeoFy(
  BuildContext context, {
  String? titulo,
  required String mensaje,
  String textoConfirmar = 'Confirmar',
  bool destructiva = false,
}) async {
  final ok = await mostrarPanelNeoFy<bool>(
    context: context,
    key: const ValueKey('panel-confirmar-neofy'),
    titulo: titulo,
    ancho: 380,
    contenido: (ctx) => T(mensaje),
    acciones: (ctx) {
      final colores = Theme.of(ctx).colorScheme;
      return [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const T('Cancelar'),
        ),
        FilledButton(
          autofocus: true,
          style: destructiva
              ? FilledButton.styleFrom(
                  backgroundColor: colores.error,
                  foregroundColor: colores.onError,
                )
              : null,
          onPressed: () => Navigator.of(ctx).pop(true),
          child: T(textoConfirmar),
        ),
      ];
    },
  );
  return ok == true;
}

// ───────────────────────────────────────────────────────── popover anclado

/// Rectángulo global de [context] (el control que abre el popover).
Rect? rectGlobalDe(BuildContext context) {
  final caja = context.findRenderObject();
  if (caja is! RenderBox || !caja.hasSize) return null;
  return caja.localToGlobal(Offset.zero) & caja.size;
}

/// Popover anclado debajo de [ancla] (o en [punto], para el clic derecho).
/// Si no cabe debajo se abre encima, y nunca se sale de la ventana. Se cierra
/// con Esc, con clic fuera o llamando a `Navigator.of(ctx).pop(valor)`.
Future<V?> mostrarPopoverNeoFy<V>({
  required BuildContext context,
  Rect? ancla,
  Offset? punto,
  required WidgetBuilder builder,
  double ancho = 260,
  double altoMax = 440,
}) {
  final rect = ancla ?? (punto != null ? punto & Size.zero : null);
  final origen = context;
  return showGeneralDialog<V>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.transparent,
    transitionDuration: duracionNeoFy(context, kDuracionFeedback),
    pageBuilder: (ctx, _, _) => _conTraductor(
      origen,
      CustomSingleChildLayout(
        delegate: _PosicionPopover(
          ancla: rect,
          ancho: ancho,
          altoMax: altoMax,
        ),
        child: SuperficiePanelNeoFy(child: Builder(builder: builder)),
      ),
    ),
    transitionBuilder: (ctx, animacion, _, hijo) => _transicion(
      ctx,
      animacion,
      hijo,
      origen: Alignment.topLeft,
      desplazamientoY: -0.015,
    ),
  );
}

class _PosicionPopover extends SingleChildLayoutDelegate {
  _PosicionPopover({
    required this.ancla,
    required this.ancho,
    required this.altoMax,
  });

  final Rect? ancla;
  final double ancho;
  final double altoMax;

  static const double _margen = 8;
  static const double _separacion = 4;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final maxAncho = math.max(0.0, constraints.maxWidth - 2 * _margen);
    final maxAlto = math.max(0.0, constraints.maxHeight - 2 * _margen);
    return BoxConstraints(
      minWidth: math.min(ancho, maxAncho),
      maxWidth: math.min(ancho, maxAncho),
      maxHeight: math.min(altoMax, maxAlto),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size hijo) {
    final r = ancla;
    if (r == null) {
      return Offset((size.width - hijo.width) / 2, (size.height - hijo.height) / 2);
    }
    var x = r.left;
    if (x + hijo.width > size.width - _margen) {
      x = math.max(_margen, r.right - hijo.width);
    }
    x = x.clamp(_margen, math.max(_margen, size.width - hijo.width - _margen));
    final debajo = r.bottom + _separacion;
    final encima = r.top - _separacion - hijo.height;
    double y;
    if (debajo + hijo.height <= size.height - _margen) {
      y = debajo;
    } else if (encima >= _margen) {
      y = encima;
    } else {
      y = math.max(_margen, size.height - hijo.height - _margen);
    }
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_PosicionPopover old) =>
      old.ancla != ancla || old.ancho != ancho || old.altoMax != altoMax;
}

// ─────────────────────────────────────────────────────────────────── menús

/// Una entrada de [mostrarMenuNeoFy].
class EntradaMenuNeoFy<V> {
  const EntradaMenuNeoFy({
    required this.texto,
    this.valor,
    this.icono,
    this.destructiva = false,
    this.separadorAntes = false,
    this.marcada = false,
    this.conSubmenu = false,
    this.esCabecera = false,
    this.traducir = true,
  });

  /// Título de sección no seleccionable («Ordenar por»).
  const EntradaMenuNeoFy.cabecera(this.texto, {this.separadorAntes = false})
    : valor = null,
      icono = null,
      destructiva = false,
      marcada = false,
      conSubmenu = false,
      esCabecera = true,
      traducir = true;

  final String texto;
  final V? valor;
  final IconData? icono;
  final bool destructiva;
  final bool separadorAntes;

  /// Muestra una marca de verificación (opción activa).
  final bool marcada;
  final bool conSubmenu;
  final bool esCabecera;
  final bool traducir;

  bool get seleccionable => !esCabecera && valor != null;
}

/// Menú propio anclado a [ancla] o abierto en [punto]. Devuelve el valor de
/// la entrada elegida o `null`.
Future<V?> mostrarMenuNeoFy<V>(
  BuildContext context, {
  Rect? ancla,
  Offset? punto,
  required List<EntradaMenuNeoFy<V>> entradas,
  double ancho = 240,
  bool mostrarIconos = false,
}) {
  if (entradas.every((e) => !e.seleccionable)) return Future.value();
  return mostrarPopoverNeoFy<V>(
    context: context,
    ancla: ancla,
    punto: punto,
    ancho: ancho,
    builder: (ctx) => ListaMenuNeoFy<V>(
      entradas: entradas,
      mostrarIconos: mostrarIconos,
      onElegir: (v) => Navigator.of(ctx).pop(v),
    ),
  );
}

/// Lista de opciones con resalte al pasar el ratón y navegación con
/// flechas, Inicio/Fin e Intro.
class ListaMenuNeoFy<V> extends StatefulWidget {
  const ListaMenuNeoFy({
    super.key,
    required this.entradas,
    required this.onElegir,
    this.mostrarIconos = false,
  });

  final List<EntradaMenuNeoFy<V>> entradas;
  final ValueChanged<V> onElegir;
  final bool mostrarIconos;

  @override
  State<ListaMenuNeoFy<V>> createState() => _ListaMenuNeoFyState<V>();
}

class _ListaMenuNeoFyState<V> extends State<ListaMenuNeoFy<V>> {
  int? _resaltada;

  List<int> get _seleccionables => [
    for (var i = 0; i < widget.entradas.length; i++)
      if (widget.entradas[i].seleccionable) i,
  ];

  void _mover(int paso) {
    final indices = _seleccionables;
    if (indices.isEmpty) return;
    final actual = _resaltada == null ? -1 : indices.indexOf(_resaltada!);
    final siguiente = actual < 0
        ? (paso > 0 ? 0 : indices.length - 1)
        : (actual + paso) % indices.length;
    setState(() => _resaltada = indices[siguiente]);
  }

  KeyEventResult _alTeclear(FocusNode _, KeyEvent evento) {
    if (evento is! KeyDownEvent && evento is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final tecla = evento.logicalKey;
    if (tecla == LogicalKeyboardKey.arrowDown) {
      _mover(1);
    } else if (tecla == LogicalKeyboardKey.arrowUp) {
      _mover(-1);
    } else if (tecla == LogicalKeyboardKey.home) {
      final indices = _seleccionables;
      if (indices.isNotEmpty) setState(() => _resaltada = indices.first);
    } else if (tecla == LogicalKeyboardKey.end) {
      final indices = _seleccionables;
      if (indices.isNotEmpty) setState(() => _resaltada = indices.last);
    } else if (tecla == LogicalKeyboardKey.enter ||
        tecla == LogicalKeyboardKey.numpadEnter ||
        tecla == LogicalKeyboardKey.space) {
      final i = _resaltada;
      if (i == null) return KeyEventResult.ignored;
      widget.onElegir(widget.entradas[i].valor as V);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    final hijos = <Widget>[];
    for (var i = 0; i < widget.entradas.length; i++) {
      final e = widget.entradas[i];
      if (e.separadorAntes && i > 0) {
        hijos.add(
          Divider(
            height: 9,
            thickness: 1,
            indent: 8,
            endIndent: 8,
            color: colores.onSurface.withValues(alpha: 0.10),
          ),
        );
      }
      if (e.esCabecera) {
        hijos.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: T(
              e.texto,
              style: tema.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: colores.onSurfaceVariant,
              ),
            ),
          ),
        );
        continue;
      }
      final color = e.destructiva ? colores.error : colores.onSurface;
      final estilo = tema.textTheme.bodyMedium?.copyWith(
        fontSize: 14,
        color: color,
      );
      hijos.add(
        _FilaMenu(
          key: ValueKey('menu-neofy-$i'),
          resaltada: _resaltada == i,
          onHover: (dentro) {
            if (dentro && _resaltada != i) setState(() => _resaltada = i);
          },
          onTap: e.seleccionable
              ? () => widget.onElegir(e.valor as V)
              : null,
          child: Row(
            children: [
              if (widget.mostrarIconos && e.icono != null) ...[
                Icon(
                  e.icono,
                  size: 18,
                  color: e.destructiva
                      ? colores.error
                      : colores.onSurfaceVariant,
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: e.traducir
                    ? T(
                        e.texto,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: estilo,
                      )
                    : Text(
                        e.texto,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: estilo,
                      ),
              ),
              if (e.marcada) ...[
                const SizedBox(width: 8),
                Icon(Icons.check, size: 16, color: colores.primary),
              ],
              if (e.conSubmenu) ...[
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right,
                  size: 16,
                  color: colores.onSurfaceVariant,
                ),
              ],
            ],
          ),
        ),
      );
    }
    return Focus(
      autofocus: true,
      onKeyEvent: _alTeclear,
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: hijos,
        ),
      ),
    );
  }
}

class _FilaMenu extends StatelessWidget {
  const _FilaMenu({
    super.key,
    required this.resaltada,
    required this.onHover,
    required this.onTap,
    required this.child,
    this.alto = 40,
  });

  final bool resaltada;
  final ValueChanged<bool> onHover;
  final VoidCallback? onTap;
  final Widget child;
  final double alto;

  @override
  Widget build(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    return MouseRegion(
      cursor: onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
      onEnter: (_) => onHover(true),
      onExit: (_) => onHover(false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: alto,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            color: resaltada
                ? colores.onSurface.withValues(alpha: 0.10)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
          ),
          child: child,
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────── selector de playlist único

/// Selector de playlist propio con filtro rápido, portadas, flechas + Intro
/// y Esc. Es el único de la app: lo usan las filas de canciones, el menú
/// contextual y el panel derecho. Con [ancla] se abre pegado al control; sin
/// ella, centrado.
Future<Playlist?> elegirPlaylistNeoFy(
  BuildContext context,
  List<Playlist> playlists, {
  Rect? ancla,
}) {
  return mostrarPopoverNeoFy<Playlist>(
    context: context,
    ancla: ancla,
    ancho: 320,
    altoMax: 460,
    builder: (ctx) => _SelectorPlaylist(
      playlists: playlists,
      onElegir: (pl) => Navigator.of(ctx).pop(pl),
    ),
  );
}

class _SelectorPlaylist extends StatefulWidget {
  const _SelectorPlaylist({required this.playlists, required this.onElegir});

  final List<Playlist> playlists;
  final ValueChanged<Playlist> onElegir;

  @override
  State<_SelectorPlaylist> createState() => _SelectorPlaylistState();
}

class _SelectorPlaylistState extends State<_SelectorPlaylist> {
  final _filtro = TextEditingController();
  final _scroll = ScrollController();
  int _resaltada = 0;

  static const double _altoFila = 52;

  @override
  void dispose() {
    _filtro.dispose();
    _scroll.dispose();
    super.dispose();
  }

  List<Playlist> get _filtradas {
    final q = _filtro.text.trim().toLowerCase();
    if (q.isEmpty) return widget.playlists;
    return [
      for (final pl in widget.playlists)
        if (pl.name.toLowerCase().contains(q) ||
            pl.owner.toLowerCase().contains(q))
          pl,
    ];
  }

  void _mover(int paso, int total) {
    if (total == 0) return;
    setState(() => _resaltada = (_resaltada + paso).clamp(0, total - 1));
    if (!_scroll.hasClients) return;
    final arriba = _resaltada * _altoFila;
    final abajo = arriba + _altoFila;
    final vista = _scroll.position.viewportDimension;
    if (arriba < _scroll.offset) {
      _scroll.jumpTo(arriba);
    } else if (abajo > _scroll.offset + vista) {
      _scroll.jumpTo(abajo - vista);
    }
  }

  KeyEventResult _alTeclear(FocusNode _, KeyEvent evento) {
    if (evento is! KeyDownEvent && evento is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final lista = _filtradas;
    final tecla = evento.logicalKey;
    if (tecla == LogicalKeyboardKey.arrowDown) {
      _mover(1, lista.length);
      return KeyEventResult.handled;
    }
    if (tecla == LogicalKeyboardKey.arrowUp) {
      _mover(-1, lista.length);
      return KeyEventResult.handled;
    }
    if ((tecla == LogicalKeyboardKey.enter ||
            tecla == LogicalKeyboardKey.numpadEnter) &&
        lista.isNotEmpty) {
      widget.onElegir(lista[_resaltada.clamp(0, lista.length - 1)]);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    final lista = _filtradas;
    final estiloCampo = tema.textTheme.bodyMedium?.copyWith(fontSize: 14);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: T(
            'Añadir a una playlist',
            style: tema.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (widget.playlists.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
            child: Focus(
              onKeyEvent: _alTeclear,
              child: SizedBox(
                height: 34,
                child: TextField(
                  key: const ValueKey('buscar-playlist-picker'),
                  controller: _filtro,
                  autofocus: true,
                  style: estiloCampo,
                  onChanged: (_) => setState(() => _resaltada = 0),
                  onSubmitted: (_) {
                    if (lista.isNotEmpty) {
                      widget.onElegir(
                        lista[_resaltada.clamp(0, lista.length - 1)],
                      );
                    }
                  },
                  decoration: InputDecoration(
                    hintText: textoFijoVisible(context, 'Buscar una playlist'),
                    hintStyle: estiloCampo?.copyWith(
                      color: colores.onSurfaceVariant,
                    ),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                    prefixIcon: const Icon(Icons.search, size: 18),
                    filled: true,
                    fillColor: colores.onSurface.withValues(alpha: 0.08),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(4),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
            ),
          ),
        Flexible(
          child: widget.playlists.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(child: T('No hay playlists cargadas.')),
                )
              : lista.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(child: T('Sin resultados.')),
                )
              : ListView.builder(
                  controller: _scroll,
                  shrinkWrap: true,
                  itemExtent: _altoFila,
                  padding: const EdgeInsets.only(bottom: 4),
                  itemCount: lista.length,
                  itemBuilder: (context, i) {
                    final pl = lista[i];
                    return _FilaMenu(
                      alto: _altoFila,
                      resaltada: i == _resaltada,
                      onHover: (dentro) {
                        if (dentro && _resaltada != i) {
                          setState(() => _resaltada = i);
                        }
                      },
                      onTap: () => widget.onElegir(pl),
                      child: Row(
                        children: [
                          ArtImage(url: pl.art, size: 36, radius: 4),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  pl.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: tema.textTheme.bodyMedium?.copyWith(
                                    fontSize: 14,
                                    color: colores.onSurface,
                                  ),
                                ),
                                if (pl.owner.isNotEmpty)
                                  Text(
                                    pl.owner,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: tema.textTheme.bodySmall?.copyWith(
                                      color: colores.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// Atajo para abrir un menú desde un botón: calcula el rectángulo del propio
/// botón y lo usa de ancla.
Future<V?> mostrarMenuDesde<V>(
  BuildContext contextoDelBoton, {
  required List<EntradaMenuNeoFy<V>> entradas,
  double ancho = 240,
  bool mostrarIconos = false,
}) => mostrarMenuNeoFy<V>(
  contextoDelBoton,
  ancla: rectGlobalDe(contextoDelBoton),
  entradas: entradas,
  ancho: ancho,
  mostrarIconos: mostrarIconos,
);

/// Ejecuta [accion] sin esperar (los menús devuelven `Future`).
void sinEsperar(Future<void> accion) => unawaited(accion);
