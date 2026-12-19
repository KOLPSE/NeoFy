import 'package:flutter/material.dart';

import 'app_config.dart';
import 'settings.dart';
import 'temas.dart';
import 'temas_incluidos.dart';

final ValueNotifier<String?> caratulaDeFondo = ValueNotifier(null);

/// Construye el tema de la app a partir de tres piezas independientes:
/// el diseño ([PresetDeInterfaz]), el brillo ([BrilloDeInterfaz]) y el color
/// de acento. Los interruptores de densidad, paneles y Modo Fluido viajan en
/// la extensión [EstiloNeoFy].
class TemaStore extends ChangeNotifier {
  TemaStore(this.config) {
    modoRendimiento.addListener(_alCambiarRendimiento);
  }

  final AppConfig config;

  ThemeData? _cacheClaro;
  ThemeData? _cacheOscuro;

  void _invalidarCache() {
    _cacheClaro = null;
    _cacheOscuro = null;
  }

  @override
  void dispose() {
    modoRendimiento.removeListener(_alCambiarRendimiento);
    super.dispose();
  }

  /// El Modo Fluido se apaga solo con el modo rendimiento: se reconstruye el
  /// tema para que los muelles vuelvan a los de serie.
  void _alCambiarRendimiento() {
    if (!config.modoFluido) return;
    _invalidarCache();
    notifyListeners();
  }

  PresetDeInterfaz get preset => config.presetInterfaz;

  BrilloDeInterfaz get brillo => config.brilloInterfaz;

  String get acento => config.acentoInterfaz;

  bool get densidadCompacta => config.densidadCompacta;

  bool get panelesSeparados => config.panelesSeparados;

  bool get modoFluido => config.modoFluido;

  /// Id de tema equivalente (para compatibilidad con versiones anteriores).
  String get idSeleccionado => config.tema;

  List<Tema> get catalogo => List.unmodifiable(temasIncluidos);

  Tema? porId(String id) => temaIncluidoPorId(id);

  bool get siguiendoAlSistema => brillo == BrilloDeInterfaz.sistema;

  OpcionesDeInterfaz get opciones => OpcionesDeInterfaz(
    preset: preset,
    densidadCompacta: densidadCompacta,
    panelesSeparados: panelesSeparados,
    fluido: modoFluido && !modoRendimiento.value,
  );

  Tema _conAcento(Tema base) {
    // Primero los retoques guardados por tema (formato antiguo, que hasta
    // ahora no se aplicaban) y encima el acento elegido en Apariencia.
    final anterior = base.esOscuro ? kIdTemaNocturno : kIdTemaClaro;
    final retoques = <String, String>{
      ...?config.temaColores[anterior],
      ...?config.temaColores[base.id],
      if (acento.isNotEmpty) 'primario': acento,
    };
    final personalizado = base.personalizado(retoques);
    final colores = personalizado.colores;
    final primario = _acentoLegible(colores, base.esOscuro);
    if (primario == colores.primario) return personalizado;
    return personalizado.conPaleta(_paletaConPrimario(colores, primario));
  }

  Tema get temaParaClaro => _conAcento(temaParaPreset(preset, oscuro: false));

  Tema get temaParaOscuro => _conAcento(temaParaPreset(preset, oscuro: true));

  ThemeMode get modo => switch (brillo) {
    BrilloDeInterfaz.sistema => ThemeMode.system,
    BrilloDeInterfaz.claro => ThemeMode.light,
    BrilloDeInterfaz.oscuro => ThemeMode.dark,
  };

  ThemeData get themeDataClaro =>
      _cacheClaro ??= construirThemeData(temaParaClaro, opciones: opciones);

  ThemeData get themeDataOscuro =>
      _cacheOscuro ??= construirThemeData(temaParaOscuro, opciones: opciones);

  Future<void> cargar() async {
    await _sincronizarTemaCompatible();
    _invalidarCache();
    notifyListeners();
  }

