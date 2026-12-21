import 'package:flutter/material.dart';

import '../core/almacen.dart';
import '../core/auth.dart';
import '../core/canal.dart';
import '../core/motor.dart';
import '../core/updater.dart';
import '../core/version.dart';
import '../core/web_api.dart';
import 'home.dart';
import 'login.dart';

/// Servicios compartidos. Se crean una vez y viven mientras viva la interfaz.
class Servicios {
  Servicios({
    required this.motor,
    required this.api,
    required this.auth,
    required this.carpetas,
    required this.ajustes,
    required this.updater,
  });

  final Motor motor;
  final WebApi api;
  final SpotifyAuth auth;
  final CarpetasStore carpetas;
  final Ajustes ajustes;
  final Updater updater;

  static Future<Servicios> crear() async {
    final motor = Motor()..escuchar();
    final dir = await motor.dirDatos();
    final ajustes = await Ajustes.abrir(dir, canalDeVersion(kVersion));
    return Servicios(
      motor: motor,
      api: WebApi(motor),
      auth: SpotifyAuth(motor),
      carpetas: await CarpetasStore.abrir(dir),
      ajustes: ajustes,
      updater: Updater(motor: motor, canalInicial: ajustes.canal),
    );
  }
}

class ServiciosScope extends InheritedWidget {
  const ServiciosScope({super.key, required this.servicios, required super.child});
  final Servicios servicios;

  static Servicios de(BuildContext c) =>
      c.dependOnInheritedWidgetOfExactType<ServiciosScope>()!.servicios;

  @override
  bool updateShouldNotify(ServiciosScope old) => false;
}

class NeofyAndroid extends StatefulWidget {
  const NeofyAndroid({super.key});

  @override
  State<NeofyAndroid> createState() => _NeofyAndroidState();
}

class _NeofyAndroidState extends State<NeofyAndroid> {
  late final Future<Servicios> _futuro = _arrancar();

  Future<Servicios> _arrancar() async {
    final s = await Servicios.crear();
    // Sesion guardada: reconecta sin pedir nada. Sin ella, pantalla de acceso.
    if (await s.motor.hayCredenciales()) await s.motor.conectar();
    // Buscar actualizaciones una vez por arranque, sin bloquear la interfaz.
    s.updater.buscar();
    return s;
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NeoFy',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFF1ED760),
        scaffoldBackgroundColor: const Color(0xFF121212),
      ),
      home: FutureBuilder<Servicios>(
        future: _futuro,
        builder: (context, snap) {
          if (snap.hasError) {
            return Scaffold(body: Center(child: Text('No se pudo iniciar: ${snap.error}')));
          }
          final s = snap.data;
          if (s == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
          return ServiciosScope(
            servicios: s,
            child: ListenableBuilder(
              listenable: s.motor,
              builder: (_, _) => s.motor.conectado || s.motor.conectando
                  ? const Home()
                  : const Login(),
            ),
          );
        },
      ),
    );
  }
}
