import 'package:flutter/material.dart';

import '../core/auth.dart';
import '../core/version.dart';
import 'app.dart';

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
      if (mounted) setState(() => _error = 'No se pudo autorizar: $e');
    } finally {
      if (mounted) setState(() => _esperando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ServiciosScope.de(context);
    final error = _error ?? s.motor.error;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('NeoFy', textAlign: TextAlign.center, style: Theme.of(context).textTheme.displaySmall),
              const SizedBox(height: 12),
              const Text(
                'Reproduce en este móvil con tu cuenta Spotify Premium, sin la app oficial.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 32),
              FilledButton(
                onPressed: _esperando ? null : _entrar,
                child: Text(_esperando ? 'Esperando al navegador…' : 'Iniciar sesión con Spotify'),
              ),
              const SizedBox(height: 12),
              const Text(
                'Se abrirá el navegador del sistema solo para autorizar la cuenta. Al terminar, vuelve a NeoFy.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Colors.white60),
              ),
              if (error != null) ...[
                const SizedBox(height: 16),
                Text(error, textAlign: TextAlign.center, style: const TextStyle(color: Colors.redAccent)),
              ],
              const SizedBox(height: 24),
              const Text(
                '$kVersion · $kCompilacion',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, color: Colors.white38),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
