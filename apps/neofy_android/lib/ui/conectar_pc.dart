import 'package:flutter/material.dart';
import 'package:neofy_core/traspaso_cuentas.dart';

import '../core/idioma.dart';
import 'app.dart';

/// Escanea el QR de NeoFy en el PC y entra con las cuentas que falten aquí.
/// Devuelve si se recibió alguna.
Future<bool> conectarConPc(BuildContext context) async {
  final s = ServiciosScope.de(context);
  final avisos = ScaffoldMessenger.of(context);
  final navegador = Navigator.of(context, rootNavigator: true);
  void avisar(String texto) => avisos.showSnackBar(SnackBar(content: Text(texto)));

  final texto = await s.motor.nativo('escanear', {
    'texto': tr('Apunta al código QR de NeoFy en el PC'),
  });
  if (texto is! String || !context.mounted) return false;
  final enlace = EnlaceTraspaso.leer(texto);
  if (enlace == null) {
    avisar(tr('Ese código no es de NeoFy. Ábrelo en el PC, en Ajustes → Conectar el móvil.'));
    return false;
  }
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 20),
            Expanded(child: Text(tr('Recibiendo tus cuentas del PC…'))),
          ],
        ),
      ),
    ),
  );
  Set<CuentaTraspaso> recibidas = const {};
  String? fallo;
  try {
    final pide = s.cuentasQueFaltan;
    recibidas = await s.recibirCuentas(
      await pedirCuentas(enlace, pide, movil: '${await s.motor.nativo('modelo') ?? 'Android'}'),
    );
  } on TraspasoException catch (e) {
    fallo = tr(e.mensaje);
  } catch (e) {
    fallo = '${tr('No se pudo guardar la cuenta')}: $e';
  }
  navegador.pop();
  avisar(
    fallo ??
        tr(switch ((
          recibidas.contains(CuentaTraspaso.spotify),
          recibidas.contains(CuentaTraspaso.youtube),
        )) {
          (true, true) => 'Spotify y YouTube Music conectados.',
          (true, false) => 'Spotify conectado.',
          (false, true) => 'YouTube Music conectado.',
          _ => 'El PC no tiene ninguna cuenta que le falte a este móvil.',
        }),
  );
  return recibidas.isNotEmpty;
}
