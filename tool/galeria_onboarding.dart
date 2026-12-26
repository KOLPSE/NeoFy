// Pantalla de bienvenida (Client ID) para capturas de QA visual en el binario real.
//
//   flutter build linux -t tool/galeria_onboarding.dart --release
//   NEOFY_TEMA=nocturno|claro  NEOFY_CLIENT_ID=<32 hex>  NEOFY_IDIOMA=es_ES|en_US
//   NEOFY_TECLEAR=<texto>  NEOFY_ESTADO=valido|error|sinred|comprobando (respuesta simulada de Spotify)
//
// Monta la LoginScreen real con una configuración en memoria; no toca la cuenta.
import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/auth.dart';
import 'package:neofy/core/comprobar_client_id.dart';
import 'package:neofy/core/temas.dart';
import 'package:neofy/core/temas_incluidos.dart';
import 'package:neofy/core/traductor.dart';
import 'package:neofy/ui/login_screen.dart';

class _Cfg extends AppConfig {
  _Cfg({super.clientId});

  @override
  Future<void> save() async {}
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final config = _Cfg(clientId: env['NEOFY_CLIENT_ID'] ?? '');
  final traductor = Traductor(
    localeEfectivo: () => env['NEOFY_IDIOMA'] ?? 'es_ES',
    simulado: env['NEOFY_IDIOMA'] == null,
  );
  final tema = env['NEOFY_TEMA'] == 'claro' ? temaNeoFyClaro : temaNeoFyNocturno;
  final tecleado = env['NEOFY_TECLEAR'];
  if (tecleado != null && tecleado.isNotEmpty) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      void visitar(Element e) {
        final w = e.widget;
        if (w is TextField && w.controller != null) {
          w.controller!.text = tecleado;
          return;
        }
        e.visitChildren(visitar);
      }

      WidgetsBinding.instance.rootElement?.visitChildren(visitar);
    });
  }
  runApp(
    TraductorScope(
      notifier: traductor,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: construirThemeData(tema),
        home: LoginScreen(
          auth: SpotifyAuth(config),
          config: config,
          onLoggedIn: () async {},
          comprobador: (_) async {
            switch (env['NEOFY_ESTADO']) {
              case 'error':
                return ResultadoClientId.desconocido;
              case 'sinred':
                return ResultadoClientId.sinConexion;
              case 'comprobando':
                return Completer<ResultadoClientId>().future;
              default:
                return ResultadoClientId.reconocido;
            }
          },
        ),
      ),
    ),
  );
}
