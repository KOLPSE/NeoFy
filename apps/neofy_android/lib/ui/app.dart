import 'dart:async';
import 'dart:convert';
import 'dart:io' show Directory, File;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:neofy_core/lrclib.dart';
import 'package:neofy_core/novedades.dart';
import 'package:neofy_core/podcasts.dart';
import 'package:neofy_core/traspaso_cuentas.dart';

import '../core/almacen.dart';
import '../core/auth.dart';
import '../core/boveda.dart';
import '../core/canal.dart';
import '../core/clave.dart';
import '../core/despensa.dart';
import '../core/gustos.dart';
import '../core/idioma.dart';
import '../core/inicio_store.dart';
import '../core/libre.dart';
import '../core/motor.dart';
import '../core/paginador.dart';
import '../core/portadas.dart';
import '../core/red.dart';
import '../core/sesion_web.dart';
import '../core/updater.dart';
import '../core/version.dart';
import '../core/web_api.dart';
import '../core/youtube.dart';
import 'biblioteca.dart';
import 'buscar.dart';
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
    this.despensa,
    Lrclib? letras,
  }) : letras = letras ?? Lrclib(agente: 'NeoFy (android music player)'),
       inicio = InicioStore(api, despensa: despensa),
       gustos = GustosStore(api),
       playlists = Paginador(api.misPlaylists, despensa: despensa, clave: 'playlists'),
       albumes = Paginador(api.misAlbumes, despensa: despensa, clave: 'albumes'),
       artistas = Paginador(api.misArtistas, despensa: despensa, clave: 'artistas'),
       programas = Paginador(api.misProgramas, despensa: despensa, clave: 'programas') {
    motor.addListener(_alConectar);
    motor.addListener(_alMoverse);
    api.clave?.addListener(_alCambiarClave);
  }

  /// Navegador de dentro del armazon: el reproductor abre ahi sus paginas.
  final navegador = GlobalKey<NavigatorState>();

  /// Nombre del dispositivo que tiene la musica, si no es este.
  final otroDispositivo = ValueNotifier<String?>(null);
  bool _aqui = true;

  void _alMoverse() {
    if (motor.estado == EstadoReproduccion.sonando) otroDispositivo.value = null;
    if (motor.aqui == _aqui) return;
    _aqui = motor.aqui;
    if (!_aqui) mirarOtros();
  }

  /// Una sola consulta: al conectar, al volver a la app y al irse la musica.
  Future<void> mirarOtros() async {
    if (!motor.conectado || motor.estado == EstadoReproduccion.sonando) return;
    try {
      final activo = (await api.dispositivos()).where((d) => d.activo && d.id != motor.dispositivo).firstOrNull;
      if (motor.estado != EstadoReproduccion.sonando) otroDispositivo.value = activo?.nombre;
    } catch (_) {
      // Es informativo: sin respuesta no se muestra nada.
    }
  }

  /// Letras de LRCLIB, con la misma seleccion que escritorio.
  final Lrclib letras;
  bool _conectado = false;

  /// Lo que fallo sin red se vuelve a pedir solo al recuperar la sesion.
  void _alConectar() {
    if (motor.conectado == _conectado) return;
    _conectado = motor.conectado;
    if (!_conectado) return;
    mirarOtros();
    if (inicio.error != null) inicio.cargar(forzar: true);
    for (final p in [playlists, albumes, artistas, programas]) {
      if (p.error != null) p.reintentar();
    }
  }

  bool _conClave = false;

  /// Con la API key recien puesta se vuelve a pedir lo que se ve.
  void _alCambiarClave() {
    if (api.conClave == _conClave) return;
    _conClave = api.conClave;
    if (!_conClave) return;
    inicio.cargar(forzar: true);
    for (final p in [playlists, albumes, artistas, programas]) {
      if (p.error != null) p.reintentar();
    }
  }

  Novedades? novedades;

  /// Sin ella (pruebas) las cuentas sin Premium solo ven su biblioteca.
  AudioYouTube? youtube;
  DescargasMovil? get descargas => youtube?.descargas;

  /// Minuto de cada episodio. [cambiosDeProgreso] avisa para volver a pintar.
  ProgresoPodcasts? progreso;
  final cambiosDeProgreso = ValueNotifier(0);

  /// Episodio que hay que elegir a mano: hay dudas o no está en YouTube.
  final episodioSinAudio = ValueNotifier<({Item episodio, bool dudoso})?>(null);

  void conProgreso(ProgresoPodcasts p) {
    progreso = p..escuchar(() => cambiosDeProgreso.value++);
    motor
      ..progreso = p
      ..fichas = api.fichas;
  }

  /// Lo descargado se reproduce aunque Spotify no conteste.
  Future<Item?> _ficha(String uri) async {
    final guardada = descargas?.pistas.where((t) => t.uri == uri).firstOrNull;
    return guardada == null ? api.fichaDe(uri) : itemDe(guardada);
  }

  /// Prepara la reproducción sin Premium y recupera las cuentas del PC.
  Future<void> _conYouTube(String datos, String cache) async {
    final boveda = Boveda(datos);
    final web = SesionWeb(boveda: boveda, meta: api.metadatos, http: api.cliente);
    await web.abrir();
    api.web = web;
    final yt = youtube = AudioYouTube(
      sesion: SesionYouTube(boveda),
      datos: datos,
      cache: cache,
      cliente: crearCliente(),
      fichaDeEpisodio: api.fichaDeEpisodio,
    );
    conProgreso(ProgresoPodcasts(carpeta: () => Directory(datos)));
    unawaited(progreso!.cargar());
    unawaited(yt.sesion.cargar());
    unawaited(yt.descargas.cargar());
    motor.libre = ReproductorLibre(
      nativo: motor.nativo,
      buscar: yt.audio,
      ficha: _ficha,
      lista: api.pistasDe,
      alFallarHttp: (via, video) => yt.resolver.reportarErrorHttp403(via, videoId: video),
      progreso: progreso,
      programaDe: api.programaDeEpisodio,
      estadoDe: (uri) => yt.matcher.podcasts?.conocido(uri)?.estado,
      sinAudio: (episodio, {required dudoso}) {
        episodioSinAudio.value = null;
        episodioSinAudio.value = (episodio: episodio, dudoso: dudoso);
      },
      alTerminar: (episodio) {
        if (ajustes.borrarEscuchados) unawaited(yt.descargas.descartar(episodio.id));
      },
    )..velocidad = ajustes.velocidad;
    motor.descargado = (uri) => yt.descargas.de(uri.split(':').last) != null;
    motor
      ..cuenta = ajustes.cuenta
      ..alSaberCuenta = ajustes.recordarCuenta;
  }

  /// Lo que se pide al PC: solo las cuentas que no están ya en este móvil.
  Set<CuentaTraspaso> get cuentasQueFaltan {
    final faltan = {
      if (!motor.conCuenta || (api.web?.caducada ?? false)) CuentaTraspaso.spotify,
      if (!(youtube?.sesion.activa ?? true)) CuentaTraspaso.youtube,
    };
    // Con las dos puestas, escanear otra vez renueva la de YouTube.
    return faltan.isEmpty ? {CuentaTraspaso.youtube} : faltan;
  }

  /// Guarda y abre las cuentas que envía el PC. Devuelve cuáles han llegado.
  Future<Set<CuentaTraspaso>> recibirCuentas(Map<String, dynamic> datos) async {
    final llegan = <CuentaTraspaso>{};
    switch (datos['spotify']) {
      case {'tipo': 'web', 'cookie': final String cookie} when cookie.isNotEmpty:
        if (motor.conectado) await motor.desconectar();
        api.olvidarToken();
        await api.web!.guardar(cookie);
        await entrarConWeb();
        llegan.add(CuentaTraspaso.spotify);
      case {
        'tipo': 'librespot',
        'credenciales': {
          'username': final String usuario,
          'auth_type': final int tipo,
          'auth_data': final String clave,
        },
      }:
        final f = File('${await motor.dirDatos()}/cred/credentials.json');
        await f.parent.create(recursive: true);
        await f.writeAsString(
          jsonEncode({'username': usuario, 'auth_type': tipo, 'auth_data': clave}),
          flush: true,
        );
        await api.web?.cerrar();
        motor.sesionWeb = false;
        api.olvidarToken();
        await motor.conectar();
        llegan.add(CuentaTraspaso.spotify);
    }
    if (datos['youtube'] case final Map yt when youtube != null) {
      await youtube!.sesion.recibir(yt);
      llegan.add(CuentaTraspaso.youtube);
    }
    return llegan;
  }

  /// Entra con la sesión web guardada. El nombre se pide aparte: sin red se
  /// entra igual y se ve lo último.
  Future<void> entrarConWeb() async {
    motor.entrarWeb(null);
    try {
      motor.entrarWeb(await api.usuarioWeb());
    } catch (e) {
      motor.anotar('sesión web: $e');
    }
  }

  final Motor motor;
  final WebApi api;
  final Despensa? despensa;
  final SpotifyAuth auth;
  final CarpetasStore carpetas;
  final Ajustes ajustes;
  final Updater updater;
  final InicioStore inicio;
  final GustosStore gustos;
  final Paginador playlists;
  final Paginador albumes;
  final Paginador artistas;
  final Paginador programas;

  static Future<Servicios> crear() async {
    final motor = Motor()..escuchar();
    final dir = await motor.dirDatos();
    final cierre = await motor.ultimoCierre();
    if (cierre != null) motor.anotar('cierre anterior · $cierre');
    final cache = await motor.dirCache();
    final novedades = await Novedades.pendientes(
      directorio: Directory(dir), version: kVersion, compilacion: kCompilacion,
      instalacionActualizada: await motor.instalacionActualizada(),
      archivosPrevios: const ['ajustes.json', 'carpetas.json'],
      leerNotas: () => rootBundle.loadString('RELEASE_NOTES.md'),
    );
    final ajustes = await Ajustes.abrir(dir, canalDeVersion(kVersion));
    final clave = await ClaveSpotify.abrir(dir);
    Portadas.abrir(Directory('$cache/portadas'));
    final s = Servicios(
      motor: motor,
      api: WebApi(motor, clave: clave, carpeta: Directory(cache)),
      auth: SpotifyAuth(motor, clave: clave),
      despensa: Despensa(Directory('$cache/listas')),
      carpetas: await CarpetasStore.abrir(dir),
      ajustes: ajustes,
      updater: Updater(motor: motor, canalInicial: ajustes.canal),
    );
    s.novedades = novedades;
    await s._conYouTube(dir, cache);
    s._conClave = clave.activa;
    // Antes de la primera pantalla: que no abra en blanco.
    if (cierre == null) {
      await s.inicio.verGuardado();
    } else {
      // Tras un cierre inesperado renovamos sólo la pantalla de Inicio.
      // No se pierden la sesión, los ajustes ni las listas del usuario.
      s.inicio.inicioLigero = true;
    }
    return s;
  }

  /// Al cerrar sesion no queda nada de la cuenta anterior en memoria.
  void olvidarCuenta() {
    despensa?.vaciar();
    Portadas.vaciar();
    api.olvidarToken();
    olvidarBiblioteca();
    olvidarBuscar();
    inicio.limpiar();
    gustos.limpiar();
    otroDispositivo.value = null;
    for (final p in [playlists, albumes, artistas, programas]) {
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
    if (s.api.web?.activa ?? false) {
      unawaited(s.entrarConWeb());
    } else if (await s.motor.hayCredenciales()) {
      await s.motor.conectar();
    }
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
          body: snap.hasError ? Center(child: Text('${tr('No se pudo iniciar')}: ${snap.error}')) : null,
        ),
      );
    },
  );
}

