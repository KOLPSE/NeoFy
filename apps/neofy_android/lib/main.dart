import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ui/app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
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
