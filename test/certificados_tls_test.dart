import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:neofy/core/certificados_tls.dart';

void main() {
  late String pemBundle;

  setUpAll(() {
    final archivo = File(kRutaCertificadosRaiz);
    expect(archivo.existsSync(), isTrue);
    pemBundle = archivo.readAsStringSync();
  });

  test('extraerCertificadosPem limpia comentarios y saltos CRLF', () {
    final certs = extraerCertificadosPem(pemBundle);
    expect(certs.length, greaterThanOrEqualTo(100));

    final conCrlf = pemBundle.replaceAll('\n', '\r\n');
    final certsCrlf = extraerCertificadosPem(conCrlf);
    expect(certsCrlf.length, equals(certs.length));
  });

  test('el paquete incluye las raíces usadas por Spotify y servicios NeoFy', () {
    for (final raiz in const [
      'Starfield Root Certificate Authority - G2',
      'Starfield Services Root Certificate Authority - G2',
      'Certainly Root R1',
      'Certainly Root E1',
      'DigiCert Global Root G2',
      'DigiCert TLS ECC P384 Root G5',
      'GlobalSign Root R46',
      'GTS Root R1',
      'GTS Root R4',
      'ISRG Root X1',
      'ISRG Root X2',
    ]) {
      expect(pemBundle, contains(raiz), reason: 'Falta la raíz: $raiz');
    }
  });

  test('construirContextoTls funciona con y sin raíces del sistema', () {
    final conSistema = construirContextoTls(
      pemBundle: pemBundle,
      incluirRaicesDelSistema: true,
    );
    expect(conSistema, isA<SecurityContext>());

    final aislado = construirContextoTls(
      pemBundle: pemBundle,
      incluirRaicesDelSistema: false,
    );
    final duplicados = agregarCertificadosRaizAContexto(
      aislado,
      extraerCertificadosPem(pemBundle),
    );
    expect(duplicados, greaterThanOrEqualTo(0));
  });

  test('construirContextoTls rechaza un PEM vacío', () {
    expect(
      () => construirContextoTls(pemBundle: '## solo comentarios\n'),
      throwsA(isA<FormatException>()),
    );
  });

  test('NeoFyHttpOverrides devuelve clientes HTTP funcionales', () {
    final contexto = construirContextoTls(
      pemBundle: pemBundle,
      incluirRaicesDelSistema: false,
    );
    final overrides = NeoFyHttpOverrides(contexto);
    final cliente = overrides.createHttpClient(null);
    cliente.close(force: true);

    final propio = SecurityContext(withTrustedRoots: false);
    final clientePropio = overrides.createHttpClient(propio);
    clientePropio.close(force: true);
  });
}