/// La aplicacion ya con servicios. Las paginas los encuentran por encima del
/// Navigator, asi que ninguna ruta tiene que volver a envolverlos.
class RaizNeoFy extends StatefulWidget {
  const RaizNeoFy({super.key});

  @override
  State<RaizNeoFy> createState() => _RaizNeoFyState();
}

class _RaizNeoFyState extends State<RaizNeoFy> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ServiciosScope.de(context).novedades?.marcarVistas();
    });
    idioma.addListener(_repintar);
    aspecto.addListener(_repintar);
  }

  @override
  void dispose() {
    idioma.removeListener(_repintar);
    aspecto.removeListener(_repintar);
    super.dispose();
  }

  /// Los textos no dependen de ningun InheritedWidget: al cambiar de idioma se
  /// reconstruye todo sin perder donde se estaba.
  void _repintar() {
    void marcar(Element e) {
      e.markNeedsBuild();
      e.visitChildren(marcar);
    }

    (context as Element).visitChildren(marcar);
    setState(() {});
  }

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
        home: s.novedades == null ? ListenableBuilder(
          listenable: s.motor,
          builder: (_, _) =>
              s.motor.conCuenta ? const Home() : const Login(),
        ) : _novedades(s.novedades!, () => setState(() => s.novedades = null)),
      ),
    );
  }

  Widget _novedades(Novedades resumen, VoidCallback continuar) => Scaffold(
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 32),
          const Icon(Icons.auto_awesome_rounded, size: 44),
          const SizedBox(height: 16),
          Text('NeoFy ${resumen.version}', textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 24)),
          for (final (titulo, frases) in [
            (tr('Novedades de la versión'), resumen.nuevas),
            (tr('Correcciones'), resumen.correcciones),
          ]) if (frases.isNotEmpty) ...[
            const SizedBox(height: 28),
            Text(titulo, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            for (final frase in frases)
              Padding(padding: const EdgeInsets.only(top: 10), child: Text(tr(frase))),
          ],
          const SizedBox(height: 32),
          FilledButton(onPressed: continuar, child: Text(tr('Entendido'))),
        ],
      ),
    ),
  );
}
