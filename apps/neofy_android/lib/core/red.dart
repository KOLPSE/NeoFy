import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// Conexiones que se quedan abiertas entre una consulta y la siguiente: abrir una
/// nueva con cobertura de movil cuesta mas que la propia respuesta.
http.Client crearCliente() => IOClient(
  HttpClient()
    ..idleTimeout = const Duration(seconds: 90)
    ..connectionTimeout = const Duration(seconds: 12)
    ..maxConnectionsPerHost = 8,
);
