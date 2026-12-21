import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// A1: pantalla vacia para medir el coste base de Flutter. Sin Material ni
/// plugins. Opciones de prueba con --dart-define:
///   NEOFY_ACCESOS=100       pinta 100 accesos ficticios bajo demanda.
///   NEOFY_PRUEBA_AUDIO=true botones para la senal de prueba del motor nativo.
const int _accesos = int.fromEnvironment('NEOFY_ACCESOS', defaultValue: 0);
const bool _pruebaAudio = bool.fromEnvironment('NEOFY_PRUEBA_AUDIO');

const _canal = MethodChannel('neofy/engine');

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
          child: _pruebaAudio
              ? const _PruebaAudio()
              : _accesos == 0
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

/// Dos botones: arrancan y paran la senal de prueba del servicio nativo. El
/// audio no pasa por Dart; esto solo envia ordenes.
class _PruebaAudio extends StatefulWidget {
  const _PruebaAudio();

  @override
  State<_PruebaAudio> createState() => _PruebaAudioState();
}

class _PruebaAudioState extends State<_PruebaAudio> {
  String _version = '...';

  @override
  void initState() {
    super.initState();
    _canal
        .invokeMethod<String>('version')
        .then((v) => setState(() => _version = v ?? '?'))
        .catchError((_) => setState(() => _version = 'motor no disponible'));
  }

  Widget _boton(String texto, String orden) => GestureDetector(
    onTap: () => _canal.invokeMethod<void>(orden),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
      color: const Color(0xFF2A2A2A),
      child: Text(texto, style: const TextStyle(color: Color(0xFFFFFFFF))),
    ),
  );

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 16,
      children: [
        Text(
          _version,
          style: const TextStyle(color: Color(0xFFB3B3B3), fontSize: 13),
        ),
        _boton('Senal de prueba', 'iniciar'),
        _boton('Parar', 'parar'),
      ],
    ),
  );
}