  /// Mantiene `tema` alineado con diseño + brillo, de modo que un id
  /// retirado o personalizado no sobreviva y una versión anterior abra con
  /// lo más parecido. Si cambia algo se guarda (esto también persiste la
  /// migración de Claro/Oscuro al diseño NeoFy).
  Future<void> _sincronizarTemaCompatible() async {
    final compatible = temaCompatibleCon(preset, brillo);
    if (config.tema == compatible) return;
    config.tema = compatible;
    await config.save();
  }

  Future<void> _guardar() async {
    config.tema = temaCompatibleCon(preset, brillo);
    config.temaElegido = true;
    _invalidarCache();
    notifyListeners();
    await config.save();
  }

  Future<void> seleccionarPreset(PresetDeInterfaz nuevo) async {
    if (config.presetInterfaz == nuevo) return;
    config.presetInterfaz = nuevo;
    await _guardar();
  }

  Future<void> seleccionarBrillo(BrilloDeInterfaz nuevo) async {
    if (config.brilloInterfaz == nuevo && config.temaElegido) return;
    config.brilloInterfaz = nuevo;
    await _guardar();
  }

  Future<void> seleccionarAcento(String hex) async {
    final valor = kAcentosDeInterfaz.contains(hex) ? hex : '';
    if (config.acentoInterfaz == valor) return;
    config.acentoInterfaz = valor;
    await _guardar();
  }

  Future<void> setDensidadCompacta(bool activa) async {
    if (config.densidadCompacta == activa) return;
    config.densidadCompacta = activa;
    await _guardar();
  }

  Future<void> setPanelesSeparados(bool activos) async {
    if (config.panelesSeparados == activos) return;
    config.panelesSeparados = activos;
    await _guardar();
  }

  Future<void> setModoFluido(bool activo) async {
    if (config.modoFluido == activo) return;
    config.modoFluido = activo;
    await _guardar();
  }

  /// API anterior: elegir por id de tema. Se traduce a diseño + brillo.
  Future<void> seleccionar(String id) async {
    final PresetDeInterfaz nuevoPreset;
    final BrilloDeInterfaz nuevoBrillo;
    if (id == kIdTemaDelSistema) {
      nuevoPreset = preset;
      nuevoBrillo = BrilloDeInterfaz.sistema;
    } else if (temaIncluidoPorId(id) != null) {
      nuevoPreset = presetEquivalenteDeTema(id);
      nuevoBrillo = brilloDeTema(id);
    } else {
      nuevoPreset = PresetDeInterfaz.neofy;
      nuevoBrillo = BrilloDeInterfaz.oscuro;
    }
    if (preset == nuevoPreset && brillo == nuevoBrillo && config.temaElegido) {
      return;
    }
    config.presetInterfaz = nuevoPreset;
    config.brilloInterfaz = nuevoBrillo;
    await _guardar();
  }
}

Paleta _paletaConPrimario(Paleta c, Color primario) => Paleta(
  primario: primario,
  sobrePrimario: contrasteSobre(primario),
  fondo: c.fondo,
  superficie: c.superficie,
  panel: c.panel,
  texto: c.texto,
  textoTenue: c.textoTenue,
  borde: c.borde,
  error: c.error,
);

/// Mantiene legible el texto de acento en los paneles y la barra inferior.
Color _acentoLegible(Paleta paleta, bool oscuro) {
  final fondos = [
    paleta.fondo,
    paleta.panel,
  ].map((color) => color.computeLuminance() + 0.05).toList();
  var color = paleta.primario;
  for (var i = 0; i < 34; i++) {
    final luz = color.computeLuminance() + 0.05;
    if (fondos.every((f) => (oscuro ? luz / f : f / luz) >= 4.5)) break;
    final actual = HSLColor.fromColor(color);
    color = actual
        .withLightness(
          (actual.lightness + (oscuro ? 0.03 : -0.03)).clamp(0.0, 1.0),
        )
        .toColor();
  }
  return color;
}
