import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/idioma.dart';
import '../core/memoria.dart';
import 'app.dart';
import 'biblioteca.dart';
import 'buscar.dart';
import 'coleccion.dart' show abrirPagina;
import 'dispositivos.dart';
import 'inicio.dart';
import 'reproductor.dart';
import 'tema.dart';
import 'version_youtube.dart';

/// Armazon: el contenido navega dentro y el minirreproductor y las pestañas se
/// quedan siempre abajo, como la barra de escritorio.
class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  late final _nav = ServiciosScope.de(context).navegador;
  late final AppLifecycleListener _ciclo;
  late final GuardaMemoria _memoria;
  final _pestana = ValueNotifier(0);
  final _estado = PageStorageBucket();

  String? _ultimoError;

  @override
  void initState() {
    super.initState();
    final s = ServiciosScope.de(context);
    s.motor.addListener(_avisarError);
    s.episodioSinAudio.addListener(_elegirEpisodio);
    _ciclo = AppLifecycleListener(
      onShow: s.mirarOtros,
      onHide: () {
        s.motor.anotarProgreso();
        unawaited(s.progreso?.guardar());
      },
    );
    _memoria = GuardaMemoria(s.motor);
  }

  /// Un fallo del motor se ve al momento; antes solo quedaba en el registro.
  void _avisarError() {
    final e = ServiciosScope.de(context).motor.error;
    if (e == _ultimoError) return;
    _ultimoError = e;
    if (e != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e)));
  }

  /// Con dudas se pregunta; si no está en YouTube se dice y se deja buscarlo.
  void _elegirEpisodio() {
    final e = ServiciosScope.de(context).episodioSinAudio.value;
    if (e == null) return;
    void abrir() => abrirPagina(context, PaginaVersionYouTube(pista: e.episodio));
    if (e.dudoso) return abrir();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 8),
        content: Text(tr('Este episodio no está en YouTube')),
        action: SnackBarAction(label: tr('Elegir en YouTube'), onPressed: abrir),
      ),
    );
  }

  @override
  void deactivate() {
    final s = ServiciosScope.de(context);
    s.motor.removeListener(_avisarError);
    s.episodioSinAudio.removeListener(_elegirEpisodio);
    super.deactivate();
  }

  @override
  void dispose() {
    _pestana.dispose();
    _ciclo.dispose();
    _memoria.dispose();
    super.dispose();
  }

  void _ir(int i) {
    _nav.currentState?.popUntil((r) => r.isFirst);
    _pestana.value = i;
  }

  Future<void> _atras() async {
    if (await _nav.currentState?.maybePop() ?? false) return;
    if (_pestana.value != 0) {
      _pestana.value = 0;
    } else {
      await SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (salio, _) {
      if (!salio) _atras();
    },
    child: Scaffold(
      resizeToAvoidBottomInset: false,
      body: Column(
        children: [
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeBottom: true,
              child: Navigator(
                key: _nav,
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  // Solo se monta la pestaña visible; PageStorage recuerda por
                  // donde iba cada una y los datos viven en Servicios.
                  builder: (_) => PageStorage(
                    bucket: _estado,
                    child: ValueListenableBuilder<int>(
                      valueListenable: _pestana,
                      builder: (_, i, _) => switch (i) {
                        0 => const PestanaInicio(),
                        1 => const PestanaBuscar(),
                        _ => const PestanaBiblioteca(),
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
          const _Estado(),
          const MiniReproductor(),
          ValueListenableBuilder<int>(
            valueListenable: _pestana,
            builder: (_, i, _) => _Pestanas(elegida: i, alElegir: _ir),
          ),
        ],
      ),
    ),
  );
}

/// Franja sobre el reproductor: sin conexion, cuenta sin Premium o musica en
/// otro dispositivo. Solo una a la vez, la que explica por que no suena.
class _Estado extends StatelessWidget {
  const _Estado();

  @override
  Widget build(BuildContext context) {
    final s = ServiciosScope.de(context);
    final motor = s.motor;
    final c = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([motor, s.otroDispositivo]),
      builder: (context, _) {
        final otro = s.otroDispositivo.value;
        final (String, String?)? aviso = motor.reconectando
            ? (tr('Sin conexión con Spotify. Se reintenta solo.'), null)
            : const {'free', 'open'}.contains(motor.cuenta) && !motor.usaLibre
            ? (tr('Esta cuenta no es Premium: Spotify no permite reproducir aquí.'), null)
            : otro != null
            ? (tr('Suena en {nombre}', {'nombre': otro}), tr('Escuchar aquí'))
            : null;
        if (aviso == null) return const SizedBox.shrink();
        final (texto, accion) = aviso;
        return Semantics(
          liveRegion: true,
          child: Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(8, 0, 8, 4),
            padding: EdgeInsets.fromLTRB(12, accion == null ? 8 : 0, 4, accion == null ? 8 : 0),
            decoration: BoxDecoration(
              color: c.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(kRadio),
            ),
            child: Row(
              children: [
                Expanded(child: Text(texto, style: TextStyle(fontSize: 13, color: c.onSurface))),
                if (accion != null)
                  TextButton(
                    onPressed: () async {
                      final mensajero = ScaffoldMessenger.of(context);
                      try {
                        await escucharAqui(s);
                      } catch (e) {
                        mensajero.showSnackBar(
                          SnackBar(content: Text('${tr('No se pudo cambiar de dispositivo')}: $e')),
                        );
                      }
                    },
                    child: Text(accion),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Pestanas extends StatelessWidget {
  const _Pestanas({required this.elegida, required this.alElegir});
  final int elegida;
  final ValueChanged<int> alElegir;

  static const _datos = [
    ('Inicio', Icons.home_outlined, Icons.home_rounded),
    ('Buscar', Icons.search_rounded, Icons.search_rounded),
    ('Biblioteca', Icons.library_music_outlined, Icons.library_music_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Row(
        children: [
          for (final (i, (texto, icono, activo)) in _datos.indexed)
            Expanded(
              child: Semantics(
                button: true,
                selected: i == elegida,
                child: InkWell(
                  onTap: () => alElegir(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          i == elegida ? activo : icono,
                          size: 26,
                          color: i == elegida ? c.onSurface : c.onSurfaceVariant,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          tr(texto),
                          maxLines: 1,
                          textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: i == elegida ? FontWeight.w700 : FontWeight.w400,
                            color: i == elegida ? c.onSurface : c.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
