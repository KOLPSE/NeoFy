import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ui/app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Presupuesto de imagenes del plan: 6 MiB y 80 entradas en memoria.
  PaintingBinding.instance.imageCache
    ..maximumSizeBytes = 6 << 20
    ..maximumSize = 80;
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
  runApp(const NeofyAndroid());
}
