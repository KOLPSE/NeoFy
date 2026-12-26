import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:flutter/services.dart' show rootBundle;

/// Paquete oficial de certificados raíz de Mozilla (`curl.se/ca/cacert.pem`).
///
/// En Windows, BoringSSL (`dart:io`) solo enumera las raíces ya cacheadas en
/// los almacenes del sistema y no dispara la descarga automática de AuthRoot.
/// En instalaciones recientes, cadenas como Certainly -> Starfield Root G2
/// (`accounts.spotify.com` / `open.spotify.com`), DigiCert G5 (`i.scdn.co`),
/// GlobalSign R46 (`mosaic.scdn.co`) o GTS Root R4 (`lrclib.net`,
/// `git.neogex.xyz`) fallan con `CERTIFICATE_VERIFY_FAILED`.
const String kRutaCertificadosRaiz = 'assets/certs/cacert.pem';

final RegExp _reBloquePem = RegExp(
  r'-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----',
  dotAll: true,
);

/// Separa un fichero PEM en bloques individuales listos para [SecurityContext].
///
/// Se añaden uno a uno porque BoringSSL en versiones antiguas corta el bucle
/// al encontrar un certificado ya presente en la tabla hash.
List<Uint8List> extraerCertificadosPem(String pemBundle) {
  final bloques = <Uint8List>[];
  for (final match in _reBloquePem.allMatches(pemBundle)) {
    final limpio = '${match.group(0)!.replaceAll('\r\n', '\n')}\n';
    bloques.add(Uint8List.fromList(utf8.encode(limpio)));
  }
  return bloques;
}

bool _esDuplicadoTls(TlsException error) {
  final texto = '${error.message} ${error.osError?.message ?? ''}'.toLowerCase();
  return texto.contains('cert_already_in_hash_table') ||
      texto.contains('already in hash table');
}

/// Añade cada certificado de [certificados] a [contexto] ignorando duplicados.
/// Devuelve cuántos certificados se añadieron sin error.
int agregarCertificadosRaizAContexto(
  SecurityContext contexto,
  Iterable<Uint8List> certificados,
) {
  var agregados = 0;
  for (final cert in certificados) {
    try {
      contexto.setTrustedCertificatesBytes(cert);
      agregados++;
    } on TlsException catch (e) {
      if (_esDuplicadoTls(e)) continue;
      rethrow;
    }
  }
  return agregados;
}

/// Construye un [SecurityContext] manteniendo las raíces del sistema (proxies
/// corporativos, antivirus) y añadiendo las raíces públicas incluidas en la app.
SecurityContext construirContextoTls({
  required String pemBundle,
  bool incluirRaicesDelSistema = true,
}) {
  final bloques = extraerCertificadosPem(pemBundle);
  if (bloques.isEmpty) {
    throw const FormatException(
      'El paquete de certificados raíz no contiene ningún bloque PEM válido.',
    );
  }
  final contexto = SecurityContext(withTrustedRoots: incluirRaicesDelSistema);
  agregarCertificadosRaizAContexto(contexto, bloques);
  return contexto;
}

/// Instala un [SecurityContext] compartido sin relajar la verificación TLS.
class NeoFyHttpOverrides extends HttpOverrides {
  NeoFyHttpOverrides(this.contextoPorDefecto);

  final SecurityContext contextoPorDefecto;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context ?? contextoPorDefecto);
  }
}

SecurityContext? _contextoInstalado;

@visibleForTesting
SecurityContext? get contextoTlsInstalado => _contextoInstalado;

/// Carga las raíces incluidas en la app y configura [HttpOverrides.global].
///
/// Debe llamarse antes de crear clientes HTTP o iniciar la interfaz. Usa
/// `cache: false` para no retener el texto PEM en la caché de assets.
Future<bool> instalarCertificadosTls({
  Future<String> Function()? cargarPem,
}) async {
  if (!Platform.isWindows && !Platform.isLinux) return false;
  try {
    final pem = cargarPem != null
        ? await cargarPem()
        : await rootBundle.loadString(kRutaCertificadosRaiz, cache: false);
    final contexto = construirContextoTls(
      pemBundle: pem,
      incluirRaicesDelSistema: true,
    );
    _contextoInstalado = contexto;
    HttpOverrides.global = NeoFyHttpOverrides(contexto);
    return true;
  } catch (e) {
    debugPrint('No se pudieron cargar los certificados raíz incluidos: $e');
    return false;
  }
}
