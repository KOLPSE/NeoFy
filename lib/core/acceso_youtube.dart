import 'models.dart';

/// Lo que YouTube necesita del usuario para esta pista. La sesión la gestiona
/// siempre la página de YouTube, en la ventana de NeoFy o en el navegador.
enum AccesoYouTube implements Exception {
  verificacion('YouTube pide confirmar que no eres un bot.'),
  inicioSesion('YouTube pide que inicies sesión.'),
  consentimiento('YouTube pregunta por sus cookies antes de reproducir.'),
  anuncio('YouTube está poniendo un anuncio. La canción empieza al terminar.');

  const AccesoYouTube(this.mensaje);
  final String mensaje;

  static bool esAvisoDeBot(String motivo) {
    final texto = motivo.toLowerCase();
    return texto.contains('not a bot') || texto.contains('no eres un bot');
  }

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
