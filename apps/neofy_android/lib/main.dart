import 'package:flutter/widgets.dart';

/// A1: pantalla vacia para medir el coste base de Flutter. Sin Material ni
/// plugins. Con `--dart-define=NEOFY_ACCESOS=100` pinta 100 accesos ficticios
/// bajo demanda (carga de la prueba "Carpetas local" del plan).
const int _accesos = int.fromEnvironment('NEOFY_ACCESOS', defaultValue: 0);

void main() => runApp(const NeofyAndroid());

class NeofyAndroid extends StatelessWidget {
  const NeofyAndroid({super.key});

  @override
  Widget build(BuildContext context) {
    return WidgetsApp(
      color: const Color(0xFF121212),
      builder: (context, _) => Directionality(
        textDirection: TextDirection.ltr,
        child: ColoredBox(
          color: const Color(0xFF121212),
          child: _accesos == 0
              ? const SizedBox.expand()
              : ListView.builder(
                  itemCount: _accesos,
                  itemBuilder: (_, i) => Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      'Acceso ficticio ${i + 1}',
                      style: const TextStyle(color: Color(0xFFFFFFFF)),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
