import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'texto_traducido.dart';

/// Acciones disponibles para los atajos de teclado de escritorio.
class AccionesAtajos {
  const AccionesAtajos({
    this.onPlayPause,
    this.onNext,
    this.onPrevious,
    this.onSeekDeltaMs,
    this.onVolumeDelta,
    this.onMute,
    this.onShuffle,
    this.onRepeat,
    this.onBack,
    this.onForward,
    this.onFocusSearch,
    this.onNewPlaylist,
    this.onToggleLike,
    this.onShowShortcuts,
    this.onToggleFullscreen,
    this.onEscape,
  });

  final VoidCallback? onPlayPause;
  final VoidCallback? onNext;
  final VoidCallback? onPrevious;
  final ValueChanged<int>? onSeekDeltaMs;
  final ValueChanged<int>? onVolumeDelta;
  final VoidCallback? onMute;
  final VoidCallback? onShuffle;
  final VoidCallback? onRepeat;
  final VoidCallback? onBack;
  final VoidCallback? onForward;
  final VoidCallback? onFocusSearch;
  final VoidCallback? onNewPlaylist;
  final VoidCallback? onToggleLike;
  final VoidCallback? onShowShortcuts;
  final VoidCallback? onToggleFullscreen;
  final bool Function()? onEscape;
}

class AtajosDeReproduccion extends StatefulWidget {
  const AtajosDeReproduccion({
    super.key,
    required this.onPlayPause,
    required this.onNext,
    required this.onPrevious,
    required this.child,
  });

  final VoidCallback onPlayPause;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final Widget child;

  @override
  State<AtajosDeReproduccion> createState() => _AtajosDeReproduccionState();

  static bool get escribiendo {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText ||
        ctx.findAncestorStateOfType<EditableTextState>() != null;
  }
}

class _AtajosDeReproduccionState extends State<AtajosDeReproduccion> {
  final FocusNode _nodo = FocusNode(debugLabel: 'atajos');

  @override
  void dispose() {
    _nodo.dispose();
    super.dispose();
  }

  KeyEventResult _alPulsarTecla(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    switch (event.logicalKey) {
      case LogicalKeyboardKey.mediaPlayPause:
        widget.onPlayPause();
      case LogicalKeyboardKey.mediaTrackNext:
        widget.onNext();
      case LogicalKeyboardKey.mediaTrackPrevious:
        widget.onPrevious();
      case LogicalKeyboardKey.space:
        if (AtajosDeReproduccion.escribiendo) return KeyEventResult.ignored;
        widget.onPlayPause();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _nodo,
      autofocus: true,
      onKeyEvent: _alPulsarTecla,
      child: widget.child,
    );
  }
}

/// Captura los atajos completos de escritorio dentro de [AppShell].
class AtajosDeEscritorio extends StatefulWidget {
  const AtajosDeEscritorio({
    super.key,
    required this.activo,
    required this.acciones,
    required this.child,
  });

  final bool activo;
  final AccionesAtajos acciones;
  final Widget child;

  @override
  State<AtajosDeEscritorio> createState() => _AtajosDeEscritorioState();
}

class _AtajosDeEscritorioState extends State<AtajosDeEscritorio> {
  final FocusNode _nodo = FocusNode(debugLabel: 'atajos_escritorio');

  @override
  void dispose() {
    _nodo.dispose();
    super.dispose();
  }

