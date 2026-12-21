import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'biblioteca.dart';
import 'buscar.dart';
import 'inicio.dart';
import 'reproductor.dart';

/// Armazon: el contenido navega dentro y el minirreproductor y las pestañas se
/// quedan siempre abajo, como la barra de escritorio.
class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final _nav = GlobalKey<NavigatorState>();
  final _pestana = ValueNotifier(0);
  final _estado = PageStorageBucket();

  String? _ultimoError;

  @override
  void initState() {
    super.initState();
    ServiciosScope.de(context).motor.addListener(_avisarError);
  }

  /// Un fallo del motor se ve al momento; antes solo quedaba en el registro.
  void _avisarError() {
    final e = ServiciosScope.de(context).motor.error;
    if (e == _ultimoError) return;
    _ultimoError = e;
    if (e != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e)));
  }

  @override
  void deactivate() {
    ServiciosScope.de(context).motor.removeListener(_avisarError);
    super.deactivate();
  }

  @override
  void dispose() {
    _pestana.dispose();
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
                          texto,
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
