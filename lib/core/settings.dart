import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'app_config.dart';
import 'idiomas_spotify.dart';

final ValueNotifier<bool> modoRendimiento = ValueNotifier(false);

/// Preferencia "menús en el elemento" en caliente: los [DesplegableEnSitio]
/// la escuchan directamente, sin necesidad de un [Settings] a mano.
final ValueNotifier<bool> menusEnElemento = ValueNotifier(true);

/// Indica en caliente si la ventana debe identificarse como Preview.
final ValueNotifier<bool> modoPreview = ValueNotifier(kEsCompilacionPreview);

class Settings extends ChangeNotifier {
  Settings(this.config) {
    modoRendimiento.value = config.performanceMode;
    menusEnElemento.value = config.menusEnElemento;
    modoPreview.value = enModoPreview;
    _aplicar();
  }

  final AppConfig config;

  void Function(bool activo)? onCambioDeModo;

  void Function(bool activo, String clientId)? onCambioDiscord;

  void Function()? onCambioIdioma;

  void Function(CanalActualizacion canal)? onCambioCanalActualizacion;
  Future<void> Function()? onCambioTransiciones;

  bool get performanceMode => modoRendimiento.value;
  bool get discordRpcEnabled => config.discordRpcEnabled;
  String get discordClientId => config.discordClientId;
  String get idiomaPreferido => config.idiomaPreferido;
  String get localeEfectivo => localeSpotifyEfectivo(config.idiomaPreferido);
  bool get sidebarPlegado => config.sidebarPlegado;
  double? get anchoSidebarIzquierdo => config.anchoSidebarIzquierdo;
  bool get sidebarDerechoPlegado => config.sidebarDerechoPlegado;
  double? get anchoSidebarDerecho => config.anchoSidebarDerecho;
  int get bitrate => config.bitrate;
  int get cacheAudioMb => config.cacheAudioMb;
  CanalActualizacion get canalActualizacion => config.canalActualizacion;
  bool get esCanalPreview =>
      config.canalActualizacion == CanalActualizacion.preview;
  bool get enModoPreview => esCanalPreview || kEsCompilacionPreview;

  ModoTransicion get modoTransicion => config.modoTransicion;
  int get crossfadeSegundos => config.crossfadeSegundos;

  List<String> get bibliotecaFijados =>
      List.unmodifiable(config.bibliotecaFijados);
  String get bibliotecaOrden => config.bibliotecaOrden;
  String get bibliotecaVista => config.bibliotecaVista;
  List<String> get busquedasRecientes =>
      List.unmodifiable(config.busquedasRecientes);

  bool estaFijadoEnBiblioteca(String key) =>
      config.bibliotecaFijados.contains(key);

  Future<bool> toggleFijadoBiblioteca(String key) async {
    final lista = List<String>.from(config.bibliotecaFijados);
    if (lista.contains(key)) {
      lista.remove(key);
    } else {
      if (lista.length >= 4) return false;
      lista.add(key);
    }
    config.bibliotecaFijados = lista;
    notifyListeners();
    await config.save();
    return true;
  }

  Future<void> setBibliotecaOrden(String orden) async {
    if (config.bibliotecaOrden == orden) return;
    config.bibliotecaOrden = orden;
    notifyListeners();
    await config.save();
  }

  Future<void> setBibliotecaVista(String vista) async {
    if (config.bibliotecaVista == vista) return;
    config.bibliotecaVista = vista;
    notifyListeners();
    await config.save();
  }

  Future<void> registrarBusquedaReciente(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    final lista = List<String>.from(config.busquedasRecientes)
      ..removeWhere((e) => e.toLowerCase() == q.toLowerCase())
      ..insert(0, q);
    if (lista.length > 8) lista.removeRange(8, lista.length);
    config.busquedasRecientes = lista;
    notifyListeners();
    await config.save();
  }

  Future<void> quitarBusquedaReciente(String query) async {
    final antes = config.busquedasRecientes.length;
    config.busquedasRecientes.removeWhere((e) => e == query);
    if (config.busquedasRecientes.length == antes) return;
    notifyListeners();
    await config.save();
  }

