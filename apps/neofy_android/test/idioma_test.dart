import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:neofy_android/core/idioma.dart';
import 'package:neofy_android/core/traducciones.dart';
import 'package:neofy_core/traducciones_ui.dart';

/// Cada texto escrito en español en la interfaz existe en los seis idiomas.
void main() {
  // Iguales en todos los idiomas, o que no se ven.
  const iguales = {
    'NeoFy', 'Preview', 'Premium', 'YouTube Music', 'Free', 'Figtree', 'NeoFy (android music player)',
    'NeoFy-actualizacion.apk', 'ERROR:', 'Performed by', 'Written by', 'Produced by',
    'Accept', 'Accept-Language', 'Skia.setResourceCacheMaxBytes', 'Authorization', 'Content-Type',
  };

  Iterable<String> textos() sync* {
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart') || f.path.endsWith('traducciones.dart') || f.path.endsWith('version.dart')) continue;
      final fuente = f.readAsStringSync();
      for (final m in RegExp(r"'((?:[^'\\\n]|\\.)*)'").allMatches(fuente)) {
        final t = m[1]!;
        final frase = RegExp(r'^[A-ZÁÉÍÓÚ¿¡{]').hasMatch(t) && RegExp('[a-záéíóúñ]{3,}').hasMatch(t);
        if (!frase || t.contains(r'$') || t.length > 200 || iguales.contains(t) || kIdiomas.containsValue(t)) continue;
        if (RegExp(r'^[A-Za-z0-9._~-]{40,}$').hasMatch(t)) continue;
        yield t;
      }
    }
  }

  test('no falta ninguna traduccion', () {
    final faltan = <String>{
      for (final t in textos())
        for (final l in kIdiomas.keys.where((l) => l != 'es'))
          if (kTraduccionesMovil[l]?[t] == null && buscarTraduccionUiFijada(l, t) == null) '$l: $t',
    };
    expect(faltan, isEmpty, reason: faltan.join('\n'));
  });

  test('las traducciones conservan los huecos', () {
    final hueco = RegExp(r'\{\w+\}');
    for (final MapEntry(key: l, value: d) in kTraduccionesMovil.entries) {
      for (final MapEntry(key: es, value: t) in d.entries) {
        expect(
          hueco.allMatches(t).map((m) => m[0]).toSet(),
          hueco.allMatches(es).map((m) => m[0]).toSet(),
          reason: '$l: $es',
        );
      }
    }
  });

  test('idioma del sistema con respaldo razonable', () {
    expect(idiomaEfectivo('', 'es_MX'), 'es');
    expect(idiomaEfectivo('', 'ca_ES'), 'es');
    expect(idiomaEfectivo('', 'pt-BR'), 'pt');
    expect(idiomaEfectivo('', 'ja_JP'), 'en');
    expect(idiomaEfectivo('fr', 'es_ES'), 'fr');
    idioma.value = 'en';
    addTearDown(() => idioma.value = 'es');
    expect(trCuenta(1, '{n} canción', '{n} canciones'), '1 song');
    expect(trCuenta(3, '{n} canción', '{n} canciones'), '3 songs');
  });
}
