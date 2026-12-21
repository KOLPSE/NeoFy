import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:neofy_android/ui/tema.dart';

/// Las dos apps comparten diseño: si cambia un color en escritorio, esto avisa.
void main() {
  final fuente = File('../../lib/core/temas_incluidos.dart').readAsStringSync();

  Map<String, int> colores(String tema) {
    final cuerpo = fuente.split('const Tema $tema = Tema(')[1].split('\nconst ').first;
    return {
      for (final m in RegExp(r'(\w+): Color\(0x([0-9A-F]{8})\)').allMatches(cuerpo))
        m[1]!: int.parse(m[2]!, radix: 16),
    };
  }

  void comparar(String tema, Paleta p) => test('$tema coincide con escritorio', () {
    final esperado = colores(tema);
    final aqui = <String, Color>{
      'primario': p.primario,
      'sobrePrimario': p.sobrePrimario,
      'fondo': p.fondo,
      'superficie': p.superficie,
      'panel': p.panel,
      'texto': p.texto,
      'textoTenue': p.textoTenue,
      'borde': p.borde,
      'error': p.error,
    };
    for (final MapEntry(:key, :value) in aqui.entries) {
      expect(value.toARGB32(), esperado[key], reason: key);
    }
  });

  comparar('temaNeoFyExperimental', Paleta.oscura);
  comparar('temaNeoFyExperimentalClaro', Paleta.clara);
}
