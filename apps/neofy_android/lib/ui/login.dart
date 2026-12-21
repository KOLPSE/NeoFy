import 'package:flutter/material.dart';

import '../core/auth.dart';
import '../core/idioma.dart';
import '../core/version.dart';
import 'app.dart';
import 'tema.dart';

class Login extends StatefulWidget {
  const Login({super.key});

  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  bool _esperando = false;
  String? _error;

  Future<void> _entrar() async {
    final s = ServiciosScope.de(context);
    setState(() {
      _esperando = true;
      _error = null;
    });
    try {
      final token = await s.auth.iniciarSesion();
      await s.motor.conectar(token: token);
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } catch (e) {
      if (mounted) setState(() => _error = '${tr('No se pudo autorizar')}: $e');
    } finally {
      if (mounted) setState(() => _esperando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ServiciosScope.de(context);
    final tema = Theme.of(context);
    final c = tema.colorScheme;
    final error = _error ?? s.motor.error;
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, caja) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: caja.maxHeight - 48),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Image.asset('assets/neofy.png', width: 56, height: 56, cacheWidth: 224, excludeFromSemantics: true),
                      const SizedBox(width: 16),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'NeoFy',
                            style: tema.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Text(
                    tr('Tu música de Spotify en este móvil, sin la app oficial. Necesitas una cuenta Premium.'),
                    style: TextStyle(fontSize: 16, height: 1.4, color: c.onSurfaceVariant),
                  ),
                  const SizedBox(height: 36),
                  FilledButton(
                    onPressed: _esperando ? null : _entrar,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                      shape: const StadiumBorder(),
                    ),
                    child: Text(
                      tr(_esperando ? 'Esperando al navegador…' : 'Iniciar sesión con Spotify'),
                      style: const TextStyle(fontSize: 16),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    tr('Se abre el navegador para autorizar la cuenta. Al terminar, vuelve a NeoFy.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, height: 1.4, color: c.onSurfaceVariant),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 20),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: c.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(kRadio),
                      ),
                      child: SelectableText(error, style: TextStyle(color: c.error, height: 1.35)),
                    ),
                  ],
                  const SizedBox(height: 28),
                  Text(
                    '$kVersion · $kCompilacion',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: c.onSurfaceVariant.withValues(alpha: 0.7)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
