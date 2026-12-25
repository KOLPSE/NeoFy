/// Version de NeoFy Android. Misma numeracion que NeoFy Desktop: `X.Y.Z` es
/// estable y `X.Y.Z.NNN` es Preview. Es la unica fuente: build_apk.sh y el
/// actualizador la leen de aqui.
const String kVersion = '1.7.3.132';

/// Fecha de compilacion (UTC). Distingue dos APK de la misma version.
const String kCompilacion = String.fromEnvironment('NEOFY_COMPILACION', defaultValue: 'local');
