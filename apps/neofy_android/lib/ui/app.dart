import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/almacen.dart';
import '../core/auth.dart';
import '../core/canal.dart';
import '../core/gustos.dart';
import '../core/inicio_store.dart';
import '../core/motor.dart';
import '../core/paginador.dart';
import '../core/updater.dart';
import '../core/version.dart';
import '../core/web_api.dart';
import 'home.dart';
import 'login.dart';
import 'tema.dart';

/// Servicios compartidos. Se crean una vez y viven mientras viva la interfaz.
class Servicios {
  Servicios({
    required this.motor,
    required this.api,
    required this.auth,
    required this.carpetas,
    required this.ajustes,
    required this.updater,
  }) : inicio = InicioStore(api),
       gustos = GustosStore(api),
       playlists = Paginador(api.misPlaylists),
       albumes = Paginador(api.misAlbumes),
       artistas = Paginador(api.misArtistas);

  final Motor motor;
  final WebApi api;
  final SpotifyAuth auth;
  final CarpetasStore carpetas;
  final Ajustes ajustes;
  final Updater updater;
  final InicioStore inicio;
  final GustosStore gustos;
  final Paginador playlists;
  final Paginador albumes;
  final Paginador artistas;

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

  /// Al cerrar sesion no queda nada de la cuenta anterior en memoria.
  void olvidarCuenta() {
    api.olvidarToken();
    inicio.limpiar();
    gustos.limpiar();
    for (final p in [playlists, albumes, artistas]) {
      p.limpiar();
    }
  }
}

class ServiciosScope extends InheritedWidget {
  const ServiciosScope({super.key, required this.servicios, required super.child});
  final Servicios servicios;

  static Servicios de(BuildContext c) =>
      c.getInheritedWidgetOfExactType<ServiciosScope>()!.servicios;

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
  Widget build(BuildContext context) => FutureBuilder<Servicios>(
    future: _futuro,
    builder: (context, snap) {
      final s = snap.data;
      if (s != null) return ServiciosScope(servicios: s, child: const RaizNeoFy());
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: construirTema(Brightness.dark),
        home: Scaffold(
          body: snap.hasError ? Center(child: Text('No se pudo iniciar: ${snap.error}')) : null,
        ),
      );
    },
  );
}

/// La aplicacion ya con servicios. Las paginas los encuentran por encima del
/// Navigator, asi que ninguna ruta tiene que volver a envolverlos.
class RaizNeoFy extends StatelessWidget {
  const RaizNeoFy({super.key});

  @override
  Widget build(BuildContext context) {
    final s = ServiciosScope.de(context);
    return ListenableBuilder(
      listenable: Listenable.merge([s.ajustes, modoRendimiento]),
      builder: (context, _) => MaterialApp(
        title: 'NeoFy',
        debugShowCheckedModeBanner: false,
        theme: construirTema(Brightness.light),
        darkTheme: construirTema(Brightness.dark),
        themeMode: s.ajustes.brillo,
        themeAnimationDuration: kDuracionVista,
        builder: (context, hijo) {
          final oscuro = Theme.of(context).brightness == Brightness.dark;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: (oscuro ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: Colors.transparent,
            ),
            child: hijo!,
          );
        },
        home: ListenableBuilder(
          listenable: s.motor,
          builder: (_, _) =>
              s.motor.conectado || s.motor.conectando ? const Home() : const Login(),
        ),
      ),
    );
  }
}
