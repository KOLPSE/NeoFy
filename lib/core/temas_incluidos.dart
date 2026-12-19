import 'package:flutter/material.dart';

import 'app_config.dart';
import 'temas.dart';

const String kIdTemaDelSistema = kIdTemaSistema;

const Tema temaNeoFyNocturno = Tema(
  id: kIdTemaNocturno,
  nombre: 'NeoFy Nocturno',
  autor: 'NeoFy',
  descripcion: 'Negro y carbón, acentos verdes y portadas protagonistas.',
  brillo: BrilloDeTema.oscuro,
  incluido: true,
  radio: 10,
  radioBoton: 22,
  radioCaratula: 6,
  tipografia: Tipografia(pesoTitulos: 700),
  colores: Paleta(
    primario: Color(0xFF55DF79),
    sobrePrimario: Color(0xFF0C1910),
    fondo: Color(0xFF090909),
    superficie: Color(0xFF252525),
    panel: Color(0xFF161616),
    texto: Color(0xFFF7F7F7),
    textoTenue: Color(0xFFB8B8B8),
    borde: Color(0xFF595959),
    error: Color(0xFFFFA0AA),
  ),
);

const Tema temaNeoFyClaro = Tema(
  id: kIdTemaClaro,
  nombre: 'NeoFy Claro',
  autor: 'NeoFy',
  descripcion: 'Blanco y piedra suave, acentos verdes y portadas protagonistas.',
  brillo: BrilloDeTema.claro,
  incluido: true,
  radio: 10,
  radioBoton: 22,
  radioCaratula: 6,
  tipografia: Tipografia(pesoTitulos: 700),
  colores: Paleta(
    primario: Color(0xFF15803D),
    sobrePrimario: Color(0xFFFFFFFF),
    fondo: Color(0xFFEEF0EE),
    superficie: Color(0xFFE4E7E4),
    panel: Color(0xFFFFFFFF),
    texto: Color(0xFF111312),
    textoTenue: Color(0xFF555956),
    borde: Color(0xFFA2A8A4),
    error: Color(0xFFC62828),
  ),
);

/// Paleta oscura del diseño NeoFy (hasta la 1.7.3.115, «NeoFy Experimental»).
const Tema temaNeoFyExperimental = Tema(
  id: kIdTemaExperimental,
  nombre: 'NeoFy Oscuro',
  autor: 'NeoFy',
  descripcion: 'Negro puro, paneles carbón y acento verde.',
  brillo: BrilloDeTema.oscuro,
  incluido: true,
  radio: 8,
  radioBoton: 22,
  radioCaratula: 4,
  tipografia: Tipografia(familia: 'Figtree', pesoTitulos: 700),
  colores: Paleta(
    primario: Color(0xFF1ED760),
    sobrePrimario: Color(0xFF071A0E),
    fondo: Color(0xFF000000),
    superficie: Color(0xFF1F1F1F),
    panel: Color(0xFF121212),
    texto: Color(0xFFFFFFFF),
    textoTenue: Color(0xFFB3B3B3),
    borde: Color(0xFF363636),
    error: Color(0xFFFF8A95),
  ),
);

/// Paleta clara del diseño NeoFy. Mantiene la jerarquía del oscuro: fondo
/// entre paneles (`fondo`), paneles blancos (`panel`) y hover/tarjetas
/// (`superficie`). El verde se oscurece hasta 5,4:1 sobre blanco para que
/// la pista activa y los enlaces se lean.
const Tema temaNeoFyExperimentalClaro = Tema(
  id: kIdTemaExperimentalClaro,
  nombre: 'NeoFy Claro',
  autor: 'NeoFy',
  descripcion: 'Paneles blancos sobre gris claro y acento verde.',
  brillo: BrilloDeTema.claro,
  incluido: true,
  radio: 8,
  radioBoton: 22,
  radioCaratula: 4,
  tipografia: Tipografia(familia: 'Figtree', pesoTitulos: 700),
  colores: Paleta(
    primario: Color(0xFF117A35),
    sobrePrimario: Color(0xFFFFFFFF),
    fondo: Color(0xFFE6E6E6),
    superficie: Color(0xFFEFEFEF),
    panel: Color(0xFFFFFFFF),
    texto: Color(0xFF0F0F0F),
    textoTenue: Color(0xFF5E5E5E),
    borde: Color(0xFFD2D2D2),
    error: Color(0xFFC62828),
  ),
);

/// Temas retirados y a qué tema de NeoFy migra cada uno. Un `config.json`
/// antiguo puede traer cualquiera de estos ids; al cargar se sustituye por el
/// suyo y se guarda.
const Map<String, String> kTemasRetirados = {
  'claro': kIdTemaClaro,
  'oscuro': kIdTemaNocturno,
  'verde-claro': kIdTemaClaro,
  'verde-oscuro': kIdTemaNocturno,
  'azul-claro': kIdTemaClaro,
  'azul-oscuro': kIdTemaNocturno,
  'rojo-claro': kIdTemaClaro,
  'rojo-oscuro': kIdTemaNocturno,
  'material-claro': kIdTemaClaro,
  'material-oscuro': kIdTemaNocturno,
  'liquid-glass': kIdTemaNocturno,
};

const List<Tema> temasIncluidos = [
  temaNeoFyNocturno,
  temaNeoFyClaro,
  temaNeoFyExperimental,
  temaNeoFyExperimentalClaro,
];

/// Paleta que corresponde a un diseño y un brillo concretos.
Tema temaParaPreset(PresetDeInterfaz preset, {required bool oscuro}) {
  if (preset == PresetDeInterfaz.clasico) {
    return oscuro ? temaNeoFyNocturno : temaNeoFyClaro;
  }
  return oscuro ? temaNeoFyExperimental : temaNeoFyExperimentalClaro;
}

Tema? temaIncluidoPorId(String id) {
  for (final tema in temasIncluidos) {
    if (tema.id == id) return tema;
  }
  return null;
}