  static bool _esTeclaAyuda(KeyEvent event, bool ctrl, bool shift, bool alt) {
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.f1 && !ctrl && !alt && !shift) {
      return true;
    }
    if (!ctrl || alt) return false;
    return key == LogicalKeyboardKey.slash ||
        key == LogicalKeyboardKey.numpadDivide ||
        (shift && key == LogicalKeyboardKey.digit7) ||
        event.character == '/' ||
        event.character == '?';
  }

  KeyEventResult _alPulsarTecla(FocusNode node, KeyEvent event) {
    if (!widget.activo || event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) {
      return KeyEventResult.ignored;
    }

    final hw = HardwareKeyboard.instance;
    final ctrl = hw.isControlPressed || hw.isMetaPressed;
    final shift = hw.isShiftPressed;
    final alt = hw.isAltPressed;
    final key = event.logicalKey;
    final escribiendo = AtajosDeReproduccion.escribiendo;

    if (key == LogicalKeyboardKey.escape && !ctrl && !shift && !alt) {
      if (widget.acciones.onEscape?.call() ?? false) {
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (key == LogicalKeyboardKey.f11 && !ctrl && !shift && !alt) {
      final cb = widget.acciones.onToggleFullscreen;
      if (cb != null) {
        cb();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (_esTeclaAyuda(event, ctrl, shift, alt)) {
      widget.acciones.onShowShortcuts?.call();
      return KeyEventResult.handled;
    }

    if (ctrl && !alt && !shift && (key == LogicalKeyboardKey.keyK || key == LogicalKeyboardKey.keyL)) {
      widget.acciones.onFocusSearch?.call();
      return KeyEventResult.handled;
    }

    if (ctrl && !alt && !shift && key == LogicalKeyboardKey.keyN) {
      widget.acciones.onNewPlaylist?.call();
      return KeyEventResult.handled;
    }

    if (alt && !ctrl && !shift && key == LogicalKeyboardKey.arrowLeft) {
      widget.acciones.onBack?.call();
      return KeyEventResult.handled;
    }

    if (alt && !ctrl && !shift && key == LogicalKeyboardKey.arrowRight) {
      widget.acciones.onForward?.call();
      return KeyEventResult.handled;
    }

    if (alt && shift && !ctrl && key == LogicalKeyboardKey.keyB) {
      widget.acciones.onToggleLike?.call();
      return KeyEventResult.handled;
    }

    if (ctrl && !alt && !shift && key == LogicalKeyboardKey.keyS) {
      widget.acciones.onShuffle?.call();
      return KeyEventResult.handled;
    }

    if (ctrl && !alt && !shift && key == LogicalKeyboardKey.keyR) {
      widget.acciones.onRepeat?.call();
      return KeyEventResult.handled;
    }

    if (ctrl && shift && !alt && key == LogicalKeyboardKey.arrowDown) {
      widget.acciones.onMute?.call();
      return KeyEventResult.handled;
    }

    if (ctrl && !alt && !shift && key == LogicalKeyboardKey.arrowUp) {
      widget.acciones.onVolumeDelta?.call(5);
      return KeyEventResult.handled;
    }

    if (ctrl && !alt && !shift && key == LogicalKeyboardKey.arrowDown) {
      widget.acciones.onVolumeDelta?.call(-5);
      return KeyEventResult.handled;
    }

    if (!escribiendo && ctrl && !alt && !shift && key == LogicalKeyboardKey.arrowRight) {
      widget.acciones.onNext?.call();
      return KeyEventResult.handled;
    }

    if (!escribiendo && ctrl && !alt && !shift && key == LogicalKeyboardKey.arrowLeft) {
      widget.acciones.onPrevious?.call();
      return KeyEventResult.handled;
    }

    if (!escribiendo && shift && !ctrl && !alt && key == LogicalKeyboardKey.arrowRight) {
      widget.acciones.onSeekDeltaMs?.call(10000);
      return KeyEventResult.handled;
    }

    if (!escribiendo && shift && !ctrl && !alt && key == LogicalKeyboardKey.arrowLeft) {
      widget.acciones.onSeekDeltaMs?.call(-10000);
      return KeyEventResult.handled;
    }

    // Respaldo cuando AppShell se monta sin AtajosDeReproduccion exterior.
    final tienePadre =
        context.findAncestorWidgetOfExactType<AtajosDeReproduccion>() != null;
    if (!tienePadre) {
      if (key == LogicalKeyboardKey.mediaPlayPause ||
          (!escribiendo && !ctrl && !alt && !shift && key == LogicalKeyboardKey.space)) {
        widget.acciones.onPlayPause?.call();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.mediaTrackNext) {
        widget.acciones.onNext?.call();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.mediaTrackPrevious) {
        widget.acciones.onPrevious?.call();
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _nodo,
      autofocus: true,
      onKeyEvent: _alPulsarTecla,
      child: widget.child,
    );
  }
}

bool _dialogoAtajosAbierto = false;

/// Muestra la ventana modal de referencia con los atajos de teclado de NeoFy.
Future<void> mostrarDialogoAtajos(BuildContext context) async {
  if (_dialogoAtajosAbierto) return;
  _dialogoAtajosAbierto = true;
  try {
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => const _DialogoAtajos(),
    );
  } finally {
    _dialogoAtajosAbierto = false;
  }
}

class _EntradaAtajo {
  const _EntradaAtajo(this.accion, this.teclas);

  final String accion;
  final List<String> teclas;
}

class _DialogoAtajos extends StatelessWidget {
  const _DialogoAtajos();

  static const _reproduccion = <_EntradaAtajo>[
    _EntradaAtajo('Reproducir o pausar', ['Espacio']),
    _EntradaAtajo('Siguiente canción', ['Ctrl', '→']),
    _EntradaAtajo('Canción anterior', ['Ctrl', '←']),
    _EntradaAtajo('Adelantar 10 s', ['Shift', '→']),
    _EntradaAtajo('Retroceder 10 s', ['Shift', '←']),
    _EntradaAtajo('Alternar aleatorio', ['Ctrl', 'S']),
    _EntradaAtajo('Alternar repetir', ['Ctrl', 'R']),
    _EntradaAtajo('Guardar en Me gusta', ['Alt', 'Shift', 'B']),
  ];

  static const _volumenYVista = <_EntradaAtajo>[
    _EntradaAtajo('Subir volumen', ['Ctrl', '↑']),
    _EntradaAtajo('Bajar volumen', ['Ctrl', '↓']),
    _EntradaAtajo('Silenciar / activar sonido', ['Ctrl', 'Shift', '↓']),
    _EntradaAtajo('Pantalla completa', ['F11']),
    _EntradaAtajo('Salir de pantalla completa', ['Esc']),
  ];

  static const _navegacion = <_EntradaAtajo>[
    _EntradaAtajo('Buscar', ['Ctrl', 'K']),
    _EntradaAtajo('Enfocar barra de búsqueda', ['Ctrl', 'L']),
    _EntradaAtajo('Atrás', ['Alt', '←']),
    _EntradaAtajo('Adelante', ['Alt', '→']),
    _EntradaAtajo('Nueva playlist', ['Ctrl', 'N']),
    _EntradaAtajo('Mostrar atajos', ['Ctrl', '/']),
  ];

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    return Dialog(
      backgroundColor: colores.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colores.outlineVariant),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680, maxHeight: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 16, 12, 12),
              child: Row(
                children: [
                  const Expanded(
                    child: T(
                      'Atajos de teclado',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 16, 22, 22),
                child: LayoutBuilder(
                  builder: (context, c) {
                    final enDosColumnas = c.maxWidth >= 520;
                    final col1 = _SeccionAtajos(
                      titulo: 'Reproducción',
                      entradas: _reproduccion,
                    );
                    final col2 = Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const _SeccionAtajos(
                          titulo: 'Volumen y vista',
                          entradas: _volumenYVista,
                        ),
                        const SizedBox(height: 18),
                        const _SeccionAtajos(
                          titulo: 'Navegación y biblioteca',
                          entradas: _navegacion,
                        ),
                      ],
                    );
                    if (!enDosColumnas) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [col1, const SizedBox(height: 18), col2],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: col1),
                        const SizedBox(width: 24),
                        Expanded(child: col2),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SeccionAtajos extends StatelessWidget {
  const _SeccionAtajos({required this.titulo, required this.entradas});

  final String titulo;
  final List<_EntradaAtajo> entradas;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        T(
          titulo,
          style: tema.textTheme.labelLarge?.copyWith(
            color: colores.onSurfaceVariant,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        for (final e in entradas)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                Expanded(
                  child: T(
                    e.accion,
                    style: tema.textTheme.bodyMedium,
                  ),
                ),
                const SizedBox(width: 10),
                Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (var i = 0; i < e.teclas.length; i++) ...[
                      if (i > 0)
                        Text(
                          '+',
                          style: tema.textTheme.bodySmall?.copyWith(
                            color: colores.onSurfaceVariant,
                          ),
                        ),
                      _TeclaVisual(texto: e.teclas[i]),
                    ],
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _TeclaVisual extends StatelessWidget {
  const _TeclaVisual({required this.texto});

  final String texto;

  @override
  Widget build(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: colores.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: colores.outlineVariant),
      ),
      child: Text(
        texto,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: colores.onSurface,
        ),
      ),
    );
  }
}
