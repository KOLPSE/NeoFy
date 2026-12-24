import 'models.dart';

/// Petición de YouTube para esta pista. Solo el navegador gestiona la sesión.
enum AccesoYouTube implements Exception {
  verificacion('YouTube pide confirmar que no eres un bot.'),
  inicioSesion('YouTube pide que inicies sesión.');

  const AccesoYouTube(this.mensaje);
  final String mensaje;

  static Uri enlace(Track pista) {
    final consulta = '${pista.name} ${pista.artists}'.trim();
    final destino = Uri(
      path: '/results',
      queryParameters: {'search_query': consulta},
    );
    return Uri.https('www.youtube.com', '/signin', {
      'next': destino.toString(),
    });
  }
}
