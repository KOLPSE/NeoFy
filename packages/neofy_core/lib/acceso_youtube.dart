/// Motivo por el que YouTube no entrega una canción sin la cuenta del usuario.
enum AccesoYouTube implements Exception {
  verificacion(
    'YouTube pide confirmar que no eres un bot. Inicia sesión una vez y NeoFy la recordará.',
  ),
  inicioSesion(
    'YouTube pide que inicies sesión. NeoFy la recordará al volver a abrirse.',
  ),
  sesionCaducada('Tu sesión de YouTube ha caducado. Vuelve a iniciarla.');

  const AccesoYouTube(this.mensaje);
  final String mensaje;

  static bool esAvisoDeBot(String motivo) {
    final texto = motivo.toLowerCase().replaceAll('’', "'");
    return texto.contains('not a bot') || texto.contains('no eres un bot');
  }
}
