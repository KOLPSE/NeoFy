import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:neofy_core/traducciones_ui.dart';

import 'traducciones.dart';

/// Los mismos seis idiomas que escritorio. Los textos van en el APK: no se
/// traduce nada en linea.
const kIdiomas = {
  'es': 'Español',
  'en': 'English',
  'fr': 'Français',
  'de': 'Deutsch',
  'pt': 'Português',
  'it': 'Italiano',
};

/// Idioma en uso. Lo fija [Ajustes]; vacio en los ajustes = el del movil.
final ValueNotifier<String> idioma = ValueNotifier('es');

String idiomaEfectivo(String elegido, [String? delSistema]) {
  if (kIdiomas.containsKey(elegido)) return elegido;
  final l = (delSistema ?? Platform.localeName).toLowerCase();
  final codigo = l.length >= 2 ? l.substring(0, 2) : 'en';
  return switch (codigo) {
    'ca' || 'gl' || 'eu' => 'es',
    _ => kIdiomas.containsKey(codigo) ? codigo : 'en',
  };
}

/// Traduce un texto de la interfaz, escrito en español. `{clave}` se sustituye
/// por el valor de [valores].
String tr(String texto, [Map<String, Object?> valores = const {}]) {
  var s = texto;
  if (idioma.value != 'es') {
    s = kTraduccionesMovil[idioma.value]?[texto] ?? buscarTraduccionUiFijada(idioma.value, texto) ?? texto;
  }
  for (final MapEntry(:key, :value) in valores.entries) {
    s = s.replaceAll('{$key}', '$value');
  }
  return s;
}

/// «1 canción», «12 canciones».
String trCuenta(int n, String uno, String varios) => tr(n == 1 ? uno : varios, {'n': n});
