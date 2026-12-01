import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'idiomas_spotify.dart';

const String kDefaultClientId = '';

const String kDiscordClientId = '1537557680024199198';

const String kVersion = '1.6.0.500';

const String kHostActualizaciones = 'git.neogex.xyz';

const String kProyectoActualizaciones = 'apps/neofy';

const String kProyectoActualizacionesPreview = 'apps/neofy-preview';

const String kUrlRepositorio =
    'https://$kHostActualizaciones/$kProyectoActualizaciones';

enum CanalActualizacion {
  estable,
  preview;

  String get valor => name;

  String get proyecto => switch (this) {
    CanalActualizacion.estable => kProyectoActualizaciones,
    CanalActualizacion.preview => kProyectoActualizacionesPreview,
  };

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

const int kCrossfadeMinSegundos = 1;
const int kCrossfadeMaxSegundos = 12;
const int kCrossfadeDefaultSegundos = 5;

enum ModoTransicion {
  desactivado,
  crossfade,
  automix;

  String get valor => name;

  static ModoTransicion desdeValor(String? valor) {
    for (final modo in values) {
      if (modo.valor == valor) return modo;
    }
    return ModoTransicion.desactivado;
  }
}

const kLimiteDesfaseLetraMs = 5000;

class AppConfig {
  String clientId;
  int initialVolume;
  int bitrate;

  bool performanceMode;

  int volumenNeoTube;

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

  /// Modo de transición entre pistas (`desactivado`, `crossfade` o `automix`).
  ModoTransicion modoTransicion;

  /// Duración del desfase simple (crossfade) en segundos.
  int crossfadeSegundos;
  final File? _archivo;
  Future<void> _guardado = Future.value();

  AppConfig({
    this.clientId = kDefaultClientId,
    this.initialVolume = 60,
    this.bitrate = 320,
    this.performanceMode = false,
    this.volumenNeoTube = 60,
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
    int crossfadeSegundos = kCrossfadeDefaultSegundos,
    this._archivo,
  }) : temaColores = temaColores ?? {},
       desfasesLetraMs = desfasesLetraMs ?? {},
       canalActualizacion = canalActualizacion ?? canalDeVersion(kVersion),
       crossfadeSegundos = crossfadeSegundos.clamp(
         kCrossfadeMinSegundos,
         kCrossfadeMaxSegundos,
       );

  static File get _file => File(p.join(appDataDir().path, 'config.json'));

  static Future<AppConfig> load({File? archivo}) async {
    try {
      final f = archivo ?? _file;
      if (!await f.exists()) return AppConfig(archivo: archivo);
      final map = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final temaGuardado = map['tema'] as String?;
      final temaElegido = map['temaElegido'] == true;
      return AppConfig(
        archivo: archivo,
        clientId: (map['clientId'] as String?) ?? kDefaultClientId,
        initialVolume: (map['initialVolume'] as int?) ?? 60,
        bitrate: (map['bitrate'] as int?) ?? 320,
        performanceMode: (map['performanceMode'] as bool?) ?? false,
        volumenNeoTube: (map['volumenNeoTube'] as int?) ?? 60,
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
        modoTransicion: ModoTransicion.desdeValor(
          map['modoTransicion'] is String
              ? map['modoTransicion'] as String
              : null,
        ),
        crossfadeSegundos: switch (map['crossfadeSegundos']) {
          final num segundos when segundos.isFinite => segundos.toInt(),
          _ => kCrossfadeDefaultSegundos,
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
      );
    } catch (_) {
      return AppConfig(archivo: archivo);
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

  Future<void> _escribirConfig() async {
    await (_archivo ?? _file).writeAsString(
      jsonEncode({
        'clientId': clientId,
        'initialVolume': initialVolume,
        'bitrate': bitrate,
        'performanceMode': performanceMode,
        'volumenNeoTube': volumenNeoTube,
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
        'modoTransicion': modoTransicion.valor,
        'crossfadeSegundos': crossfadeSegundos,
      }),
    );
  }
}
