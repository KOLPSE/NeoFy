import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:neofy_core/descargas.dart';
import 'package:path/path.dart' as p;

import 'app_config.dart';
import 'models.dart';
import 'track_catalog.dart';

export 'package:neofy_core/descargas.dart';

/// Canciones guardadas en el PC para el modo sin Premium.
class DescargasFree extends Descargas with ChangeNotifier {
  DescargasFree({
    required super.buscar,
    Directory Function()? carpeta,
    super.cliente,
    super.simultaneas,
  }) : super(
         carpeta:
             carpeta ?? () => Directory(p.join(appDataDir().path, 'canciones')),
       );

  @override
  void alCambiar() => notifyListeners();

  @override
  bool sePuede(Track t) => super.sePuede(t) && !TrackCatalog.esMarcador(t);

  @override
  void dispose() {
    cerrar();
    super.dispose();
  }
}
