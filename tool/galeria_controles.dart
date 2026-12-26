// Galería de controles para capturas de QA visual en el binario real.
//
//   flutter build linux -t tool/galeria_controles.dart --release
//   NEOFY_TEMA=nocturno|claro  NEOFY_VISTA=ajustes|controles
//
// Monta la página de Ajustes real (PanelAjustes) con datos en memoria, o una
// hoja con el resto de controles de selección; no toca la cuenta ni la red.
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:neofy/core/app_config.dart';
import 'package:neofy/core/resource_monitor.dart';
import 'package:neofy/core/settings.dart';
import 'package:neofy/core/tema_store.dart';
import 'package:neofy/core/temas.dart';
import 'package:neofy/core/temas_incluidos.dart';
import 'package:neofy/core/traductor.dart';
import 'package:neofy/core/updater.dart';
import 'package:neofy/ui/controles_neofy.dart';
import 'package:neofy/ui/idioma_dialog.dart';
import 'package:neofy/ui/settings_dialog.dart';
import 'package:neofy/ui/temas_dialog.dart';
import 'package:neofy/ui/transiciones_ajustes.dart';

class _Cfg extends AppConfig {
  @override
  Future<void> save() async {}
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final config = _Cfg();
  final settings = Settings(config);
  await settings.setTransiciones(ModoTransicion.crossfade, 6);
  final temas = TemaStore(config);
  final traductor = Traductor(localeEfectivo: () => 'es_ES', simulado: true);
  final monitor = ResourceMonitor(pidsDeSidecars: () => const <int?>[]);
  final updater = Updater(instalaSolo: false);
  final tema = Platform.environment['NEOFY_TEMA'] == 'claro'
      ? temaNeoFyClaro
      : temaNeoFyNocturno;
  runApp(
    TraductorScope(
      notifier: traductor,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: construirThemeData(tema),
        home: Scaffold(
          body: Platform.environment['NEOFY_VISTA'] == 'controles'
              ? const _HojaDeControles()
              : PanelAjustes(
                  monitor: monitor,
                  settings: settings,
                  updater: updater,
                  enPagina: true,
                  onSalirParaActualizar: () async {},
                  apariencia: [
                    BotonDeTemas(temas: temas, settings: settings),
                    BotonDeIdioma(settings: settings),
                  ],
                  audio: [
                    CalidadDeAudio(
                      settings: settings,
                      onReiniciar: () async {},
                    ),
                    ConfiguracionDeTransiciones(settings: settings),
                    ReiniciarAudioDeNeoFy(onReiniciar: () async {}),
                  ],
                ),
        ),
      ),
    ),
  );
}

class _HojaDeControles extends StatefulWidget {
  const _HojaDeControles();

  @override
  State<_HojaDeControles> createState() => _HojaDeControlesState();
}

class _HojaDeControlesState extends State<_HojaDeControles> {
  var _cola = false;
  var _filtro = 'Canciones';
  var _voz = true;
  var _rendimiento = false;
  var _idioma = 'es_ES';
  double _desfase = 200;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            SegmentadoNeoFy<bool>(
              seleccion: _cola,
              onChanged: (v) => setState(() => _cola = v),
              segmentos: const [
                SegmentoNeoFy(valor: false, etiqueta: 'A continuación'),
                SegmentoNeoFy(valor: true, etiqueta: 'Recientes'),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              children: [
                for (final f in ['Todo', 'Artistas', 'Canciones', 'Playlists'])
                  FiltroNeoFy(
                    etiqueta: f,
                    seleccionado: _filtro == f,
                    onSelected: (_) => setState(() => _filtro = f),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            FilaInterruptorNeoFy(
              titulo: 'Modo rendimiento',
              subtitulo: 'Elimina las portadas por cuadrados de color',
              valor: _rendimiento,
              onChanged: (v) => setState(() => _rendimiento = v),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SegmentadoNeoFy<bool>(
                  expandir: false,
                  seleccion: true,
                  onChanged: (_) {},
                  segmentos: const [
                    SegmentoNeoFy(valor: false, etiqueta: 'Por letras'),
                    SegmentoNeoFy(valor: true, etiqueta: 'Por palabras'),
                  ],
                ),
                FilaInterruptorNeoFy(
                  compacto: true,
                  titulo: 'Sincronizar con voz',
                  valor: _voz,
                  onChanged: (v) => setState(() => _voz = v),
                ),
              ],
            ),
            const SizedBox(height: 8),
            DeslizadorNeoFy(
              etiqueta: 'Sincronización de esta canción',
              textoValor: '+${_desfase.round()} ms',
              valor: _desfase,
              min: -500,
              max: 500,
              divisiones: 10,
              onChanged: (v) => setState(() => _desfase = v),
            ),
            const SizedBox(height: 16),
            SelectorNeoFy<String>(
              valor: _idioma,
              onChanged: (v) => setState(() => _idioma = v),
              opciones: const [
                OpcionSelector(
                  valor: 'es_ES',
                  etiqueta: 'Español (España)',
                  traducir: false,
                ),
                OpcionSelector(
                  valor: 'en_US',
                  etiqueta: 'English (United States)',
                  traducir: false,
                ),
              ],
            ),
            const SizedBox(height: 16),
            FilaOpcionNeoFy(
              titulo: 'Español (España)',
              detalle: 'es_ES',
              elegida: _idioma == 'es_ES',
              onTap: () => setState(() => _idioma = 'es_ES'),
            ),
            FilaOpcionNeoFy(
              titulo: 'English (United States)',
              detalle: 'en_US',
              elegida: _idioma == 'en_US',
              onTap: () => setState(() => _idioma = 'en_US'),
            ),
          ],
        ),
      ),
    );
  }
}