  Future<void> limpiarBusquedasRecientes() async {
    if (config.busquedasRecientes.isEmpty) return;
    config.busquedasRecientes.clear();
    notifyListeners();
    await config.save();
  }

  Future<void> setTransiciones(ModoTransicion modo, int segundos) async {
    final duracion = segundos.clamp(
      kCrossfadeMinSegundos,
      kCrossfadeMaxSegundos,
    );
    if (modo == modoTransicion && duracion == crossfadeSegundos) return;
    config.modoTransicion = modo;
    config.crossfadeSegundos = duracion;
    notifyListeners();
    await config.save();
    await onCambioTransiciones?.call();
  }

  Future<void> setCanalActualizacion(CanalActualizacion canal) async {
    if (config.canalActualizacion == canal) return;
    config.canalActualizacion = canal;
    modoPreview.value = enModoPreview;
    onCambioCanalActualizacion?.call(canal);
    notifyListeners();
    await config.save();
  }

  Future<void> setBitrate(int valor) async {
    if (config.bitrate == valor) return;
    config.bitrate = valor;
    notifyListeners();
    await config.save();
  }

  Future<void> setCacheAudioMb(int mb) async {
    final valido = cacheAudioValida(mb);
    if (config.cacheAudioMb == valido) return;
    config.cacheAudioMb = valido;
    notifyListeners();
    await config.save();
  }

  Future<void> setMenusEnElemento(bool activo) async {
    if (config.menusEnElemento == activo) return;
    menusEnElemento.value = activo;
    config.menusEnElemento = activo;
    notifyListeners();
    await config.save();
  }

  Future<void> setSidebarPlegado(bool plegado) async {
    if (config.sidebarPlegado == plegado) return;
    config.sidebarPlegado = plegado;
    notifyListeners();
    await config.save();
  }

  Future<void> setAnchoSidebarIzquierdo(double? ancho) async {
    if (config.anchoSidebarIzquierdo == ancho) return;
    config.anchoSidebarIzquierdo = ancho;
    notifyListeners();
    await config.save();
  }

  Future<void> setSidebarDerechoPlegado(bool plegado) async {
    if (config.sidebarDerechoPlegado == plegado) return;
    config.sidebarDerechoPlegado = plegado;
    notifyListeners();
    await config.save();
  }

  Future<void> setAnchoSidebarDerecho(double? ancho) async {
    if (config.anchoSidebarDerecho == ancho) return;
    config.anchoSidebarDerecho = ancho;
    notifyListeners();
    await config.save();
  }

  Future<void> setPerformanceMode(bool activo) async {
    if (modoRendimiento.value == activo) return;
    modoRendimiento.value = activo;
    config.performanceMode = activo;
    _aplicar();
    onCambioDeModo?.call(activo);
    notifyListeners();
    await config.save();
  }

  Future<void> setDiscordRpcEnabled(bool activo) async {
    if (config.discordRpcEnabled == activo) return;
    config.discordRpcEnabled = activo;
    onCambioDiscord?.call(activo, config.discordClientId);
    notifyListeners();
    await config.save();
  }

  Future<void> setDiscordClientId(String id) async {
    final recortado = id.trim();
    if (config.discordClientId == recortado) return;
    config.discordClientId = recortado;
    onCambioDiscord?.call(config.discordRpcEnabled, recortado);
    notifyListeners();
    await config.save();
  }

  Future<void> setIdiomaPreferido(String codigo) async {
    if (config.idiomaPreferido == codigo) return;
    config.idiomaPreferido = codigo;
    onCambioIdioma?.call();
    notifyListeners();
    await config.save();
  }

  void _aplicar() {
    final cache = PaintingBinding.instance.imageCache;
    if (modoRendimiento.value) {
      cache.clear();
      cache.clearLiveImages();
      cache.maximumSizeBytes = 1 << 20;
      cache.maximumSize = 20;
    } else {
      cache.maximumSizeBytes = 8 << 20;
      cache.maximumSize = 120;
    }
  }
}
