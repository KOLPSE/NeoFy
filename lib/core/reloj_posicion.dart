/// Umbral a partir del cual un sondeo de `/me/player` resincroniza el reloj
/// local directamente (p. ej. un salto hecho desde otro dispositivo Connect).
const int kUmbralResincronizacionSondeoMs = 1500;

/// Corrección máxima por sondeo en modo Premium cuando la diferencia entra en
/// el umbral: absorbe derivas reales sin provocar retrocesos bruscos (dientes
/// de sierra) cuando la API responde con retraso.
const int kMaxAjusteSuaveSondeoMs = 50;

/// Posición interpolada entre dos sondeos: la última posición confirmada más el
/// tiempo transcurrido en un reloj monotónico, sin salirse de la pista.
///
/// Con [duracionMs] desconocida (0 o negativa, como en las pistas de Inicio en
/// Free hasta que el motor informa de la del audio) no hay tope: acotar a 0
/// dejaría la letra clavada en el primer verso.
int interpolarPosicionMs({
  required int anclaMs,
  required int transcurridoMs,
  int duracionMs = 0,
}) {
  final ms = anclaMs + (transcurridoMs < 0 ? 0 : transcurridoMs);
  if (duracionMs > 0 && ms > duracionMs) return duracionMs;
  return ms < 0 ? 0 : ms;
}

/// Reconcilia el reloj monotónico local con el progreso devuelto por un sondeo
/// de `/me/player` en modo Premium.
///
/// Acepta [servidorMs] tal cual cuando cambia la pista, cambia el estado
/// play/pausa, hay un cambio explícito (arranque, salto o confirmación) o la
/// desviación supera [umbralResincronizacionMs]. Mientras siga sonando la misma
/// pista dentro del umbral, acerca el reloj local como máximo
/// ±[maxAjusteSuaveMs] por sondeo.
int reconciliarPosicionSondeoMs({
  required int localMs,
  required int servidorMs,
  required bool mismaPista,
  required bool estabaSonando,
  required bool estaSonando,
  bool cambioExplicito = false,
  int duracionMs = 0,
  int umbralResincronizacionMs = kUmbralResincronizacionSondeoMs,
  int maxAjusteSuaveMs = kMaxAjusteSuaveSondeoMs,
}) {
  int acotar(int ms) {
    if (ms < 0) return 0;
    if (duracionMs > 0 && ms > duracionMs) return duracionMs;
    return ms;
  }

  if (cambioExplicito || !mismaPista || !estabaSonando || !estaSonando) {
    return acotar(servidorMs);
  }

  final delta = servidorMs - localMs;
  if (delta.abs() > umbralResincronizacionMs) {
    return acotar(servidorMs);
  }
  final ajuste = delta.clamp(-maxAjusteSuaveMs, maxAjusteSuaveMs);
  return acotar(localMs + ajuste);
}
