import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:neofy_android/core/almacen.dart';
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
  comparar('temaNeoFyNocturno', Paleta.clasicaOscura);
  comparar('temaNeoFyClaro', Paleta.clasicaClara);

  test('los textos se leen con cualquier diseño, brillo y acento', () {
    for (final clasico in [false, true]) {
      for (final acento in kAcentos.keys) {
        aspecto.value = (clasico: clasico, acento: acento);
        for (final brillo in Brightness.values) {
          final p = Paleta.actual(brillo);
          final c = construirTema(brillo).colorScheme;
          final caso = '$clasico $acento ${brillo.name}';
          for (final fondo in [p.fondo, p.panel, p.superficie, c.surfaceContainerHighest]) {
            expect(contraste(p.texto, fondo), greaterThan(4.5), reason: caso);
            expect(contraste(p.textoTenue, fondo), greaterThan(4.5), reason: caso);
          }
          expect(contraste(p.primario, p.panel), greaterThan(4.5), reason: caso);
          expect(contraste(p.sobrePrimario, p.primario), greaterThan(4.5), reason: caso);
        }
      }
    }
    aspecto.value = (clasico: false, acento: '');
  });
}
