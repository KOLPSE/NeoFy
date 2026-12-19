import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'idiomas_spotify.dart';

const String kDefaultClientId = '';

const String kDiscordClientId = '1537557680024199198';

const String kVersion = '1.7.3.115';

const String kHostActualizaciones = 'git.neogex.xyz';

const String kProyectoActualizaciones = 'apps/neofy';

const String kUrlRepositorio =
    'https://$kHostActualizaciones/$kProyectoActualizaciones';

enum CanalActualizacion {
  estable,
  preview;

  String get valor => name;

  String get proyecto => kProyectoActualizaciones;

  String get rama => switch (this) {
        CanalActualizacion.estable => 'main',
        CanalActualizacion.preview => 'PREVIEW',
      };

  bool coincideVersion(String version) {
    final limpia = version.trim().replaceFirst(RegExp('^v'), '');
    return switch (this) {
      CanalActualizacion.estable => kRegexVersionEstable.hasMatch(limpia),
      CanalActualizacion.preview => kRegexVersionPreview.hasMatch(limpia),
    };
  }

  static CanalActualizacion desdeValor(
    String? valor, {
    CanalActualizacion? respaldo,
  }) {
    if (valor == preview.valor) return preview;
    if (valor == estable.valor) return estable;
    return respaldo ?? canalDeVersion(kVersion);
  }
}

final RegExp kRegexVersionEstable = RegExp(r'^\d+\.\d+\.\d+$');
final RegExp kRegexVersionPreview = RegExp(r'^\d+\.\d+\.\d+\.\d{3}$');
final RegExp kRegexVersionValida = RegExp(r'^\d+\.\d+\.\d+(?:\.\d{3})?$');

bool esVersionPreview(String version) => kRegexVersionPreview.hasMatch(version);

CanalActualizacion canalDeVersion(String version) => esVersionPreview(version)
    ? CanalActualizacion.preview
    : CanalActualizacion.estable;

bool get kEsCompilacionPreview => esVersionPreview(kVersion);

String nombreVentanaNeoFy({required bool preview, bool debug = false}) {
  final base = preview ? 'NeoFy (PREVIEW)' : 'NeoFy';
  return debug ? '$base (debug)' : base;
}

const int kRedirectPort = 8898;

const int kLibrespotOAuthPort = 8899;

const String kDeviceName = 'NeoFy';

const String kIdTemaNocturno = 'neofy-nocturno';

const String kIdTemaClaro = 'neofy-claro';

const String kIdTemaExperimental = 'neofy-experimental';

const String kTemaPorDefecto = kIdTemaNocturno;

const List<String> kScopes = [
  'user-read-private',
  'user-read-playback-state',
  'user-modify-playback-state',
  'user-read-currently-playing',
  'playlist-read-private',
  'playlist-read-collaborative',
  'playlist-modify-private',
  'playlist-modify-public',
  'user-library-read',
  'user-library-modify',
  'user-follow-read',
  'user-follow-modify',
  'user-top-read',
  'user-read-recently-played',
];

const String kScopeLibraryModify = 'user-library-modify';

const String kScopePlaylistModify = 'playlist-modify-private';

const String kScopeLibraryRead = 'user-library-read';

const String kScopeFollowRead = 'user-follow-read';

const String kScopeFollowModify = 'user-follow-modify';

const String kScopeTopRead = 'user-top-read';
const String kScopeRecentlyPlayed = 'user-read-recently-played';

Directory appDataDir() {
  final base = Platform.isWindows
      ? Platform.environment['APPDATA']
      : _xdg('XDG_CONFIG_HOME', '.config');
  final dir = Directory(p.join(base ?? Directory.systemTemp.path, 'neofy'));
  if (!dir.existsSync()) {
    _migrarDesdeElNombreViejo(dir);
    if (!dir.existsSync()) dir.createSync(recursive: true);
  }
  return dir;
}

