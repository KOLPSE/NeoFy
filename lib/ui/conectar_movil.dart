import 'dart:async';

import 'package:flutter/material.dart';
import 'package:neofy_core/traspaso_cuentas.dart';
import 'package:qr/qr.dart';

import 'texto_traducido.dart';

typedef CuentasDelPc =
    Future<Map<String, dynamic>> Function(Set<CuentaTraspaso> pide);

/// Deja a los ajustes ofrecer las cuentas de este PC al móvil.
class CuentasParaMovil extends InheritedWidget {
  const CuentasParaMovil({
    super.key,
    required this.cuentas,
    required super.child,
  });

  final CuentasDelPc cuentas;

  static CuentasDelPc? de(BuildContext context) => context
      .getInheritedWidgetOfExactType<CuentasParaMovil>()
      ?.cuentas;

  @override
  bool updateShouldNotify(CuentasParaMovil oldWidget) => false;
}

/// Fila de Ajustes que enseña el QR para entrar en NeoFy desde el móvil.
class ConectarMovil extends StatelessWidget {
  const ConectarMovil({super.key});

  @override
  Widget build(BuildContext context) {
    final cuentas = CuentasParaMovil.de(context);
    if (cuentas == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              T('Conectar el móvil', style: theme.textTheme.bodyMedium),
              const SizedBox(height: 2),
              T(
                'Entra en NeoFy para Android con tus cuentas de Spotify y YouTube Music.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        OutlinedButton.icon(
          onPressed: () => unawaited(
            showDialog<void>(
              context: context,
              builder: (_) => DialogoQrMovil(cuentas: cuentas),
            ),
          ),
          icon: const Icon(Icons.qr_code_2_rounded, size: 18),
          label: const T('Mostrar código QR'),
        ),
      ],
    );
  }
}

class DialogoQrMovil extends StatefulWidget {
  const DialogoQrMovil({super.key, required this.cuentas, this.direcciones});
  final CuentasDelPc cuentas;
  final List<String>? direcciones;

  @override
  State<DialogoQrMovil> createState() => _DialogoQrMovilState();
}

class _DialogoQrMovilState extends State<DialogoQrMovil> {
  ServidorTraspaso? _servidor;
  Timer? _reloj;
  String? _error;
  String? _movil;
  Set<CuentaTraspaso> _enviadas = const {};
  bool _caducado = false;

  @override
  void initState() {
    super.initState();
    unawaited(_abrir());
  }

  Future<void> _abrir() async {
    setState(() {
      _error = null;
      _caducado = false;
    });
    try {
      final s = await ServidorTraspaso.abrir(
        cuentas: widget.cuentas,
        direcciones: widget.direcciones,
        alEnviar: (movil, enviadas) {
          if (!mounted) return;
          setState(() {
            _movil = movil;
            _enviadas = enviadas;
          });
        },
      );
      if (!mounted) return unawaited(s.cerrar());
      unawaited(
        s.cerrado.then((_) {
          _reloj?.cancel();
          if (mounted && _movil == null) setState(() => _caducado = true);
        }),
      );
      _reloj = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
      setState(() => _servidor = s);
    } on TraspasoException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo preparar el código.');
    }
  }

  @override
  void dispose() {
    _reloj?.cancel();
    unawaited(_servidor?.cerrar());
    super.dispose();
  }

  String get _resultado => switch ((
    _enviadas.contains(CuentaTraspaso.spotify),
    _enviadas.contains(CuentaTraspaso.youtube),
  )) {
    (true, true) => 'Spotify y YouTube Music enviados al móvil.',
    (true, false) => 'Spotify enviado al móvil.',
    (false, true) => 'YouTube Music enviado al móvil.',
    _ => 'El móvil ya tenía las cuentas de este PC.',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final servidor = _servidor;
    final quedan = servidor?.caduca.difference(DateTime.now()).inSeconds ?? 0;
    final Widget cuerpo;
    if (_movil case final movil?) {
      cuerpo = Column(
        key: const ValueKey('enviado'),
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_circle_rounded, size: 56, color: theme.colorScheme.primary),
          const SizedBox(height: 14),
          T(_resultado, textAlign: TextAlign.center),
          if (movil.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(movil, style: theme.textTheme.bodySmall),
          ],
        ],
      );
    } else if (_error != null || _caducado) {
      cuerpo = Column(
        key: const ValueKey('otro'),
        mainAxisSize: MainAxisSize.min,
        children: [
          T(_error ?? 'El código ha caducado.', textAlign: TextAlign.center),
          const SizedBox(height: 14),
          FilledButton(onPressed: _abrir, child: const T('Generar otro')),
        ],
      );
    } else if (servidor == null) {
      cuerpo = const Center(child: CircularProgressIndicator());
    } else {
      cuerpo = Column(
        key: const ValueKey('qr'),
        mainAxisSize: MainAxisSize.min,
        children: [
          // Siempre oscuro sobre blanco: muchas cámaras no leen el inverso.
          Semantics(
            label: 'Código QR',
            image: true,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SizedBox.square(
                dimension: 220,
                child: CustomPaint(painter: _PintorQr(servidor.enlace.aTexto())),
              ),
            ),
          ),
          const SizedBox(height: 14),
          const T(
            'En el móvil, abre NeoFy y pulsa «Conectar con el PC». Los dos deben estar en la misma red Wi-Fi.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            '${quedan ~/ 60}:${(quedan.clamp(0, 600) % 60).toString().padLeft(2, '0')}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      );
    }
    return AlertDialog(
      title: const T('Conectar el móvil'),
      content: SizedBox(
        width: 320,
        child: AnimatedSize(
          duration: const Duration(milliseconds: 180),
          child: cuerpo,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const T('Cerrar'),
        ),
      ],
    );
  }
}

class _PintorQr extends CustomPainter {
  _PintorQr(this.texto)
    : _imagen = QrImage(
        QrCode.fromData(
          data: texto,
          errorCorrectLevel: QrErrorCorrectLevel.M,
        ),
      );

  final String texto;
  final QrImage _imagen;

  @override
  void paint(Canvas canvas, Size size) {
    final n = _imagen.moduleCount;
    final lado = size.shortestSide / n;
    final tinta = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (!_imagen.isDark(y, x)) continue;
        canvas.drawRect(
          Rect.fromLTRB(
            (x * lado).floorToDouble(),
            (y * lado).floorToDouble(),
            ((x + 1) * lado).ceilToDouble(),
            ((y + 1) * lado).ceilToDouble(),
          ),
          tinta,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_PintorQr viejo) => viejo.texto != texto;
}
