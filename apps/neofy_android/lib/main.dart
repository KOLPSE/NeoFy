import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/almacen.dart';
import 'ui/app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  modoRendimiento.addListener(_ajustarCache);
  _ajustarCache();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  LicenseRegistry.addLicense(() async* {
    for (final paquete in ['librespot', 'Figtree']) {
      yield LicenseEntryWithLineBreaks(
        [paquete],
        await rootBundle.loadString('assets/licencias/$paquete.txt'),
      );
    }
  });
  runApp(const NeofyAndroid());
}

/// Portadas en memoria: 16 MiB (una pantalla de Inicio completa) o, en modo
/// rendimiento, 1 MiB y 20 entradas.
void _ajustarCache() {
  final bajo = modoRendimiento.value;
  final cache = PaintingBinding.instance.imageCache;
  if (bajo) cache.clear();
  cache
    ..maximumSizeBytes = (bajo ? 1 : 16) << 20
    ..maximumSize = bajo ? 20 : 120;
}