Directory cacheDir() {
  if (Platform.isWindows) return appDataDir();
  final base = _xdg('XDG_CACHE_HOME', '.cache') ?? Directory.systemTemp.path;
  final dir = Directory(p.join(base, 'neofy'));
  if (!dir.existsSync()) dir.createSync(recursive: true);
  return dir;
}

String? _xdg(String variable, String respaldo) {
  final valor = Platform.environment[variable];
  if (valor != null && valor.isNotEmpty && p.isAbsolute(valor)) return valor;
  final home = Platform.environment['HOME'];
  return home == null || home.isEmpty ? null : p.join(home, respaldo);
}

void _migrarDesdeElNombreViejo(Directory nueva) {
  if (!Platform.isWindows) return;
  try {
    final vieja = Directory(p.join(nueva.parent.path, 'spotify-native'));
    if (!vieja.existsSync()) return;
    vieja.renameSync(nueva.path);
  } catch (_) {}
}

const kLimiteDesfaseLetraMs = 5000;
const kCrossfadeMinSegundos = 1;
const kCrossfadeMaxSegundos = 12;

enum ModoTransicion {
  desactivado,
  crossfade,
  automix;

  static ModoTransicion desdeValor(Object? valor) => switch (valor) {
    'crossfade' => crossfade,
    'automix' => automix,
    _ => desactivado,
  };
}

/// Tamaños de la caché de audio de Premium que se ofrecen en Ajustes (MB).
/// librespot guarda ahí lo que suena y lo reutiliza sin volver a descargarlo.
const List<int> kOpcionesCacheAudioMb = [512, 1024, 2048, 5120, 10240];
const int kCacheAudioPorDefectoMb = 1024;

/// Devuelve [valor] si es uno de los tamaños ofrecidos; si no, el de serie.
int cacheAudioValida(Object? valor) =>
    valor is int && kOpcionesCacheAudioMb.contains(valor)
    ? valor
    : kCacheAudioPorDefectoMb;

class AppConfig {
  String clientId;
  int initialVolume;
  int bitrate;

  /// Límite de la caché de audio de librespot en MB.
  int cacheAudioMb;

  bool performanceMode;

  bool discordRpcEnabled;

  String discordClientId;

  String tema;
  bool temaElegido;

  /// Vacío = sigue el idioma del PC. Formato Spotify: `es_ES`, `en_US`…
  String idiomaPreferido;

  /// Colores propios para los temas de Material: id del tema → clave de la
  /// paleta ('primario', 'fondo', 'panel') → color '#RRGGBB'.
  Map<String, Map<String, String>> temaColores;
  final Map<String, int> desfasesLetraMs;
  bool modoLetraPorPalabras;
  bool sincronizacionPorVoz;

  /// Los menús se abren ocupando el rectángulo del elemento en vez de
  /// flotar encima (estilo Material Expressive).
  bool menusEnElemento;

  /// La barra lateral se muestra como rail de iconos en vez de panel ancho.
  bool sidebarPlegado;

  /// Ancho personalizado del panel izquierdo cuando está expandido.
  double? anchoSidebarIzquierdo;

  /// El panel derecho de Reproducción Actual se muestra plegado en el borde.
  bool sidebarDerechoPlegado;

  /// Ancho personalizado del panel derecho cuando está expandido en columna.
  double? anchoSidebarDerecho;

  /// Rama de actualizaciones preferida (`estable` o `preview`).
  CanalActualizacion canalActualizacion;
  ModoTransicion modoTransicion;
  int crossfadeSegundos;

  /// Preferencias locales de Biblioteca unificada y búsquedas recientes.
  List<String> bibliotecaFijados;
  String bibliotecaOrden;
  String bibliotecaVista;
  List<String> busquedasRecientes;

  Future<void> _guardado = Future.value();

