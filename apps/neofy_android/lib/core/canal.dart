import 'version.dart';

/// Destino de las actualizaciones: el mismo que NeoFy Desktop (releases de
/// GitLab en el portal publico). Mantener sincronizado con
/// `lib/core/app_config.dart` del escritorio.
const String kHostActualizaciones = 'git.neogex.xyz';
const String kProyectoActualizaciones = 'apps/neofy';

final RegExp kRegexVersionEstable = RegExp(r'^\d+\.\d+\.\d+$');
final RegExp kRegexVersionPreview = RegExp(r'^\d+\.\d+\.\d+\.\d{3}$');

enum CanalActualizacion {
  estable,
  preview;

  bool coincideVersion(String version) {
    final limpia = version.trim().replaceFirst(RegExp('^v'), '');
    return switch (this) {
      CanalActualizacion.estable => kRegexVersionEstable.hasMatch(limpia),
      CanalActualizacion.preview => kRegexVersionPreview.hasMatch(limpia),
    };
  }

  static CanalActualizacion desdeValor(String? valor) => switch (valor) {
    'estable' => estable,
    'preview' => preview,
    _ => canalDeVersion(kVersion),
  };
}

CanalActualizacion canalDeVersion(String version) =>
    kRegexVersionPreview.hasMatch(version)
    ? CanalActualizacion.preview
    : CanalActualizacion.estable;

/// Los pódcasts se prueban en Preview antes de llegar a la estable.
bool get conPodcasts =>
    podcastsDePrueba ?? canalDeVersion(kVersion) == CanalActualizacion.preview;

/// Solo para las pruebas: fuerza que haya pódcasts o que no los haya.
bool? podcastsDePrueba;

bool esMasNueva(String candidata, String actual) {
  List<int> tramos(String v) =>
      v.split(RegExp(r'[.+-]')).map((t) => int.tryParse(t) ?? 0).toList();
  final a = tramos(candidata);
  final b = tramos(actual);
  for (var i = 0; i < (a.length > b.length ? a.length : b.length); i++) {
    final x = i < a.length ? a[i] : 0;
    final y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}