  AppConfig({
    this.clientId = kDefaultClientId,
    this.initialVolume = 60,
    this.bitrate = 320,
    this.cacheAudioMb = kCacheAudioPorDefectoMb,
    this.performanceMode = false,
    this.discordRpcEnabled = false,
    this.discordClientId = kDiscordClientId,
    this.tema = kTemaPorDefecto,
    this.temaElegido = false,
    this.idiomaPreferido = kIdiomaSistema,
    Map<String, Map<String, String>>? temaColores,
    Map<String, int>? desfasesLetraMs,
    this.modoLetraPorPalabras = false,
    this.sincronizacionPorVoz = false,
    this.menusEnElemento = true,
    this.sidebarPlegado = false,
    this.anchoSidebarIzquierdo,
    this.sidebarDerechoPlegado = false,
    this.anchoSidebarDerecho,
    CanalActualizacion? canalActualizacion,
    this.modoTransicion = ModoTransicion.desactivado,
    int crossfadeSegundos = 5,
    List<String>? bibliotecaFijados,
    this.bibliotecaOrden = 'recientes',
    this.bibliotecaVista = 'lista',
    List<String>? busquedasRecientes,
  }) : temaColores = temaColores ?? {},
       desfasesLetraMs = desfasesLetraMs ?? {},
       canalActualizacion = canalActualizacion ?? canalDeVersion(kVersion),
       crossfadeSegundos = crossfadeSegundos.clamp(
         kCrossfadeMinSegundos,
         kCrossfadeMaxSegundos,
       ),
       bibliotecaFijados = bibliotecaFijados ?? ['neofy:liked'],
       busquedasRecientes = busquedasRecientes ?? [];

  static File get _file => File(p.join(appDataDir().path, 'config.json'));

  static Future<AppConfig> load() async {
    try {
      final f = _file;
      if (!await f.exists()) return AppConfig();
      final map = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final temaGuardado = map['tema'] as String?;
      final temaElegido = map['temaElegido'] == true;
      return AppConfig(
        clientId: (map['clientId'] as String?) ?? kDefaultClientId,
        initialVolume: (map['initialVolume'] as int?) ?? 60,
        bitrate: (map['bitrate'] as int?) ?? 320,
        cacheAudioMb: cacheAudioValida(map['cacheAudioMb']),
        performanceMode: (map['performanceMode'] as bool?) ?? false,
        discordRpcEnabled: (map['discordRpcEnabled'] as bool?) ?? false,
        discordClientId:
            (map['discordClientId'] as String?) ?? kDiscordClientId,
        tema: temaGuardado ?? kTemaPorDefecto,
        temaElegido: temaElegido,
        idiomaPreferido: (map['idiomaPreferido'] as String?) ?? kIdiomaSistema,
        temaColores: {
          for (final entrada
              in ((map['temaColores'] as Map?) ?? const {}).entries)
            entrada.key.toString(): {
              for (final color in (entrada.value as Map).entries)
                color.key.toString(): color.value.toString(),
            },
        },
        menusEnElemento: (map['menusEnElemento'] as bool?) ?? true,
        sidebarPlegado: (map['sidebarPlegado'] as bool?) ?? false,
        anchoSidebarIzquierdo: (map['anchoSidebarIzquierdo'] as num?)
            ?.toDouble(),
        sidebarDerechoPlegado: (map['sidebarDerechoPlegado'] as bool?) ?? false,
        anchoSidebarDerecho: (map['anchoSidebarDerecho'] as num?)?.toDouble(),
        canalActualizacion: CanalActualizacion.desdeValor(
          map['canalActualizacion'] as String?,
        ),
        modoTransicion: ModoTransicion.desdeValor(map['modoTransicion']),
        crossfadeSegundos: switch (map['crossfadeSegundos']) {
          final int segundos => segundos,
          _ => 5,
        },
        modoLetraPorPalabras: (map['modoLetraPorPalabras'] as bool?) ?? false,
        sincronizacionPorVoz: (map['sincronizacionPorVoz'] as bool?) ?? false,
        desfasesLetraMs: {
          if (map['desfasesLetraMs'] case Map<String, dynamic> desfases)
            for (final entrada in desfases.entries)
              if (entrada.value case int ms when ms != 0)
                entrada.key: ms.clamp(
                  -kLimiteDesfaseLetraMs,
                  kLimiteDesfaseLetraMs,
                ),
        },
        bibliotecaFijados: map['bibliotecaFijados'] is List
            ? [
                for (final s in (map['bibliotecaFijados'] as List))
                  if (s is String && s.isNotEmpty) s,
              ]
            : null,
        bibliotecaOrden: (map['bibliotecaOrden'] as String?) ?? 'recientes',
        bibliotecaVista: (map['bibliotecaVista'] as String?) ?? 'lista',
        busquedasRecientes: map['busquedasRecientes'] is List
            ? [
                for (final s in (map['busquedasRecientes'] as List))
                  if (s is String && s.trim().isNotEmpty) s.trim(),
              ]
            : null,
      );
    } catch (_) {
      return AppConfig();
    }
  }

  Future<void> save() {
    final guardado = _guardado.then((_) => _escribirConfig());
    _guardado = guardado.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return guardado;
  }

  /// Clave de almacenamiento del desfase de letra por canción y motor
  /// (`premium` o `free`) para que el ajuste de cada motor no pise al otro.
  static String claveDesfaseLetra(String uri, {required bool esFallback}) =>
      '$uri|${esFallback ? 'free' : 'premium'}';

  /// Devuelve el desfase guardado en milisegundos para [uri] y el motor activo.
  /// En Premium respeta claves antiguas sin sufijo de motor por compatibilidad.
  int desfaseLetraPara(String uri, {required bool esFallback}) {
    final clave = claveDesfaseLetra(uri, esFallback: esFallback);
    final especifico = desfasesLetraMs[clave];
    if (especifico != null) return especifico;
    return esFallback ? 0 : (desfasesLetraMs[uri] ?? 0);
  }

  /// Fija o elimina el desfase guardado en milisegundos para [uri] y el motor.
  void fijarDesfaseLetra(String uri, int ms, {required bool esFallback}) {
    final clave = claveDesfaseLetra(uri, esFallback: esFallback);
    final acotado = ms.clamp(-kLimiteDesfaseLetraMs, kLimiteDesfaseLetraMs);
    if (acotado == 0) {
      desfasesLetraMs.remove(clave);
    } else {
      desfasesLetraMs[clave] = acotado;
    }
    if (!esFallback) {
      desfasesLetraMs.remove(uri);
    }
  }

  Future<void> _escribirConfig() async {
    await _file.writeAsString(
      jsonEncode({
        'clientId': clientId,
        'initialVolume': initialVolume,
        'bitrate': bitrate,
        'cacheAudioMb': cacheAudioMb,
        'performanceMode': performanceMode,
        'discordRpcEnabled': discordRpcEnabled,
        'discordClientId': discordClientId,
        'tema': tema,
        'temaElegido': temaElegido,
        'idiomaPreferido': idiomaPreferido,
        if (temaColores.isNotEmpty) 'temaColores': temaColores,
        if (desfasesLetraMs.isNotEmpty) 'desfasesLetraMs': desfasesLetraMs,
        'modoLetraPorPalabras': modoLetraPorPalabras,
        'sincronizacionPorVoz': sincronizacionPorVoz,
        'menusEnElemento': menusEnElemento,
        'sidebarPlegado': sidebarPlegado,
        if (anchoSidebarIzquierdo != null)
          'anchoSidebarIzquierdo': anchoSidebarIzquierdo,
        'sidebarDerechoPlegado': sidebarDerechoPlegado,
        if (anchoSidebarDerecho != null)
          'anchoSidebarDerecho': anchoSidebarDerecho,
        'canalActualizacion': canalActualizacion.valor,
        'modoTransicion': modoTransicion.name,
        'crossfadeSegundos': crossfadeSegundos,
        'bibliotecaFijados': bibliotecaFijados,
        'bibliotecaOrden': bibliotecaOrden,
        'bibliotecaVista': bibliotecaVista,
        if (busquedasRecientes.isNotEmpty)
          'busquedasRecientes': busquedasRecientes,
      }),
    );
  }
}
